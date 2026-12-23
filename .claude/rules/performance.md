---
paths:
  - "api/**/jobs/**"
  - "api/config/puma.rb"
  - "api/config/queue.yml"
  - "api/config/recurring.yml"
  - "api/config/database.yml"
---

# performance.md checklist

Walk these before handing over a change to the matching files. Full rules by number: `docs/performance.md`.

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
