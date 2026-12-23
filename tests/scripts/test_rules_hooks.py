import json
import subprocess
import sys
from pathlib import Path
from typing import Any

import pytest
import yaml

ROOT = Path(__file__).resolve().parents[2]
HOOKS = ROOT / "scripts" / "rules_hooks.py"
RULES_NONE = "Rules: none - only a rename inside one file"
NONE = f"{RULES_NONE}\nFacts checked: none - only repo code changes"
WINDOWS_ONLY = pytest.mark.skipif(sys.platform != "win32", reason="backslash separators and trailing dots are Windows")
MODEL = str(ROOT / "api" / "app" / "models" / "order.rb")


def _run_hook(mode: str, stdin: bytes, tmp: Path, *, utf8: bool = True) -> str:
    env = {"TEMP": str(tmp), "TMP": str(tmp), "TMPDIR": str(tmp), "SYSTEMROOT": "C:\\Windows"}
    env["RULES_PLANS_DIR"] = str(tmp / "plans")
    env |= {"PYTHONUTF8": "1"} if utf8 else {"PYTHONUTF8": "0", "PYTHONIOENCODING": "cp1252"}
    done = subprocess.run(
        [sys.executable, str(HOOKS), mode], input=stdin, capture_output=True, check=True, env=env, cwd=ROOT
    )
    return done.stdout.decode("utf-8")


def _hook(mode: str, payload: dict[str, object], tmp: Path, *, utf8: bool = True) -> str:
    return _run_hook(mode, json.dumps(payload, ensure_ascii=False).encode("utf-8"), tmp, utf8=utf8)


def _write(path: str, session: str = "s1", agent: str | None = None) -> dict[str, object]:
    payload: dict[str, object] = {"session_id": session, "tool_input": {"file_path": path, "content": "x"}}
    return payload | ({"agent_id": agent} if agent else {})


def _reason(out: str) -> str:
    return str(json.loads(out)["hookSpecificOutput"]["permissionDecisionReason"])


def _context(out: str) -> str:
    return str(json.loads(out)["hookSpecificOutput"]["additionalContext"])


def test_an_edit_brings_each_checklist_once_per_agent(tmp_path: Path) -> None:
    assert "## ruby.md" in _context(_hook("post", _write(MODEL), tmp_path))
    assert _hook("post", _write(MODEL), tmp_path) == ""
    assert "## ruby.md" in _context(_hook("post", _write(MODEL, agent="sub-1"), tmp_path))


def test_a_compaction_shows_the_checklists_again(tmp_path: Path) -> None:
    assert "## ruby.md" in _hook("post", _write(MODEL), tmp_path)
    assert _hook("post", _write(MODEL), tmp_path) == ""
    _hook("session", {"session_id": "s1", "source": "compact"}, tmp_path)
    assert "## ruby.md" in _hook("post", _write(MODEL), tmp_path)


def test_a_file_outside_the_repo_gets_nothing(tmp_path: Path) -> None:
    assert _hook("post", {"tool_input": {"file_path": str(tmp_path / "x.rb")}}, tmp_path) == ""


@pytest.mark.parametrize(
    ("plan", "denied"),
    [("Fix it.", True), ("Fix it; keeps ruby 2.3.", True), (RULES_NONE, True), (NONE, False)],
)
def test_leaving_plan_mode_needs_rules_and_facts(plan: str, *, denied: bool, tmp_path: Path) -> None:
    out = _hook("plan", {"tool_input": {"plan": plan}}, tmp_path)
    assert ('"deny"' in out) is denied


def _handlers(settings: dict[str, Any]) -> list[dict[str, Any]]:
    return [h for group in settings["hooks"].values() for entry in group for h in entry["hooks"]]


def test_project_settings_register_every_hook_mode_in_exec_form() -> None:
    """Exec form: no shell, so a path with spaces or a quote cannot break the command on any OS."""
    settings = json.loads((ROOT / ".claude" / "settings.json").read_text(encoding="utf-8"))
    used = {(Path(str(h["args"][0])).name, h["args"][1] if len(h["args"]) > 1 else "") for h in _handlers(settings)}
    rules = {"post", "plan", "planned", "edit", "session", "stop", "shell"}
    assert used == {("rules_hooks.py", mode) for mode in rules} | {
        ("audit_hooks.py", mode) for mode in ("command", "denied", "notify")
    } | {("format_hook.py", "")}
    assert all(h["command"] == "python" and str(h["args"][0]).startswith("${CLAUDE_PROJECT_DIR}/scripts/") for h in
               _handlers(settings))  # fmt: skip


def _lefthook() -> dict[str, Any]:
    config: dict[str, Any] = yaml.safe_load((ROOT / "lefthook.yml").read_text(encoding="utf-8"))
    return config


