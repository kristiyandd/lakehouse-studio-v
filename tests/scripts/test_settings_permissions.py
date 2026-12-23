import importlib.util
import json
import sys
from pathlib import Path

import pytest

ROOT = Path(__file__).resolve().parents[2]
SETTINGS = json.loads((ROOT / ".claude" / "settings.json").read_text(encoding="utf-8"))
ALLOW = set(SETTINGS["permissions"]["allow"])
ASK = set(SETTINGS["permissions"]["ask"])
DENY = set(SETTINGS["permissions"]["deny"])
MUTATING_GIT = (
    "commit", "push", "branch", "checkout", "switch", "merge", "rebase", "reset", "stash", "tag", "pull",
    "restore", "clean", "cherry-pick", "revert", "rm", "mv", "am", "apply", "worktree", "update-ref", "-C", "-c",
)  # fmt: skip
GATES = (
    "scripts/rules_hooks.py",
    "scripts/rules_scope.py",
    "scripts/escalation_check.py",
    "scripts/audit_hooks.py",
    "scripts/format_hook.py",
    "lefthook.yml",
    ".claude/context/",
)
SHOWN_NOT_ASKED = (".claude/agent-memory/",)
"""The reviewer writes its memory without a prompt; the owner sees each change in the escalation report."""
DANGEROUS = (
    "git push --force*",
    "git push -f*",
    "git push * --force*",
    "rm -rf *",
    "*db:drop*",
    "*db:reset*",
    "*db:schema:load*",
    "*db:purge*",
    "*credentials:show*",
    "*credentials:edit*",
    "*master.key*",
    "*bin/setup --reset*",
    "*down -v*",
    "*down --volumes*",
    "*volume rm*",
    "touch *var/*-passed*",
    "*> var/*",
    "rm *var/*",
)
SECRETS = (
    "**/.env",
    "**/.env.*",
    "/api/config/master.key",
    "**/master.key",
    "**/credentials/*.key",
    "**/*.key",
    "**/*.pem",
)
COMPOSE = (
    "up *",
    "ps*",
    "logs*",
    "build*",
    "run --rm api bin/ci",
    "run --rm api bin/rspec*",
    "run --rm -T api bin/rspec*",
    "run --rm api bin/rubocop*",
    "run --rm api bundle exec srb tc*",
    "run --rm api bin/packwerk*",
    "exec -T api bin/rails db:prepare",
)
TEST_GATES = (
    "api/bin/rspec",
    "api/.rspec",
    "api/spec/spec_helper.rb",
    "api/spec/rails_helper.rb",
    "api/spec/support/",
    "api/sorbet/config",
    "web/scripts/vitest-marked.mjs",
    "web/vite.config.ts",
    "web/eslint.config.ts",
    "web/tsconfig*.json",
    "web/knip.json",
    "web/playwright.config.ts",
)


def _protected() -> list[str]:
    spec = importlib.util.spec_from_file_location("escalation_check_paths", ROOT / "scripts" / "escalation_check.py")
    assert spec is not None
    assert spec.loader is not None
    module = importlib.util.module_from_spec(spec)
    sys.modules[spec.name] = module
    spec.loader.exec_module(module)
    return [path for path, _ in module.PROTECTED]


def _edit_rule(path: str) -> str:
    return f"Edit(/{path}**)" if path.endswith("/") else f"Edit(/{path})"


def test_every_mutating_git_command_asks_the_owner() -> None:
    assert {f"Bash(git {verb} *)" for verb in MUTATING_GIT} <= ASK


def test_every_git_rule_for_bash_has_a_powershell_twin() -> None:
    bash = {rule.removeprefix("Bash(") for rule in ASK if rule.startswith("Bash(git ")}
    powershell = {rule.removeprefix("PowerShell(") for rule in ASK if rule.startswith("PowerShell(git ")}
    assert bash
    assert bash == powershell


