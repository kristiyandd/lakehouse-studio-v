# Performance rules

Rules for code outside SQL: Puma request threads, Solid Queue jobs, imports and exports, outbound calls, memory and
boot. SQL, indexes, N+1, bulk writes and database timeouts are in `docs/database.md`; the web bundle in
`docs/web.md` 7. Apply these rules when you plan a change (name the rules it touches) and walk the checklist at the
end before handing over. A rule is the distilled result of research done under `docs/research.md`; its links stay
in the plan that checked them.

The **Status** column uses the same four words as `docs/database.md`: `ok`, `open` (with the place to fix,
file:line as of the audit date), `not audited`, `future` (with the condition that makes it binding). Update a
rule's Status in the change that fixes it or touches the code it covers.

## 1. Measure before and after

| # | Rule | Status |
|---|---|---|
| 1.1 | A performance change states a number before and after (wall time, p95, rows per second, peak memory, boot time), measured the same way; no "should be faster". | not audited |
| 1.2 | Profile before you optimise: `EXPLAIN (ANALYZE, BUFFERS)` for a query, a sampling profiler (stackprof or vernier, unverified as current) for Ruby time, `memory_profiler` or the process RSS for memory. | not audited |
| 1.3 | Production latency is watched as p50/p95 per endpoint and per job class, from `ActiveSupport::Notifications` (`process_action.action_controller`, `perform.active_job` with its `db_runtime`). | not audited |
| 1.4 | Benchmarks run on realistic volume: a seed task generates millions of rows and a bad-data CSV of a set size, so numbers are comparable between changes. | not audited |

## 2. Requests and jobs

| # | Rule | Status |
|---|---|---|
| 2.1 | A request does only what fits its budget (for example 200 ms p95): parsing a file, exporting, recomputing or calling a slow partner runs in a Solid Queue job (api 6.3). | not audited |
| 2.2 | A request thread never waits on another job or polls; the client polls the job's resource. | not audited |
| 2.3 | Jobs are split by kind into queues (`imports`, `exports`, `default`) with their own worker threads, so a long import cannot starve short jobs. | not audited |
| 2.4 | A long job is resumable (Active Job continuations with a cursor; database 5.4) and keeps only cheap, idempotent setup outside its steps; `max_resumptions` is set. | not audited |
| 2.5 | A job of a worker that died is not retried automatically by Solid Queue; the import job is idempotent (database 1.6), and a stuck import is found by its heartbeat age and restarted. | not audited |

## 3. Bounded work and outbound calls

| # | Rule | Status |
|---|---|---|
| 3.1 | Fan-out over N items is bounded: jobs enqueued in batches (`perform_all_later`), never one job per row of a million-row file without a reason in the plan. | not audited |
| 3.2 | Memory per job is bounded: files are streamed (ruby 1.2), batches have a fixed size, and no array holds a whole file or table. A spec or benchmark checks peak memory on the large fixture. | not audited |
| 3.3 | Every outbound call has open and read timeouts (Net::HTTP's defaults are long; set them explicitly) and a bounded retry with jittered backoff for transient errors only. | not audited |
| 3.4 | Every long computation has one overall deadline, not only a per-step limit. | not audited |
| 3.5 | Rate limits that protect a shared quota (a partner API) are shared by every process that spends it (Solid Cache or a database row), not per thread. | not audited |

## 4. Fixed costs per process and per request

| # | Rule | Status |
|---|---|---|
| 4.1 | Work whose result does not change within a process (config, column maps, compiled regexes, contracts) is built once at boot or on first use, frozen, and reused. | not audited |
| 4.2 | HTTP clients and other pools are created once per process and reused, not per job or request (ruby 5.3). | not audited |
| 4.3 | Production runs with YJIT enabled and eager loading on (`config.eager_load = true`); boot time is measured with `bin/rails runner` and has a recorded baseline (unverified whether Rails 8.1 turns YJIT on by default on Ruby 4.0). | not audited |
| 4.4 | Data a request recomputes from unchanged inputs is cached in Solid Cache, keyed by a version of its inputs (`cache_key_with_version`), with an expiry. | not audited |
| 4.5 | Caches and in-memory collections are bounded (ruby 11.4). | not audited |
| 4.6 | Regexes are constants, compiled once. | not audited |
| 4.7 | Serialising a large response builds the JSON once from plain hashes; no model instantiation for rows that are only read (`pluck`, `select_all`). | not audited |

## 5. Pools and overload

| # | Rule | Status |
|---|---|---|
| 5.1 | The API's `statement_timeout` is short (a few seconds) and shorter than the time a request waits for a connection (`checkout_timeout`); jobs use their own, longer value. | not audited |
| 5.2 | Overload answers fast and honestly: `ActiveRecord::ConnectionTimeoutError` becomes 503 with a retry hint, not a 500 (api 7.3). | not audited |
| 5.3 | Expensive actions are serialised or queued and say so: a second concurrent run of the same import gets 409 (api 6.4). | not audited |
| 5.4 | Pool size ≥ threads of the process: Puma threads for the web, Solid Queue worker threads plus its own needs for jobs (database 8.1). | not audited |
| 5.5 | Puma workers and threads are set from measured memory and CPU, not copied; each worker is a separate process with its own pools. | not audited |

## 6. Benchmarks to keep

| # | Rule | Status |
|---|---|---|
| 6.1 | The import has a scale benchmark: rows per second and peak memory for 10k, 100k and 1M rows with a set share of bad rows. A change to the import path reruns it and reports the numbers. | not audited |
| 6.2 | The export has the same benchmark for 1M rows. | not audited |
| 6.3 | Boot time (`bin/rails runner 'nil'`) has a recorded baseline; a new gem reports the new number. | not audited |
| 6.4 | The API has a load test with p50/p95 and requests per second for its main list endpoint and its heaviest endpoint. | not audited |

## Checklist for a plan or a handover

- Anything in a request that parses a file, exports, or calls a slow service? Move it to a job. (2.1)
- A new job: which queue, resumable, idempotent, `max_resumptions` set? (2.3–2.5)
- A whole file or table held in memory, or one job per row? (3.1, 3.2)
- Every outbound call with a timeout and a bounded retry for transient errors only? (3.3)
- A long computation without one overall deadline? (3.4)
- Something built, opened or loaded again per request or job that could be done once per process? (4.1, 4.2, 4.6)
- A new cache: keyed by a version, bounded, with an expiry? (4.4, 4.5)
- A new request path: does overload give 503 fast, and is its statement timeout below the checkout timeout? (5.1, 5.2)
- New threads or workers: pools sized to them? (5.4)
- A performance claim: numbers before and after, measured the same way on realistic volume? (1.1, 1.4, 6.x)
- A rule's Status changed by this work: updated in this doc?
