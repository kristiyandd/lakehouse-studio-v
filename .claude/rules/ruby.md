---
paths:
  - "api/**/*.rb"
  - "api/Gemfile"
  - "api/.rubocop.yml"
  - "api/sorbet/**"
---

# ruby.md checklist

Walk these before handing over a change to the matching files. Full rules by number: `docs/ruby.md`.

- A new `rescue`: a project error class, the cause kept, reported or re-raised, never `Exception`? (3.1–3.4)
- A new number, date, boolean or decimal from outside: `Integer()`, `BigDecimal`, `strptime`, an explicit set, never `to_i` or `Date.parse`? (4.1–4.5)
- A new file, tempfile, client or thread: opened with a block, closed in `ensure`, timeouts set, connection returned? (5.1–5.4, 12.2)
- A new log line or event: a hash payload, ids not values, no personal data? (6.2, 6.4)
- A new callback: does it touch anything but its own attributes? A model method with business logic? (1.11, 1.12)
- A new `send`, `constantize`, `method_missing`, `define_method`, reopened class or refinement? (1.9, 1.10)
- A new class-level variable, mutable constant, or `||=` on a value that may be `nil`? (1.13, 1.14)
- A new shell command, regex, or YAML/Marshal call on outside input? (7.2, 7.3, 7.5)
- A new `T.untyped`, `T.must`, `T.unsafe`: at a boundary, proven, with a reason? (2.3, 2.4)
- A new service: one `call`, keyword arguments, a result value, dependencies passed in, inside its pack? (10.1–10.5)
- A new `include?`, sort or nested loop over records: a `Set` or `Hash`, the sort outside the loop? (11.1, 11.2)
- Money in `BigDecimal` or cents, floats compared with a tolerance? (11.5, 11.6)
- A new spec: time frozen, no real personal data, no `allow_any_instance_of`, a property test for an invariant? (9.4–9.7)
- A write that may run twice at once: a race spec? (9.9)
- A rule's Status changed by this work: updated in this doc?
