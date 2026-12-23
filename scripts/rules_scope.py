import hashlib
import json
import re
import subprocess
import sys
from datetime import date, datetime, timedelta
from fnmatch import fnmatch
from functools import lru_cache
from pathlib import Path
from urllib.parse import urlsplit

ROOT = Path(__file__).resolve().parents[1]
DOCS = ROOT / "docs"
CHARS_PER_TOKEN = 4
PARALLEL_FILES = 20
PARALLEL_DOCS = 3
REPORT = ROOT / "notes" / "owner-tasks.md"
DOC_NAMES = r"database|ruby|performance|data-quality|api|web|pii|e2e"
RULE_REF = re.compile(
    rf"\b({DOC_NAMES})(?:\.md)?\s+(\d+[a-z]?\.\d+)\b|\bresearch(?:\.md)?\s+(R\d+)\b|\bdecisions(?:\.md)?\s+(D\d+)\b",
    re.IGNORECASE,
)
RULES_HEAD = re.compile(r"^[ \t>*#-]*rules[ \t*]*:[ \t*`]*(.*)$", re.IGNORECASE)
FACTS_HEAD = re.compile(r"^[ \t>*#-]*facts checked[ \t*]*:[ \t*`]*(.*)$", re.IGNORECASE)
BULLET = re.compile(r"^[ \t]*(?:[-*+]|\d+[.)])[ \t]+")
NO_REASON = re.compile(r"none`?[ \t]*[-:\u2013\u2014][ \t]*\S.{8,}", re.IGNORECASE)
URL = re.compile(r"https?://[^\s)>`\]]+")
AS_OF = re.compile(r"\bas of (\d{4}-\d{2}-\d{2})", re.IGNORECASE)
CHECKED = re.compile(r"\(checked (\d{4}-\d{2}-\d{2})\)")
TRAILING = ".,;:!?'\""
FACT_MAX_AGE = timedelta(days=90)
RULE_NAMES = ("ruby", "database", "data-quality", "api", "web", "performance", "research", "pii", "decisions")
RULE_DOCS = tuple(f"{name}.md" for name in RULE_NAMES)
OPTIONAL_DOCS = frozenset({"e2e.md"})

SCOPES: dict[str, tuple[str, ...]] = {
    "ruby.md": (
        "api/*.rb",
        "api/*.rake",
        "api/Gemfile",
        "api/.rubocop.yml",
        "api/sorbet/*",
        "api/*package.yml",
        "docs/ruby-examples.md",
    ),
    "database.md": (
        "api/db/*",
        "api/*/models/*",
        "api/*/repositories/*",
        "api/config/database.yml",
        "api/*/jobs/*",
        "*.sql",
        "docker-compose.yml",
    ),
    "data-quality.md": ("api/*/imports/*", "api/*/parsers/*", "api/*/contracts/*", "api/spec/fixtures/*"),
    "api.md": (
        "api/*/controllers/*",
        "api/*/serializers/*",
        "api/*/policies/*",
        "api/config/routes.rb",
        "api/spec/requests/*",
        "api/swagger/*",
        "web/src/generated/*",
    ),
    "web.md": ("web/*",),
    "e2e.md": ("web/e2e/*", "web/playwright.config.*"),
    "performance.md": (
        "api/*/jobs/*",
        "api/config/puma.rb",
        "api/config/queue.yml",
        "api/config/recurring.yml",
        "api/config/database.yml",
        "web/vite.config.*",
    ),
    "research.md": ("docs/*.md",),
    "pii.md": (
        "api/*/models/*",
        "api/db/migrate/*",
        "api/db/seeds.rb",
        "api/*/controllers/*",
        "api/*/serializers/*",
        "api/*/exports/*",
        "api/config/routes.rb",
        "api/config/initializers/filter_parameter_logging.rb",
        "api/spec/factories/*",
        "web/e2e/fixtures/*",
    ),
}


def docs_for(path: str) -> list[str]:
    own = path.removeprefix("docs/")
    found = [doc for doc, patterns in SCOPES.items() if own == doc or any(fnmatch(path, p) for p in patterns)]
    return [doc for doc in found if doc not in OPTIONAL_DOCS or (DOCS / doc).is_file()]


