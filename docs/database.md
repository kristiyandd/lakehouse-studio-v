# Database rules

Rules for every query, model, migration and bulk write against Postgres 18 through Active Record and `pg`. Apply
them when you plan a change (name the rules it touches) and when you write it (walk the checklist at the end
before handing over). A rule is the distilled result of research done under `docs/research.md`; its links stay in
the plan that checked them.

The **Status** column records what the last audit of the code found, using four words only:

- `ok`: checked and kept;
- `open`: broken today, with the place to fix (file:line as of the audit date; search for the name if it moved);
- `not audited`: a rule nobody has checked against the code yet;
- `future`: not relevant at today's size or setup, binding once the condition in the cell holds.

When you fix an `open` rule or change code a rule covers, update its Status in the same change.

## 1. Atomicity and transactions

| # | Rule | Status |
|---|---|---|
| 1.1 | One logical operation runs in one `transaction` block, so it commits whole or not at all; for an import that is one batch, not the whole file (a million-row transaction holds locks and bloats). | not audited |
| 1.2 | A loop that writes per item collects the rows and writes them once per batch (`insert_all`/`upsert_all`), never `create!` per row. | not audited |
| 1.3 | Read-modify-write loses updates under READ COMMITTED: do the arithmetic in SQL (`update_counters`, `update_all("n = n + 1")`), use `upsert_all` with `on_duplicate:`, or lock the row (`lock`, `with_lock`). | not audited |
| 1.4 | Per-row failure isolation inside a batch uses a savepoint (`transaction(requires_new: true)`) only for the rare retry; the normal path validates with dry-schema before the write, so bad rows never reach the batch. Quarantine rows that must survive a rollback are written outside the batch transaction. | not audited |
| 1.5 | Every replace (delete then insert of a set) is one transaction. | not audited |
| 1.6 | Writes are idempotent so a job can rerun after a crash: `upsert_all(..., unique_by:)` on a unique index of source keys (import id plus line, or the source's natural key), never "insert if my count says so". | not audited |
| 1.7 | Transactions that lock several rows take the locks in one fixed order (`order(:id).lock`), so two workers cannot deadlock. | not audited |
| 1.8 | A deadlock (`ActiveRecord::Deadlocked`) or serialization failure (`ActiveRecord::SerializationFailure`) retries the whole transaction with backoff and a cap, never one statement. | not audited |
| 1.9 | The database enforces integrity, not only the model: `null: false`, check constraints, unique indexes and foreign keys for every rule the data must keep. A model validation always has its matching constraint. database_consistency, RuboCop Rails/UniqueValidationWithoutIndex. | not audited |
| 1.10 | `insert_all` and `upsert_all` skip validations and callbacks, so the constraints of 1.9 are the guard and the rows were validated by dry-schema first. RuboCop Rails/SkipsModelValidations is allowed only at these call sites. | not audited |
| 1.11 | Side effects of a write (jobs, mail) happen after commit: `enqueue_after_transaction_commit` on, `after_commit` for anything else. | not audited |

## 2. Timeouts and locks

| # | Rule | Status |
|---|---|---|
| 2.1 | Every connection sets `statement_timeout` (Postgres default 0, never) through `variables:` in `database.yml`; the API and the jobs may use different values (performance 5.1). | not audited |
| 2.2 | Every connection sets `lock_timeout`, so a blocked lock fails fast instead of queuing everything behind it. | not audited |
| 2.3 | `idle_in_transaction_session_timeout` (or `transaction_timeout`, Postgres 17+) ends a transaction left open by a crashed worker. | not audited |
| 2.4 | No network call, mail, file upload or `sleep` inside an open transaction. | not audited |

## 3. Indexing

| # | Rule | Status |
|---|---|---|
| 3.1 | Every column used in a frequent `WHERE`, `JOIN` or `ORDER BY` has an index; composite indexes put equality columns first, range and sort columns after. | not audited |
| 3.2 | Foreign-key columns are indexed (`references` does it; a hand-written `add_foreign_key` does not). database_consistency. | not audited |
| 3.3 | A partial index (`where: "status = 'pending'"`) for queries that touch a small live subset; the query's `WHERE` must match the predicate. | not audited |
| 3.4 | Every `upsert_all` `unique_by:` names an existing unique index. | not audited |
| 3.5 | Don't over-index: each index costs every write and every bulk load. Drop an index only on production `pg_stat_user_indexes` evidence, not a dev database. | not audited |

## 4. Query performance

| # | Rule | Status |
|---|---|---|
| 4.1 | No N+1 reads: `strict_loading_by_default` is on, associations are loaded with `includes`/`preload`, and prosopite raises in specs (ruby 9.3). | not audited |
| 4.2 | Every new or changed heavy query is checked with `EXPLAIN (ANALYZE, BUFFERS)` on realistic volume (millions of rows, the seed generator) before handover; wrap a write in `BEGIN ... ROLLBACK`. `relation.explain(:analyze, :buffers)` prints it. | not audited |
| 4.3 | List endpoints are bounded and deep pages use keyset (`where("(created_at, id) > (?, ?)", t, id).order(:created_at, :id).limit(n)`), not `offset`: rows skipped by `OFFSET` are still computed (api 5.2). | not audited |
| 4.4 | Select the columns you use (`select`, `pluck`); no `all.to_a`, `all.each` or `map` over a table that grows with the data. RuboCop Rails/FindEach. | not audited |
| 4.5 | Large reads iterate with `find_each`/`in_batches` (primary-key order, no custom order) or keyset pages when another order is needed. | not audited |
| 4.6 | JIT is for long analytical queries; for short queries it costs more than it saves. Set `jit: off` in the app's connection `variables`. | not audited |
| 4.7 | Aggregates (counts, sums, group by) run in SQL, not over loaded records; counts read often use `counter_cache` (repaired with `reset_counters`). | not audited |
| 4.8 | A long set of values goes in one array bind (`where(id: ids)` per batch, or `= ANY($1)` in raw SQL), with the set itself bounded by the batch size. | not audited |
| 4.9 | A result too large for memory is streamed in batches or keyset pages; exports write each batch to the file as it comes. | not audited |
| 4.10 | Behind PgBouncer in transaction mode: no session state (temp tables, session advisory locks, `SET` outside a transaction), and prepared statements need PgBouncer ≥ 1.22 or `prepared_statements: false`. | not audited |

## 4b. Observing the database

| # | Rule | Status |
|---|---|---|
| 4b.1 | `pg_stat_statements` is on, and slow queries are found by total time, not by average. | not audited |
| 4b.2 | Slow statements are logged (`log_min_duration_statement`, for example 500 ms; `auto_explain` for their plans). | not audited |
| 4b.3 | No long-running or idle-in-transaction sessions: they hold locks and stop autovacuum. Watch `pg_stat_activity`, alert past a few minutes. | not audited |
| 4b.4 | Run `ANALYZE` on the table after a bulk load or a large replace, so the planner sees the new row counts. | not audited |
| 4b.5 | Query logs tag the source (`config.active_record.query_log_tags_enabled`), so a slow query names its controller or job. | not audited |

## 5. Batching and bulk loads

| # | Rule | Status |
|---|---|---|
| 5.1 | Many rows: `insert_all`/`upsert_all` with `unique_by:` and `returning:` in batches of 1–5k rows, each batch one transaction. | not audited |
| 5.2 | Bulk loads of hundreds of thousands of rows and up: `COPY` into a staging table through the raw `pg` connection (`copy_data`), then one `INSERT ... SELECT ... ON CONFLICT` into the real table, then `ANALYZE`. The staging rows were validated by dry-schema first. | not audited |
| 5.3 | `upsert_all` with `on_duplicate:` updates only the columns you list; name every column that must change. | not audited |
| 5.4 | Long imports checkpoint their cursor (Active Job continuations, `step` and `checkpoint!`), so a restarted worker resumes after the last committed batch. | not audited |

## 6. Schema and migrations

| # | Rule | Status |
|---|---|---|
| 6.1 | Applied migrations are never edited or moved; a change goes in a new timestamped migration. `db/schema.rb` (or `structure.sql`) is committed with it. | not audited |
| 6.2 | `timestamptz` for times (Rails' `datetime` on Postgres must map to it: set `datetime_type = :timestamptz`), `text` with a check constraint rather than `string` with a limit, `bigint` or `uuid` keys, no `NOT IN (subquery)` (a NULL makes it match nothing). | not audited |
| 6.3 | Migrations are safe online, checked by strong_migrations: `algorithm: :concurrently` with `disable_ddl_transaction!` for indexes on tables with data; foreign keys and check constraints added with `validate: false` and validated in a second migration; `lock_timeout` set. | not audited |
| 6.4 | A migration that loses data (`remove_column`, `drop_table`, a type change, `rename_column`, a `DELETE`) needs the owner's go-ahead; columns are removed in two steps (`ignored_columns`, then drop). | not audited |
| 6.5 | SQL is built with binds (`where("x = ?", v)`, `sanitize_sql_array`, `exec_query(sql, "name", binds)`); identifiers come from an allow-list or `connection.quote_column_name`; interpolation only of constants. brakeman. | not audited |
| 6.6 | Backfills are not migrations: they run as a job or rake task in batches, outside the migration transaction, with throttling; strong_migrations does not detect them. | not audited |

## 6b. Concurrency: races and deadlocks

| # | Rule | Status |
|---|---|---|
| 6b.1 | `find_or_create_by` is not atomic (a SELECT then an INSERT): on a hot path use `create_or_find_by` on a unique index or `upsert_all`, and have a race spec (ruby 9.9). | not audited |
| 6b.2 | Two runs of the same import must not overlap: Solid Queue `limits_concurrency key:` per import or source, plus `pg_advisory_xact_lock` in the write when the work must be strictly serial. `duration` is a failsafe, so the work stays idempotent (1.6). | not audited |
| 6b.3 | Check-then-act on shared rows (read a total, then insert) is serialised by one lock or done in one statement. | not audited |
| 6b.4 | A lock covers only the read-decide-write, never a network call or a slow computation. | not audited |
| 6b.5 | A session advisory lock is released in `ensure`; prefer the transaction-scoped one, which releases itself. | not audited |

## 7. Access and security

| # | Rule | Status |
|---|---|---|
| 7.1 | The app never connects as a superuser: one owner role runs migrations, a separate app role has only `SELECT/INSERT/UPDATE/DELETE` on its tables; audit tables are insert-only for it. | not audited |
| 7.2 | No object is created in `public` by the app role; a `SECURITY DEFINER` function pins its `search_path`. | not audited |
| 7.3 | Credentials come from Rails credentials or the environment, never from code or the repository (gitleaks checks every commit). | not audited |
| 7.4 | Backups are taken and a restore is tested; backup retention follows pii 6.5. | not audited |

## 8. Connection pools

| # | Rule | Status |
|---|---|---|
| 8.1 | The pool size of each process is at least its threads: Puma's `RAILS_MAX_THREADS` for the web, Solid Queue's worker `threads` plus its dispatcher and supervisor needs for jobs (performance 5.4). | not audited |
| 8.2 | The total of all pools across processes stays below Postgres `max_connections` minus a reserve for admin and migrations. | not audited |
| 8.3 | Solid Queue, Solid Cache and the app share a server but have separate databases (`queue`, `cache`, `primary` in `database.yml`), each with its own pool. | not audited |

## Checklist for a plan or a handover

- Which tables does it read and write, and is each write one transaction per batch? (1.1, 1.2)
- Can it rerun after a crash without duplicates (`upsert_all` with `unique_by:` on source keys), and does the schema enforce what the data must keep? (1.6, 1.9)
- A bulk write that skips validations: were the rows validated first, and do constraints guard the rest? (1.10)
- Any network, mail or sleep call inside an open transaction? (2.4)
- A write per row inside a loop? (1.2, 5.1)
- A new `WHERE`/`JOIN`/`ORDER BY` column: an index, and does `EXPLAIN (ANALYZE, BUFFERS)` on realistic volume use it? (3.1, 4.2)
- A new list endpoint or large read: bounded, keyset pages, only the columns used, batches? (4.3–4.5, 4.9)
- A new association use: preloaded, strict loading still on? (4.1)
- SQL built from values: binds only, identifiers allow-listed? (6.5)
- A new migration: forward-only, no data loss, concurrent index, `validate: false` then validate, backfill outside? (6.1, 6.3, 6.4, 6.6)
- A new `find_or_create_by` or check-then-act: atomic, with a race spec? (6b.1, 6b.3)
- Can two runs of this job overlap, and what happens if they do? (6b.2)
- Bulk load or large replace: `ANALYZE` afterwards? (4b.4)
- New threads or processes: pools sized to them, total under `max_connections`? (8.1, 8.2)
- New role, grant or function: least privilege, `search_path` pinned? (7.1, 7.2)
- A rule's Status changed by this work: updated in this doc? (intro)
