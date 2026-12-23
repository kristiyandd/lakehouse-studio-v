# Runbook: failures, data loss and mismatches

What can break between an upload and the stored orders, how it shows, what the system does on its own, and what
an operator does. Every "the system does" line has a test; the spec is named after it.

## Signals

| Log event (`Rails.logger`, JSON) | Meaning | Alert? |
|---|---|---|
| `import.failed` | a stage stopped for good (after its resumptions) | yes |
| `import.reconciliation_failed` | an applied import does not match the stored orders | yes, page |
| `import.requeued` | the sweeper restarted an import stuck in a stage | if it repeats for one import |
| `import.reinspected_before_apply` | the diff was stale, so apply inspected again instead | no |
| `import.reinspected_after_writes` | an apply of the same source wrote while the file was inspected, so it was read again | if it repeats for one source |

| Metric on `/metrics` | Alert (`ops/prometheus/alerts.yml`) | What an operator does |
|---|---|---|
| `csv_triage_reconciliation_failures > 0` | `ImportReconciliationFailed`, page, at once | "Mismatch" below |
| `max_over_time(csv_triage_applying_oldest_seconds[1h]) > 1800` | `ImportApplyStalled`, ticket, at once | the sweeper already requeued it and reset the age; read the job error, and check whether it waits behind a long apply of the same source |
| `csv_triage_queue_oldest_ready_seconds > 600` | `ImportQueueBacklog`, ticket, after 10 min | check that the `jobs` process runs; add workers |
| `csv_triage_failed_jobs > 0` | `ImportJobsFailed`, ticket, after 15 min | retry or discard in Solid Queue after reading the error |
| `up == 0` | `ImportMetricsDown`, page, after 5 min | the API is down or the token is wrong |

Set `METRICS_TOKEN` in the API's environment; Prometheus sends it as a bearer token (`credentials_file` in
production; the dev config in `ops/prometheus/prometheus.dev.yml` has a dev-only value inline).

`imports.reconciliation` holds the last check of every applied import (`ok`, `missing`, `mismatched`, `stamped`,
`problems`); the import page shows the problems in an alert.

## Failure modes

| What happens | What the system does | What an operator does |
|---|---|---|
| Worker killed mid-inspection (deploy, OOM, SIGKILL) | the job runs again; rows after the last saved batch are deleted and written again, so no line is doubled (`inspection_spec`: resume) | nothing |
| Worker killed mid-apply | each batch commits its orders, its counts and the applied-through line together; the rerun starts after that line and does not reset counts (`apply_spec`: runs again from the start) | nothing |
| An error after some progress (deadlock, timeout) | Rails resumes the job up to 5 times; the import stays in its stage meanwhile; after the 5th it becomes `failed` (`stage_job_spec`) | read `import.failed`, fix the cause, upload again |
| Enqueue lost after the status changed | `Imports::SweepJob` (every 10 min) queues any import untouched for 30 min in `queued`, `inspecting` or `applying`; a second copy finds the stage done and does nothing (`sweep_job_spec`) | if `import.requeued` repeats, look at the job error |
| Two copies of one apply job at once (the 2-hour concurrency limit lapsed, a sweeper copy) | each batch locks the import and skips lines at or below its cursor, so nothing is written or counted twice (`parallel_apply_spec`) | nothing |
| Two applies on one source, or an inspection during an apply | the first apply holds the source until it is done or failed, also between resumes; the other job waits and retries every 30 s (`stage_job_spec`) | nothing |
| Orders of the source change while a file is being inspected, or after (another apply, a failed partial apply) | the source's write counter moved, so the file is read again, and an apply of the old diff inspects again instead (`import_integrity_spec`) | nothing |
| Stored orders drift from the applied file | the reconciliation after apply reports missing or different orders and the import page says so (`apply_spec`: tampered order) | see "Mismatch" below |
| Broken file (unclosed quote, bytes not valid in the encoding, header only) | the import fails with the line and the reason; no row after the break is read | the user fixes the file |
| Database down | the job raises and resumes; requests get 500 | restore the database; the sweeper restarts stuck imports |

Behind a load balancer, set the trusted proxies (`config.action_dispatch.trusted_proxies`) so `request.remote_ip`
is the client's address. Without that, every user shares the per-address sign-in limit (60 in 3 minutes), and a run
of bad passwords from one place blocks sign-in for everyone. The per-account limit (10 in 3 minutes) is not affected.

## Mismatch: what to do

1. Read the reconciliation on the import (`GET /api/v1/imports/:id` → `reconciliation.problems`).
2. Run it again to see whether it still holds; a later import of the same source may have changed the orders on
   purpose:
   `bin/rails runner 'p Imports::Reconciliation.check(Imports::Import.find(ID))'`
3. Before any repair, take a backup: `pg_dump -t orders -t customers`.
4. If orders are missing or differ and no later import explains it, mark the import replaced, so the same bytes are
   no longer a duplicate, and upload the file again:
   `bin/rails runner 'Imports::Import.find(ID).update!(status: :superseded)'`. The new import's diff lists exactly
   the orders to restore, and apply writes them; the upsert is idempotent.

## Data that is not kept

The encrypted copy of a row (`import_rows.payload`) is written only for rows that will change orders and is cleared
when the batch is applied. Unchanged rows never get one.

## Lakehouse handoff

`lakehouse/e2e.sh` runs the whole path: `bin/rails lake:export`, then the Spark runner, then the checksum of every
source on both sides. Run the runner alone with `docker compose --profile lakehouse run --rm lakehouse`.

| What happens | What the system does | What an operator does |
|---|---|---|
| Export killed mid-write | the data file is written under `.tmp` and renamed, the manifest last, then the import is marked exported; without that mark the next export writes it again | nothing |
| Batch damaged in transit (SHA-256, row count, checksum, schema, a field like `email` that must not be there) | the runner refuses it before writing, moves it to `quarantine/import-N/` with `reason.txt` and exits 1; other batches still load (`test_runner_quarantines_a_bad_batch_and_loads_the_rest`) | read `reason.txt`; to send it again, `Imports::Import.find(ID).update!(exported_at: nil)` and `lake:export`. A refused batch was never logged, so the new one merges normally; the conflict check applies only to a batch already in `handoff_log` |
| Runner killed between the `MERGE` and the log entry | the next run merges again; rows already there are not newer, so nothing changes, and the log entry is written (`test_converges_after_a_crash_between_merge_and_log`); that entry then shows 0 inserted and 0 updated | nothing; the first merge's counts are in `DESCRIBE HISTORY` |
| Batches arrive out of order | a row is replaced only by a batch applied later in the app (`test_a_late_older_batch_does_not_overwrite_a_newer_one`) | nothing |
| The same import comes again with other rows | refused as a conflict and quarantined (`test_refuses_a_second_load_of_an_import_with_other_rows`) | see the row above |
| Rows deleted in the lake | removing the import from `silver/handoff_log` and running again restores them (`test_loading_a_batch_again_restores_rows_the_lake_lost`) | that, after a Delta `DESCRIBE HISTORY` to see who deleted them |
| A row changed in the lake behind the handoff | the reconcile after the merge fails with the number of rows and the runner exits 1 (`test_reports_a_row_changed_in_the_lake_behind_the_handoff`) | `RESTORE TABLE` to the version before the change, then run again |
| Two runners at once | the second stops at `.handoff.lock` | if no runner is alive, delete the lock |
| App and lake disagree for a source | `e2e.sh` prints `MISMATCH` with both counts and checksums | export again; if it persists, compare per import with the log |