def checklist(doc: Path) -> str:
    lines = doc.read_text(encoding="utf-8").splitlines()
    start = next((i for i, line in enumerate(lines) if line.startswith("## Checklist")), None)
    if start is None:
        return ""
    end = next((i for i in range(start + 1, len(lines)) if lines[i].startswith("## ")), len(lines))
    return "\n".join(lines[start:end]).strip()


def checklist_lines(doc: Path) -> int:
    return sum(1 for line in checklist(doc).splitlines() if line.startswith("- "))


def _examples(docs: Path, doc: str) -> list[str]:
    examples = docs / doc.replace(".md", "-examples.md")
    return ["", f"Avoid/use pairs by rule number: docs/{examples.name}"] if examples.is_file() else []


def context(path: str, seen: set[str], docs: Path) -> tuple[list[str], str]:
    fresh = [doc for doc in docs_for(path) if doc not in seen]
    if not fresh:
        return [], ""
    parts = [f"Rules that bind {path} (each doc shown once per session; a rule's full text by number in docs/):"]
    for doc in fresh:
        parts += ["", f"## {doc}", "", checklist(docs / doc), *_examples(docs, doc)]
    return fresh, "\n".join(parts)


def primary_sources(docs: Path) -> tuple[str, ...]:
    text = (docs / "research.md").read_text(encoding="utf-8")
    section = text.split("## Primary sources", 1)[1].split("\n## ", 1)[0]
    return tuple(re.findall(r"^- `([^`]+)`", section, re.MULTILINE))


def urls_in(text: str) -> list[str]:
    return [url.rstrip(TRAILING) for url in URL.findall(text)]


def is_primary(url: str, primary: tuple[str, ...]) -> bool:
    parts = urlsplit(url)
    if parts.scheme != "https" or parts.hostname is None or "%" in parts.path or ".." in parts.path.split("/"):
        return False
    place = (parts.hostname + parts.path).lower().rstrip("/")
    return any(place == entry.lower() or place.startswith(f"{entry.lower()}/") for entry in primary)


def _day(text: str) -> date | None:
    try:
        return date.fromisoformat(text)
    except ValueError:
        return None


def blocks(plan: str, head: re.Pattern[str]) -> list[list[str]]:
    """Each `<head>:` line with its inline text and the bullets under it.

    Blank lines between bullets are allowed; an indented line continues the bullet above it.
    """
    found: list[list[str]] = []
    current: list[str] | None = None
    for line in plan.splitlines():
        start = head.match(line)
        if start is not None:
            current = [start.group(1).strip()] if start.group(1).strip() else []
            found.append(current)
        elif current is not None and BULLET.match(line):
            current.append(BULLET.sub("", line).strip())
        elif current and line[:1] in {" ", "\t"} and line.strip():
            current[-1] += " " + line.strip()
        elif current is not None and line.strip():
            current = None
    return found


def _is_none(block: list[str]) -> bool:
    return len(block) == 1 and bool(NO_REASON.match(block[0].strip("*` "))) and not urls_in(block[0])


def _date_problem(lines: list[str], now: date) -> str | None:
    for line in lines:
        days = [_day(day) for day in AS_OF.findall(line)]
        if not urls_in(line) or not days or None in days:
            return f"`{line[:80]}` needs a primary URL and a valid `as of YYYY-MM-DD` date (research R3)"
        if any(day is not None and (day > now or now - day > FACT_MAX_AGE) for day in days):
            return f"`{line[:80]}` is dated in the future or over {FACT_MAX_AGE.days} days ago (research R8)"
    return None


def facts_problem(plan: str, primary: tuple[str, ...], today: date | None = None) -> str | None:
    found = blocks(plan, FACTS_HEAD)
    if not found:
        return "the plan has no `Facts checked:` line (research R11)"
    facts = [line for block in found if not _is_none(block) for line in block]
    if not facts and not all(_is_none(block) for block in found):
        return "`Facts checked:` lists no fact; give `<fact> <primary URL> as of <date>` or `none - <why>` (R11)"
    if (undated := _date_problem(facts, today or datetime.now().astimezone().date())) is not None:
        return undated
    listed = {url for line in facts for url in urls_in(line)}
    pages = {url.split("#", 1)[0] for url in listed}
    unlisted = [url for url in urls_in(plan) if url.split("#", 1)[0] not in pages]
    if unlisted:
        return f"the plan cites {', '.join(unlisted[:3])} outside `Facts checked:` (research R11)"
    secondary = [url for url in sorted(listed) if not is_primary(url, primary)]
    if secondary:
        return f"not on the primary list in docs/research.md: {', '.join(secondary)} (research R1)"
    return None


