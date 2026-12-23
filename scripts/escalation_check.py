import argparse
import re
import subprocess
import sys
from collections.abc import Callable
from dataclasses import dataclass
from fnmatch import fnmatchcase
from pathlib import PurePosixPath

MIGRATION = re.compile(r"^api/db/migrate/\d{14}_[^/]+\.rb$")
PROTECTED: tuple[tuple[str, str], ...] = (
    ("api/Gemfile", "dependencies"),
    ("api/Gemfile.lock", "locked dependencies"),
    ("web/package.json", "web dependencies"),
    ("web/package-lock.json", "locked web dependencies"),
    ("api/config/credentials*", "encrypted credentials"),
    ("api/config/initializers/filter_parameter_logging.rb", "the PII filter of logs and errors"),
    ("api/config/ci.rb", "local CI steps"),
    ("api/.rubocop.yml", "lint rules"),
    ("api/packwerk.yml", "architecture boundaries"),
    ("api/package.yml", "architecture boundaries"),
    ("api/packs/**/package.yml", "architecture boundaries"),
    ("lefthook.yml", "quality gates"),
    ("api/bin/rspec", "the test gate and its marker"),
    ("api/.rspec", "the test gate"),
    ("api/spec/spec_helper.rb", "the test gate"),
    ("api/spec/rails_helper.rb", "the test gate"),
    ("api/spec/support/", "the test gate"),
    ("api/sorbet/config", "type checking"),
    ("web/scripts/vitest-marked.mjs", "the test gate and its marker"),
    ("web/vite.config.ts", "the test gate"),
    ("web/eslint.config.ts", "lint rules"),
    ("web/tsconfig*.json", "type checking"),
    ("web/knip.json", "dead-code checks"),
    ("web/playwright.config.ts", "the e2e gate"),
    ("var/", "test markers the Stop hook trusts"),
    ("docker-compose.yml", "database and service images"),
    (".github/", "CI"),
    ("scripts/", "harness and gates"),
    (".claude/settings.json", "agent harness"),
    (".claude/agents/", "agent harness"),
    (".claude/skills/", "agent harness"),
    (".claude/rules/", "agent harness"),
    (".claude/context/", "critical context the hooks inject"),
    (".claude/agent-memory/", "what the reviewer learned"),
)
NEVER_COMMITTED = ("api/config/master.key", "api/config/credentials/*.key", "*.pem", ".env", ".env.*")
EXAMPLE_ENV = ".env.example"
COMMENT_OR_STRING = re.compile(r"(\"(?:[^\"\\\n]|\\.)*\"|'(?:[^'\\\n]|\\.)*')|#[^\n]*")
BLOCK_COMMENT = re.compile(r"^=begin\b.*?^=end\b[^\n]*", re.MULTILINE | re.DOTALL)
ROLLBACK_BLOCK = re.compile(r"^(\s*)(?:def\s+down\b(?!\s*=)|\w+\.down\s+do\b)")
ROLLBACK_LINE = re.compile(r"^\s*(?:def\s+down\b\s*=|\w+\.down\s*\{)")
HEREDOC = re.compile(r"<<[~-]?(['\"]?)(\w+)\1")
EXECUTE = re.compile(r"\b(?:execute|exec_query|exec_update|exec_delete)\b\s*\(?\s*(.?)")
STRING = re.compile(r"\"((?:[^\"\\\n]|\\.)*)\"|'((?:[^'\\\n]|\\.)*)'")
LOSSY_CALLS: tuple[tuple[re.Pattern[str], str], ...] = (
    (re.compile(r"\bremove_columns?\b"), "remove_column"),
    (re.compile(r"\bremove_(?:reference|belongs_to|timestamps)\b"), "remove_reference/remove_timestamps"),
    (re.compile(r"\bdrop_(?:join_)?table\b"), "drop_table"),
    (re.compile(r"\brename_column\b"), "rename_column"),
    (re.compile(r"\brename_table\b"), "rename_table"),
    (re.compile(r"\bchange_column\b"), "change_column"),
    (re.compile(r"\b\w+\.(?:remove|remove_references|remove_belongs_to|remove_timestamps)\b"), "t.remove"),
    (re.compile(r"\b\w+\.rename\b"), "t.rename"),
    (re.compile(r"\b\w+\.change\b"), "t.change"),
    (re.compile(r"\bcreate_(?:join_)?table\b[^\n]*\bforce:\s*(?:true|:cascade)"), "create_table force:"),
    (re.compile(r"\b(?:delete_all|destroy_all|delete_by|destroy_by)\b"), "delete_all/destroy_all"),
    (re.compile(r"\b(?:update_all|update_columns|update_column)\b"), "update_all/update_columns"),
    (re.compile(r"\bdrop_schema\b"), "drop_schema"),
    (re.compile(r"\bdrop_enum\b"), "drop_enum"),
    (re.compile(r"\bdrop_view\b[^\n]*\b(?:cascade|force)\b"), "drop_view cascade/force"),
    (re.compile(r"\btruncate(?:_tables?)?\b"), "truncate"),
)
UNIQUE_INDEX_REMOVAL = re.compile(r"\bremove_index\b[^\n]*unique", re.IGNORECASE)
INDEX_REMOVAL = re.compile(r"\bremove_index\b")
REBUILDABLE_DROPS = frozenset({"VIEW", "MATERIALIZED", "INDEX", "TRIGGER", "FUNCTION", "PROCEDURE", "POLICY"})
TABLE_SAFE_DROPS = frozenset({"CONSTRAINT", "DEFAULT", "IDENTITY", "EXPRESSION"})
IDENT = r'(?:"[^"]+"|\w+)'
SQL_NOISE = re.compile(r"--[^\n]*|/\*.*?\*/|'(?:[^']|'')*'|\$(\w*)\$.*?\$\1\$", re.DOTALL)
TABLE_DROP = re.compile(rf"\bDROP\s+({IDENT})(?:\s+({IDENT}))?", re.IGNORECASE)
TYPE_CHANGE = re.compile(rf"\bALTER\s+(?:COLUMN\s+)?{IDENT}\s+(?:SET\s+DATA\s+)?TYPE\b", re.IGNORECASE)
RENAME = re.compile(r"\bRENAME\b(?!\s+CONSTRAINT\b)", re.IGNORECASE)


