# Data correctness and quality rules

Rules for every upload, parser, import job, stage and served value. Database integrity (constraints,
transactions, idempotent writes) is in `docs/database.md`; value parsing in Ruby is in `docs/ruby.md` 4; personal
data in `docs/pii.md`. This doc covers whether the data itself is valid, complete, fresh and traceable. Apply the
rules when you plan a change (name the rules it touches) and walk the checklist at the end before handing over. A
rule is the distilled result of research done under `docs/research.md`; its links stay in the plan that checked
them.

The **Status** column uses the same four words as `docs/database.md`: `ok`, `open` (with the place to fix,
file:line as of the audit date), `not audited`, `future` (with the condition that makes it binding). Update a
rule's Status in the change that fixes it or touches the code it covers.

Quality dimensions used below: validity, completeness, uniqueness, consistency, freshness, provenance; they follow
the ISO/IEC 25012 data quality model (accuracy, completeness, consistency, currentness, traceability among its
fifteen characteristics).

The bad data every import must expect, each with a named spec and a fixture: wrong or mixed encoding, a BOM,
malformed quotes, a wrong delimiter, missing or extra columns, renamed or reordered headers, empty lines, empty
cells, ambiguous dates (`03/04/2026`), impossible dates (`31/02/2026`), decimal commas, thousands separators,
numbers as text, values out of range, duplicates inside a file and across files, the same file uploaded twice, a
truncated file, a huge file, formula cells, and personal data in free-text fields.

## 1. Validity at the boundary

