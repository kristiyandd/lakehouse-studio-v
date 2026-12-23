# CSV Triage

## The problem

A shop sends its order export as CSV every week. The file is never clean, and the hard part is not the broken rows.
It is the rows that look fine and are wrong:

- `03/04/2026` is 3 April in Sofia and 4 March in Ohio. Nothing in the row says which.
- `1.234` is one thousand two hundred thirty-four, or one point two three four. A file with only such amounts gives
  no hint.
- The file says nothing about its encoding. Windows-1251 Cyrillic read as Windows-1252 does not fail; `Иван`
  becomes `Èâàí`, and the damage is silent. UTF-8 read as Windows-1252 gives `Ð˜Ð²Ð°Ð½`, and some files arrive
  already saved that way.
- Next week the same shop sends the same orders again, plus some new ones and a few corrected amounts. Importing it
  must change exactly those, and importing it twice must change nothing.
- The file holds customer emails and names, and every copy the system makes is one more place they can leak.
- Files grow. A 640 000-row export must not take the worker down, and a crash in the middle must not leave half an
  import or counts that lie.

The naive importer (`CSV.foreach`, `Date.parse`, `create!` per row) gets every one of these wrong. `Date.parse`
guesses the date order, `"1.234".to_d` guesses the decimal mark, a wrong encoding passes without a sound, a second
upload duplicates or silently overwrites, and a crash at row 300 000 leaves no way to know what was written.

## What CSV Triage does about it

Every problem in a file is sorted into one of three kinds, and each kind is treated differently:

| Kind | Meaning | What happens to the row |
|---|---|---|
| error | the value cannot be right (`31/02/2026`, `abc` as an amount, unknown currency, a repeated order id) | refused |
| warning | possible but worth a look (negative amount, future date, formula in a cell, a name that looks like mojibake, an email mixing Latin and Cyrillic letters, a probable duplicate under another id) | kept, flagged |
| ambiguity | two readings, and the file cannot tell which (`03/04/2026`, `1.234`, a file that is not valid UTF-8) | held until someone decides |

An ambiguity is settled **once per source**, not per row: "this shop writes day first" becomes a rule of the source,
the file is inspected again, and the next upload from that shop is read with the rule. A rule only fills a gap: when
a file shows its own answer (a `13/04` proves day first), the file wins over the rule.

Before anything is written, the screen shows what applying will do: orders to create, to update, unchanged. The same
bytes uploaded twice are a duplicate. A new version updates only the orders whose content changed, and an older
version can be applied again on purpose. Every order keeps the import and line it came from.

## How it works

Upload, review and apply are requests that return at once. Inspection and apply run as background jobs, and the
page polls the import while they work.

1. **Upload.** `POST /api/v1/sources/:id/imports` takes a multipart file of up to 50 MB, at most 30 uploads a
   minute per user. The content type must be one that browsers send for CSV (`text/csv`, `text/plain`, the Excel label,
   `application/octet-stream` and a few more), since the bytes decide. The first 8 KB are sniffed: zip, PDF,
   OLE, empty files and NUL bytes without a UTF-16 byte order mark are refused. The file is stored (Active Storage)
   with its SHA-256. If those bytes are already a live import of the source, the answer is a new import marked
   `duplicate` that points at the earlier one. It copies its counts and writes no orders. Otherwise the import is
   `queued`.
2. **Inspect** (`InspectJob`). The job reads the dialect from a 64 KB sample: encoding, separator, decimal mark
   and date order. It maps the header aliases (`E-mail`, `Order ID`, ...) to the canonical columns, runs every row
   through the strict parsers and the row checker, and compares each row's digest with the stored order. Each row
   ends up `accepted`, `rejected` or `ambiguous`, marked `create`, `update` or `same`. If any row is ambiguous or
   the file itself raises a question (a guessed encoding, say), the import goes to `review`; otherwise it goes to
   `ready`. A file that cannot be read as CSV at all (broken quoting, no rows) goes to `failed` with the line.
3. **Review.** The page groups the problems by field and code, with line numbers and masked sample values, and
   asks one question per open ambiguity. An answer (`POST .../resolutions`) becomes a rule on the source and puts
   the import back to `queued`, so the file is inspected again under the rule.
4. **Apply** (`ApplyJob`, after `POST .../apply`). The job writes only the rows marked `create` or `update`, in
   batches of 1000. Each batch is one `COPY` into a staging table and one `INSERT ... ON CONFLICT DO UPDATE`, and
   it commits its orders, its counts and its cursor together. The import is `applying` until it is `done`.
5. **Reconcile.** At the end of the apply job, a check compares the stored orders with the accepted rows and the
   counts. The result is stored on the import and shown on its page.