def test_every_path_the_escalation_gate_protects_asks_or_is_denied() -> None:
    missing = [path for path in _protected() if _edit_rule(path) not in ASK | DENY and path not in SHOWN_NOT_ASKED]
    assert not missing
    assert set(SHOWN_NOT_ASKED) <= set(_protected())


def test_claude_may_never_edit_the_gates_themselves() -> None:
    assert {_edit_rule(path) for path in GATES} <= DENY
    assert not {_edit_rule(path) for path in GATES} & ASK


@pytest.mark.parametrize("command", DANGEROUS)
def test_destructive_commands_are_denied_in_both_shells(command: str) -> None:
    assert {f"Bash({command})", f"PowerShell({command})"} <= DENY


@pytest.mark.parametrize("path", SECRETS)
def test_secrets_can_be_neither_read_nor_written(path: str) -> None:
    assert {f"Read({path})", f"Edit({path})"} <= DENY


def test_the_env_example_stays_denied_because_no_allow_rule_can_beat_a_deny() -> None:
    assert "Read(**/.env.*)" in DENY
    assert not [rule for rule in ALLOW if ".env" in rule]


def test_the_test_markers_cannot_be_forged() -> None:
    assert "Edit(/var/**)" in DENY
    assert "var/" in _protected()


@pytest.mark.parametrize("path", TEST_GATES)
def test_the_files_that_decide_a_green_run_ask_and_are_escalated(path: str) -> None:
    assert _edit_rule(path) in ASK
    assert path in _protected()


def test_docker_compose_is_allowed_only_for_named_verbs() -> None:
    compose = {rule for rule in ALLOW if rule.startswith("Bash(docker compose")}
    assert compose == {f"Bash(docker compose {verb})" for verb in COMPOSE}
    assert not any(rule.endswith(("compose *)", "compose run *)", "compose exec *)")) for rule in ALLOW)


@pytest.mark.parametrize(
    "rule",
    [
        "Edit(/api/Gemfile)",
        "Edit(/api/Gemfile.lock)",
        "Edit(/web/package.json)",
        "Edit(/web/package-lock.json)",
        "Edit(/api/db/migrate/**)",
        "Bash(bundle add *)",
        "Bash(npm --prefix web install*)",
        "Bash(npx --prefix web playwright install --with-deps*)",
    ],
)
def test_dependency_and_migration_changes_ask_the_owner(rule: str) -> None:
    assert rule in ASK


@pytest.mark.parametrize(
    "rule",
    [
        "Bash(api/bin/rspec *)",
        "Bash(api/bin/rubocop *)",
        "Bash(api/bin/ci)",
        "Bash(bundle exec srb tc*)",
        "Bash(bundle exec packwerk *)",
        "Bash(npm --prefix web *)",
        "Bash(npx --prefix web playwright *)",
        "Bash(python -m pytest tests/scripts*)",
        "Bash(python scripts/rules_scope.py *)",
    ],
)
def test_the_check_commands_run_without_a_prompt(rule: str) -> None:
    assert rule in ALLOW


def test_the_project_file_never_turns_off_the_prompts() -> None:
    assert "defaultMode" not in SETTINGS["permissions"]
    assert "skipDangerousModePermissionPrompt" not in SETTINGS


def test_subprocesses_get_no_credentials_from_the_environment() -> None:
    assert SETTINGS["env"]["CLAUDE_CODE_SUBPROCESS_ENV_SCRUB"] == "1"


def test_the_settings_name_their_schema() -> None:
    assert SETTINGS["$schema"] == "https://json.schemastore.org/claude-code-settings.json"


def test_personal_notes_settings_keys_and_reports_stay_out_of_git() -> None:
    ignored = set((ROOT / ".gitignore").read_text(encoding="utf-8").splitlines())
    assert {
        "CLAUDE.local.md",
        ".claude/settings.local.json",
        ".claude/agent-memory-local/",
        "api/config/master.key",
        "web/test-results/",
        "web/playwright-report/",
        "web/blob-report/",
    } <= ignored
