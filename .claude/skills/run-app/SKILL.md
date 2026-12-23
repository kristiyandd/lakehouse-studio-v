---
name: run-app
description: Runs the changed code path for real (the compose stack, an import, a screen) and reports what was seen. Use in the Verify step before calling work done, and when asked to run, start or try the app. It only starts local containers and sends requests to localhost, so Claude may load it on its own.
---

# run-app

The Verify step asks for a run in the real app, not only specs. Pick the row of what changed, run it, and report the
command, what it printed and whether that is what the change promised. A run that could not be done is reported as
not done, with why. Use generated fake data only, never a real person's file.

| Changed | Run | What proves it |
|---|---|---|
| anything in `api/` or `web/` | `docker compose up --build -d`, then `docker compose ps` | every service `running`/`healthy`; `curl -fsS localhost:3000/up` answers 200 |
| a controller, route or serializer | the compose api service, or `bin/rails s` in `api/` on a host with Ruby; then `curl -fsS -H "Authorization: Bearer $TOKEN" localhost:3000/api/v1/<route>` | the status code and the body match the OpenAPI file; personal fields masked |
| an import (parser, contract, job) | `curl -fsS -H "Authorization: Bearer $TOKEN" -F file=@spec/fixtures/files/<bad_file>.csv localhost:3000/api/v1/imports`, then poll the returned import URL until it ends | 202, then the import's accepted, rejected and seen counts and its reasons; accepted + rejected = seen; the same file again answers with the first import |
| a job or a long import | `docker compose logs -f api` (and the jobs service if separate) while the import runs | the `Rails.event` lines with import id and counts, no personal values; the job ends `done` or `failed` as promised |
| a migration | `docker compose run --rm api bin/rails db:migrate` then `bin/rails db:rollback` and migrate again | both directions succeed; strong_migrations raised nothing |
| Ruby code with specs | `docker compose run --rm api bin/rspec <files>` | the example count and `0 failures`; `var/rspec-passed` updated |
| a screen in `web/src/` | `npm --prefix web run dev` (or the compose web service), open the page in a browser | a screenshot of the loading, error, empty and filled states; masked personal data |
| a user flow | `npm --prefix web run e2e -- e2e/<feature>.spec.ts` against the compose stack | the Playwright report: passed tests, axe scan clean, no retry needed |
| `scripts/` (the harness) | the script itself, as `lefthook.yml` or `.claude/settings.json` runs it, and `python -m pytest tests/scripts` | its exit code and output on this repo |
| hooks | a real session: make the edit or command the hook is for | the refusal or the `var/` log line it wrote |

`$TOKEN` comes from a dev user created with `bin/rails runner` or the seed task; never paste a real user's token.
When the project gets a new entry point (a CLI, a rake task, a scheduled job), add its row here first: how to start
it, what to do in it, and what to look at. Check what is rendered or printed, not only the code.
