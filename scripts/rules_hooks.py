"""Claude Code hooks of this repo; registered in .claude/settings.json, standard library only.

At session start and after a compaction it puts `.claude/context/critical.md` back in context.
The commit gate is not here: the lefthook pre-commit command `rules-report` runs `rules_scope.py --check-report`
on the digest of the index git is about to commit, whatever command or wrapper started the commit.
Every Edit/Write/MultiEdit/NotebookEdit of product code (`api/app/`, `api/lib/`, `api/config/`, `api/db/migrate/`,
`api/packs/`, `web/src/`) in a session or its subagents needs a valid plan in `notes/plans/<session_id>.md`; a plan
mode plan is written there once ExitPlanMode succeeds. A shell command is not refused before it runs; after a Bash
command, the files it changed (`tool_response.bashEditDiff`, Claude Code 2.1.269+) raise the Stop flag like an
edit, and product code changed without a plan is named back to Claude (PowerShell sends no such list). The
`reviewer` subagent may write only its own memory folder. A UNC, `\\??\\` or volume path with a folder named like
this repo (or an 8.3 short name) followed by a product folder is refused, wherever that folder is. The plan check
fails closed. An error inside the edit check denies when the input may name product code; a hook that cannot
start or times out blocks every edit (`onFailure: "block"`): Claude may not edit this file, the owner repairs it.
The Stop hook sends Claude back once per turn when this session edited Ruby (`.rb`, `.rake` under `api/app`,
`api/lib`, `api/config`, `api/db`, `api/packs`, `api/spec`) or TypeScript (`.ts`, `.tsx` under `web/src`,
`web/tests`) and a file of that kind changed after its last green run: `var/rspec-passed` for Ruby,
`var/vitest-passed` for TypeScript, each written by its runner only on a run with no failure and at least one
example. A file counts as changed after the run when it is more than 5 seconds newer than the UTC time on the
marker's first line (or the marker's mtime, whichever is earlier). Playwright specs under `web/e2e/` need the
compose stack and raise no flag. It lets the stop through when Claude is already continuing because of a stop
hook, and on any error of its own. A Bash edit raises the flag from its `bashEditDiff`; a PowerShell edit does
not (once it is raised, the newest file counts however it was written), and a green run of a few spec files counts.
"""

import json
import os
import re
import sys
import tempfile
from dataclasses import dataclass
from datetime import UTC, datetime
from pathlib import Path

import rules_scope

STATE = Path(tempfile.gettempdir()) / "claude-rules-context"
SAFE = re.compile(r"[^\w.-]")
GUARDED = ("api/app/", "api/lib/", "api/config/", "api/db/migrate/", "api/packs/", "web/src/")
GUARDED_PARTS = tuple(tuple(folder.rstrip("/").split("/")) for folder in GUARDED)
PATH_KEYS = ("file_path", "notebook_path")
DEVICE_PREFIX = re.compile(r"^[\\/]{2}[?.][\\/](?=[A-Za-z]:)")
MAYBE_GUARDED = re.compile(r"(?:^|[\\/\"]|(?:^|\")[A-Za-z]:)(?:api|src)(?:[ .]+|:[^\\/\"]*)?[\\/]", re.IGNORECASE)
DRIVE_RELATIVE = re.compile(r"^(?:[A-Za-z]:|[\\/])")
SEPARATORS = re.compile(r"[\\/]+")
SHORT = re.compile(r"^[^~]{1,6}~\d+$")
OFF_DRIVE = re.compile(r"^(?:[\\/]{2}(?![?.][\\/][A-Za-z]:)|[\\/]\?\?[\\/])")
ODD_PLACE = "?"
REVIEWER = "reviewer"
SKEW_SECONDS = 5.0
REVIEWER_MEMORY = ".claude/agent-memory/reviewer/"
CRITICAL = rules_scope.ROOT / ".claude" / "context" / "critical.md"


@dataclass(frozen=True)
class Suite:
    name: str
    folders: tuple[str, ...]
    suffixes: tuple[str, ...]
    command: str

    @property
    def marker(self) -> Path:
        return Path("var") / f"{self.name}-passed"

    def covers(self, relative: str) -> bool:
        folded = relative.casefold()
        return folded.startswith(self.folders) and folded.endswith(self.suffixes)


