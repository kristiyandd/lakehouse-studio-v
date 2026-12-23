# Changelog

## 0.6.0 (2026-12-23)

- Renamed to CSV Triage, and the metrics to `csv_triage_*`. The Docker project is now `csv-triage`, so a stack
  started under the old name keeps its own volumes.
- A fresh clone starts cleanly: the worker waits until the API has installed the gems, and the health checks allow
  for the first install.
- The page:
  - a source that is not the user's shows only "Source not found", with no upload box;
  - moving between pages sets the tab title, scrolls to the top and puts focus on the page for keyboard and
    screen-reader users;
  - problem headings read as words, not codes;
  - the server's message after a 409 on apply stays in view, as it already did for answering a question;
  - times show their zone;
  - a failed sign-out keeps the user signed in and says why;
  - the error view links back to the sources;
  - a filtered orders page names its source.
- CI also runs the end-to-end suite on the nginx build, checks the alert rules with `promtool` and runs the
  lakehouse tests. The secret scan skips the generated gem signatures, whose documentation holds sample
  passwords.
- The migration check no longer flags a `t.change` that only raises a string column's limit, when the migration's
  own rollback lowers it back with the same options. Any other change of a column is still held for review.
- `dry-schema` is removed: it was never used, and decision D2 now says what replaced it. The decisions, the runbook
  and `api/README.md` match the code again.

## 0.5.0 (2026-12-23)

- Property tests (`prop_check`) for the parsers and detectors, each on generators aimed at its input: amounts in
  either decimal mark and any grouping read back exactly; while the mark is a guess, a value comes back only if it
  is the right one and the other mark agrees; dates read back under their order and never come out swapped; emails,
  order ids and currencies come out trimmed and cased and read back unchanged; names keep one line and single
  spaces; any bytes decode to valid UTF-8; separators, date orders and header aliases are found in generated tables.
- They found three bugs:
  - A Windows-1251 file starting with "юя" was read as UTF-16, because those letters are the bytes of a byte order
    mark. The mark now counts only with a zero byte in the sample.
  - A file of amounts like `1000,000` was called a point file with certainty, and every row was then refused. The
    decimal mark is now voted by which mark each amount can be read with.
  - An email, order id, currency or date padded with a no-break space (common in spreadsheet exports) was refused.
    The parsers now trim every Unicode space and zero-width character at the edges.
- A long email in four-byte characters encrypts to over 1 000 characters (990 for 244 characters in a probe), more
  than the 510 of `customers.email`, so applying such a row failed. Both customer columns now hold 2 048.
- A state conflict on resolve or apply answers 409 instead of 422, and the page reloads the import and keeps the
  server's message in view. A query or path id that is not an id, a rows cursor past a line number and an unknown
  row status answer 422 naming the parameter (they were "Missing parameter", a silent filter, a cast of `"1abc"` or
  a 500). `text/tab-separated-values` uploads are accepted, as the page offers `.tsv`, and the zip, PDF and OLE
  checks also look behind a UTF-16 byte order mark.
- The web client times out a request after 20 s and an upload after 1 min plus 1 s per 32 KB, maps a dropped
  connection or timeout to its own message whether it happens while sending or while reading the answer, explains
  409 and 5xx answers, does not retry an answer of the wrong shape, keys an import's problems and rows on what the
  inspection found so a new inspection is fetched again, marks a guessed decimal mark, offers "Try again" on every
  failed section except a 404 (retrying only the failed page of a list), and shows amounts with more decimals than
  the currency's.
- Every `/api/v1` endpoint is in `openapi.yaml`, validated by rswag specs; the web types are compared with the
  generated ones at compile time, which found two drifts (D19).
- Every read, change and list of an import, source or order owned by someone else is tested to answer 404 or
  nothing, and to change nothing; removing the ownership filter fails the test.
- The page has a production build behind nginx (`web/deploy`) with a strict content policy (`script-src 'self'`,
  no framing), `nosniff`, `no-referrer`, a permissions policy and HSTS. Every end-to-end test fails on a console
  report of blocked content, and the whole suite passes on the build.
- On a phone the orders table spilled out of the page; it now scrolls inside its box, keeps its columns aligned
  with a reserved scrollbar gutter, and no longer keeps an empty 36 rem box under a short list.

## 0.4.0 (2026-12-22)

- Two copies of one apply job running at once counted every row once as created and again as unchanged (found by a new spec that runs
  them in real threads against Postgres). Each batch now locks the import and writes only lines past its cursor;
  `reset` and `finish` take the same lock, `finish` acts only on an import still applying, and `stale?` reloads
  the import, so a copy that loaded it early does not send it back to inspection.