6. **Export** (optional, `bin/rails lake:export`). Each import that wrote orders becomes a batch for Spark and
   Delta Lake, written under `var/lake/exports`; see "Moving it to a lakehouse".

```text
            +-------- an answer, or another apply of the same source ---------+
            v                                                                  |
upload -> queued -> inspecting -> review / ready --------- apply ---------> applying -> done -> superseded
            ^           |                                                      |
            +-----------+---- the source was written meanwhile: inspect again -+
any job error -> failed
duplicate: the same bytes as a live import; nothing written
superseded: a done import that a later done import overtook, marked when its bytes are uploaded again;
            that upload starts a new import of them
```

Both jobs share `StageJob`: each runs as resumable steps (`ActiveJob::Continuable`), one stage job per source at a
time, and an apply holds its source until it is done or failed. A sweeper (`SweepJob`, every 10 minutes) restarts
any import stuck in `queued`, `inspecting` or `applying` for 30 minutes.

## Architecture

```text
 browser ── React SPA (Vite in dev; nginx with a strict CSP for the built page)
    │  /api/v1  JSON, cookie session, Origin check on writes
    ▼
 Rails 8.1 API (Puma) ── Packwerk packs ──────────────┐
    │  enqueue                                        │  SQL
    ▼                                                 ▼
 Solid Queue worker (bin/jobs): Inspect, Apply,    Postgres 18: users, sources, imports, import_rows,
 Sweep; the queue is a Postgres database too       customers, orders (PII encrypted), queue tables
    │
    ├─ GET /metrics ── Prometheus (alert rules in ops/prometheus)
    └─ lake:export ── gzip NDJSON + manifest ── PySpark + Delta Lake (lakehouse/)
```

- One Postgres server and no Redis. The app data and the Solid Queue jobs are two databases on it; locks
  (`pg_advisory_xact_lock` per source) and the metrics are read from it too, so a crash leaves nothing to rebuild.
- The API is split into Packwerk packs with privacy on: a pack can call another only through that pack's
  `app/public`, and `bin/packwerk check` fails the build on any other reference.

| Pack | Owns |
|---|---|
| `quality` | pure Ruby, Sorbet `strict`: dialect detection, strict field parsers, the row checker. No database. |
| `imports` | sources and their rules, imports, import rows; upload, review, apply, reconcile, lake export; the jobs |
| `records` | customers and orders, the set-based merge, the audit of stored orders, masking, keyset listing, export reads |
| `identity` | users and sessions |
| `platform` | base classes, `COPY` helper, keyset pager |

The web app uses React 19, TypeScript, TanStack Query and a small router of its own. It is organised by feature
(`auth`, `sources`, `imports`, `orders`); `shared/` holds the HTTP client, the query keys, formatting and UI
states. The response types are checked at compile time against types generated from the API's OpenAPI file.

## Project structure

```text
api/                      Rails API
  app/controllers/api/v1/   HTTP layer: params, status codes, JSON shapes
  packs/<pack>/app/         models, domain classes, jobs; public/ is the pack's API
  packs/<pack>/spec/        the pack's own specs
  spec/requests/            request specs: flows, edges, cross-user access, rswag contract
  spec/fixtures/files/hard_cases/   19 hostile files with expected outcomes
  script/generate_orders.rb the large-file generator for the measurements
  swagger/v1/openapi.yaml   the API contract, generated by the rswag specs
web/                      React SPA
  src/features/             one folder per screen area, with its tests
  src/shared/               HTTP client, query keys, router, UI pieces
  src/generated/            types generated from openapi.yaml
  e2e/                      Playwright tests, run on the dev server and on the nginx build
  deploy/                   nginx config, security headers and the production image
lakehouse/                PySpark + Delta handoff, its tests and an end-to-end script
ops/prometheus/           alert rules, their tests and a dev scrape config
samples/                  the two demo files of the walkthrough
docs/                     decisions, runbook, rule checklists
scripts/, tests/scripts/, .claude/   the agent harness (see "How the code was written")
.github/workflows/ci.yml  CI: API, web, e2e on both builds, alerts, lakehouse, harness, secret scan
```

## Run it

You need Docker with Compose. The app runs inside the containers. The web checks and the end-to-end tests below run
on the host and need Node 24 (`npm --prefix web ci`, and `npx --prefix web playwright install chromium` once).

```sh
docker compose up -d --wait
docker compose exec api bin/rails db:seed
```

The first start installs the gems and npm packages inside the containers, which takes a few minutes. Open
http://localhost:5173 and sign in as `demo@example.com` / `demo-password-1` (development only). Upload
`samples/sofia-shop.csv`, confirm the encoding, apply, then upload `samples/sofia-shop-v2.csv`.

