import importlib.util
import json
import subprocess
import sys
from pathlib import Path
from types import ModuleType

import pytest

ROOT = Path(__file__).resolve().parents[2]
RULES = ROOT / "scripts" / "rules_hooks.py"
AUDIT = ROOT / "scripts" / "audit_hooks.py"
PLAN = "Rules: none - only a rename inside one file\nFacts checked: none - only repo code changes"
DIGEST_LENGTH = 16
CRITICAL_MAX_LINES = 15


def _env(tmp: Path) -> dict[str, str]:
    env = {"TEMP": str(tmp), "TMP": str(tmp), "TMPDIR": str(tmp), "SYSTEMROOT": "C:\\Windows", "PYTHONUTF8": "1"}
    return env | {"RULES_PLANS_DIR": str(tmp / "plans"), "RULES_STOP_ROOT": str(tmp), "AUDIT_ROOT": str(tmp)}


def _run(script: Path, mode: str, payload: dict[str, object], tmp: Path) -> str:
    stdin = json.dumps(payload).encode("utf-8")
    done = subprocess.run(
        [sys.executable, str(script), mode], input=stdin, capture_output=True, check=True, env=_env(tmp), cwd=ROOT
    )
    return done.stdout.decode("utf-8")


def _shell(changed: list[str], tmp: Path) -> str:
    response = {"bashEditDiff": {"changedFiles": [str(ROOT / path) for path in changed]}}
    return _run(RULES, "shell", {"session_id": "s1", "tool_name": "Bash", "tool_response": response}, tmp)


def _stop(tmp: Path) -> str:
    return _run(RULES, "stop", {"session_id": "s1"}, tmp)


def _audit() -> ModuleType:
    spec = importlib.util.spec_from_file_location("audit_hooks_under_test", AUDIT)
    assert spec is not None
    assert spec.loader is not None
    module = importlib.util.module_from_spec(spec)
    sys.modules[spec.name] = module
    spec.loader.exec_module(module)
    return module


@pytest.mark.parametrize(("changed", "marker"), [("api/spec/x_spec.rb", "rspec"), ("web/src/x.tsx", "vitest")])
def test_code_changed_by_a_shell_command_holds_the_stop_until_tests_pass(
    changed: str, marker: str, tmp_path: Path
) -> None:
    assert _stop(tmp_path) == ""
    _shell([changed], tmp_path)
    assert f"var/{marker}-passed" in json.loads(_stop(tmp_path))["reason"]


def test_product_code_changed_by_a_shell_command_without_a_plan_is_named_back(tmp_path: Path) -> None:
    out = json.loads(_shell(["api/app/models/order.rb", "docs/ruby.md"], tmp_path))
    context = out["hookSpecificOutput"]["additionalContext"]
    assert "api/app/models/order.rb" in context
    assert "docs/ruby.md" not in context
    (tmp_path / "plans").mkdir()
    (tmp_path / "plans" / "s1.md").write_text(PLAN, encoding="utf-8")
    assert _shell(["api/app/models/order.rb"], tmp_path) == ""


def test_a_command_without_a_diff_changes_nothing(tmp_path: Path) -> None:
    assert _run(RULES, "shell", {"session_id": "s1", "tool_name": "PowerShell", "tool_response": {}}, tmp_path) == ""
    assert _stop(tmp_path) == ""


@pytest.mark.parametrize(
    ("path", "denied"),
    [
        ("api/app/models/order.rb", True),
        ("docs/ruby.md", True),
        (".claude/agent-memory/reviewer/MEMORY.md", False),
    ],
)
def test_the_reviewer_may_write_only_its_memory(path: str, *, denied: bool, tmp_path: Path) -> None:
    who = {"session_id": "s1", "agent_id": "a1", "agent_type": "reviewer"}
    out = _run(RULES, "edit", {**who, "tool_input": {"file_path": str(ROOT / path)}}, tmp_path)
    assert ('"deny"' in out) is denied


@pytest.mark.parametrize("source", ["startup", "compact"])
def test_a_session_start_brings_back_the_critical_context(source: str, tmp_path: Path) -> None:
    out = json.loads(_run(RULES, "session", {"session_id": "s1", "source": source}, tmp_path))["hookSpecificOutput"]
    assert out["hookEventName"] == "SessionStart"
    text = out["additionalContext"]
    for needle in ("api/bin/rspec", "npm --prefix web test", "notes/plans/", "owner commits"):
        assert needle in text
    assert text.index("docker compose run --rm api bin/rspec") < text.index("`api/bin/rspec` on the host")


