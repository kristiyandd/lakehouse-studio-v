# Personal data (PII) rules

Rules for every column, upload, log line, response, export and fixture that holds or may hold personal data:
names, e-mail addresses, phone numbers, postal addresses, dates of birth, national ids, IBANs and anything that
identifies a person with other data. Language-level logging is in `docs/ruby.md` 6; API authorization and response
shape in `docs/api.md`; the web view in `docs/web.md` 3. Apply the rules when you plan a change (name the rules it
touches) and walk the checklist at the end before handing over. A rule is the distilled result of research done
under `docs/research.md`; its links stay in the plan that checked them.

The **Status** column uses the four words of `docs/ruby.md`: `ok`, `open` (with file:line and the date),
`not audited`, `future` (with the condition that makes it binding). Legal statements below are a lead for the
owner, not legal advice: they are marked (unverified) until checked against the regulation's own text.

## 1. Inventory and classification

| # | Rule | Status |
|---|---|---|
| 1.1 | Every column is classified in one registry (a YAML file under `api/config/`): `pii`, `pii_lookup` (searched by value), `sensitive` or `none`. A spec fails when a table column in `db/schema.rb` has no class. | not audited |
| 1.2 | A new PII column states in the plan why it is needed and how long it is kept (6.1); a field nobody uses is not collected. Data minimisation, GDPR Art. 5(1)(c) (unverified). | not audited |
| 1.3 | Raw uploads are treated as PII as a whole, whatever their columns claim: a CSV can hold personal data in any free-text field. | not audited |

## 2. Encryption at rest

| # | Rule | Status |
|---|---|---|
| 2.1 | Every `pii` column uses Active Record `encrypts`. Encryption is non-deterministic by default; keep it so. | not audited |
| 2.2 | `deterministic: true` only for `pii_lookup` columns that are queried by exact value (e-mail login, IBAN match). Rotating keys is not supported for deterministic encryption, so those keys are chosen to last and the plan says so. | not audited |
| 2.3 | Case-insensitive lookup uses `ignore_case: true` (the original kept for display), not `downcase: true` (the original case is lost) unless losing it is intended. | not audited |
| 2.4 | An encrypted column is sized for the ciphertext (up to about four times the clear size); a `limit` on the clear value is checked by the dry-schema contract, not the column. | not audited |
| 2.5 | `support_unencrypted_data` is on only during a migration to encryption, with a dated plan to turn it off. | not audited |
| 2.6 | Encryption keys live in Rails credentials per environment, never in the repo or an `.env` committed by mistake; production keys are not on developer machines. gitleaks, review. | not audited |
| 2.7 | Non-deterministic columns cannot be searched, sorted or uniquely indexed; a feature that needs one of those on PII states the trade-off in `docs/decisions.md`. | not audited |

## 3. Logs, events and errors

| # | Rule | Status |
|---|---|---|
| 3.1 | `filter_parameters` extends the Rails default (`:passw, :email, :secret, :token, :_key, :crypt, :salt, :certificate, :otp, :ssn, :cvv, :cvc`, partial match) with every `pii` and `pii_lookup` attribute name in the registry (`:iban`, `:phone`, `:name`, `:address`, `:birth`). A spec checks the registry against the list. | not audited |
| 3.2 | Encrypted attributes are filtered from logs automatically; unencrypted PII is not, so 3.1 covers it. | not audited |
| 3.3 | `Rails.event` payloads are hashes (filtered); an event object is never used for a payload that can hold PII. | not audited |
| 3.4 | A redaction spec sends sample e-mails, IBANs, phone numbers and bearer tokens through the logger, `Rails.event`, a job's arguments and an error report, and fails if any appears in the output. | not audited |
| 3.5 | Jobs receive record ids, never PII values, so the queue table and its logs hold none. Active Job argument logging is off for jobs whose arguments could hold any (unverified option name `log_arguments`). | not audited |
| 3.6 | Exception messages name the row and the reason, not the value (`line 42: email_invalid`, not the address). Error reports carry ids in their context. | not audited |
| 3.7 | Quarantined rows keep the raw line encrypted and the reason in clear; the reason never quotes the value. | not audited |

## 4. API responses

| # | Rule | Status |
|---|---|---|
| 4.1 | Responses are built by an explicit serializer allow-list per endpoint, never `render json: record` or `as_json` of a model, so a new column cannot leak. | not audited |
| 4.2 | PII is masked by default in list and detail responses (`j***@example.com`, `**** 1234`). The clear value comes only from a separate reveal endpoint, behind its own permission, one record at a time, and every reveal writes an audit row (who, which record, which field, when). | not audited |
| 4.3 | Responses that carry PII send `Cache-Control: no-store`. | not audited |
| 4.4 | PII never goes in a URL (path or query), where proxies and browser history keep it; lookups by e-mail or IBAN are POST bodies. | not audited |
| 4.5 | Search by a PII value matches exactly through a `pii_lookup` column; no `LIKE` over PII and no autocomplete that lists other people's values. | not audited |