SUITES = (
    Suite(
        "rspec",
        ("api/app/", "api/lib/", "api/config/", "api/db/", "api/packs/", "api/spec/"),
        (".rb", ".rake"),
        "`docker compose run --rm api bin/rspec` (or `api/bin/rspec` on the host)",
    ),
    Suite("vitest", ("web/src/", "web/tests/"), (".ts", ".tsx"), "`npm --prefix web test -- --run`"),
)


def _seen_file(data: dict[str, object]) -> Path:
    owner = f"{data.get('session_id') or 'no-session'}-{data.get('agent_id') or 'main'}"
    return STATE / f"{SAFE.sub('_', owner)}.txt"


def _clean(part: str) -> str:
    """A path part as Windows opens it: no `:stream` suffix, no trailing dots or spaces."""
    plain = part.split(":", 1)[0]
    return plain.rstrip(" .") or plain


def _under_root(path: Path) -> str | None:
    """Repo-relative POSIX path, comparing parts as Windows does (case, streams, trailing dots and spaces)."""
    if not path.parts or path.parts[0].casefold() != rules_scope.ROOT.parts[0].casefold():
        return None
    tail = [_clean(part) for part in path.parts[1:]]
    root = [part.casefold() for part in rules_scope.ROOT.parts[1:]]
    if [part.casefold() for part in tail[: len(root)]] != root or len(tail) <= len(root):
        return None
    return "/".join(tail[len(root) :])


def _collapsed(raw: str) -> list[str]:
    """Path parts as Windows opens them: cleaned, `.` dropped, `..` taking back the part before it."""
    parts: list[str] = []
    for part in (_clean(piece).casefold() for piece in SEPARATORS.split(raw) if piece):
        if part == "..":
            if parts:
                parts.pop()
        elif part != ".":
            parts.append(part)
    return parts


def _off_drive_product(raw: str) -> bool:
    r"""A UNC, `\??\` or volume path with a folder named like this repo (or an 8.3 short name) and then a product
    folder. It matches by name, wherever the folder is: a same-named copy elsewhere is refused too."""
    parts = _collapsed(raw)
    name = rules_scope.ROOT.name.casefold()
    starts = [index + 1 for index, part in enumerate(parts) if part == name or SHORT.match(part)]
    return any(tuple(parts[start : start + len(folder)]) == folder for start in starts for folder in GUARDED_PARTS)


def _raw_path(data: dict[str, object]) -> str | None:
    tool_input = data.get("tool_input")
    if not isinstance(tool_input, dict):
        return None
    return next((str(tool_input[key]) for key in PATH_KEYS if isinstance(tool_input.get(key), str)), None)


def _relative(data: dict[str, object]) -> str | None:
    raw = _raw_path(data)
    if raw is None:
        return None
    plain = DEVICE_PREFIX.sub("", raw)
    base = str(data.get("cwd") or rules_scope.ROOT)
    joined = plain if DRIVE_RELATIVE.match(plain) else f"{base}\\{plain}"
    if OFF_DRIVE.match(joined):
        return ODD_PLACE if _off_drive_product(joined) else None
    absolute = Path(os.path.abspath(Path(base) / plain))  # noqa: PTH100
    found = [rel for rel in (_under_root(absolute.resolve()), _under_root(absolute)) if rel is not None]
    return next((rel for rel in found if rel.casefold().startswith(GUARDED)), found[0] if found else None)


def _plan_file(data: dict[str, object]) -> Path:
    plans = Path(os.environ.get("RULES_PLANS_DIR") or rules_scope.ROOT / "notes" / "plans")
    return plans / f"{SAFE.sub('_', str(data.get('session_id') or 'no-session'))}.md"


def _plan_text(data: dict[str, object]) -> str:
    for key in ("tool_response", "tool_input"):
        part = data.get(key)
        plan = part.get("plan") if isinstance(part, dict) else None
        if isinstance(plan, str) and plan:
            return plan
    return ""