def test_the_critical_context_stays_short() -> None:
    lines = (ROOT / ".claude" / "context" / "critical.md").read_text(encoding="utf-8").splitlines()
    assert len(lines) <= CRITICAL_MAX_LINES


def test_the_session_hook_runs_on_startup_and_after_a_compaction() -> None:
    settings = json.loads((ROOT / ".claude" / "settings.json").read_text(encoding="utf-8"))
    [entry] = settings["hooks"]["SessionStart"]
    assert set(entry["matcher"].split("|")) == {"startup", "compact"}
    assert [hook["args"][1] for hook in entry["hooks"]] == ["session"]


def test_every_command_is_logged_with_its_secrets_masked(tmp_path: Path) -> None:
    command = 'export API_KEY=sk-123 && curl -H "Authorization: Bearer abc.def" x --password=hunter2'
    _run(AUDIT, "command", {"session_id": "s1", "tool_name": "Bash", "tool_input": {"command": command}}, tmp_path)
    entry = json.loads((tmp_path / "var" / "commands.jsonl").read_text(encoding="utf-8"))
    assert entry["tool"] == "Bash"
    assert entry["agent"] == "main"
    for secret in ("sk-123", "abc.def", "hunter2"):
        assert secret not in entry["command"]
    assert entry["command"].startswith("export API_KEY=***")


def test_a_rails_master_key_in_a_command_is_masked(tmp_path: Path) -> None:
    command = "RAILS_MASTER_KEY=0123abcd api/bin/rails credentials:show"
    _run(AUDIT, "command", {"session_id": "s1", "tool_name": "Bash", "tool_input": {"command": command}}, tmp_path)
    assert "0123abcd" not in (tmp_path / "var" / "commands.jsonl").read_text(encoding="utf-8")


def test_a_denial_is_logged_without_its_input(tmp_path: Path) -> None:
    payload: dict[str, object] = {"tool_name": "Bash", "tool_input": {"command": "rm -rf / token=x"}, "reason": "[D]"}
    _run(AUDIT, "denied", payload, tmp_path)
    text = (tmp_path / "var" / "permission-denied.jsonl").read_text(encoding="utf-8")
    entry = json.loads(text)
    assert entry["reason"] == "[D]"
    assert "rm -rf" not in text
    assert len(entry["input"]) == DIGEST_LENGTH


def test_a_broken_input_never_stops_the_work(tmp_path: Path) -> None:
    command = [sys.executable, str(AUDIT), "command"]
    done = subprocess.run(command, input=b"{not json", capture_output=True, env=_env(tmp_path), check=False)
    assert done.returncode == 0
    assert b"audit hook command failed" in done.stderr


@pytest.mark.parametrize(
    ("platform", "found", "program"),
    [("win32", {"powershell.exe": "ps.exe"}, "ps.exe"), ("darwin", {"osascript": "osa"}, "osa"),
     ("linux", {"notify-send": "ns"}, "ns")],
)  # fmt: skip
def test_the_owner_is_told_through_the_desktop_with_the_text_outside_the_script(
    platform: str, found: dict[str, str], program: str
) -> None:
    argv, env = _audit().notifier('wait "now"; rm x', "Claude", platform, found.get)
    assert argv[0] == program
    assert 'wait "now"; rm x' in [*argv, *env.values()]
    assert all('wait "now"' not in arg for arg in argv if arg.startswith(("Add-Type", "display")))


def test_a_desktop_without_a_notifier_still_logs(tmp_path: Path, monkeypatch: pytest.MonkeyPatch) -> None:
    audit = _audit()
    monkeypatch.setenv("AUDIT_ROOT", str(tmp_path))
    monkeypatch.setattr(audit.shutil, "which", lambda _: None)
    spawned: list[object] = []
    audit.notify({"message": "needs your yes", "notification_type": "permission_prompt"}, spawned.append)
    assert spawned == []
    assert "needs your yes" in (tmp_path / "var" / "notifications.jsonl").read_text(encoding="utf-8")
