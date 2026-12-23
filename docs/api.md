# API rules

Rules for the Rails JSON API in `api/` (controllers, routes, serializers, the OpenAPI file) and the generated
client types in `web/src/generated/`. Language-level security is in `docs/ruby.md` 7; personal data in responses,
logs and exports in `docs/pii.md`; pool sizing and overload in `docs/performance.md`; pagination queries in
`docs/database.md` 4. Apply the rules when you plan a change (name the rules it touches) and walk the checklist
before handing over. The **Status** words work as in `docs/ruby.md`: `ok`, `open` (with file:line and the date),
`not audited`, `future` (with the condition that makes the rule binding).

**Threat model.** A multi-user API on the internet behind a TLS proxy. Every route except health and sign-in is
authenticated. Users belong to an account (tenant) and must never see another account's data. Clients are
hostile: they send unknown fields, huge bodies, other users' ids, malformed files and many requests. Write down in
the project's own docs if its threat model differs.

## 1. Authentication

| # | Rule | Status |
|---|---|---|
| 1.1 | Authentication is on by default: `ApplicationController` requires a signed-in user, and a route opts out by name (`allow_unauthenticated_access only:`) with a reason in the plan. A request spec lists the unauthenticated routes and fails when one is added. | not audited |
| 1.2 | One mechanism per client kind, chosen in `docs/decisions.md`: a session cookie (`HttpOnly`, `Secure`, `SameSite=Lax` or stricter) for the web app on the same site, or bearer tokens for other clients. Never both on one request. | not audited |
| 1.3 | Passwords use `has_secure_password` (bcrypt); tokens are random (`SecureRandom`), stored only as a digest, compared with `ActiveSupport::SecurityUtils.secure_compare`, and expire. | not audited |
| 1.4 | Sign-in, password reset and token creation are rate-limited per IP and per account name (6.1) and answer the same way for an unknown and a known user. | not audited |
| 1.5 | Signing out and a password change revoke every session or token of that user. | not audited |

## 2. Authorization

| # | Rule | Status |
|---|---|---|
| 2.1 | Object level: every record is loaded through the current account's scope (`Current.account.imports.find(params.expect(:id))`), never `Import.find(params[:id])`. Another account's id answers 404, the same as an id that does not exist. brakeman Unscoped Find, review. | not audited |
| 2.2 | Function level: each action is allowed by one policy object (plain Ruby, deny by default), checked by role, not by what the web app shows. An `after_action` fails any request whose action never called the policy check. | not audited |
| 2.3 | Bulk and nested routes check each object, not only the parent: an import's rows are reached through the import, which is reached through the account. | not audited |
| 2.4 | Attributes a user may not set (role, account id, status) are never in the permitted params of that user's routes (3.1). | not audited |
| 2.5 | Every authorization rule has a request spec with a user of another account and a user with too small a role. | not audited |

## 3. Input

