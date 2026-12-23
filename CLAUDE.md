# Project instructions

<!-- Maintainers: keep this file under 200 lines and only for what Claude cannot learn from the repo. Long rule
text lives in docs/ and loads through .claude/rules/ (path-scoped) and the hooks; do not @-import docs here,
imports load in full and save no context. Rules that must never bend go in hooks, deny rules or CI (D4). -->

Stack: Rails 8.1.4.1 API on Ruby 4.0.10 in `api/` (Postgres 18, Solid Queue, Solid Cache), React 19 + Vite 8 +
TypeScript 6.0 in `web/`, `docker-compose.yml` at the root (db, api, web). The harness (`scripts/`, `tests/scripts/`)
is Python stdlib only (D1). Rule docs are in `docs/`.

## Done means green

Before you say a change works, run and read the output of:

- `docker compose run --rm api bin/ci` (RuboCop, Sorbet, Packwerk, brakeman, bundler-audit, database_consistency,
  RSpec with coverage) and `npm --prefix web run check` (tsc, eslint, prettier, vitest, knip).
- `npm --prefix web run e2e` when the compose stack is up and the change touches a screen or an endpoint it uses.
- The `verify` skill runs all of them and reports the real output; "all tests pass" without output is not evidence.

## Commands

- Start the stack: `docker compose up --build` (api on :3000, web on :5173).
- All Ruby gates: `docker compose run --rm api bin/ci`.
- Ruby specs: `docker compose run --rm api bin/rspec`; one file `bin/rspec spec/path/to/thing_spec.rb`; one example
  `bin/rspec spec/path/to/thing_spec.rb:42`; reproduce an order bug with `bin/rspec --seed <seed>`.
- Ruby lint and types: `bin/rubocop` (`-a` only for safe autocorrect), `bundle exec srb tc`, `bin/packwerk check`,
  `bin/rails db:migrate` then `bundle exec tapioca dsl` after a model or migration change.
- Web checks: `npm --prefix web run check`; one Vitest file `npm --prefix web exec -- vitest run src/path/file.test.ts`.
- Web e2e: `npm --prefix web run e2e`; one file `npm --prefix web run e2e -- e2e/smoke.spec.ts`; one test
  `npm --prefix web run e2e -- -g "duplicate upload"`.
- API contract: `bin/rails rswag:specs:swaggerize`, then `npm --prefix web run gen:api` (@hey-api/openapi-ts); stage
  both generated files.
- Harness tests: `python -m pytest tests/scripts`.
- Rules that bind files: `python scripts/rules_scope.py <files>`.

Inside the api container the commands run from `api/`; on a host with Ruby 4.0.10, `cd api` first.

## Workflow

- Plan first for anything of three or more steps. A plan has a `Rules:` line (`Rules: ruby 4.1, database 1.6` or
  `Rules: none - <why>`) and a `Facts checked:` line (each outside fact with a primary https source from
  `docs/research.md` and `as of YYYY-MM-DD`, or `none - <why>`). Edits of `api/app/`, `api/lib/`, `api/config/`,
  `api/db/migrate/`, `api/packs/` and `web/src/` are refused until `notes/plans/<session_id>.md` holds such a plan
  (`scripts/rules_hooks.py`).
- Code and its tests together; a fix ships with a spec that fails without it.
- After an Edit or Write of Ruby or TypeScript in the guarded paths, the Stop hook sends Claude back until a green
  run (`var/rspec-passed`, `var/vitest-passed`) is newer than every such file.
- Verify before done: the specs of the touched modules, a run in the real app (the `run-app` skill), and a
  fresh-context review (the `reviewer` agent or `/code-review`) of every new number, claim and user-facing text.
- Before handover run the `rules-check` skill; its report goes under `## Review` in `notes/owner-tasks.md`. The
  lefthook pre-commit hook `rules-report` refuses a commit whose staged digest has no report.
- Root causes, no workarounds; minimal impact; re-plan when an approach fails.

## Rules

- The rule docs bind every plan and handover: `docs/ruby.md` (with `ruby-examples.md`), `database.md`,
  `data-quality.md`, `pii.md`, `api.md`, `performance.md`, `web.md`, `research.md`; choices in `decisions.md`.
  `scripts/rules_scope.py` maps files to docs; `.claude/rules/` loads each doc's checklist for matching files.
- At most 400 lines per file; `# frozen_string_literal: true` first; Sorbet `typed: strict` in pack cores; no
  `puts`/`print`/`console.log`, use `Rails.logger`/`Rails.event`; no narrating comments.
- Top rules no tool catches, by doc section:
  - every outside value goes through the `quality` parsers before Active Record (D2); `Integer()`, `BigDecimal()`,
    `Date.strptime` with a declared format, never `to_i`, `to_f`, `Date.parse` (ruby 4, data-quality 1.1);
  - every reject is counted and quarantined with its reason; missing stays `nil`, never `|| 0` (data-quality 1.2,
    2.1); the file's encoding is detected and recorded, `liberal_parsing` is never on (data-quality 1.3, 1.4);
  - bulk writes are `upsert_all` with `unique_by:` on source keys, one transaction per batch, no write per row
    (database 1.2, 1.6, 5.1); no network call inside a transaction (database 2.4);
  - every record is loaded through the current account's scope; every action has a policy check (api 2.1, 2.2);
  - no personal data in a log line, event, job argument, error message, URL or fixture (pii 3, 4.4, 7.1);
  - `rescue` names project or library errors, keeps the cause, and reports or re-raises (ruby 3);
  - business logic in plain objects in their pack, not in callbacks or models (ruby 1.11, 1.12, 10.1);
  - money is `BigDecimal` or cents; times are `Time.zone`/`Time.current` (ruby 4.2, 4.4).
- Research: model memory is a lead, never a source (`docs/research.md`). Links stay in the plan, never in a rule doc.
- A rule a machine can check becomes a hook, a cop, a spec or a CI step, and its checklist line goes (D4).

## Do not copy

These patterns come from Rails generators or older Rails code; new code does not follow them:

- `params.require(:x).permit(...)` from scaffolds: use `params.expect` (api 3.1).
- `Model.find(params[:id])` and `render json: @record` from scaffolds: scoped lookup and a serializer (api 2.1, 4.1).
- `test/` with Minitest fixtures: specs live in `api/spec/` with factories and fakes.
- `rubocop-rails-omakase` as the only style: `api/.rubocop.yml` is the house config; style is RuboCop's job, not
  review's.
- Business logic in `after_save`/`before_create` callbacks, as many Rails guides show: a service object (ruby 1.11).
- `Time.now`, `Date.today`, `Date.parse`, `to_i` on input in examples found online (ruby 4).
- Generated `config/master.key` and any `*.key`: never committed, never read into a plan or log.

## Tools

- Install the code-intelligence plugins for Ruby (Ruby LSP) and TypeScript from `/plugin`, so go-to-definition and
  diagnostics replace reading many files.
- Personal notes go in `CLAUDE.local.md` (gitignored), not here.

## Git

- The owner runs every mutating git command; Claude hands over a summary, a branch name (`feat|fix/<kebab>`) and a
  commit message. The owner is the only author: no tool trailers, no secrets or personal data in the diff.
- Never skip a hook (`--no-verify`, `LEFTHOOK=0`, `core.hooksPath`) and never force push; skipping one named hook is
  the owner's call only.
