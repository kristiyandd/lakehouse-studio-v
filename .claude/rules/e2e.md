---
paths:
  - "web/e2e/**"
  - "web/playwright.config.*"
---

# web.md checklist

Walk these before handing over a change to the matching files. Full rules by number: `docs/web.md` section 10.

- A new e2e test: role locators, no sleeps, its own data, no real personal data? (10.1–10.4)
- A new feature: a happy path and the bad-data paths in Playwright, each main screen scanned by axe? (10.5, 10.6)
- A rule's Status changed by this work: updated in this doc?