@dataclass(frozen=True)
class Change:
    status: str
    path: str
    old: str | None = None


@dataclass(frozen=True)
class Finding:
    path: str
    reason: str
    blocking: bool


def parse_name_status(raw: str) -> list[Change]:
    fields = [field for field in raw.split("\0") if field]
    changes: list[Change] = []
    i = 0
    while i + 1 < len(fields):
        status = fields[i]
        if status[0] in "RC" and i + 2 < len(fields):
            changes.append(Change(status, fields[i + 2], fields[i + 1]))
            i += 3
        else:
            changes.append(Change(status, fields[i + 1]))
            i += 2
    return changes


def _alter_table_losses(statement: str) -> list[str]:
    found: list[str] = []
    for match in TABLE_DROP.finditer(statement):
        target, following = match.group(1).upper(), (match.group(2) or "").upper()
        if target not in TABLE_SAFE_DROPS and not (target == "NOT" and following == "NULL"):
            found.append("DROP COLUMN")
    if TYPE_CHANGE.search(statement):
        found.append("ALTER COLUMN ... TYPE")
    if RENAME.search(statement):
        found.append("RENAME")
    return found


def _statement_losses(statement: str) -> list[str]:
    words = statement.upper().split()
    head = words[0]
    if head == "DROP":
        target = words[1] if len(words) > 1 else ""
        if target in REBUILDABLE_DROPS and "CASCADE" not in words:
            return []
        return [f"DROP {target}" + (" ... CASCADE" if "CASCADE" in words else "")]
    if head in {"TRUNCATE", "DELETE", "UPDATE"}:
        return [{"TRUNCATE": "TRUNCATE", "DELETE": "DELETE FROM", "UPDATE": "UPDATE"}[head]]
    if head == "DO":
        return ["DO block (not analysed)"]
    if words[:2] == ["ALTER", "TABLE"]:
        return _alter_table_losses(statement)
    return []


def destructive_sql(sql: str) -> list[str]:
    statements = [part.strip() for part in SQL_NOISE.sub(" ", sql).split(";") if part.strip()]
    return sorted({loss for statement in statements for loss in _statement_losses(statement)})


def _decommented(source: str) -> str:
    text = BLOCK_COMMENT.sub("", source)
    return COMMENT_OR_STRING.sub(lambda match: match.group(1) or "", text)