def test_the_commit_gate_is_a_lefthook_pre_commit_command_that_always_runs() -> None:
    commands = _lefthook()["pre-commit"]["commands"]
    gate = commands["rules-report"]
    assert gate["run"].endswith("scripts/rules_scope.py --check-report")
    assert "glob" not in gate
    assert "files" not in gate
    assert "scripts/escalation_check.py --block" in commands["escalation-check"]["run"]


def test_the_push_gate_runs_the_unit_tiers() -> None:
    commands = _lefthook()["pre-push"]["commands"]
    assert any("scripts/ci_check.py" in str(command.get("run")) for command in commands.values())


def test_a_plan_is_read_as_utf8_whatever_the_console_code_page(tmp_path: Path) -> None:
    plan = "Rules: none – only a rename inside one file\nFacts checked: none – only repo code changes, “quoted”"
    assert _hook("plan", {"tool_input": {"plan": plan}}, tmp_path, utf8=False) == ""


def test_an_error_in_the_plan_check_denies_with_its_cause(tmp_path: Path) -> None:
    out = json.loads(_run_hook("plan", b"\xff not utf-8", tmp_path))
    assert "UnicodeDecodeError" in out["hookSpecificOutput"]["permissionDecisionReason"]
    assert _run_hook("post", b"\xff not utf-8", tmp_path) == ""


@pytest.mark.parametrize(
    "path",
    [
        "api/app/models/order.rb",
        "api/app/controllers/orders_controller.rb",
        "api/lib/tasks/import.rake",
        "api/config/routes.rb",
        "api/db/migrate/20261222000000_add_orders.rb",
        "api/packs/orders/app/models/order.rb",
        "web/src/orders.tsx",
    ],
)
def test_product_code_needs_a_plan_for_the_session(path: str, tmp_path: Path) -> None:
    reason = _reason(_hook("edit", _write(str(ROOT / path)), tmp_path))
    assert "no plan" in reason
    assert (tmp_path / "plans" / "s1.md").as_posix() in reason


@pytest.mark.parametrize(
    "path",
    [
        "docs/ruby.md",
        "api/spec/models/order_spec.rb",
        "api/db/schema.rb",
        "api/Gemfile",
        "scripts/rules_scope.py",
        "web/e2e/orders.spec.ts",
        "web/tests/orders.test.ts",
    ],
)
def test_other_paths_are_not_gated(path: str, tmp_path: Path) -> None:
    assert _hook("edit", _write(str(ROOT / path)), tmp_path) == ""
    assert _hook("edit", _write(str(tmp_path / "api" / "app" / "x.rb")), tmp_path) == ""


def test_a_valid_plan_opens_the_session_and_its_subagents(tmp_path: Path) -> None:
    (tmp_path / "plans").mkdir()
    (tmp_path / "plans" / "s1.md").write_text(f"Rename the order scope.\n{NONE}\n", encoding="utf-8")
    assert _hook("edit", _write(MODEL), tmp_path) == ""
    assert _hook("edit", _write(MODEL, agent="sub-1"), tmp_path) == ""
    assert '"deny"' in _hook("edit", _write(MODEL, session="s2"), tmp_path)


def test_an_invalid_plan_is_denied_with_its_problem(tmp_path: Path) -> None:
    (tmp_path / "plans").mkdir()
    (tmp_path / "plans" / "s1.md").write_text(f"Rename it.\n{RULES_NONE}\n", encoding="utf-8")
    reason = _reason(_hook("edit", _write(MODEL), tmp_path))
    assert "Facts checked" in reason
    assert "s1.md" in reason


def test_only_a_plan_that_left_plan_mode_opens_the_edit_gate(tmp_path: Path) -> None:
    assert _hook("plan", {"session_id": "s1", "tool_input": {"plan": NONE}}, tmp_path) == ""
    assert not (tmp_path / "plans" / "s1.md").exists()
    _hook("planned", {"session_id": "s1", "tool_input": {}, "tool_response": {"plan": NONE}}, tmp_path)
    assert (tmp_path / "plans" / "s1.md").read_text(encoding="utf-8") == NONE
    assert _hook("edit", _write(MODEL), tmp_path) == ""
    _hook("planned", {"session_id": "s3", "tool_input": {"plan": "x"}}, tmp_path)
    assert not (tmp_path / "plans" / "s3.md").exists()


@pytest.mark.parametrize(
    "path",
    [
        "\\\\?\\" + MODEL,
        "\\\\.\\" + MODEL,
        pytest.param(str(ROOT) + "\\api \\app\\x.rb", marks=WINDOWS_ONLY),
        pytest.param(str(ROOT) + "\\API.\\APP\\x.rb", marks=WINDOWS_ONLY),
        pytest.param(str(ROOT) + "\\api\\app::$DATA\\x.rb", marks=WINDOWS_ONLY),
        str(ROOT).lower() + "/web/Src/orders.ts",
        str(ROOT).lower() + "/Api/Config/routes.rb",
        str(ROOT / "api" / "spec" / ".." / "app" / "x.rb"),
    ],
)
def test_windows_path_forms_of_product_code_are_gated(path: str, tmp_path: Path) -> None:
    assert '"deny"' in _hook("edit", _write(path), tmp_path)


