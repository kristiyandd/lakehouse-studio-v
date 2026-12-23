# Decisions

Each decision gives what was chosen, why, what it costs if it is wrong, and when to revisit it. A new decision
takes the next number; a reversed decision stays, marked `replaced by Dn`, so the reason is not lost.

## D1. Harness scripts stay Python stdlib (2026-12-22)

**Chosen:** the harness (`scripts/*.py`: plan gate, rules scope, hooks, file length, escalation and CI checks) and
its tests (`tests/scripts/`, run with `python -m pytest tests/scripts`) stay Python with the standard library
only, as in the Python project template the harness was first written for. The product is Ruby and TypeScript; the harness is not.

**Why:**
- The hooks run in every Claude Code session on the host, before Docker is up and before `bundle install`; a
  Python interpreter is on every machine that runs Claude Code here, a Ruby with the right gems is not.
- The scripts are already proven by their own test suite in the Python template; porting them would mean
  re-proving the plan gate, the digest and the refusal paths for no gain to the product.
- Standard library only: no `pip install`, no lock to keep in step, no supply-chain surface in the gates.

**Cost if wrong:** two languages for contributors to read; a Ruby-only machine cannot run the hooks. The hooks
touch only text files and git, so a later port is mechanical.

**Revisit when:** the hooks need to parse Ruby itself (then a Ruby helper called from the Python hook), or a
machine without Python must run them.

## D2. dry-schema before Active Record (2026-12-22; replaced the same day)

**Replaced:** the contracts were never written. Every outside value goes through the parsers in the `quality` pack
(`FieldParsers`, `RowChecker`, `Header`), which do the same job with the error codes the review screen needs, and
the gem was removed on 2026-12-23. The reasons below still hold for those parsers. The original decision follows.

**Chosen:** every record from outside (CSV rows, API bodies, partner payloads) is parsed by a dry-schema contract
before any Active Record object is built. Model validations stay, but only to mirror database constraints.

**Why (checked 2026-12-22 on Ruby 4.0.10, Rails 8.1.4.1):**
- Active Record casts leniently: `"abc"` assigned to an integer attribute becomes `0`, so a bad cell turns into a
  valid-looking value before any validation runs.
- `insert_all` and `upsert_all`, which the import needs for millions of rows, skip validations and callbacks; a
  contract that runs on plain hashes is the only validation those rows get besides the constraints.
- A contract gives every failure as a field path and a rule, which is what the quarantine row and the import report
  need (data-quality 1.2, 3.5); model errors arrive per record and per attribute only after instantiation.
- Contracts are plain Ruby, typed at the boundary and testable without a database, so parser specs stay fast.

**Cost if wrong:** two places describe a field (contract and schema); a spec compares the contract's keys with the
table's columns for each import. dry-schema 1.17 is one more dependency to keep current.

**Revisit when:** Rails gains a strict-cast mode for attributes that refuses instead of coercing, measured on our
bad-data fixtures.

## D3. TypeScript 6.0.3, not 7.x (2026-12-22)

**Chosen:** `typescript` pinned to 6.0.3 in `web/`.

**Why (checked 2026-12-22):** typescript-eslint 8.77, which the lint gate needs, declares the peer range
`typescript <6.1`; a 7.x install breaks the lint step or runs it unsupported.

**Cost if wrong:** the web misses the 7.x compiler speed-up until the switch.

**Revisit when:** typescript-eslint supports TypeScript 7 in a released version.

## D4. Rules that must never bend live in hooks, deny rules or CI (2026-12-22)

**Chosen:** a rule that must hold every time (no skipped hooks, no force push, no edits of applied migrations, no
product edit without a plan, 400 lines per file, no secrets) is enforced by a hook, a permission deny rule, a gate
in `bin/ci` or CI. `CLAUDE.md` names such rules and where they are enforced, without emphasis words.

**Why (checked 2026-12-22):** the Claude Code best practices say that `CLAUDE.md` is for guidelines, which Claude
may decide do not apply, and that a rule left out of Claude's judgment belongs in a hook, a deny rule or a managed
setting. They also say that more emphasis on a missed line does not help: either the file is too long or the line
belongs in a hook. The memory guide targets under 200 lines per `CLAUDE.md`, because longer files reduce adherence.

**Cost if wrong:** each new hard rule needs a script and a test before it binds, which is slower than a line of
text. A hook that fails to start blocks work until the owner repairs it.

**Revisit when:** never for the principle; per rule, when a hook proves too blunt (then narrow the hook, do not
move the rule back to text).

## D5. API types from @hey-api/openapi-ts, not openapi-typescript (2026-12-22)

openapi-typescript 7.13.0 declares the peer `typescript ^5.x`, so it cannot be installed next to
TypeScript 6.0.3 (D3) without `--force`. @hey-api/openapi-ts 0.99.0 declares `>=6.0.0`; it runs with only
the `@hey-api/typescript` plugin, so it emits types and no client code. Revisit if openapi-typescript
supports TypeScript 6.

