# Ruby rules

Rules for all Ruby code in `api/` (Rails 8.1.4.1 API on Ruby 4.0.10): `app/`, `lib/`, `packs/`, `config/`,
`db/` and `spec/`. Database, performance, data quality, PII and API rules are in their own docs; this doc covers
the language and the Rails code around it: strengths and weaknesses, typing, errors, parsing values, resources,
logging, security, dependencies, tests, design, algorithms, concurrency and text. Avoid/use pairs for the
review-only rules are in `docs/ruby-examples.md`, by rule number. Apply the rules when you plan a change (name the
rules it touches) and walk the checklist at the end before handing over. A rule is the distilled result of
research done under `docs/research.md`; its links stay in the plan that checked them.

Each rule ends with what enforces it: a tool (RuboCop cop, Sorbet, Packwerk, brakeman, a spec) or `review`. A rule
with a tool needs no manual check; a `review` rule is checked only by the checklist, so it is the one to read
carefully. Cop names that the research did not open on the RuboCop docs are marked (unverified) until
`bin/rubocop` runs with them enabled.

The **Status** column uses four words: `ok` (the code follows the rule), `open` (a known gap, with file:line and
the date), `not audited` (nobody has checked yet), `future` (with the condition that makes it binding). Update a
rule's Status in the change that fixes it or touches the code it covers.

Facts marked "checked 2026-12-22 on 4.0.10" were run on Ruby 4.0.10 in Docker on that day.

## 1. Ruby strengths to use / weaknesses to guard

Strengths to use:

| # | Rule | Status |
|---|---|---|
| 1.1 | Collections are walked with blocks and `Enumerable` (`map`, `filter_map`, `each_with_object`, `group_by`, `tally`, `sum`, `each_slice`), not index loops or `while`. Review. | not audited |
| 1.2 | Pipelines over large or unbounded input are lazy (`each_line.lazy`, `CSV.foreach` without a block returns an enumerator) and end with one `each`, `first(n)` or `eager`; no intermediate array of a whole file. Review. | not audited |
| 1.3 | Methods with more than one argument of the same kind, and every optional argument, take keyword arguments; required keywords have no default (`def call(import:, clock:)`). Review. | not audited |
| 1.4 | Value objects are immutable: `T::Struct` with `const` props in `typed: strict` files (Sorbet needs sigs for `Data.define` members there, checked 2026-12-22 on 4.0.10), `Data.define` elsewhere. A missing member raises `ArgumentError` (checked 2026-12-22 on 4.0.10). Review. | not audited |
| 1.5 | Branching on the shape of a record uses `case/in`; a value no branch matches raises `NoMatchingPatternError` (checked 2026-12-22 on 4.0.10), so there is no silent fall-through and no `else` that hides a new shape. Review. | not audited |
| 1.6 | A method that hands out a resource (a file, a lock, a transaction) takes a block and cleans up in `ensure`, so the caller cannot forget it (see 5.1). Review. | not audited |
| 1.7 | `Hash#fetch` for keys that must be there; `dig` only where the path may be missing and the caller handles `nil`. Review. | not audited |

Weaknesses to guard:

