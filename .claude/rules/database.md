---
paths:
  - "api/db/**"
  - "api/**/models/**"
  - "api/**/repositories/**"
  - "api/config/database.yml"
---

# database.md checklist

Walk these before handing over a change to the matching files. Full rules by number: `docs/database.md`.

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