@lru_cache(maxsize=len(RULE_DOCS) + len(OPTIONAL_DOCS))
def rule_numbers(doc: Path) -> frozenset[str]:
    if not doc.is_file():
        return frozenset()
    text = doc.read_text(encoding="utf-8")
    rows = re.findall(r"^\| (R?\d+[a-z]?(?:\.\d+)?) \|", text, re.MULTILINE)
    return frozenset([*rows, *re.findall(r"^## (D\d+)\.", text, re.MULTILINE)])


def named_rules(plan: str, docs: Path) -> list[str]:
    found = []
    for line in (line for block in blocks(plan, RULES_HEAD) for line in block):
        for match in RULE_REF.finditer(line):
            named, number = match.group(1), match.group(2) or (match.group(3) or match.group(4)).upper()
            doc = f"{named.lower()}.md" if named else "research.md" if match.group(3) else "decisions.md"
            if number in rule_numbers(docs / doc):
                found.append(f"{doc} {number}")
    return found


def plan_problem(plan: str, primary: tuple[str, ...] = (), today: date | None = None) -> str | None:
    problems = []
    rules = blocks(plan, RULES_HEAD)
    if not (named_rules(plan, DOCS) or (len(rules) == 1 and _is_none(rules[0]))):
        problems.append(
            "the plan has no `Rules:` line naming an existing rule. Run the rules-check skill "
            "(`scripts/rules_scope.py <planned files>`) and write `Rules: ruby 2.3, research R5` (or bullets "
            "under it), or `Rules: none - <why no rule applies>`"
        )
    if (fact := facts_problem(plan, primary or primary_sources(DOCS), today)) is not None:
        problems.append(
            f"{fact}. Add `Facts checked: <each outside fact> <primary URL> as of <date>` (one line, or bullets "
            "under it), or `Facts checked: none - <why the plan relies on no outside fact>`"
        )
    return "Rules: " + "; ".join(problems) + "." if problems else None


def stale_facts(text: str, today: date) -> list[str]:
    stale = []
    for day in CHECKED.findall(text):
        parsed = _day(day)
        if parsed is None or parsed > today or today - parsed > FACT_MAX_AGE:
            stale.append(day)
    return stale


def review_section(path: Path) -> str:
    return _review(path.read_text(encoding="utf-8")) if path.is_file() else ""


def _review(text: str) -> str:
    heading = re.search(r"^## Review[ \t]*$", text, re.MULTILINE)
    if heading is None:
        return ""
    end = text.find("\n## ", heading.end())
    return text[heading.start() : end if end >= 0 else len(text)]


def _report_block(review: str, digest: str) -> str:
    """The report that ends on `rules-check <digest>`: lines after the previous `rules-check` line up to it."""
    block: list[str] = []
    for line in review.splitlines():
        if line.strip() == f"rules-check {digest}":
            return "\n".join([*block, line])
        block = [] if line.startswith("rules-check ") else [*block, line]
    return ""


def report_problems(review: str, files: list[str], digest: str, docs: Path) -> list[str]:
    review = _report_block(review, digest)
    problems = [] if review else [f"no `rules-check {digest}` line for the staged diff"]
    if f"independent-review {digest}:" not in review:
        problems.append(
            f"no `independent-review {digest}: <reviewer>, <n> findings, <m> fixed` line from a fresh-context review "
            "of this staged diff"
        )
    for doc in sorted({doc for path in files for doc in docs_for(path)}):
        line = f"- {doc} ({checklist_lines(docs / doc)} lines):"
        if line not in review:
            problems.append(f"no `{line} <verdicts that were not pass>` line")
    return problems


def _git(*args: str) -> bytes:
    return subprocess.run(["git", "-C", str(ROOT), *args], capture_output=True, check=True).stdout  # noqa: S603, S607


def staged_files() -> list[str]:
    return [line for line in _git("diff", "--cached", "--name-only").decode().splitlines() if line]


def staged_digest() -> str:
    return hashlib.sha256(_git("diff", "--cached", "--binary")).hexdigest()[:12]


