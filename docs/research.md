# Research rules

Rules for every fact that comes from outside the repo and shapes a plan, a rule or code: a gem's API or default, a
version, a best practice, a standard, a benchmark, a price, a law, a timetable. Model memory is not a source; it is
a lead to check. The other rule docs (`docs/ruby.md`, `database.md`, `performance.md`, `data-quality.md`, `pii.md`,
`api.md`, `web.md`) are built from research done this way. Research is a working step, not an archive: the links
serve the analysis and stay in the plan that checked them; the repo keeps only what the analysis took from them
(R10). Enforced-by and Status work as in `docs/ruby.md`: `ok` (the repo follows the rule), `open` (a known gap,
with file:line and the date it was found), `not audited` (nobody has checked yet), `future` (with the condition
that makes the rule binding).

## Rules

| # | Rule | Enforced by | Status |
|---|---|---|---|
| R1 | **Primary sources.** A fact is backed by a primary source: the official documentation, the specification or standard, the project's own repository or tracker, or the issuing authority. A secondary source (a blog, an engineering write-up) is a lead to the primary one and is not cited in a plan. Forums, AI summaries and search snippets are leads, never sources. | the plan hook (every `http(s)` link in the plan sits in its `Facts checked:` lines and is on the list below); review (links without a scheme) | not audited |
| R2 | **Opened, not glimpsed.** A source counts only after its page was opened and the claim found in it; a claim seen only in a search summary is marked **unverified** and cannot become a rule or code. | review | not audited |
| R3 | **Quoted and dated in the plan.** Each fact a plan depends on is listed under `Facts checked:` with its URL and the date checked (`as of YYYY-MM-DD`), and the sentence that states it is quoted in the analysis. | plan hook (every non-`none` fact line carries a primary URL and an `as of` date); review (the quote) | not audited |
| R4 | **Our version.** Library and tool facts come from the documentation of the version we run (`api/Gemfile.lock`, `api/.ruby-version`, `web/package-lock.json`); the version is named next to the fact. | review | not audited |
| R5 | **Search wide, then narrow.** At least two searches with different wording, then the primary page itself; for a "best practices" question, also search for the known pitfalls and the counter-position. | review | not audited |
| R6 | **Contradictions recorded.** When sources disagree (two docs, docs and an issue, docs and our measurement), the doc says which wins and why. | review | not audited |
| R7 | **Behaviour and speed are measured here.** A claim about runtime behaviour (what a parser accepts, what raises) or about speed becomes a rule only after a run on our version (a spec, or a one-off run in the project's Docker image), or the rule says "benchmark first". | review | not audited |
| R8 | **Time-sensitive facts expire.** Currency, prices, law, timetables, supported versions and deprecations carry `(checked YYYY-MM-DD)` in their rule, with no link, and are researched again after 90 days or a major dependency bump; stale forms are removed from the product (data-quality 1.9). | the staged handover report of `scripts/rules_scope.py` lists each `(checked ...)` date in the rule docs that is over 90 days old or in the future; monthly audit | not audited |
| R9 | **Delegated research is spot-checked.** Every claim a subagent returns that becomes a rule, a Status or code is checked against the code or the source before it is written (file:line or the quoted sentence). | review | not audited |
| R10 | **The analysis lands, the links do not.** What the analysis needs is taken into the repo: a rule in a rule doc, a Status, code, or data; the links, quotes and notes of the research stay in the plan. The rule docs carry no URL. | a repo test that no rule doc holds a URL | not audited |
| R11 | **Plans state their rules and facts.** A plan has a `Rules:` line naming the rules it touches (`ruby 4.1`, `research R5`) or `Rules: none - <why>`, and a `Facts checked:` line listing each outside fact it relies on with its primary URL and date, or `Facts checked: none - <why>` (then the plan cites no URL). | plan hook (`scripts/rules_hooks.py plan`) | not audited |

## Primary sources

The complete list of hosts (or host/path prefixes) accepted as primary, over `https` only; anything else is refused
by the plan hook. Add one only for an official source: the vendor, the standards body, the project's own
repository or tracker, or the authority. Add the sources of the project's own domain (its data providers,
regulators, authorities) here.