| # | Rule | Status |
|---|---|---|
| 1.8 | Every file starts with `# frozen_string_literal: true`: in Ruby 4.0.10 string literals are not frozen by default (`"abc" << "d"` works, checked 2026-12-22 on 4.0.10). RuboCop Style/FrozenStringLiteralComment. | not audited |
| 1.9 | No monkey patching and no refinements in app code: no reopening of core, stdlib or gem classes outside `config/initializers/` for a framework setting. A gem bug is fixed upstream or wrapped in our own object. Review (proposed spec below). | not audited |
| 1.10 | No `method_missing`, no `define_method` or `instance_variable_get/set` on project types, no `send`/`public_send`/`constantize` with a name from input: Sorbet cannot see such methods and a reader cannot find them. A DSL that is unavoidable gets an RBI; `T.unsafe` carries its reason. Sorbet strict, brakeman Dangerous Send, review. | not audited |
| 1.11 | No Active Record callbacks for business logic: callbacks only normalise the record's own attributes. Effects on other records, mail, jobs and outside calls run from an explicit service object; `after_commit` only to enqueue. Review. | not audited |
| 1.12 | No fat models: a model holds associations, scopes, validations that mirror DB constraints and `encrypts`. Import, scoring, matching and export logic live in plain Ruby objects in their pack. Review. | not audited |
| 1.13 | No mutable global or class-level state: no `@@vars`, no class instance variable written at runtime, no mutable constant (freeze it). Per-request data goes in `ActiveSupport::CurrentAttributes` and is read only at the edge. RuboCop Style/ClassVars, Style/MutableConstant (unverified). | not audited |
| 1.14 | `x ||= value` memoises only values that are never `nil` or `false`; otherwise use `defined?(@x)` or an explicit cache. Review. | not audited |
| 1.15 | No `rescue` modifier (`foo rescue nil`) and no empty `rescue`: both hide every `StandardError`. RuboCop Style/RescueModifier, Lint/SuppressedException (unverified). | not audited |

## 2. Typing (Sorbet)

| # | Rule | Status |
|---|---|---|
| 2.1 | `typed: strict` in the core (domain, services and parsers of every pack); `typed: true` at the Rails edges (controllers, jobs, mailers, migrations); `typed: false` only for generated files. Sorbet `srb tc`, rubocop-sorbet sigil cops. | not audited |
| 2.2 | Rails DSLs come from `tapioca dsl`, gems from `tapioca gem`; CI runs `tapioca dsl --verify` and `tapioca check-shims`, so RBIs never go stale. CI. | not audited |
| 2.3 | `T.untyped` only at untyped boundaries (a parsed JSON hash, a raw CSV row); never in a domain signature. Review. | not audited |
| 2.4 | `T.must` and `T.cast` only after a check that proves them; `T.unsafe` and `# typed: ignore` carry a reason on the same line. Review. | not audited |
| 2.5 | Closed value sets are `T::Enum` (or a Rails `enum` backed by a DB check constraint), never bare strings compared in several places. Review. | not audited |
| 2.6 | A `case` over a `T::Enum` or a sealed union ends in `T.absurd`, so a new member fails the type check. Sorbet. | not audited |
| 2.7 | Ports are interfaces (`interface!` modules with `abstract!` methods); every fake includes the interface it stands for. Sorbet. | not audited |

## 3. Errors