| Step | Result |
|---|---|
| `sofia-shop.csv` (Windows-1251, `;`, decimal comma, 12 rows) | review: 6 accepted, 6 refused, 4 with warnings, encoding guessed |
| confirm Windows-1251 | rule saved on the source, file inspected again, ready |
| apply | 6 orders created, reconciliation passed |
| the same file again | duplicate of the first import, nothing written |
| `sofia-shop-v2.csv` | encoding not asked again; 1 to create, 1 to update, 5 unchanged |
| `customers` table | ciphertext only |

| Service | Port | Started by |
|---|---|---|
| `web` (Vite dev server, proxies `/api` to the API) | 5173 | `docker compose up` |
| `api` (Rails, Puma) | 3000 | `docker compose up` |
| `jobs` (Solid Queue worker) | none | `docker compose up` |
| `db` (Postgres 18) | inside the network | `docker compose up` |
| `web-prod` (nginx with the built page) | 8080 | `docker compose --profile prod up -d --build web-prod` |
| `prometheus` | 9090 | `docker compose --profile metrics up -d` |
| `lakehouse` (PySpark + Delta) | none | `lakehouse/e2e.sh`, or `docker compose --profile lakehouse run --rm lakehouse ...` |

The tests: `docker compose exec api bin/ci` (the whole API gate), `npm --prefix web run check` (types, lint, unit
tests), and `npm --prefix web run e2e` with the stack up. `docker compose down` stops everything; add `-v` to drop
the database too. Development keys and passwords are in the compose file and in `config/environments/development.rb`
and are not secrets. Production needs `AR_ENCRYPTION_PRIMARY_KEY`, `AR_ENCRYPTION_DETERMINISTIC_KEY` and
`AR_ENCRYPTION_KEY_DERIVATION_SALT` (it will not boot without them), the page origins in `APP_ORIGINS`, the host
names in `APP_HOSTS`, and `METRICS_TOKEN` to turn on `/metrics` (it answers 404 without one).

| Endpoint | What it does |
|---|---|
| `GET/POST/DELETE /api/v1/session` | who is signed in, sign in, sign out |
| `GET/POST /api/v1/sources` | list sources with their rules, add one |
| `POST /api/v1/sources/:id/imports` | upload a file |
| `GET /api/v1/imports`, `GET /api/v1/imports/:id` | list imports (keyset pages), one import with dialect, counts, diff |
| `GET /api/v1/imports/:id/issues`, `.../rows?status=` | problems grouped by field and code; rows by status |
| `POST /api/v1/imports/:id/resolutions`, `.../apply` | settle an ambiguity as a source rule; apply |
| `GET /api/v1/orders` | stored orders, masked, newest first, with their import and line |
| `GET /up`, `GET /api/v1/status`, `GET /metrics` | health check, API status, Prometheus metrics (bearer token) |

The full contract with every response and error is `api/swagger/v1/openapi.yaml`.

## How each part of the problem is handled

**Ambiguity is detected, not guessed.** Every outside value goes through strict parsers in the `quality` pack
before Active Record sees it. The dialect (encoding, separator, decimal mark, date order) is read from a 64 KB
sample, and each part records whether it was proven or guessed. A guess becomes a question to the user, never a
silent default. When the sample says UTF-8 but the file is larger, the whole file is scanned for a bad byte, so a
Windows-1252 `é` on line 2 000 still turns the encoding into a question.

**Re-imports change only what changed.** Each order carries a SHA-256 digest of its content and is unique on
`(source, external_id)`. Inspection compares digests and marks each row `create`, `update` or `same`; apply writes
only the first two. The write is one `COPY` into a staging table and one `INSERT ... ON CONFLICT DO UPDATE ...
WHERE digest IS DISTINCT FROM ...` per 1000 rows, under an advisory lock per source. Every batch also raises a
write counter on the source in the same transaction. If the counter moved while a file was being inspected, it is
read again; if it moved after, apply inspects again instead of writing an old diff.

**A crash costs nothing.** Inspect and apply are resumable jobs (`ActiveJob::Continuable`). Each apply batch commits
its orders, its counts and the last applied line in one transaction, so a job killed at any point resumes after the
last committed batch and counts nothing twice. An apply holds its source until it is done or failed, also in the
seconds between two resumes, so no other apply or inspection of the source can slip in. A sweeper restarts any import
stuck in a stage for 30 minutes. If two copies of one apply job run anyway, each batch locks the import and skips
the lines another copy already wrote; a test runs them side by side in real threads against Postgres. After the
last batch, a reconciliation checks the stored orders against the accepted rows and the counts in one query through
the `records` public API, and the import page shows the result.