def _without_rollback(lines: list[str]) -> list[str]:
    """The lines a forward run executes: `def down` and `dir.down` bodies only run on a rollback."""
    kept: list[str] = []
    closing: re.Pattern[str] | None = None
    for line in lines:
        if closing is not None:
            if closing.match(line):
                closing = None
            continue
        if ROLLBACK_LINE.match(line):
            continue
        block = ROLLBACK_BLOCK.match(line)
        if block is not None:
            closing = re.compile(rf"^{re.escape(block.group(1))}end\b")
            continue
        kept.append(line)
    return kept


def _split_heredocs(lines: list[str]) -> tuple[list[str], list[tuple[int, str]]]:
    """Code lines with heredoc bodies blanked, and each heredoc body with the line that opened it."""
    code: list[str] = []
    bodies: list[tuple[int, str]] = []
    index = 0
    while index < len(lines):
        line = lines[index]
        code.append(line)
        opened = HEREDOC.search(line)
        index += 1
        if opened is None:
            continue
        end = re.compile(rf"^\s*{re.escape(opened.group(2))}\s*$")
        body: list[str] = []
        while index < len(lines) and not end.match(lines[index]):
            body.append(lines[index])
            code.append("")
            index += 1
        bodies.append((len(code) - len(body) - 1, "\n".join(body)))
    return code, bodies


def _executed_sql(code: list[str], bodies: list[tuple[int, str]]) -> tuple[list[str], bool]:
    """The SQL each `execute` runs, and whether one passes something this check cannot read."""
    heredoc_at = dict(bodies)
    found: list[str] = []
    unread = False
    for number, line in enumerate(code):
        for call in EXECUTE.finditer(line):
            rest = line[call.start(1) :]
            literal = STRING.match(rest)
            if rest.startswith("<<") and number in heredoc_at:
                found.append(heredoc_at[number])
            elif literal is not None and "#{" not in literal.group(0):
                found.append(literal.group(1) if literal.group(1) is not None else literal.group(2))
            else:
                unread = True
    return found, unread


WIDENING = re.compile(r"^\s*\w+\.change\s+:(\w+),\s*:string,\s*limit:\s*(\d+)(.*)$")


def _string_limits(lines: list[str]) -> dict[str, tuple[int, str]]:
    found = (WIDENING.match(line) for line in lines)
    return {match.group(1): (int(match.group(2)), match.group(3).strip()) for match in found if match}


def _without_widenings(forward: list[str], every: list[str]) -> list[str]:
    """Drops a forward `t.change` that only raises a string column's limit, as its own rollback proves."""
    rollback = [line for line in every if line not in forward]
    before = _string_limits(rollback)

    def widens(line: str) -> bool:
        match = WIDENING.match(line)
        if match is None or match.group(1) not in before:
            return False
        old_limit, old_rest = before[match.group(1)]
        return int(match.group(2)) > old_limit and match.group(3).strip() == old_rest

    return [line for line in forward if not widens(line)]


def destructive_statements(source: str) -> list[str]:
    """The data-losing operations a Rails migration runs forward, by DSL call and by the SQL it executes."""
    every = _decommented(source).splitlines()
    lines = _without_widenings(_without_rollback(every), every)
    code, bodies = _split_heredocs(lines)
    sql, unread = _executed_sql(code, bodies)
    dsl = STRING.sub('""', "\n".join(code))
    found = {name for pattern, name in LOSSY_CALLS if pattern.search(dsl)}
    if UNIQUE_INDEX_REMOVAL.search("\n".join(code)):
        found.add("remove_index of a unique index")
    found |= {f"execute {loss}" for text in sql for loss in destructive_sql(text)}
    if unread:
        found.add("execute (not analysed)")
    return sorted(found)


def index_removals(source: str) -> bool:
    code = "\n".join(_without_rollback(_decommented(source).splitlines()))
    return INDEX_REMOVAL.search(STRING.sub('""', code)) is not None and UNIQUE_INDEX_REMOVAL.search(code) is None


def _matches(path: str, pattern: str) -> bool:
    if pattern.endswith("/"):
        return path.startswith(pattern)
    return fnmatchcase(path, pattern)


