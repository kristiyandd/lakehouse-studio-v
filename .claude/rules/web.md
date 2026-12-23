---
paths:
  - "web/src/**"
  - "web/package.json"
  - "web/vite.config.*"
  - "web/tsconfig*.json"
---

# web.md checklist

Walk these before handing over a change to the matching files. Full rules by number: `docs/web.md`.

- A new response type: imported from the generated API types and passed through `checked()`? (1.2, 1.3)
- A new query: every variable in the key, the signal passed on, loading, error and empty states rendered? (2.1, 2.3, 2.4)
- A new list: keyset pages from the API, virtualised when long? (2.6, 7.3)
- A new link or text from data: through `safeHref`, rendered as text, `rel` set? (3.1–3.3)
- Personal data on screen: masked until revealed, never stored in the browser or the URL? (3.6, 3.7)
- A new `useEffect`: does it synchronise an outside system, or does it belong in render or a handler? (4.3)
- A new handler: named, with its logic in a tested `.ts` module? (4.5)
- A new view: inside an error boundary, with an axe test? (4.6, 5.1)
- A new colour: contrast checked in the browser? (5.2)
- A new date or amount shown: formatted with the domain's `timeZone` and `Intl.NumberFormat`? (8.1, 8.2)
- A new dependency: `npm audit` clean, knip clean, size checked against the budget? (1.5, 7.1, 9.2)
- A new e2e test: role locators, no sleeps, its own data, no real personal data? (10.1–10.4)
- A new feature: a happy path and the bad-data paths in Playwright, each main screen scanned by axe? (10.5, 10.6)
- A rule's Status changed by this work: updated in this doc?