**Failures are measured, not only logged.** `GET /metrics` (Prometheus text, bearer token, absent when no token is set)
reads its numbers from the database at each scrape, so the web and job processes need no shared state: imports by
status, failed reconciliations, the age of the oldest apply's last update, the waiting and failed jobs.
`ops/prometheus/alerts.yml` pages on a failed reconciliation and on a failing scrape, and opens a ticket for a
stalled apply, a queue backlog and failed jobs; its `promtool` tests run with
`docker run --rm -v "$PWD/ops/prometheus:/r" -w /r --entrypoint promtool prom/prometheus:v3.17.0 test rules
alerts_test.yml`, and `docker compose --profile metrics up` starts a Prometheus that scrapes the dev API. Each stage
run that completes also emits a `Rails.event` (`import.stage_ran`: stage, status, rows, seconds), logged as one JSON line.

**Personal data is kept as little as possible.** Emails (deterministic, so they can be looked up) and names are
encrypted with Active Record Encryption, and so is the copy of a row waiting to be applied. That copy is made only
for rows that will change something, and it is deleted when its batch is applied. The API masks emails and names,
issue samples never carry them, and logs filter them.

**Bad data has a catalogue.** `api/spec/fixtures/files/hard_cases/` holds 19 files, each with an expected outcome
written by hand in `cases.json`: UTF-16 from Excel, a bare `CR` line ending, a header with no rows, an unclosed quote
on the last line, a 200 KB line, an invalid byte after 64 KB, mojibake, `1 234.56` with a no-break space,
`(12.00)`, `1e3`, an amount too large for `numeric(15,4)`, 29 February 2025, two-digit years, Excel serial dates,
combining accents, emoji, a Cyrillic letter inside a Latin email, formulas in every column, 300 customers paying
9.99 on the same day, 3 000 orders of one customer. One spec runs them all. The JSON is not tied to Ruby, so a future
Spark port of the checks can run the same cases.

## Measured

640 000 rows, 48.9 MB, 2 % broken lines; then a second version with 1 % of amounts changed. Same machine, Docker
on Windows, `RUBY_YJIT_ENABLE=1` in the worker. The files come from
`docker compose exec api ruby script/generate_orders.rb --rows 640000 --bad 0.02 --out tmp/big-v1.csv`, and the
same command with `--changed 0.01 --out tmp/big-v2.csv`.

| Step | First build | Now (4 runs) |
|---|---|---|
| inspect v1 | ~270 s | 88–115 s |
| apply v1 (627 388 created) | ~390 s | 193–220 s |
| inspect v2 | ~480 s | 90–112 s |
| apply v2 (6 310 updated, 621 078 unchanged) | ~130 s | 5.2–6.7 s |
| `GET` import, issues, rejected rows, orders | up to 1.1 s | 0.21–0.39 s |

Where the time went and what changed it: YJIT and no Sorbet runtime checks in the worker (2x on the checks), `COPY`
instead of `insert_all` (123 → 42 µs a row), the twin lookup through `unnest` instead of a scan per batch, and apply
skipping unchanged rows. Parsing CSV is 7 % of inspection, so a faster parser was measured and left out. Details:
`docs/decisions.md` D13 and D14.

## Moving it to a lakehouse

`lakehouse/` hands applied imports to Spark and Delta Lake without giving the lake database access or personal data.

```sh
lakehouse/e2e.sh
```

1. `bin/rails lake:export` writes each import that wrote orders, once, as gzip NDJSON plus a manifest: row count, an
   order-independent checksum, the file's SHA-256, the source's write counter, whether it reconciled. Emails become
   an HMAC per user, the content digest (which hashes email and name) another HMAC; names stay out.
2. The Spark runner (PySpark 4.3, Delta 4.5) checks each batch whole before writing: hash, count, checksum, exact
   schema (an unexpected field such as `email` is refused), exact decimals and dates. A bad batch goes to
   `quarantine/` with its reason. A good one is `MERGE`d into `silver/orders` on `(source_id, external_id)`, only
   where the batch's write counter is higher than the stored row's, so batches can arrive in any order and run any
   number of times.
3. After the merge, the batch is reconciled against the table, then logged in `silver/handoff_log`.
4. The script compares row count and checksum for every source between Postgres and Delta.

| Measured (640 000 rows, local Spark in Docker) | |
|---|---|
| export v1 + v2 | 58 s (60 MB gzip for v1, 0.6 MB for v2) |
| Spark validate + merge + reconcile, both batches | 57 s (621 078 rows from v1; the 6 310 orders v2 changed carry its stamp, so they come in its batch) |
| Postgres and Delta per source | 627 388 rows and the same checksum; a second run exports nothing and merges nothing (19 s) |