def _protected_reason(path: str) -> str | None:
    return next((reason for pattern, reason in PROTECTED if _matches(path, pattern)), None)


def _never_committed(path: str) -> bool:
    name = PurePosixPath(path).name
    if name == EXAMPLE_ENV:
        return False
    return any(_matches(path, pattern) or fnmatchcase(name, pattern) for pattern in NEVER_COMMITTED)


def _new_migration(change: Change, read_new: Callable[[str], str]) -> Finding | None:
    source = read_new(change.path)
    lossy = destructive_statements(source)
    if lossy:
        return Finding(change.path, "loses data: " + ", ".join(lossy), True)
    if index_removals(source):
        return Finding(change.path, "removes an index; check it was not the one keeping a column unique", False)
    return None


def _migration_finding(change: Change, read_new: Callable[[str], str]) -> Finding | None:
    if change.status.startswith("R"):
        same_name = change.old is not None and PurePosixPath(change.old).name == PurePosixPath(change.path).name
        if change.status == "R100" and same_name and MIGRATION.match(change.path):
            lossy = destructive_statements(read_new(change.path))
            if lossy:
                return Finding(change.path, "moved into migrations and loses data: " + ", ".join(lossy), True)
            return Finding(change.path, f"migration moved unchanged (from {change.old})", False)
        return Finding(change.path, f"moves an applied migration (from {change.old})", True)
    if change.status != "A":
        return Finding(change.path, "changes an applied migration; add a new timestamped one", True)
    return _new_migration(change, read_new)


def review(changes: list[Change], read_new: Callable[[str], str]) -> list[Finding]:
    findings: list[Finding] = []
    for change in changes:
        if MIGRATION.match(change.path) or (change.old and MIGRATION.match(change.old)):
            finding = _migration_finding(change, read_new)
            if finding:
                findings.append(finding)
            continue
        reasons = ["deleted"] if change.status == "D" else []
        protected = _protected_reason(change.path) or (change.old and _protected_reason(change.old))
        if protected:
            reasons.append(f"protected path ({protected})")
        if protected and change.old:
            reasons.append(f"moved from {change.old}")
        secret = change.status != "D" and _never_committed(change.path)
        if secret:
            reasons.append("a key or secret file; it must never reach git")
        if reasons:
            findings.append(Finding(change.path, ", ".join(reasons), secret))
    return findings


def format_report(findings: list[Finding]) -> str:
    if not findings:
        return "escalation-check: nothing for the owner to look at first\n"
    blocking = sum(f.blocking for f in findings)
    lines = [f"escalation-check: {len(findings)} for the owner to look at first, {blocking} blocking"]
    lines += [f"  {'BLOCK' if f.blocking else 'LOOK '}  {f.path}: {f.reason}" for f in findings]
    if blocking:
        lines.append("  intended? commit with LEFTHOOK_EXCLUDE=escalation-check and say why in the message")
    return "\n".join(lines) + "\n"


class GitError(RuntimeError):
    def __init__(self, args: tuple[str, ...], stderr: bytes) -> None:
        super().__init__(f"git {' '.join(args)}: {stderr.decode('utf-8', 'replace').strip()}")


def _git(*args: str) -> str:
    result = subprocess.run(["git", *args], capture_output=True, check=False)  # noqa: S603, S607
    if result.returncode != 0:
        raise GitError(args, result.stderr)
    return result.stdout.decode("utf-8", "replace")


def main(argv: list[str] | None = None) -> int:
    parser = argparse.ArgumentParser(description="Point the owner at the changes a person must look at first.")
    parser.add_argument("--base", help="compare <base>...HEAD instead of the staged changes")
    parser.add_argument("--block", action="store_true", help="exit 1 when a blocking rule fires")
    args = parser.parse_args(argv)
    diff = ["diff", "--name-status", "-z", "-M", f"{args.base}...HEAD" if args.base else "--cached"]
    revision = "HEAD" if args.base else ""
    try:
        findings = review(parse_name_status(_git(*diff)), lambda path: _git("show", f"{revision}:{path}"))
    except GitError as error:
        sys.stdout.write(f"escalation-check: could not read the changes ({error})\n")
        return 2
    sys.stdout.write(format_report(findings))
    return 1 if args.block and any(f.blocking for f in findings) else 0


if __name__ == "__main__":
    raise SystemExit(main())