def _edited_flag(data: dict[str, object], suite: Suite) -> Path:
    return STATE / f"{SAFE.sub('_', str(data.get('session_id') or 'no-session'))}.{suite.name}-edited"


def _raise_flags(data: dict[str, object], relative: str) -> None:
    for suite in SUITES:
        if suite.covers(relative):
            STATE.mkdir(exist_ok=True)
            _edited_flag(data, suite).touch()


def _root() -> Path:
    return Path(os.environ.get("RULES_STOP_ROOT") or rules_scope.ROOT)


def _newest(root: Path, suite: Suite) -> float:
    found = 0.0
    for folder in suite.folders:
        for path in (root / folder).rglob("*"):
            if path.suffix.casefold() in suite.suffixes and path.is_file():
                found = max(found, path.stat().st_mtime)
    return found


def _green_at(marker: Path) -> float:
    """When the run passed: the UTC time its runner wrote, never later than the file itself was written."""
    written = marker.stat().st_mtime
    head = marker.read_text(encoding="utf-8", errors="replace").split(maxsplit=1)
    try:
        stamp = datetime.fromisoformat(head[0]) if head else None
    except ValueError:
        stamp = None
    if stamp is None:
        return written
    return min(written, (stamp if stamp.tzinfo else stamp.replace(tzinfo=UTC)).timestamp())


def untested(root: Path, suite: Suite) -> bool:
    """True when the suite has no green run recorded, or a file it covers changed more than the clock skew
    between the host and the test container after that run."""
    marker = root / suite.marker
    if not marker.is_file():
        return True
    return _newest(root, suite) > _green_at(marker) + SKEW_SECONDS


def before_stop(data: dict[str, object]) -> str | None:
    if data.get("stop_hook_active") is True:
        return None
    due = [suite for suite in SUITES if _edited_flag(data, suite).is_file() and untested(_root(), suite)]
    if not due:
        return None
    runs = " and ".join(f"{suite.command} (writes {suite.marker.as_posix()})" for suite in due)
    reason = (
        f"Code changed after the last green test run. Run {runs} and fix what fails before you stop; if you "
        "cannot, say so to the owner instead of reporting the work as done."
    )
    return json.dumps({"decision": "block", "reason": reason})


def after_edit(data: dict[str, object]) -> str | None:
    relative = _relative(data)
    if relative is None or relative == ODD_PLACE:
        return None
    _raise_flags(data, relative)
    state = _seen_file(data)
    seen = state.read_text(encoding="utf-8") if state.is_file() else ""
    shown, text = rules_scope.context(relative, {doc for doc in seen.split(",") if doc}, rules_scope.DOCS)
    if not shown:
        return None
    STATE.mkdir(exist_ok=True)
    state.write_text(",".join([*filter(None, seen.split(",")), *shown]), encoding="utf-8")
    return json.dumps({"hookSpecificOutput": {"hookEventName": "PostToolUse", "additionalContext": text}})


def at_session_start(data: dict[str, object]) -> str | None:
    """On start and after a compaction: the critical context again; after a compaction the checklists too."""
    if data.get("source") == "compact":
        session = SAFE.sub("_", str(data.get("session_id") or "no-session"))
        for state in STATE.glob(f"{session}-*.txt"):
            state.unlink(missing_ok=True)
    if not CRITICAL.is_file():
        return None
    text = CRITICAL.read_text(encoding="utf-8").strip()
    return json.dumps({"hookSpecificOutput": {"hookEventName": "SessionStart", "additionalContext": text}})


def before_plan(data: dict[str, object]) -> str | None:
    reason = rules_scope.plan_problem(_plan_text(data))
    return _deny(reason) if reason else None


def after_plan(data: dict[str, object]) -> str | None:
    text = _plan_text(data)
    reason = rules_scope.plan_problem(text) if text else "the accepted plan reached the hook empty."
    if reason is None:
        _plan_file(data).parent.mkdir(parents=True, exist_ok=True)
        _plan_file(data).write_text(text, encoding="utf-8")
        return None
    context = f"The accepted plan was not stored for the product-code gate: {reason} Write it to {_plan_file(data)}."
    return json.dumps({"hookSpecificOutput": {"hookEventName": "PostToolUse", "additionalContext": context}})