## D6. The community Sorbet annotation for globalid is not used (2026-12-22)

`sorbet/rbi/annotations/globalid.rbi` from `tapioca annotations` disagrees with the gem RBI of globalid
1.5.0 (four "redefined without matching argument count" errors, srb 4010). The annotation is deleted;
after every `bin/tapioca annotations` run, delete it again until the annotation is updated upstream.


## D7. Bulk writes skip model validations on purpose (2026-12-22)
Import rows and orders are written with `COPY` into a staging table and one set-based statement (D13), and
customers with `Customer.upsert_all`; none of it runs Active Record validations. Every value was already parsed by
`Quality` (stricter than the model validations), and the database enforces the rest with NOT NULL, CHECK, unique
and foreign-key constraints. Per-row `save!` would cost one round trip per row on million-row files. RuboCop's
`Rails/SkipsModelValidations` is excluded for `records/ledger.rb` and `imports/apply.rb` only.

## D8. `import_rows` has no timestamps (2026-12-22)
A row is written once with its import and never updated; the import carries the times. Two timestamp columns on
millions of rows buy nothing.

## D9. Journey request specs may be long (2026-12-22)
`spec/requests/*_flow_spec.rb` walks a whole user journey (upload → review → rule → apply → orders) in one example
because the state between steps is the point. Only those files are excluded from `RSpec/ExampleLength` and
`RSpec/MultipleExpectations`; unit specs keep the limits.

## D10. Prosopite allows the apply batch loop (2026-12-22)
`Imports::Apply#write` reads accepted rows in keyset batches; Prosopite sees the repeated query shape as an N+1. The
loop is the batching itself. `Prosopite.allow_stack_paths` lists the three batch loops: `imports/apply.rb`,
`imports/inspect_job.rb` and `records/export.rb`.

## D11. database_consistency skips two checkers on `Records::Customer` (2026-12-22)
database_consistency 3.1.4 crashes ("can't add a new key into hash during iteration") when it loads the length
validations Active Record Encryption adds to encrypted columns. `.database_consistency.yml` turns off only the two
checkers that crash, on that one model; the presence and uniqueness of `email` are still covered by model specs and
the NOT NULL + unique index.

## D12. database_consistency skips the live-checksum index pair on `Imports::Import` (2026-12-22)
The partial unique index `index_imports_one_live_per_checksum` and the model's uniqueness validation use the same
condition (not a duplicate, not failed, not superseded). Postgres stores `status NOT IN (...)` as
`status <> ALL (ARRAY[...])`, and database_consistency compares the SQL text, so it reports the pair as mismatched.
The two checkers are off for that one index; `spec/requests/import_integrity_spec.rb` covers the behaviour.

## D13. set-based writes in Postgres, checks in Ruby (2026-12-22)
Measured on 640 000 rows: Ruby ran at 99 % CPU while Postgres sat at 17 %, and `insert_all` cost 123 µs a row
against 42 µs for `COPY`. Import rows now go in with `COPY`; orders go to a temp staging table with `COPY`, then one
`INSERT ... ON CONFLICT DO UPDATE ... WHERE digest IS DISTINCT FROM ... RETURNING xmax = 0` per batch. The database
reports created, updated and unchanged, and an unchanged row is not rewritten. The row checks stay in Ruby
(`quality`), where the knowledge of what is ambiguous lives. A faster CSV parser was measured and rejected: parsing is
7 % of the inspection time.


## D14. apply writes only the rows the diff marked as changing (2026-12-22)
Applying the second version of a 640 000-row file took 130–160 s across runs, though only 6 310 orders differed: every accepted row
went through the merge to be found unchanged. Apply now reads only rows marked `create` or `update`, and counts the
`same` rows as unchanged up front. A skipped row is only right while the diff is fresh, so every source keeps a
write counter (`sources.write_seq`) that each apply batch raises in the same transaction as its orders. Inspection
records the counter when it starts; if it moved by the end, the file is read again, and apply refuses a diff whose
counter is not the current one and inspects again instead. A counter and not a clock, because it orders writes by
commit, covers failed and partial applies the same way, and does not depend on which host's time is right. An apply
also holds its source (`sources.held_by_import_id`) from the start of its job to done or failed, so another apply or
inspection of the source waits even in the seconds between two resumes of a continuable job; a hold whose import is
no longer applying can be taken over. Every stage job has to say whether it takes the hold or waits for it
(`guarded(..., hold: :claim | :wait)` in `StageJob`), and `StageJob` releases it; the release is refused in SQL while
the import is still applying, so a job that will resume keeps it. Rows marked `same` never get an encrypted payload.

