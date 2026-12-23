---
name: rules-check
description: Checks a change against the rule docs (ruby, database, data-quality, pii, api, performance, web, research). Use when planning a change, before handing over staged work, and when asked whether code follows the rules. Read-only apart from the report in notes/, so Claude may load it on its own.
---

# rules-check

The rules live in `docs/ruby.md` (with avoid/use pairs in `ruby-examples.md`), `database.md`, `data-quality.md`,
`pii.md`, `api.md`, `performance.md`, `web.md` and `research.md` (how outside facts are found, sourced and dated);
choices are in `decisions.md`. Each doc has numbered rules, a Status column and a **checklist** of the rules no tool
enforces. `scripts/rules_scope.py` (its `SCOPES` table is the single source of which paths a doc covers) prints, for
a set of files, the matched docs and only their checklists; read a full rule by its number only when a checklist
line points at it or fails. Tools already enforce the other rules (RuboCop, Sorbet, Packwerk, brakeman, specs, CI),
so a check spends its attention on the checklist.

Run the scripts with `python scripts/rules_scope.py` from the repo root.

## Before handover (critical path)

1. **Scope.** Stage everything, then run `python scripts/rules_scope.py` with no arguments. It reads the staged
   files, prints the checklists, the share read, and the `rules-check <digest>` line for the staged diff.
2. **Verdicts.** Give every checklist line of every matched doc a verdict against `git diff --cached`: `pass` with
   the file:line that shows it, `fail` with the file:line that breaks it, or `n/a` with the reason. Fix every
   `fail`. When the script says the change is large, give each doc to its own subagent with the checklist and the
   diff of its files, and take back only the `fail` lines. Done when every line has a verdict.
3. **Status drift.** For each `open` or `not audited` row naming a staged file, set `ok since <date>:` with the
   evidence if the change fixed it, or `open` with file:line if the change broke an `ok` rule. Done when every row
   naming a staged file reflects the staged code.
4. **Fresh review.** Give `git diff --cached` to the `reviewer` agent (or `/code-review`), with the checklists and
   the instruction to check every new number, claim and user-facing text. Fix or report each finding. Done when it
   has answered.
5. **Gates.** Run the `verify` skill (it runs `api/bin/ci`, `npm --prefix web run check`, and e2e when the stack is
   up) and `lefthook run pre-commit`. Done when they are green, or each finding is fixed or reported. Before the
   gates, run `/simplify` on the change and keep what makes it smaller. A change the owner cannot review in one
   sitting (roughly over 400 changed lines, or several unrelated parts) is split into smaller handovers.
6. **Report.** Re-stage if steps 2–5 changed files and re-run the script for the new digest. Under `## Review` in
   `notes/owner-tasks.md`, write the script's `Report line` for every matched doc filled in with the verdicts that
   were not `pass` and the Status rows changed (`- ruby.md (15 lines): ...`), the
   `independent-review <digest>: <reviewer>, <n> findings, <m> fixed` line, the `rules-scope:` lines (stale facts
   included) with the minutes the check took, and the `rules-check <digest>` line. The lefthook pre-commit hook
   `rules-report` (`python scripts/rules_scope.py --check-report`) refuses a commit unless the report that ends on
   `rules-check <digest>` holds the `independent-review <digest>:` line and a counted line per matched doc. It takes
   the digest from the index git is about to commit; the report is read from the working tree (`notes/` is not
   tracked). It checks that the lines exist, not what the verdicts say. Give the user the same summary.

## When planning

1. Run `python scripts/rules_scope.py <files the plan will touch>`.
2. Write into the plan, per matched doc, the checklist lines and `open` rules that bear on the planned files, and
   how the change keeps each. Add `Rules: ruby 4.1, pii 3.4` (bullets for several) or `Rules: none - <why>`, and
   `Facts checked: <fact> <primary URL> as of <date>` (bullets for several) or `Facts checked: none - <why>`. Done
   when every planned file is matched (or named as having no doc), every touched rule is named and every outside
   fact is listed.

## When researching

Every outside fact a plan or rule relies on follows `docs/research.md`: a primary source on its list, the page
opened, the sentence quoted, `as of <date>`, our version named (`api/Gemfile.lock`, `web/package-lock.json`); at
least two searches, then pitfalls and counter-positions; runtime behaviour run on our Ruby in the Docker image; a
subagent's claim spot-checked before use. The links and quotes live in the plan's `Facts checked:` lines; what the
analysis takes lands as a rule, Status, code or data, with `(checked <date>)` on a time-sensitive rule and no link
in the doc.

## What runs without being asked

Hooks (`scripts/rules_hooks.py`, `scripts/audit_hooks.py`, registered in `.claude/settings.json`) bring each doc's
checklist into context on the first edit, refuse product-code edits without a plan, refuse a plan without `Rules:`
and `Facts checked:`, hold the stop until the specs pass, log every shell command and denial, and tell the owner when
Claude waits. `.claude/rules/*.md` load the same checklists when Claude reads or edits a matching file with Read,
Edit or Write (not on a `sed -i`, which is why the hook stays). The lefthook hook `rules-report` gates the commit.
The full mechanics are in `references/hooks.md`: read it when a hook refuses something or behaves unexpectedly.

## Growing the rules

- A practice no doc holds: add it to the matching doc in the same change: the next number in its section, what
  enforces it, its Status, and a checklist line if only review catches it; update `.claude/rules/<doc>.md` to the
  same checklist.
- A rule a machine can check: make it a tool (a cop, a spec, a hook, a CI step) and drop its checklist line;
  checklists hold only what review alone catches (decision D4).
- A new area: a new doc plus a row in `SCOPES` and a `.claude/rules/` file, never a new skill.
- A new review-only rule: add a planted Ruby or TypeScript case to `tests/fixtures/rules_eval/cases.json` (path,
  doc, rule, code) and a clean look-alike (`doc` and `rule` null).
- Catch rate: `python scripts/rules_scope.py --blind-eval` prints the cases without answers; a fresh subagent
  reviews them with this skill; score caught/planted and false alarms/clean against `--blind-key` in
  `notes/owner-tasks.md`. Rerun when a checklist changes.
- A new primary source: add its host to the list in `docs/research.md` only if it is the vendor, the standards
  body, the project's own repo or the authority.

## Gotchas

- The digest is of the index: a fix made after staging is not in the report until it is staged again and the
  script re-run.
- A fetch tool can hand back a model's summary instead of the page. Only text copied from the page counts as a quote
  for `Facts checked`; say which parts were summary.
- A `Facts checked` date over 90 days old refuses the plan; a link without `https://` is not seen at all.
- A checklist `pass` needs the file:line that shows it; "looks fine" is not a verdict.
- A shell command is not refused before it runs: after a Bash command the hook names product code it changed
  without a plan, but a PowerShell command sends no file list, so a change made from PowerShell still needs its plan
  and its spec run.
- A spec run inside Docker writes `var/rspec-passed` through the mounted volume; a run in a container without the
  repo mounted does not count for the Stop hook.