- More threaded specs: six imports claiming one source in the same instant (exactly one wins), and two imports of
  one source applied at once (one writes, the other is sent back to inspection).
- `GET /metrics` in Prometheus text behind a bearer token, read from the database at each scrape; alert rules with
  `promtool` unit tests in `ops/prometheus/`; a `metrics` compose profile that runs Prometheus against the dev API.
- Each stage run emits `import.stage_ran` through `Rails.event`, logged as one JSON line.
- The test environment has its own Solid Queue database, as development does.

## 0.3.0 (2026-12-22)

- The reconciliation reads the orders only through `Records::Audit`, which takes a relation of the accepted rows;
  `imports` no longer queries the `orders` table, and the check is still one query (0.34–0.41 s on 627 388 rows).
- The lake export is split into the selection (`LakeExport`), the batch writer (`LakeBatch`) and the keyed hashes
  (`LakeHash`).
- The source hold lives in `StageJob`: each stage job declares `hold: :claim` or `hold: :wait`, and the release is
  refused in SQL while the import is still applying.
- Playwright: sign-in failures, sign-out, an expired session, files refused before upload, a header-only file,
  broken quoting, server errors and the 50 MB limit, an API outage with retry, an unreadable answer, a double click
  on apply, and a Windows-1251 source through a new version. Each worker signs in once with its own seeded account
  and reuses the session; 3 × 15 tests pass on 6 workers.
- A double click on a write button sent two requests (the button is disabled only after React renders); every write
  form now drops a second call while one is in flight (`useSingleFlight`).
- The upload limit is per user instead of per address; sign-in is limited per account (an HMAC of the email) and,
  more loosely, per address.
- A failed step after an import was already done no longer turns it into failed; the audit counts a row with no
  digest as different.
- The web container polls for file changes (`VITE_POLL_FILES=1`): on Docker Desktop for Windows, Vite missed edits
  and served stale modules.

## 0.2.0 (2026-12-22)

- Writes are set-based: `COPY` into a staging table and one `INSERT ... ON CONFLICT DO UPDATE` per batch under an
  advisory lock per source; the database reports created, updated and unchanged.
- Apply writes only rows the diff marked as changing, and inspects again when another import of the source was
  applied after this one was inspected. Unchanged rows never get an encrypted copy.
- Each apply is reconciled against the stored orders; the result is shown on the import and logged on failure.
- Crash safety: counts and the last applied line commit with each batch; a second copy of a job does nothing; a
  sweeper restarts imports stuck in a stage; an apply holds its source between resumes; a write counter per source
  makes a stale diff read again instead of applied.
- An older version of a file can be applied again (the earlier import becomes "Replaced").
- New checks: invalid bytes past the 64 KB sample, UTF-16 files, a header with no rows, amounts beyond
  `numeric(15,4)`, mojibake-like names, emails mixing Latin with Cyrillic or Greek, formulas in the email column;
  line breaks inside a name become spaces; no cell value is kept in an issue when the cells of a row shift.
- A catalogue of 19 hard input files with hand-written expected outcomes, run by one spec.
- Lakehouse handoff: gzip NDJSON batches with manifests (keyed customer and digest hashes), a PySpark + Delta runner that validates, quarantines,
  merges idempotently in any order and reconciles, and `lakehouse/e2e.sh` that compares both sides.
- `docs/runbook.md`: failure modes, how each shows, what to do.

## 0.1.0 (2026-12-22)

- CSV import for shop order exports: encoding, delimiter, decimal-mark and date-order detection; strict field parsing;
  errors, warnings and ambiguities per line; per-source rules that settle an ambiguity once.
- Diff before apply (create / update / unchanged), duplicate-file detection by SHA-256, content digests per order,
  probable-duplicate warning under another order id, lineage from every order to its import line.
- Resumable inspect and apply jobs in batches of 1000; encrypted customer PII, masked in the API.
- React app: sign in, sources, upload, inspection, settle rules, apply, masked orders; Playwright e2e with axe.
- Review fixes: no PII in issue values when cells shift; decimal mark asked when the file gives no evidence
  (`1.234`); a d/m date after an all-ISO sample is asked, not guessed; the 64 KB sample survives a quoted line break;
  an encoding rule no longer overrides a valid UTF-8 file; a file whose quoting breaks part way fails with its line
  instead of offering apply; oversized bodies refused before reading; jobs serialised per source; index on
  `orders(source_id, id)`.
- Built from the team's Rails project template (agent harness, gates and rule docs), version 0.2.0.
