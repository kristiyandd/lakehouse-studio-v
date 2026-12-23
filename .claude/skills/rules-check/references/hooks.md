# The hooks, in detail

The hooks are `scripts/rules_hooks.py` and `scripts/audit_hooks.py` (Python stdlib, decision D1), registered in
`.claude/settings.json`, so every session and subagent in this repo runs them. Git hooks are in `lefthook.yml`.

- **Editing:** the first edit of a file brings the checklists of its docs into context, once per doc per session and
  per subagent; a compaction resets it. `.claude/rules/*.md` do the same when a matching file is read or edited with
  Read, Edit or Write.
- **Product code:** every Edit/Write/MultiEdit/NotebookEdit of the guarded paths (`api/app/`, `api/lib/`,
  `api/config/`, `api/db/migrate/`, `api/packs/`, `web/src/`) in a session, its subagents included, is refused while
  `notes/plans/<session_id>.md` holds no plan that passes the plan check below; the refusal names the path. A plan
  mode plan is written there after ExitPlanMode succeeds. If an accepted plan mode plan fails the check, it is not
  stored and the hook says why. An error inside the check refuses edits whose input may name product code; a hook
  that cannot start or times out blocks every edit; the gate files are denied to Claude, so the owner repairs a
  broken hook. A shell command is not refused before it runs (see Shell edits).
- **Planning:** leaving plan mode is refused until the plan has a `Rules:` line naming existing rules or
  `none - <why>`, and `Facts checked:` lines that are `none - <why>` (then no URL in the plan) or facts that each
  carry a primary `https` URL from `docs/research.md` and an `as of` date no older than 90 days; every `http(s)` link
  in the plan must be one of them. An error in the check denies the plan with its cause.
- **Migrations:** `scripts/escalation_check.py` refuses an edit of a committed migration under `api/db/migrate/`
  and lists a new migration that loses data for the owner first (database 6.1, 6.4).
- **Committing:** the lefthook `rules-report` pre-commit hook (SKILL.md, Before handover, step 6), plus gitleaks,
  the 400-line check, RuboCop on staged Ruby and `npm run check` on staged `web/` files.
- **Pushing:** the lefthook pre-push hook runs `api/bin/ci` and the web checks.
- **Shell edits:** after a Bash command, `rules_hooks.py shell` reads the changed-file list Claude Code sends (files
  git ignores are not listed): Ruby or TypeScript in the guarded paths raises the Stop flag, and product code changed
  while the session has no valid plan is named back to Claude. PowerShell sends no such list.
- **Reviewer:** the `reviewer` subagent has only Read, Grep and Glob, so it cannot write.
- **Audit:** `audit_hooks.py` appends every Bash and PowerShell command to `var/commands.jsonl` before it runs, with
  values after key, token, secret or password and `Bearer` tokens masked; each permission denial to
  `var/permission-denied.jsonl`; each wait for the owner to `var/notifications.jsonl`, with a desktop notice. It
  never blocks and exits 0 on its own errors.
- **Form:** every hook is exec form (`command` plus `args`, no shell), so a path with spaces or quotes cannot break it.
- **Stopping:** the Stop hook sends Claude back once per turn while this session edited Ruby or TypeScript in the
  guarded paths and any such file is newer than the last green run: `var/rspec-passed` (written by the RSpec
  formatter only with zero failures and more than zero examples) for Ruby, `var/vitest-passed` (same rule) for
  TypeScript. A green run of a few files counts.
- **No links in rule docs:** a harness test fails when a rule doc holds a URL; the handover report lists each
  `(checked <date>)` over 90 days old.
- **Routing:** a harness test proves each planted case in `tests/fixtures/rules_eval/cases.json` reaches the
  checklist line of its rule.
