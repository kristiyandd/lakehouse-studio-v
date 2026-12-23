---
paths:
  - "api/**/models/**"
  - "api/**/serializers/**"
  - "api/**/exports/**"
  - "api/config/initializers/filter_parameter_logging.rb"
  - "api/spec/factories/**"
  - "api/db/seeds.rb"
  - "web/e2e/fixtures/**"
---

# pii.md checklist

Walk these before handing over a change to the matching files. Full rules by number: `docs/pii.md`.

- A new column: classified in the registry, encrypted if `pii`, deterministic only if looked up by value? (1.1, 2.1, 2.2)
- A new PII field: why it is needed and how long it is kept? (1.2, 6.1)
- A new log line, event, job argument or error message: ids and reasons only, the redaction spec still green? (3.3–3.6)
- A new response: an explicit serializer, PII masked, `no-store`, nothing personal in the URL? (4.1–4.4)
- A new reveal or export path: its own permission, an audit row, formula cells neutralised, files that expire? (4.2, 8.1–8.4)
- A new upload path: stored privately, purged on schedule, temp copies deleted? (5.1–5.3)
- A new table with PII: covered by erasure and its spec? (6.2, 6.4)
- A new fixture, factory, seed, sample file or e2e fixture: fakes only, no real person? (7.1)
- A rule's Status changed by this work: updated in this doc?