How the parts map: `import_rows` is bronze, `orders` is silver, the upsert is `MERGE INTO`, the diff is what Delta's
Change Data Feed gives, source rules are a data contract. What has no lakehouse equivalent is the person who settles
an ambiguity; that step stays in the app. The lake mirrors what Postgres holds, including what a failed import
wrote part way; each batch says in its manifest whether it reconciled. While an apply is still running its orders
are in no batch yet, so the per-source comparison is only meaningful when no import of the source is applying.

Failure modes on both sides, how each is detected, and what to do: `docs/runbook.md`.

## Security

`httpOnly` `SameSite=Strict` session cookie, `Origin` check on writes, rate limits on sign-in (per account,
keyed by an HMAC of the email, and more loosely per address) and on upload (per user, so an office behind one address
does not share one limit), every query scoped to the user (another user's data is a 404), uploads sniffed (zip, PDF,
NUL bytes refused), bodies over 50 MB refused before reading, formulas stored as text and flagged. The built page
is served by nginx with a strict content policy, no framing, `nosniff` and `no-referrer` (`web/deploy`).

## How the code was written

The project was built with an AI coding agent working inside a harness of hard checks:

- `.claude/` holds the agent's settings, hooks and skills;
- `scripts/` holds the Python checks those hooks run:
  - `escalation_check.py` stops any change to a gate or a dependency until the owner reviews it;
  - `rules_scope.py` maps each file to the rule doc it falls under;
- `tests/scripts` tests those checks;
- `lefthook.yml` runs the same gates before every commit and push.

`docs/api.md`, `data-quality.md`, `database.md`, `performance.md`, `pii.md`, `ruby.md` and `web.md` are the
checklists the agent applies when it touches those files. A rule's status says whether it was checked against this
code: `not audited` means it has not been yet. `docs/decisions.md` records the choices made along the way.

## Gates (run on 2026-12-23)

| Gate | Command | Result |
|---|---|---|
| API: RuboCop, Sorbet, Tapioca, Packwerk, bundler-audit, Brakeman, database_consistency, RSpec | `docker compose exec api bin/ci` | 9/9 steps; 211 examples; line 99.3 %, branch 93.4 % |
| Web: tsc, ESLint, Prettier, knip, Vitest | `npm --prefix web run check` | 87 tests; lines 97.0 % |
| End to end in Chromium with axe | `npm --prefix web run e2e` | 15 passed on the dev server; 16 on the nginx build (`E2E_BASE_URL=http://localhost:8080`), each page checked for blocked content; 90 of 90 over two runs with `--repeat-each=3 --workers=6` |
| Alert rules | `promtool test rules ops/prometheus/alerts_test.yml` (command above) | 5 rules; SUCCESS |
| Lakehouse: pytest on local Spark + Delta | `docker compose --profile lakehouse run --rm lakehouse python -m pytest` | 18 passed |
| API contract: every endpoint's responses checked against `swagger/v1/openapi.yaml`, web types generated from it and compared at compile time | `docker compose exec -e RAILS_ENV=test api bin/rails rswag:specs:swaggerize`, `npm --prefix web run gen:api` | both files unchanged after regeneration |
| Harness scripts | `python -m pytest tests/scripts` | 571 passed |

## Known limits

- Mixed date orders inside one file are not detected: one `13/04` decides the whole file.
- A UTF-16 file is recognised by its byte order mark only when it also holds a zero byte, which any line break or
  ASCII separator brings; a one-cell file of non-Latin text falls back to a guessed code page, and a Windows-1251
  file that starts with "юя" and holds a stray zero byte is still read as UTF-16.
- On a phone the orders table scrolls sideways; the order id and date are in view first.
- A failed import has no retry button; upload the file again.
- The worker's memory stays near 580 MB on the large file, most of it YJIT and the Rails process, not the data.
- Numbers come from a development stack on one machine; a production run would differ.
- Rows deleted from a shop's export are not deleted from orders, here or in the lake.
- A probable duplicate is missed when its twin is an unchanged row read before a resume: unchanged rows keep no
  copy of their data, so a resumed inspection cannot compare against them.
- Rotating `secret_key_base` changes every customer key and digest in the lake; it needs a full re-export.
- The checks in `quality` run in Ruby only; porting them to Spark is the next phase, with the hard-case catalogue as
  its test.

Decisions and their reasons: `docs/decisions.md`. Failures and recovery: `docs/runbook.md`.