## 5. Uploads and raw files

| # | Rule | Status |
|---|---|---|
| 5.1 | A raw upload is kept only until its import ends plus a fixed retention period (set per project in config); a scheduled job purges it (`purge_later` for Active Storage) and the import row records when. A spec proves the purge. | not audited |
| 5.2 | Uploads are stored outside any public path, in an encrypted bucket or volume, and served only through an authorized endpoint (api 2). | not audited |
| 5.3 | Temporary copies (tempfiles, extracted archives) are deleted in `ensure` (ruby 5.2), never left in `tmp/`. | not audited |
| 5.4 | The size, extension and sniffed content type of an upload are checked before it is stored; a mismatch is refused with a reason (api 3.5). | not audited |

## 6. Retention and erasure

| # | Rule | Status |
|---|---|---|
| 6.1 | Every table with PII has a retention period in the registry and a job that deletes or anonymises rows past it. Storage limitation, GDPR Art. 5(1)(e) (unverified). | not audited |
| 6.2 | An erasure request is one service that removes or anonymises a person's rows in every table, their uploads, quarantined lines, exports and derived data (aggregates keep only counts). The right to erasure, GDPR Art. 17 (unverified). | not audited |
| 6.3 | Erasure leaves a record without PII: request id, subject's pseudonymous id, tables touched, row counts, when, by whom. | not audited |
| 6.4 | Erasure is idempotent and has a spec that seeds a person in every PII table and checks nothing is left (a query over the registry's `pii` columns). | not audited |
| 6.5 | Backups expire on a schedule shorter than or stated next to the retention periods; a restore re-applies the erasure log before the data is used. | not audited |

## 7. Test data and non-production copies

| # | Rule | Status |
|---|---|---|
| 7.1 | No real personal data in fixtures, factories, seeds, spec snapshots, Playwright fixtures or sample CSVs: use generated fakes and reserved domains (`example.com`, unverified as RFC 2606 reserved). gitleaks custom rules for IBAN and e-mail shapes outside `example.*` (proposed). | not audited |
| 7.2 | A bug report built from a production file uses a minimised, anonymised copy; the original never enters the repo or a ticket. | not audited |
| 7.3 | Development and staging databases are never restored from production without an anonymising step that is itself tested. | not audited |

## 8. Exports

| # | Rule | Status |
|---|---|---|
| 8.1 | Every export writes an audit row: who, which filter, how many rows, which PII columns, when. | not audited |
| 8.2 | Exports mask PII unless the requester has the reveal permission (4.2), and say so in the file name or header. | not audited |
| 8.3 | CSV exports neutralise formula cells: a cell starting with `=`, `+`, `-`, `@`, tab, carriage return, line feed or their full-width forms (`＝＋－＠`) gets a leading single quote, every cell is quoted and inner quotes are doubled. A unit spec covers each start character. | not audited |
| 8.4 | Export files expire: generated into private storage, served by a short-lived signed link, purged by a job. | not audited |
| 8.5 | Exports are rate-limited per user and run as jobs; a large export streams rows in batches (database 4.9), never one array. | not audited |

## 9. Access

| # | Rule | Status |
|---|---|---|
| 9.1 | Production console and database access is limited to named people and audited; data fixes run as reviewed scripts or migrations, not by hand. | not audited |
| 9.2 | The app's database role cannot read the audit and erasure tables' history for rewriting: they are append-only for it (database 7.1). | not audited |

## Checklist for a plan or a handover

- A new column: classified in the registry, encrypted if `pii`, deterministic only if looked up by value? (1.1, 2.1, 2.2)
- A new PII field: why it is needed and how long it is kept? (1.2, 6.1)
- A new log line, event, job argument or error message: ids and reasons only, the redaction spec still green? (3.3–3.6)
- A new response: an explicit serializer, PII masked, `no-store`, nothing personal in the URL? (4.1–4.4)
- A new reveal or export path: its own permission, an audit row, formula cells neutralised, files that expire? (4.2, 8.1–8.4)
- A new upload path: stored privately, purged on schedule, temp copies deleted? (5.1–5.3)
- A new table with PII: covered by erasure and its spec? (6.2, 6.4)
- A new fixture, factory, seed, sample file or e2e fixture: fakes only, no real person? (7.1)
- A rule's Status changed by this work: updated in this doc?

## Proposed mechanical checks

| Check | Rules | Cost |
|---|---|---|
| A spec that every column in `db/schema.rb` is classified, and every `pii` column is encrypted | 1.1, 2.1 | low |
| A spec that `filter_parameters` covers every registry name | 3.1 | low |
| The redaction spec over logger, events, job arguments, error reports | 3.4 | low |
| A spec that no serializer exposes a `pii` attribute unmasked outside the reveal endpoint | 4.1, 4.2 | medium |
| gitleaks rules for IBAN and e-mail shapes in fixtures and spec files | 7.1 | low |
