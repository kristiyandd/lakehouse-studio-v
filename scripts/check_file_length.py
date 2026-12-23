import sys
from fnmatch import fnmatchcase
from pathlib import Path

MAX_LINES = 400
GENERATED = (
    "api/db/schema.rb",
    "api/db/*schema.rb",
    "api/db/structure.sql",
    "api/sorbet/rbi/*",
    "web/src/generated/*",
    "web/test-results/*",
    "web/playwright-report/*",
    "web/blob-report/*",
    "*.lock",
    "*package-lock.json",
    "*pnpm-lock.yaml",
    "*yarn.lock",
)


def generated(name: str) -> bool:
    """Files a tool writes (schema dumps, RBI stubs, the OpenAPI types, lockfiles, test reports): not split by hand."""
    path = Path(name).as_posix()
    return any(fnmatchcase(path, pattern) or fnmatchcase(path, f"*/{pattern}") for pattern in GENERATED)


def too_long(paths: list[str]) -> list[tuple[str, int]]:
    found = []
    for name in paths:
        path = Path(name)
        if generated(name) or not path.is_file():
            continue
        count = len(path.read_text(encoding="utf-8", errors="replace").splitlines())
        if count > MAX_LINES:
            found.append((name, count))
    return found


def main() -> int:
    offenders = too_long(sys.argv[1:])
    for name, count in offenders:
        sys.stdout.write(f"{name}: {count} lines (max {MAX_LINES})\n")
    return 1 if offenders else 0


if __name__ == "__main__":
    raise SystemExit(main())