def test_relative_paths_and_notebooks_are_gated(tmp_path: Path) -> None:
    relative: dict[str, object] = {"session_id": "s1", "cwd": str(ROOT), "tool_input": {"file_path": "api/app/x.rb"}}
    assert '"deny"' in _hook("edit", relative, tmp_path)
    inside: dict[str, object] = {"session_id": "s1", "cwd": str(ROOT / "api"), "tool_input": {"file_path": "lib/x.rb"}}
    assert '"deny"' in _hook("edit", inside, tmp_path)
    notebook: dict[str, object] = {"session_id": "s1", "tool_input": {"notebook_path": str(ROOT / "web/src/n.ipynb")}}
    assert '"deny"' in _hook("edit", notebook, tmp_path)


def test_a_broken_input_blocks_product_code_but_not_the_fix_of_the_hook(tmp_path: Path) -> None:
    product = json.dumps([Path(MODEL).as_posix()]).encode()
    tooling = json.dumps([(ROOT / "scripts" / "x.py").as_posix()]).encode()
    assert '"deny"' in _run_hook("edit", product, tmp_path)
    assert _run_hook("edit", tooling, tmp_path) == ""


def test_an_error_in_the_edit_gate_denies_product_code_with_its_cause(tmp_path: Path) -> None:
    broken = b"\xff " + Path(MODEL).as_posix().encode()
    assert "UnicodeDecodeError" in _reason(_run_hook("edit", broken, tmp_path))
    assert _run_hook("edit", b"\xff not utf-8", tmp_path) == ""


TAIL = str(Path(MODEL).relative_to(Path(MODEL).anchor))


@pytest.mark.parametrize(
    "path",
    [
        "\\??\\" + MODEL,
        "\\\\localhost\\D$\\" + TAIL,
        "\\\\?\\UNC\\localhost\\D$\\" + TAIL,
        "\\\\?\\Volume{db20202c-0000-0000-0000-000000000000}\\" + TAIL,
    ],
)
def test_product_code_off_a_drive_letter_is_refused(path: str, tmp_path: Path) -> None:
    assert "drive-letter" in _reason(_hook("edit", _write(path), tmp_path))


@pytest.mark.parametrize("raw", [b'\xff{"file_path":"api\\\\app\\\\x.rb"}', b'\xff{"file_path":"web/src/x.ts"}'])
def test_a_broken_input_naming_a_relative_product_path_is_refused(raw: bytes, tmp_path: Path) -> None:
    assert '"deny"' in _run_hook("edit", raw, tmp_path)


def test_both_gates_block_when_they_cannot_run() -> None:
    settings = json.loads((ROOT / ".claude" / "settings.json").read_text(encoding="utf-8"))
    gates = [h for entry in settings["hooks"]["PreToolUse"] for h in entry["hooks"]]
    planned = [entry["matcher"] for entry in settings["hooks"]["PostToolUse"] if "planned" in str(entry)]
    assert planned == ["ExitPlanMode"]
    assert {h["args"][1] for h in gates} == {"plan", "edit", "command"}
    blocking = {h["args"][1] for h in gates if h.get("onFailure") == "block"}
    assert blocking == {"plan", "edit"}
    assert "Edit|Write|MultiEdit|NotebookEdit" in {entry["matcher"] for entry in settings["hooks"]["PreToolUse"]}


def test_the_accepted_plan_wins_and_a_failing_one_is_reported(tmp_path: Path) -> None:
    accepted = f"Edited by the owner.\n{NONE}"
    _hook("planned", {"session_id": "s1", "tool_input": {"plan": NONE}, "tool_response": {"plan": accepted}}, tmp_path)
    assert (tmp_path / "plans" / "s1.md").read_text(encoding="utf-8") == accepted
    out = _hook("planned", {"session_id": "s2", "tool_response": {"plan": RULES_NONE}}, tmp_path)
    assert "Facts checked" in _context(out)
    assert not (tmp_path / "plans" / "s2.md").exists()


@WINDOWS_ONLY
def test_checklists_follow_the_real_name_of_a_file_typed_in_another_case(tmp_path: Path) -> None:
    typed = str(ROOT).upper() + r"\DOCS\RUBY.MD"
    out = _hook("post", {"session_id": "c1", "tool_input": {"file_path": typed}}, tmp_path)
    assert "## ruby.md" in _context(out)
