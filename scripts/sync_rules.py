"""Rebuild `.claude/rules/*.md` from the checklist of each rule doc: `python scripts/sync_rules.py [--check]`."""

import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
MAX_LINES = 40
TOPICS: dict[str, tuple[str, list[str], str | None]] = {
    "ruby": ("ruby.md", ["api/**/*.rb", "api/Gemfile", "api/.rubocop.yml", "api/sorbet/**"], None),
    "database": (
        "database.md",
        ["api/db/**", "api/**/models/**", "api/**/repositories/**", "api/config/database.yml"],
        None,
    ),
    "data-quality": (
        "data-quality.md",
        ["api/**/imports/**", "api/**/parsers/**", "api/**/contracts/**", "api/spec/fixtures/**"],
        None,
    ),
    "pii": (
        "pii.md",
        [
            "api/**/models/**",
            "api/**/serializers/**",
            "api/**/exports/**",
            "api/config/initializers/filter_parameter_logging.rb",
            "api/spec/factories/**",
            "api/db/seeds.rb",
            "web/e2e/fixtures/**",
        ],
        None,
    ),
    "api": (
        "api.md",
        [
            "api/**/controllers/**",
            "api/**/serializers/**",
            "api/**/policies/**",
            "api/config/routes.rb",
            "api/spec/requests/**",
            "api/swagger/**",
            "web/src/generated/**",
        ],
        None,
    ),
    "performance": (
        "performance.md",
        [
            "api/**/jobs/**",
            "api/config/puma.rb",
            "api/config/queue.yml",
            "api/config/recurring.yml",
            "api/config/database.yml",
        ],
        None,
    ),
    "web": ("web.md", ["web/src/**", "web/package.json", "web/vite.config.*", "web/tsconfig*.json"], None),
    "e2e": ("web.md", ["web/e2e/**", "web/playwright.config.*"], "- A new e2e test"),
}


class ChecklistTooLongError(ValueError):
    def __init__(self, name: str, doc: str) -> None:
        super().__init__(f"{name}.md would have more than {MAX_LINES} lines; shorten the checklist in docs/{doc}")


def checklist(doc: Path) -> list[str]:
    lines = doc.read_text(encoding="utf-8").splitlines()
    start = next(i for i, line in enumerate(lines) if line.startswith("## Checklist"))
    end = next((i for i in range(start + 1, len(lines)) if lines[i].startswith("## ")), len(lines))
    return [line for line in lines[start + 1 : end] if line.startswith("- ")]


def render(root: Path, doc: str, paths: list[str], only: str | None) -> str:
    items = checklist(root / "docs" / doc)
    if only:
        items = [line for line in items if line.startswith((only, "- A new feature"))] + [items[-1]]
    where = " section 10." if only else "."
    head = [
        "---",
        "paths:",
        *[f'  - "{path}"' for path in paths],
        "---",
        "",
        f"# {doc} checklist",
        "",
        f"Walk these before handing over a change to the matching files. Full rules by number: `docs/{doc}`{where}",
        "",
    ]
    return "\n".join(head + items) + "\n"


def stale(root: Path) -> list[str]:
    found = []
    for name, (doc, paths, only) in TOPICS.items():
        target = root / ".claude" / "rules" / f"{name}.md"
        if not target.is_file() or target.read_text(encoding="utf-8") != render(root, doc, paths, only):
            found.append(name)
    return found


def write(root: Path) -> None:
    for name, (doc, paths, only) in TOPICS.items():
        text = render(root, doc, paths, only)
        if text.count("\n") > MAX_LINES:
            raise ChecklistTooLongError(name, doc)
        (root / ".claude" / "rules" / f"{name}.md").write_text(text, encoding="utf-8", newline="\n")


def main(argv: list[str]) -> int:
    if "--check" in argv:
        names = stale(ROOT)
        if names:
            sys.stderr.write(f"stale .claude/rules: {', '.join(names)}; run python scripts/sync_rules.py\n")
        return 1 if names else 0
    write(ROOT)
    return 0


if __name__ == "__main__":
    raise SystemExit(main(sys.argv[1:]))