def before_edit(data: dict[str, object]) -> str | None:
    relative = _relative(data)
    if data.get("agent_type") == REVIEWER and not (relative or "").casefold().startswith(REVIEWER_MEMORY):
        return _deny(f"Rules: the reviewer only reviews; it may write its memory ({REVIEWER_MEMORY}), not {relative}.")
    if relative == ODD_PLACE:
        return _deny(
            f"Rules: {_raw_path(data)} reaches this repo's product code off a drive letter; use its drive-letter path."
        )
    if relative is None or not relative.casefold().startswith(GUARDED):
        return None
    plan = _plan_file(data)
    if not plan.is_file():
        return _deny(
            f"Rules: {relative} is product code and this session has no plan. Run `scripts/rules_scope.py <files>`, "
            f"then write the plan to {plan.as_posix()} with what changes, a `Rules:` line and a `Facts checked:` line "
            "(a one-line fix: one sentence plus both lines), or pass ExitPlanMode, then retry the edit."
        )
    reason = rules_scope.plan_problem(plan.read_text(encoding="utf-8"))
    return _deny(f"{reason} Fix {plan.as_posix()}, then retry the edit of {relative}.") if reason else None


def _shell_changes(data: dict[str, object]) -> list[str]:
    response = data.get("tool_response")
    diff = response.get("bashEditDiff") if isinstance(response, dict) else None
    changed = diff.get("changedFiles") if isinstance(diff, dict) else None
    return [str(path) for path in changed] if isinstance(changed, list) else []


def after_shell(data: dict[str, object]) -> str | None:
    """A shell edit counts like an Edit: code under test raises the Stop flag, product code needs its plan."""
    notes: list[str] = []
    for path in _shell_changes(data):
        relative = _relative({**data, "tool_input": {"file_path": path}})
        if relative is None or relative == ODD_PLACE:
            continue
        _raise_flags(data, relative)
        if relative.casefold().startswith(GUARDED) and (
            not _plan_file(data).is_file() or rules_scope.plan_problem(_plan_file(data).read_text(encoding="utf-8"))
        ):
            notes.append(relative)
    if not notes:
        return None
    text = (
        f"Rules: a shell command changed product code ({', '.join(sorted(notes))}) while this session has no valid "
        f"plan in {_plan_file(data).as_posix()}. Write the plan now, or undo the change; the Stop hook holds you "
        "until the tests pass."
    )
    return json.dumps({"hookSpecificOutput": {"hookEventName": "PostToolUse", "additionalContext": text}})


def _deny(reason: str) -> str:
    decision = {"hookEventName": "PreToolUse", "permissionDecision": "deny", "permissionDecisionReason": reason}
    return json.dumps({"hookSpecificOutput": decision})


HANDLERS = {
    "post": after_edit,
    "plan": before_plan,
    "planned": after_plan,
    "edit": before_edit,
    "session": at_session_start,
    "stop": before_stop,
    "shell": after_shell,
}


def _fails_closed(mode: str, raw: bytes) -> bool:
    return mode == "plan" or (mode == "edit" and MAYBE_GUARDED.search(raw.decode("utf-8", "replace")) is not None)


def _load(raw: bytes) -> dict[str, object]:
    data = json.loads(raw.decode("utf-8") or "{}")
    if not isinstance(data, dict):
        message = f"hook input is {type(data).__name__}, not an object"
        raise TypeError(message)
    return data


def main(argv: list[str]) -> int:
    handler = HANDLERS.get(argv[0]) if argv else None
    if handler is None:
        return 0
    raw = sys.stdin.buffer.read()
    try:
        output = handler(_load(raw))
    except Exception as error:  # noqa: BLE001
        cause = f"rules hook {argv[0]} failed ({type(error).__name__}: {error}); fix scripts/rules_hooks.py"
        sys.stderr.write(cause + "\n")
        if not _fails_closed(argv[0], raw):
            return 0
        output = _deny(f"Rules: {cause}.")
    if output:
        sys.stdout.write(output)
    return 0


if __name__ == "__main__":
    raise SystemExit(main(sys.argv[1:]))
