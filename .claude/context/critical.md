# Critical rules (re-read at start and after every compaction)

- Plan gate: before editing product code (`api/app/`, `api/lib/`, `api/config/`, `api/db/migrate/`, `api/packs/`,
  `web/src/`), run `python scripts/rules_scope.py <files>` and write `notes/plans/<session_id>.md` with what changes,
  a `Rules:` line and a `Facts checked:` line, or pass plan mode. The edit hook refuses product code without it.
- Checks before you stop: `docker compose run --rm api bin/rspec` (or `api/bin/rspec` on the host) after Ruby
  edits, `npm --prefix web test -- --run` after `web/src` edits; the Stop hook sends you back while either is older
  than your last edit. `docker compose run --rm api bin/ci` runs every Ruby gate; `npm --prefix web run e2e` needs
  `docker compose up`. Never write, touch or delete `var/*-passed`: only the runners do.
- A failing check is reported to the owner as failing, never as done.
- The owner commits and pushes. Never run a mutating git command; hand over a branch name and a commit message.
- Never read or write `.env*`, `api/config/master.key` or `*.key`; never put PII or secrets in logs or fixtures.
- Gates (`scripts/`, `lefthook.yml`, `.claude/settings.json`) are the owner's: do not weaken or bypass them.
