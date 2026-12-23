---
paths:
  - "api/**/imports/**"
  - "api/**/parsers/**"
  - "api/**/contracts/**"
  - "api/spec/fixtures/**"
---

# data-quality.md checklist

Walk these before handing over a change to the matching files. Full rules by number: `docs/data-quality.md`.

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