## D15. every apply is reconciled against the stored orders (2026-12-22)
After the last batch, `imports` hands `Records::Audit.compare` a relation of its accepted rows that selects
`external_id, digest`, and `records` joins it to the orders in one query; `imports` never names the `orders` table.
Reading the rows into Ruby in batches of 10 000 kept the same boundary but took 5.7 s instead of 0.34–0.41 s on 627 388
rows, so it was dropped. The check covers that every accepted row has an order with the same digest, that the counts
add up to the accepted rows, and that the orders stamped with the import match what it wrote. The result is kept on
the import (`reconciliation`) and shown on its page; a failure logs `import.reconciliation_failed`. The import is
still marked done, because its orders are already committed; hiding that would be worse than flagging it.

## D16. the lakehouse gets batches with a manifest, not database access (2026-12-22)
Each import that wrote orders (done, replaced or failed part way) is written once as gzip NDJSON plus a manifest
(row count, order-independent checksum, file SHA-256, the source's write counter after its last batch, whether it
reconciled). Exporting failed imports too means every order of a source is in some batch, so the two sides can be
compared by checksum. The manifest is written last, by rename, so a half-written batch is never picked up.
Emails become an HMAC keyed from `secret_key_base` and scoped to the user; names are left out; the content digest,
which hashes the email and name, is itself passed through an HMAC, so a list of guessed emails cannot be checked
against it. The Spark side checks
the whole batch before touching a table, `MERGE`s into Delta on `(source_id, external_id)` only when the batch's write counter is higher than the stored
row's (so batches may arrive in any order), reconciles the batch against the table, and records
it in a Delta log, so a second run is a no-op. Rejected: CDC from Postgres (needs a decrypting consumer and gives
the lake row-level PII), and Parquet from Ruby (it needs the native Arrow library in the app image; NDJSON with a
strict schema check costs little on the Spark side).

## D17. a batch writes only the lines past the import's cursor (2026-12-22)
The per-source concurrency limit lasts 2 hours and the source hold is re-entrant for one import, so two copies of
one apply job can run at once (a lapsed limit, a sweeper copy). A threaded spec showed the result: the orders were
right, but `unchanged` was counted twice (1 200 + 1 200), so the counts no longer added up. Each batch now locks the
import row, drops the lines at or below its `applied_through` cursor, and writes the rest; `reset` and `finish` take
the same lock, and `finish` does nothing on an import already done. The lock order is always import row, then the
source's advisory lock, so the copies queue instead of deadlocking. A batch holds the lock for about 0.3 s, well under the 5 s
`lock_timeout`; a longer wait raises and the job resumes. `stale?` reloads the import, so a copy that loaded it
before the other copy's first batch does not send it back to inspection, and `finish` acts only on an import that
is still applying. Rejected: a job token on the source hold (it
would make a resumed job lose its own hold).

## D18. metrics are read from the database at scrape time (2026-12-22)
Puma and the Solid Queue worker are separate processes, so in-process counters would need a shared store or a
push gateway. Every number on `/metrics` is a count or an age the database already holds (imports by status,
failed reconciliations, the oldest apply's last progress, Solid Queue's ready and failed executions), so a scrape
is a few queries over `imports` (one row per file, no index on `status`; a scan stays cheap at that size) and
Solid Queue's tables, and any process can answer it. The sweeper touches a stuck apply every 30 minutes, which
resets its age, so the stall alert looks at the hour's maximum, not the current value. Durations per run are not state, so they go out as a
`Rails.event` (`import.stage_ran`) for the log pipeline to aggregate. The endpoint needs a bearer token and returns
404 when none is configured.

## D19. the server's OpenAPI file is the contract, and the web types are checked against it (2026-12-23)
Only `/api/v1/status` was in the OpenAPI file, so the web types were written by hand and a renamed key or a new status
would surface as a runtime shape error. Every `/api/v1` endpoint now has an rswag spec whose response is validated against a
schema with `additionalProperties: false` and explicit `required`; a field the serializer adds or drops fails the
spec. CI regenerates `openapi.yaml` and `web/src/generated/types.gen.ts` and fails on a diff, and
`contract.test.ts` asserts with `expectTypeOf` that each hand-written type equals the generated one. The first run
found two drifts: `reconciliation` was optional on the web though the server always sends it, and a source's
`encoding` rule was any string though the server allows four. The hand types stay because they carry the domain
names the components use. A nullable reference is written as `allOf` with `nullable`, because OpenAPI 3.0 ignores
keys beside `$ref`. Rejected: switching the components to the generated types (a large diff for no extra check).

## D20. a UTF-16 byte order mark counts only with a zero byte beside it (2026-12-23)
A property test found Windows-1251 text that starts with "юя" or "яю": those letters are the bytes `FE FF` and
`FF FE`, the UTF-16 byte order marks, so the file was read as UTF-16 and became noise. A UTF-16 CSV always holds
zero bytes (every ASCII separator and line break has one), and text in a single-byte code page has none. The
detector now trusts the mark only when the sample holds a zero byte. A Windows-1251 file that starts with "юя" and
also carries a stray zero byte is still read as UTF-16; the upload cannot refuse that byte, since the file looks
like it has a byte order mark.
