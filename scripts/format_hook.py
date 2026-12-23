"""PostToolUse hook on Edit|Write|MultiEdit: format the one edited file, never fail the edit; standard library only.

A `.rb` or `.rake` under `api/` runs `ruby bin/rubocop -a --force-exclusion --format quiet <file>` in `api/` when
Ruby and `api/bin/rubocop` exist. A `.ts` or `.tsx` under `web/` runs `npx --prefix web prettier --write <file>`
when `web/node_modules/.bin/prettier` exists. Anything else, a missing tool, an error or a timeout: nothing
happens and the hook exits 0, so formatting never stands between Claude and its edit.
"""

import json
import os
import shutil
import subprocess
import sys
from collections.abc import Callable
from fnmatch import fnmatchcase
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
TIMEOUT_SECONDS = 25
NPX = "npx.cmd" if os.name == "nt" else "npx"
RUBY_SUFFIXES = (".rb", ".rake")
WEB_SUFFIXES = (".ts", ".tsx")
SKIPPED = ("api/db/schema.rb", "api/db/structure.sql", "web/src/generated/*")

type Which = Callable[[str], str | None]


def _relative(raw: str, root: Path) -> str | None:
    try:
        return Path(raw).resolve().relative_to(root.resolve()).as_posix()
    except (OSError, ValueError):
        return None


def command(raw: str, root: Path, which: Which) -> tuple[list[str], Path] | None:
    """The formatter for this file and the folder to run it in, or None when there is none to run."""
    relative = _relative(raw, root)
    if relative is None or any(fnmatchcase(relative, pattern) for pattern in SKIPPED):
        return None
    folded = relative.casefold()
    target = str(root / relative)
    if folded.startswith("api/") and folded.endswith(RUBY_SUFFIXES):
        ruby = which("ruby")
        if ruby is None or not (root / "api" / "bin" / "rubocop").is_file():
            return None
        return [ruby, "bin/rubocop", "-a", "--force-exclusion", "--format", "quiet", target], root / "api"
    if folded.startswith("web/") and folded.endswith(WEB_SUFFIXES):
        npx = which(NPX)
        if npx is None or not (root / "web" / "node_modules" / ".bin" / "prettier").exists():
            return None
        return [npx, "--prefix", str(root / "web"), "prettier", "--write", target], root
    return None


def _path(data: dict[str, object]) -> str | None:
    tool_input = data.get("tool_input")
    path = tool_input.get("file_path") if isinstance(tool_input, dict) else None
    return path if isinstance(path, str) else None


def main() -> int:
    try:
        data = json.loads(sys.stdin.buffer.read().decode("utf-8") or "{}")
        raw = _path(data) if isinstance(data, dict) else None
        found = command(raw, Path(os.environ.get("FORMAT_ROOT") or ROOT), shutil.which) if raw else None
        if found is not None:
            argv, cwd = found
            subprocess.run(argv, cwd=cwd, capture_output=True, timeout=TIMEOUT_SECONDS, check=False)  # noqa: S603
    except Exception as error:  # noqa: BLE001
        sys.stderr.write(f"format hook skipped ({type(error).__name__}: {error})\n")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