| # | Rule | Status |
|---|---|---|
| 3.1 | Params are read with `params.expect`, which answers 400 when the shape is wrong. RuboCop Rails/StrongParametersExpect. | not audited |
| 3.2 | `config.action_controller.action_on_unpermitted_parameters = :raise` in every environment, so an unknown field is refused, not dropped; the error maps to 400 (7.2). | not audited |
| 3.3 | Every body and query goes through a dry-schema contract (decision D2): every string has a max length, every list a max size, every number a range, ids a type; a failure answers 422 with the field paths (7.2). | not audited |
| 3.4 | Request bodies have a size limit before parsing, set at the proxy and checked by a request spec (Puma's own limit unverified). | not audited |
| 3.5 | Uploads: a size cap, an extension allow-list and the sniffed content type are checked before storage; Active Storage falls back to the type the client claims, so the sniff is ours. File names from the client are never used as paths (8.3). | not audited |
| 3.6 | No endpoint fetches a URL a client supplies. | not audited |

## 4. Output

| # | Rule | Status |
|---|---|---|
| 4.1 | Every response is built by an explicit serializer per endpoint (an allow-list of fields), never `render json: record`; personal data is masked by default with an explicit reveal (pii 4.1, 4.2). | not audited |
| 4.2 | Ids sent to clients are opaque (UUIDs or another non-guessable key); internal sequence ids are not part of the contract. | open (2026-12-23): sequential ids, e.g. `/imports/7`; every query is scoped to its owner and a guessed id answers 404 (`spec/requests/cross_user_access_spec.rb`) |
| 4.3 | Links sent to clients are http(s) only. | not audited |
| 4.4 | Responses carry `X-Content-Type-Options: nosniff`; responses with personal data or auth state carry `Cache-Control: no-store`. A request spec checks the headers. | not audited |

## 5. Lists and pagination

| # | Rule | Status |
|---|---|---|
| 5.1 | Every list endpoint is bounded: a default page size and a maximum (for example 50 and 200), refused above it with 422. | not audited |
| 5.2 | Pagination is keyset (`WHERE (created_at, id) > (?, ?) ORDER BY created_at, id LIMIT n`), with a unique tie-breaker; the cursor is opaque to the client. `OFFSET` only for small, bounded lists (database 4.3). | not audited |
| 5.3 | Filters and sort keys come from an allow-list, each backed by an index (database 3.1); no free sort by any column. | not audited |
| 5.4 | Totals are not counted on every page of a large table: return `has_more`, or an estimate marked as one. | not audited |

## 6. Rate limits and costly work

| # | Rule | Status |
|---|---|---|
| 6.1 | `rate_limit to:, within:, by:, name:` on sign-in, uploads, exports, reveal and every write; the store is shared across processes (Solid Cache), never the memory store in production. The default refusal is 429; a `Retry-After` header is added by us (unverified whether Rails sets it). | not audited |
| 6.2 | `by:` uses the user or account for authenticated routes and the client IP only for anonymous ones; the IP comes from `request.remote_ip` with the proxy listed in trusted proxies. | not audited |
| 6.3 | Work longer than a request should take (imports, exports, reprocessing) runs as a job: the endpoint answers 202 with the job's resource URL, and the client polls that resource. | not audited |
| 6.4 | Costly jobs are limited per account (Solid Queue `limits_concurrency`); a second start of the same import answers 409. | not audited |

## 7. Errors

| # | Rule | Status |
|---|---|---|
| 7.1 | No stack trace, SQL or class name in a response: production has `consider_all_requests_local = false`, and a request spec forces a 500 and checks the body. | not audited |
| 7.2 | One error shape, RFC 9457 `application/problem+json` (`type`, `title`, `status`, `detail`, plus `errors` with field paths for 422), built in one `rescue_from` table in `ApplicationController`. | not audited |
| 7.3 | Status codes carry the meaning: 400 malformed or unknown field, 401 not signed in, 403 signed in but not allowed for a function, 404 unknown or another account's object, 409 busy or already done, 413 too large, 415 wrong media type, 422 invalid value, 429 throttled, 503 overloaded. | not audited |
| 7.4 | Error details name the field and the rule, never echo the submitted value (pii 3.6). | not audited |

## 8. Writes and imports

| # | Rule | Status |
|---|---|---|
| 8.1 | A retried POST does not repeat its effect: a natural key with a unique index, or an `Idempotency-Key` header stored with the result. Uploading the same file twice is detected by its content hash per account and answers with the first import. | not audited |
| 8.2 | An import endpoint only stores the file and enqueues the job; parsing, validation and writes run in the job (data-quality 1). | not audited |
| 8.3 | File paths are built from our ids, never from client input. | not audited |
| 8.4 | Every write records who, what and when (an audit row or event with ids, not values). | not audited |
| 8.5 | A state change uses a precondition (`status: :pending` in the `WHERE`) so two concurrent requests cannot both apply it; the loser gets 409. | not audited |

## 9. Transport and browser

| # | Rule | Status |
|---|---|---|
| 9.1 | TLS terminates at the proxy, which sets HSTS; Rails has `assume_ssl` and `force_ssl` in production. | not audited |
| 9.2 | CORS (rack-cors, inserted first) lists explicit origins; never `*` with credentials. With the web app on the same site, no CORS at all. | not audited |
| 9.3 | Cookie-authenticated writes are protected against cross-site requests: `SameSite` plus a CSRF token or an `Origin` check. | not audited |
| 9.4 | `/up` (health) exposes no version, host or dependency detail. | not audited |

## 10. Contract and versioning

| # | Rule | Status |
|---|---|---|
| 10.1 | Every product route is under `/api/v1`; a breaking change gets `/api/v2`, and v1 lives until its clients move. | not audited |
| 10.2 | The OpenAPI file is generated from the rswag request specs (`rake rswag:specs:swaggerize`) and committed; the web types in `web/src/generated/` are generated from it with @hey-api/openapi-ts. CI regenerates both and fails on a diff. | not audited |
| 10.3 | Every endpoint in the routes has an rswag spec with its success and its main error responses; a spec compares `rails routes` under `/api` with the paths in the OpenAPI file. | not audited |
| 10.4 | Response schemas in the specs are closed (`additionalProperties: false`), so a new field is a reviewed contract change. | not audited |

## Checklist for a plan or a handover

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

## Proposed mechanical checks

| Check | Rules | Cost |
|---|---|---|
| A spec that lists unauthenticated routes and fails on a new one | 1.1 | low |
| A spec that every controller action calls the policy check | 2.2 | low |
| A spec that every route under `/api` is in the OpenAPI file | 10.3 | low |
| A spec that a forced 500 has no backtrace and uses the problem shape | 7.1, 7.2 | low |
| A spec for the security headers | 4.4 | low |
