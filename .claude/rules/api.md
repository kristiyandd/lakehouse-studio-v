---
paths:
  - "api/**/controllers/**"
  - "api/**/serializers/**"
  - "api/**/policies/**"
  - "api/config/routes.rb"
  - "api/spec/requests/**"
  - "api/swagger/**"
  - "web/src/generated/**"
---

# api.md checklist

Walk these before handing over a change to the matching files. Full rules by number: `docs/api.md`.

- A new route: authenticated, or on the opt-out list with a reason? (1.1)
- A new record lookup: through the current account's scope, 404 for another account? (2.1, 2.3)
- A new action: a policy check, and a spec with another account and a smaller role? (2.2, 2.5)
- A new input: `params.expect`, a dry-schema contract, every string and list bounded? (3.1–3.3)
- A new upload: size, extension and sniffed type checked, no client file name in a path? (3.5, 8.3)
- A new response: an explicit serializer, personal data masked, headers set? (4.1, 4.4)
- A new list: bounded, keyset cursor, allow-listed filters with an index? (5.1–5.3)
- A new costly or write route: rate-limited with a shared store, a job with 202, 409 when busy? (6.1, 6.3, 6.4)
- A new POST: what happens when the client retries it or two requests race? (8.1, 8.5)
- A new error: the problem shape, the right status, no value or internals echoed? (7.1–7.4)
- A schema changed: OpenAPI file and web types regenerated and staged? (10.2)
- A rule's Status changed by this work: updated in this doc?