- `www.ruby-lang.org` Ruby release notes and news
- `ruby-lang.org` Ruby
- `docs.ruby-lang.org` Ruby core and standard library documentation
- `github.com/ruby` Ruby, csv, bigdecimal repositories and issues
- `guides.rubyonrails.org` Rails guides
- `api.rubyonrails.org` Rails API documentation
- `github.com/rails` Rails, Solid Queue, Solid Cache repositories and issues
- `rubygems.org` gem versions and metadata
- `bundler.io` Bundler
- `docs.rubocop.org` RuboCop and its extensions
- `github.com/rubocop` RuboCop repositories
- `sorbet.org` Sorbet
- `github.com/sorbet` Sorbet repositories
- `github.com/Shopify/tapioca` Tapioca
- `github.com/Shopify/packwerk` Packwerk
- `github.com/Shopify/ruby-lsp` Ruby LSP
- `rspec.info` RSpec
- `github.com/rspec` RSpec repositories
- `github.com/rswag` rswag
- `github.com/simplecov-ruby` SimpleCov
- `github.com/thoughtbot/factory_bot` factory_bot
- `github.com/charkost/prosopite` prosopite
- `github.com/ankane/strong_migrations` strong_migrations
- `github.com/djezzzl/database_consistency` database_consistency
- `dry-rb.org` dry-schema and dry-types
- `github.com/dry-rb` dry-rb repositories
- `brakemanscanner.org` Brakeman
- `github.com/presidentbeef/brakeman` Brakeman repository
- `github.com/rubysec` bundler-audit and the advisory database
- `github.com/cyu/rack-cors` rack-cors
- `github.com/Qqwy/ruby-prop_check` prop_check
- `github.com/puma` Puma
- `github.com/evilmartians/lefthook` lefthook
- `github.com/gitleaks` gitleaks
- `www.postgresql.org` PostgreSQL
- `postgresql.org` PostgreSQL
- `wiki.postgresql.org` PostgreSQL wiki
- `docs.docker.com` Docker and Compose
- `react.dev` React
- `github.com/facebook/react` React repository and issues
- `github.com/react/react` React repository (facebook/react redirects here)
- `vite.dev` Vite
- `github.com/vitejs` Vite and its plugins
- `vitest.dev` Vitest
- `github.com/vitest-dev` Vitest repositories
- `playwright.dev` Playwright
- `github.com/microsoft/playwright` Playwright repository and issues
- `github.com/dequelabs/axe-core-npm` @axe-core/playwright
- `www.typescriptlang.org` TypeScript
- `devblogs.microsoft.com/typescript` TypeScript release announcements
- `typescript-eslint.io` typescript-eslint
- `github.com/typescript-eslint` typescript-eslint repository and issues
- `eslint.org` ESLint
- `github.com/eslint` ESLint repositories
- `knip.dev` knip
- `github.com/webpro-nl/knip` knip repository
- `heyapi.dev` @hey-api/openapi-ts
- `github.com/hey-api/openapi-ts` @hey-api/openapi-ts repository
- `tanstack.com` TanStack Query and Virtual
- `github.com/tanstack` TanStack repositories and issues
- `testing-library.com` Testing Library
- `github.com/testing-library` Testing Library repositories
- `github.com/jsdom` jsdom repository and releases
- `docs.npmjs.com` npm
- `developer.mozilla.org` MDN web docs
- `web.dev` Chrome web platform guidance
- `owasp.org` OWASP
- `cheatsheetseries.owasp.org` OWASP Cheat Sheets
- `community.owasp.org` OWASP community pages (CSV injection)
- `www.rfc-editor.org` IETF RFCs
- `www.w3.org` W3C (WCAG)
- `www.iso.org` ISO standards
- `eur-lex.europa.eu` EU law (GDPR)
- `www.edpb.europa.eu` European Data Protection Board guidance
- `code.claude.com` Claude Code documentation
- `docs.claude.com` Anthropic and Claude Code

## Checklist for a plan or a handover

- Each outside fact the change relies on: primary source opened, sentence quoted, date and our version named? (R1–R4)
- A best practice adopted: searched wide, pitfalls and counter-positions looked at, contradictions recorded? (R5, R6)
- A claim about behaviour or speed: run on our version before it became a rule? (R7)
- A time-sensitive fact: `(checked <date>)` in its rule, and stale forms gone from the product? (R8)
- A subagent's claim that became a rule, Status or code: spot-checked against the code or the source? (R9)
- What the analysis took is in a rule, Status, code or data, no link left in a rule doc, and the plan's `Facts checked:` line filled? (R10, R11)