| # | Rule | Status |
|---|---|---|
| 3.1 | One project hierarchy under `StandardError` carries the retry class: `App::Error` → `Transient`, `Permanent`, `RowInvalid`. Never subclass `Exception`. Review. | not audited |
| 3.2 | `rescue => e` catches `StandardError` only; it does not catch `Interrupt`, `SignalException`, `SystemExit` or `NoMemoryError`. Never `rescue Exception` outside a top-level cleanup that re-raises. RuboCop Lint/RescueException, Style/RescueStandardError. | not audited |
| 3.3 | A translated error is raised inside the `rescue` block, so `cause` keeps the original. Review. | not audited |
| 3.4 | A broad rescue reports the cause where someone will see it (`Rails.error.report`, a quarantine row, the import's error count) or re-raises; `Rails.error.unexpected` for a path that cannot happen. Review. | not audited |
| 3.5 | `ActiveRecord::Rollback` is not re-raised by `transaction`, so it is never used for an error the caller must see. Review. | not audited |
| 3.6 | Jobs retry only `Transient` (`retry_on` with a wait and an attempt cap) and drop `Permanent` with `discard_on` plus a report. Review. | not audited |

## 4. Parsing values

Every outside record goes through a dry-schema contract before Active Record sees it (data-quality 1.1, decision
D2): Active Record casts leniently, so `"abc"` assigned to an integer column becomes `0`.

| # | Rule | Status |
|---|---|---|
| 4.1 | Numbers are parsed with `Integer(s, 10)` / `Float(s)`, which raise `ArgumentError` on `"abc"` and `""`; never `to_i`/`to_f`, which turn `"abc"` into `0` (checked 2026-12-22 on 4.0.10). `exception: false` only where the `nil` becomes a counted reject. Review. | not audited |
| 4.2 | Money and decimals are `BigDecimal`, never `Float`. `BigDecimal("1,5")` raises `ArgumentError` (checked 2026-12-22 on 4.0.10), so a decimal comma is converted by the source's declared locale rule first. Review. | not audited |
| 4.3 | Dates use `Date.strptime(s, fmt)` with a format declared per source: `"31/02/2026"` raises `Date::Error`. Never `Date.parse`: `"May the 4th"` silently returns 2026-05-01 (checked 2026-12-22 on 4.0.10). Review. | not audited |
| 4.4 | Times are zone-aware: `Time.zone.parse`, `Time.current`, `Date.current`; no `Time.now`, `Date.today`. RuboCop Rails/TimeZone, Rails/Date. | not audited |
| 4.5 | Booleans from text are matched against an explicit set per source (`"true"`, `"1"`, `"yes"`); anything else is a reject, never `false`. Review. | not audited |

## 5. Resources

| # | Rule | Status |
|---|---|---|
| 5.1 | Files are opened with a block (`File.open(path, "rb") { ... }`, `CSV.foreach`), so they close on error. Review. | not audited |
| 5.2 | A `Tempfile` is closed and unlinked in `ensure` (`close!`); raw uploads follow the retention rule in pii 5.1. Review. | not audited |
| 5.3 | HTTP clients are built once per process with open, read and write timeouts set; no client per row (performance 3.3). Review. | not audited |
| 5.4 | A thread outside Puma or Solid Queue that uses the database wraps its work in `ActiveRecord::Base.connection_pool.with_connection`, so the connection returns to the pool. Review. | not audited |

## 6. Logging and events

| # | Rule | Status |
|---|---|---|
| 6.1 | No `puts`, `print`, `p` or `pp` in `app`, `lib` or `packs`; use `Rails.logger` or `Rails.event`. RuboCop Rails/Output. | not audited |
| 6.2 | Domain events go through `Rails.event.notify("import.row_rejected", import_id:, reason:)` with a hash payload: hash payloads are filtered, event objects are not. Review. | not audited |
| 6.3 | Per-request and per-job context (`request_id`, `import_id`) is set once with `Rails.event.set_context` or tagged logging, never pasted into each message. Review. | not audited |
| 6.4 | No secret or personal data in a log line, event or error message: log ids, counts and reasons, not values (pii 3). Review plus the redaction spec (pii 3.4). | not audited |
| 6.5 | Log calls with a costly message use the block form (`Rails.logger.debug { ... }`). Review. | not audited |

## 7. Security

| # | Rule | Status |
|---|---|---|
| 7.1 | brakeman runs with `--exit-on-warn` in `bin/ci`; an ignored warning has a note in `config/brakeman.ignore`. brakeman. | not audited |
| 7.2 | No `eval`, `instance_eval` of a string, `Marshal.load` or `YAML.load` on data; `YAML.safe_load` and `JSON.parse` only. RuboCop Security/Eval, Security/MarshalLoad, Security/YAMLLoad (unverified). | not audited |
| 7.3 | Shell commands use the argv form (`system("pg_dump", "--file", path)`, `Open3.capture3(*argv)`), never one string; programs come from an allow-list; no `Kernel#open` or `IO.read` on a name from input. RuboCop Security/Open (unverified), brakeman Command Injection. | not audited |
| 7.4 | SQL takes values only as binds (`where("code = ?", v)`, `sanitize_sql_array`); identifiers come from an allow-list (database 6.5). brakeman SQL Injection. | not audited |
| 7.5 | A validation regex is anchored with `\A` and `\z`, never `^` and `$`, which match at every line (unverified). Regexes over outside text get their input length capped first; `Regexp.timeout` is set at boot (unverified). Review. | not audited |
| 7.6 | Secrets come from Rails credentials or the environment, read once at boot into config; `config/master.key` and `*.key` are never committed. gitleaks, review. | not audited |
| 7.7 | A gem with a known vulnerability fails CI: `bundle-audit check --update` in `bin/ci`. bundler-audit. | not audited |

## 8. Dependencies

| # | Rule | Status |
|---|---|---|
| 8.1 | `Gemfile.lock` is committed and installs run frozen (`BUNDLE_FROZEN=true`), so CI fails on a stale lock. CI. | not audited |
| 8.2 | `.ruby-version` and the Gemfile's `ruby` line name the same version; gems use `~>` lower bounds, the lock holds exact versions. Review. | not audited |
| 8.3 | `csv` and `bigdecimal` are listed in the Gemfile: they are bundled gems, not default gems, since Ruby 3.4. bundler (LoadError). | not audited |
| 8.4 | A new gem states in the plan why it is needed; one gem per job (no second HTTP client, no second JSON library). Review. | not audited |

## 9. Tests (RSpec)

| # | Rule | Status |
|---|---|---|
| 9.1 | Every change ships its specs. RSpec runs in random order with the seed printed (`config.order = :random`), so hidden shared state shows up; a seed is never hard-coded. `.rspec`, CI. | not audited |
| 9.2 | Branch coverage with a floor: SimpleCov `enable_coverage :branch` and a minimum of 90 for line and branch. CI. | not audited |
| 9.3 | N+1 queries fail the spec: prosopite in raise mode around each example, and `strict_loading_by_default` on (database 4.1). prosopite. | not audited |
| 9.4 | Factories use sequences and fakes, never real names, e-mails or IBANs (pii 7.1); each bad-data variant is a trait; `build`/`build_stubbed` where no row is needed. rubocop-factory_bot, review. | not audited |
| 9.5 | A parser or normaliser with an invariant (round trip, idempotence, ordering) gets a property test with generated input (prop_check) as well as named cases for each bad-data class. Review. | not audited |
| 9.6 | Time is frozen with `travel_to` or passed in as a clock; randomness takes a seeded `Random`. No spec depends on today. Review. | not audited |
| 9.7 | Mocks only for what has no port (time, a third-party client); no `allow_any_instance_of`, no stubbing of the object under test. rubocop-rspec (cop names unverified), review. | not audited |
| 9.8 | Request specs are the OpenAPI contract (rswag); a changed endpoint regenerates the OpenAPI file and the web types (api 10.2). CI. | not audited |
| 9.9 | A write that must happen once under concurrency (upsert, the same file imported twice) has a race spec with two threads and two connections: one row, no error. Review. | not audited |
| 9.10 | A flaky spec is fixed or quarantined with a reason and an owner, never retried until green (no rspec-retry). Review. | not audited |

## 10. Design and structure

| # | Rule | Status |
|---|---|---|
| 10.1 | Code lives in Packwerk packs (`api/packs/<context>/`); a pack is used only through its public folder and only by packs that declare it as a dependency. Packwerk (`bin/packwerk check`). | not audited |
| 10.2 | Layers inside a pack: controllers and jobs call one service object; services call domain objects and repositories; domain objects make no Active Record, HTTP or job calls. Packwerk, review. | not audited |
| 10.3 | A service object has one public method (`call`) with keyword arguments and returns a result value (`T::Struct` or `Data`), not `true`/`false` with errors on the side. Review. | not audited |
| 10.4 | Dependencies arrive as keyword arguments with production defaults built at the composition root; no service locator, no reading of `ENV` or `Rails.application.credentials` below `config/`. Review. | not audited |
| 10.5 | Composition over inheritance: subclass only framework bases (`ApplicationRecord`, `ApplicationJob`, `ApplicationController`, `StandardError`, `T::Struct`). Shared behaviour is an object passed in, not a concern mixed into many models. Review. | not audited |
| 10.6 | RuboCop Metrics (`AbcSize`, `CyclomaticComplexity` ≤ 10, `MethodLength`, `ParameterLists` ≤ 5) stay at their configured limits; a disable comment needs the owner's yes. RuboCop. | not audited |
| 10.7 | No positional boolean parameter: a keyword, two methods or a `T::Enum`. RuboCop Style/OptionalBooleanParameter (unverified). | not audited |
| 10.8 | ≤ 400 lines per file; no narrating comments, no commented-out code. `scripts/check_file_length.py`, review. | not audited |
| 10.9 | A public method in a pack's public folder has a one-line summary of what it promises; private code stays without narration. Review. | not audited |

## 11. Algorithms and data structures

| # | Rule | Status |
|---|---|---|
| 11.1 | Membership tests inside a loop use a `Set` or a `Hash`, not `Array#include?`. Review. | not audited |
| 11.2 | Sort once with `sort_by`, outside the loop; `min_by`/`max_by`/`max(n)` for top-k; `bsearch` on sorted data. Review. | not audited |
| 11.3 | Group and count with `group_by`, `tally` or `each_with_object(Hash.new(0))` in Ruby, or `GROUP BY` in SQL when the rows live there. Review. | not audited |
| 11.4 | Caches are bounded (`ActiveSupport::Cache::MemoryStore` with `size:`, or Solid Cache); no `Hash` used as a cache that grows with input. Review. | not audited |
| 11.5 | Money is `BigDecimal` or integer cents; a `Float` input goes through `BigDecimal(x.to_s)`; floats only for display. Review. | not audited |
| 11.6 | Floats are compared with a tolerance; `==` only against an exact sentinel. Review. | not audited |

## 12. Concurrency and threading

| # | Rule | Status |
|---|---|---|
| 12.1 | App code assumes Puma threads and Solid Queue threads run it at once: no state shared between requests except through the database or a thread-safe cache. Review. | not audited |
| 12.2 | No raw `Thread.new` in app code: background work is a Solid Queue job. A thread that must exist is joined on shutdown and uses `with_connection` (5.4). Review. | not audited |
| 12.3 | State shared between threads is guarded by a `Mutex` or a `Concurrent` structure; check-then-act on shared rows is one statement or one lock (database 6b.3). Review. | not audited |
| 12.4 | No Ractors in app code (experimental). Review. | not audited |

## 13. Text and encoding

| # | Rule | Status |
|---|---|---|
| 13.1 | Text compared across sources is normalised with `unicode_normalize(:nfc)` to store, and `:nfkc` plus `downcase(:fold)` to match. Review. | not audited |
| 13.2 | Every read names its encoding (`"rb"` then a detected encoding, or `encoding: "bom|utf-8"`); the encoding of an upload is detected and recorded, never guessed. Windows-1252 decodes every byte (`"\xFF"` becomes `ÿ`, checked 2026-12-22 on 4.0.10), so a decode that succeeds proves nothing (data-quality 1.3). Review. | not audited |
| 13.3 | Strings from outside are checked with `valid_encoding?`; `scrub` only with a count of scrubbed rows. Review. | not audited |

## Checklist for a plan or a handover

Rules a tool enforces are checked by the hooks and `bin/ci`; walk these, which only review catches:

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

## Proposed mechanical checks

| Check | Rules | Cost |
|---|---|---|
| A spec that no file under `app`, `lib`, `packs` reopens a core or gem class | 1.9 | low |
| A custom cop or spec refusing `to_i`, `to_f`, `Date.parse` in pack parsers | 4.1–4.3 | low |
| A spec that every Active Record callback is on an allow-list | 1.11 | low |
| A redaction spec with sample e-mails, IBANs and tokens through the logger and `Rails.event` | 6.4 | low |
| Mutation testing on the parsing packs | 9.5 | medium |
