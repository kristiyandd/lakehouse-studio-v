---
name: verify
description: Runs every gate before a commit or a handover (api/bin/ci, the web check, e2e when the stack is up) and reports the commands with their real output as evidence. Use before saying work is done, before rules-check's Gates step, and when asked whether everything passes. It only runs checks and writes test markers under var/, so Claude may load it on its own.
---

# verify

Evidence, not a claim: the report quotes what each command printed. "All tests pass" without the output is not a
result. A gate that could not run is reported as not run, with why, never as passed.

## Steps (run in this order; stop and fix at the first red one)

1. **Ruby gates.** `docker compose run --rm api bin/ci`. Done when it exits 0. Quote the summary lines of each
   step (RuboCop offenses, Sorbet errors, Packwerk violations, brakeman warnings, bundler-audit, database_consistency,
   RSpec examples and failures, coverage line and branch percentages).
2. **Web checks.** `npm --prefix web run check`. Done when it exits 0. Quote tsc's result, the eslint and knip
   counts, and Vitest's test and failure counts.
3. **End-to-end.** If `docker compose ps` shows db, api and web running: `npm --prefix web run e2e`. Done when it
   exits 0. Quote passed, failed and flaky counts; a test that passed only on retry is listed as flaky, not passed
   (web 10.7). If the stack is not up, say "e2e not run: stack down" and name the screens the change touches.
4. **Harness.** If `scripts/` or `tests/scripts/` changed: `python -m pytest tests/scripts`. Quote the counts.
5. **Generated files.** If an endpoint changed: `bin/rails rswag:specs:swaggerize` and the web type generation, then
   `git status --short` shows no unstaged change to the OpenAPI file or `web/src/generated/`.

## Report

One block per step:

```
<command>
exit <code>
<the lines that show the counts, copied from the output>
```

Then one line: `verify: <n> of <m> gates green; not run: <list or none>`. If anything is red, list each failure with
its file:line and say what you will fix; do not hand over with a red gate.

## Gotchas

- Run the gates on the staged state you are handing over; a fix after the run needs a new run.
- `bin/ci` inside Docker sees the repo through the mounted volume; output from a container built without the mount
  is from old code.
- Coverage below the floor (90 line, 85 branch, both runners) fails `bin/ci` even when every spec passes.
- A Vitest or RSpec run with zero examples is not green: the marker files are written only with more than zero.