| # | Rule | Status |
|---|---|---|
| 1.1 | Every record from outside is parsed by the `quality` parsers before Active Record sees it (decision D2): strict types (`Types::Strict` or `:filled?` with explicit coercion from strings), unknown keys refused, every string bounded, ranges checked. Active Record's lenient cast (`"abc"` → `0` for an integer column) is never the validator. | not audited |
| 1.2 | A record that fails validation is counted and kept with its reason (a quarantine row: import id, line number, rule, encrypted raw line), never dropped with `next` or `nil`. | not audited |
| 1.3 | The encoding of a file is detected and recorded, never guessed: UTF-8 (with or without BOM) is checked with `valid_encoding?`; another encoding must be declared for the source or detected with evidence. Windows-1252 accepts every byte, so a decode that succeeds proves nothing (ruby 13.2). `scrub` or `invalid: :replace` only with a count of affected rows. | not audited |
| 1.4 | CSV is read strictly: no `liberal_parsing`, which silently accepts bad quotes (checked 2026-12-22 on 4.0.10). `CSV::MalformedCSVError` quarantines the file (or the rest of it) with the line number and the reason. | not audited |
| 1.5 | Headers are checked against the source's declared set before any row is read: a missing, extra, renamed or duplicated header refuses the file with the list of differences. | not audited |
| 1.6 | Dates and numbers follow a format and locale declared per source (ruby 4.1–4.3); a value that fits more than one declared format is a reject, not a guess. | not audited |
| 1.7 | Datetimes are zone-aware; "today" and day boundaries are computed in the zone that applies to the data or the user (`Time.use_zone`), never the server's. | not audited |
| 1.8 | A config map keyed by source or kind (formats, column maps, thresholds) fails on an unknown key (`fetch`) instead of defaulting. | not audited |
| 1.9 | A fact about the world that changes with time (currency, prices, laws, timetables, a library's API) is checked against a current primary source when planned; a stale form is rejected, not normalised. | not audited |
| 1.10 | File-level limits are checked before parsing: size, line count, field size, column count; above a limit the file is refused with the limit named. | not audited |

## 2. Completeness and missing values

| # | Rule | Status |
|---|---|---|
| 2.1 | Missing is not zero: `nil` means unknown and is never turned into a safe value with `|| 0`, `.to_i`, `.to_s` or `fetch(k, 0)` when that changes a decision. Unknown is shown as unknown ("no data"), not as a neutral value. | not audited |
| 2.2 | An empty cell, a cell of spaces and an absent column are told apart in the contract; which of them a field allows is declared. | not audited |
| 2.3 | A source field that fails a shape check is reported (event and count), not silently turned into `nil`. | not audited |
| 2.4 | Unknown and a real negative state (closed, absent, zero) are different states and stay different end to end, in the column (nullable, or an enum with `unknown`) and in the API. | not audited |
| 2.5 | A field the product filters on is checked for coverage (its null rate in real data) before it is trusted. | not audited |

## 3. Checks after each stage

| # | Rule | Status |
|---|---|---|
| 3.1 | After each import, SQL expectations on this import's rows: row count against the file's line count (accepted + rejected = seen), null rate of key columns, ranges, uniqueness, orphan keys; each `fail` or `warn`; results stored on the import record and shown to the user. | not audited |
| 3.2 | An import fails (status `failed`, not `done`) when its rejected/seen rate passes a threshold, so a broken file cannot pass as a quiet success. | not audited |
| 3.3 | Guards against a shrinking source: a replace that would drop more than a set share of rows stops and asks. | not audited |
| 3.4 | Every check is versioned with the code and runs in CI on the bad-data fixtures. | not audited |
| 3.5 | The import report a user sees lists counts by reason and the first lines of each reason, without the values of personal fields (pii 3.7). | not audited |

## 4. Freshness

| # | Rule | Status |
|---|---|---|
| 4.1 | Every stored row knows when it was last confirmed by its source (`last_seen_at`), distinct from when its content last changed (`updated_at`). | not audited |
| 4.2 | Rows kept from a failed import keep their original import id and time, have a maximum age, and the import records that it was partial. | not audited |
| 4.3 | A served result says how old its data is when it passes a limit, for every input it relies on. | not audited |

## 5. Provenance and consistency

| # | Rule | Status |
|---|---|---|
| 5.1 | Every stored value can be traced to its import, file (content hash) and line. | not audited |
| 5.2 | Duplicates are decided by a declared key: inside a file the later line is a reject with reason `duplicate_in_file`; across files the upsert key decides (database 1.6), and the same file twice is detected by its hash (api 8.1). | not audited |
| 5.3 | Rows that refer to a retired or merged entity are cleaned or marked when the entity retires. | not audited |
| 5.4 | An allowed duplicate is stated in a constraint or a doc, not left to look like a bug. | not audited |
| 5.5 | Normalisation (trim, Unicode NFC, case fold for keys) happens once, in the contract, and the stored form is the normalised one; the raw form lives only in quarantine. | not audited |

## Checklist for a plan or a handover

- New source or parser: a dry-schema contract before Active Record, unknown keys refused, every reject counted with its reason? (1.1, 1.2)
- Encoding detected and recorded, `liberal_parsing` off, headers checked, file limits checked first? (1.3–1.5, 1.10)
- Formats and locale declared per source, an ambiguous value rejected? (1.6)
- Any `|| 0`, `.to_i`, `.to_s`, `fetch(k, 0)` or bare `rescue` that turns missing into a value a decision uses? (2.1, 2.3, 1.8)
- Empty, blank and absent told apart? Unknown kept apart from a real zero? (2.2, 2.4)
- A fact that changes with time: checked against a current primary source, stale forms rejected? (1.9)
- Datetimes aware, the local day from the right zone? (1.7)
- New or changed import: expectations on this import's rows, accepted + rejected = seen, failing above the threshold? (3.1, 3.2)
- Each bad-data class named in the intro: a fixture and a spec? (3.4)
- Rows kept on failure: original import and time kept, a maximum age, a partial flag? (4.2)
- New served value: traceable to import, file and line, and does the result say when it is old? (4.3, 5.1)
- A field the product filters on: coverage checked first? (2.5)
- A doc that describes a check or guarantee: does the code do it? If not, fix one or the other in the same change.
- A rule's Status changed by this work: updated in this doc?