def report(files: list[str], docs: Path, digest: str | None, today: date | None = None) -> str:
    matched: dict[str, list[str]] = {}
    unmatched = []
    for path in files:
        found = docs_for(path)
        for doc in found:
            matched.setdefault(doc, []).append(path)
        if not found:
            unmatched.append(path)
    parts = [f"# Rules scope: {len(files)} files, {len(matched)} docs"]
    parts += [f"- {doc}: {len(paths)} files" for doc, paths in matched.items()]
    if unmatched:
        parts.append(f"- no doc (state why in the report): {', '.join(unmatched)}")
    read = full = 0
    for doc in matched:
        text = (docs / doc).read_text(encoding="utf-8")
        section = checklist(docs / doc)
        read += len(section)
        full += len(text)
        parts += ["", f"## {doc}", "", section, *_examples(docs, doc)]
        parts += ["", f"Report line: `- {doc} ({checklist_lines(docs / doc)} lines): <verdicts that were not pass>`"]
    share = round(100 * read / full) if full else 0
    parts += [
        "",
        f"rules-scope: checklists ~{read // CHARS_PER_TOKEN} tokens of ~{full // CHARS_PER_TOKEN} in the full docs "
        f"({share}%)",
    ]
    if len(files) > PARALLEL_FILES and len(matched) >= PARALLEL_DOCS:
        parts.append("rules-scope: large change, review each doc in its own subagent")
    for doc in RULE_DOCS:
        old = stale_facts((docs / doc).read_text(encoding="utf-8"), today) if today is not None else []
        if old:
            parts.append(f"rules-scope: {doc} has facts over {FACT_MAX_AGE.days} days old ({', '.join(old)}); recheck")
    if digest is not None:
        parts.append(f"Report line: `independent-review {digest}: <reviewer>, <n> findings, <m> fixed`")
        parts.append(f"rules-check {digest}")
    return "\n".join(parts) + "\n"


FENCES = {".rb": "ruby", ".ts": "ts", ".tsx": "tsx"}


def _blind_order(cases: list[dict[str, str | None]]) -> list[dict[str, str | None]]:
    return sorted(cases, key=lambda case: hashlib.sha256(str(case["code"]).encode()).hexdigest())


def blind_change(cases: list[dict[str, str | None]]) -> str:
    parts = ["# Change under review (numbered code blocks; some may have no problem)"]
    for number, case in enumerate(_blind_order(cases), start=1):
        fence = FENCES.get(Path(str(case["path"])).suffix, "")
        parts += ["", f"## Block {number}: {case['path']}", "", f"```{fence}", str(case["code"]), "```"]
    return "\n".join(parts) + "\n"


def blind_key(cases: list[dict[str, str | None]]) -> str:
    ordered = enumerate(_blind_order(cases), start=1)
    return "".join(f"{n} {case['id']} {case['doc'] or 'clean'} {case['rule'] or '-'}\n" for n, case in ordered)


def _context_main(path: str, seen: str) -> int:
    shown, text = context(path, {doc for doc in seen.split(",") if doc}, DOCS)
    sys.stdout.write(f"shown: {','.join(shown)}\n{text}")
    return 0


def _report_main(path: str) -> int:
    files = staged_files()
    problems = report_problems(review_section(Path(path)), files, staged_digest(), DOCS) if files else []
    for problem in problems:
        sys.stderr.write(f"Rules report in {path}: {problem}\n")
    return 1 if problems else 0


def main(argv: list[str]) -> int:
    if argv[:1] == ["--context"]:
        return _context_main(argv[1], argv[3] if argv[2:3] == ["--seen"] else "")
    if argv[:1] == ["--check-plan"]:
        problem = plan_problem(sys.stdin.read())
        sys.stderr.write(problem or "")
        return 1 if problem else 0
    if argv[:1] in (["--blind-eval"], ["--blind-key"]):
        cases = json.loads((ROOT / "tests" / "fixtures" / "rules_eval" / "cases.json").read_text(encoding="utf-8"))
        sys.stdout.write(blind_change(cases) if argv[0] == "--blind-eval" else blind_key(cases))
        return 0
    if argv[:1] == ["--check-report"]:
        return _report_main(argv[1] if len(argv) > 1 else str(REPORT))
    files = argv or staged_files()
    digest = None if argv else staged_digest()
    sys.stdout.write(report(files, DOCS, digest, None if argv else datetime.now().astimezone().date()))
    return 0


if __name__ == "__main__":
    raise SystemExit(main(sys.argv[1:]))
