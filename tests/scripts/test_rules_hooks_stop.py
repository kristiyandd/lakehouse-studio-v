import json
import os
import subprocess
import sys
from datetime import UTC, datetime
from pathlib import Path

import pytest

ROOT = Path(__file__).resolve().parents[2]
HOOKS = ROOT / "scripts" / "rules_hooks.py"
MODEL = "api/app/models/order.rb"
SPEC = "api/spec/models/order_spec.rb"
COMPONENT = "web/src/components/Orders.tsx"
E2E = "web/e2e/orders.spec.ts"


def _project(tmp: Path) -> Path:
    root = tmp / "project"
    for relative in (MODEL, SPEC, "api/lib/tasks/import.rake", COMPONENT, "web/tests/orders.test.ts", E2E):
        (root / relative).parent.mkdir(parents=True, exist_ok=True)
        (root / relative).write_text("x\n", encoding="utf-8")
    return root


def _age(path: Path, seconds: int) -> None:
    stamp = path.stat().st_mtime - seconds
    os.utime(path, (stamp, stamp))


def _green(root: Path, suite: str, content: str = "") -> Path:
    marker = root / "var" / f"{suite}-passed"
    marker.parent.mkdir(exist_ok=True)
    marker.write_text(content, encoding="utf-8")
    for path in root.rglob("*"):
        if path.is_file():
            _age(path, 60 if path == marker else 120)
    return marker


def _iso(seconds: float) -> str:
    return datetime.fromtimestamp(seconds, UTC).isoformat().replace("+00:00", "Z")


def _run(mode: str, payload: dict[str, object] | bytes, tmp: Path, root: Path) -> str:
    env = {"TEMP": str(tmp), "TMP": str(tmp), "TMPDIR": str(tmp), "SYSTEMROOT": "C:\\Windows", "PYTHONUTF8": "1"}
    env["RULES_STOP_ROOT"] = str(root)
    stdin = payload if isinstance(payload, bytes) else json.dumps(payload).encode("utf-8")
    done = subprocess.run(
        [sys.executable, str(HOOKS), mode], input=stdin, capture_output=True, check=True, env=env, cwd=ROOT
    )
    return done.stdout.decode("utf-8")


def _edit(tmp: Path, root: Path, relative: str = MODEL) -> None:
    _run("post", {"session_id": "s1", "tool_input": {"file_path": str(ROOT / relative)}}, tmp, root)


def _touch(root: Path, relative: str) -> None:
    (root / relative).write_text("y\n", encoding="utf-8")


def _stop(tmp: Path, root: Path, *, active: bool = False) -> str:
    return _run("stop", {"session_id": "s1", "stop_hook_active": active}, tmp, root)


def _reason(tmp: Path, root: Path) -> str:
    answer = json.loads(_stop(tmp, root))
    assert answer["decision"] == "block"
    return str(answer["reason"])


def test_a_session_without_code_edits_stops(tmp_path: Path) -> None:
    root = _project(tmp_path)
    _edit(tmp_path, root, "docs/ruby.md")
    assert _stop(tmp_path, root) == ""


def test_a_ruby_edit_needs_a_green_rspec_run(tmp_path: Path) -> None:
    root = _project(tmp_path)
    _edit(tmp_path, root)
    reason = _reason(tmp_path, root)
    assert reason.index("docker compose run --rm api bin/rspec") < reason.index("`api/bin/rspec` on the host")
    assert "var/rspec-passed" in reason
    assert "vitest" not in reason
    _green(root, "vitest")
    assert "var/rspec-passed" in _reason(tmp_path, root)
    _green(root, "rspec")
    assert _stop(tmp_path, root) == ""


def test_a_tsx_edit_needs_a_green_vitest_run(tmp_path: Path) -> None:
    root = _project(tmp_path)
    _edit(tmp_path, root, COMPONENT)
    reason = _reason(tmp_path, root)
    assert "npm --prefix web test" in reason
    assert "var/vitest-passed" in reason
    assert "rspec" not in reason
    _green(root, "rspec")
    assert "var/vitest-passed" in _reason(tmp_path, root)
    _green(root, "vitest")
    assert _stop(tmp_path, root) == ""


def test_edits_of_both_kinds_name_both_runs(tmp_path: Path) -> None:
    root = _project(tmp_path)
    _edit(tmp_path, root)
    _edit(tmp_path, root, COMPONENT)
    reason = _reason(tmp_path, root)
    assert "var/rspec-passed" in reason
    assert "var/vitest-passed" in reason


@pytest.mark.parametrize(
    ("suite", "changed"),
    [
        ("rspec", MODEL),
        ("rspec", SPEC),
        ("rspec", "api/lib/tasks/import.rake"),
        ("vitest", COMPONENT),
        ("vitest", "web/tests/orders.test.ts"),
    ],
)
def test_a_change_after_the_green_run_is_sent_back(tmp_path: Path, suite: str, changed: str) -> None:
    root = _project(tmp_path)
    _edit(tmp_path, root, changed)
    _green(root, suite)
    assert _stop(tmp_path, root) == ""
    _touch(root, changed)
    assert f"var/{suite}-passed" in _reason(tmp_path, root)


def test_a_change_inside_the_clock_skew_still_counts_as_tested(tmp_path: Path) -> None:
    root = _project(tmp_path)
    _edit(tmp_path, root)
    marker = _green(root, "rspec")
    stamp = marker.stat().st_mtime + 3
    os.utime(root / MODEL, (stamp, stamp))
    assert _stop(tmp_path, root) == ""
    os.utime(root / MODEL, (stamp + 4, stamp + 4))
    assert "var/rspec-passed" in _reason(tmp_path, root)


def test_the_time_the_runner_wrote_wins_over_a_later_mtime(tmp_path: Path) -> None:
    root = _project(tmp_path)
    _edit(tmp_path, root)
    marker = _green(root, "rspec")
    ran = marker.stat().st_mtime - 600
    marker.write_text(f"{_iso(ran)} full\n", encoding="utf-8")
    stamp = ran + 60
    os.utime(root / MODEL, (stamp, stamp))
    assert "var/rspec-passed" in _reason(tmp_path, root)


def test_a_marker_dated_in_the_future_is_held_to_its_mtime(tmp_path: Path) -> None:
    root = _project(tmp_path)
    _edit(tmp_path, root)
    marker = _green(root, "rspec", f"{_iso(4_102_444_800)} full\n")
    _touch(root, MODEL)
    assert marker.read_text(encoding="utf-8").startswith("2100-")
    assert "var/rspec-passed" in _reason(tmp_path, root)


@pytest.mark.parametrize(
    "content", ["2026-12-22T10:00:00.123Z full\n", "2026-12-22T10:00:00Z spec/a_spec.rb\n", "junk\n"]
)
def test_markers_from_both_runners_or_without_a_time_are_read(tmp_path: Path, content: str) -> None:
    root = _project(tmp_path)
    _edit(tmp_path, root)
    marker = _green(root, "rspec", content)
    for path in (root / "api").rglob("*"):
        if path.is_file():
            os.utime(path, (86_400, 86_400))
    assert marker.stat().st_mtime > 86_400
    assert _stop(tmp_path, root) == ""


def test_a_file_changed_by_the_shell_counts_once_the_flag_is_up(tmp_path: Path) -> None:
    root = _project(tmp_path)
    _edit(tmp_path, root)
    _green(root, "rspec")
    _touch(root, "api/lib/tasks/import.rake")
    assert "var/rspec-passed" in _reason(tmp_path, root)


@pytest.mark.parametrize("path", [E2E, "web/playwright.config.ts", "api/Gemfile", "tests/fixtures/cases.json"])
def test_edits_no_unit_suite_covers_raise_no_flag(tmp_path: Path, path: str) -> None:
    root = _project(tmp_path)
    _edit(tmp_path, root, path)
    assert _stop(tmp_path, root) == ""


def test_an_e2e_change_does_not_make_a_green_vitest_run_stale(tmp_path: Path) -> None:
    root = _project(tmp_path)
    _edit(tmp_path, root, COMPONENT)
    _green(root, "vitest")
    _touch(root, E2E)
    assert _stop(tmp_path, root) == ""


def test_an_upper_case_ruby_path_raises_the_flag(tmp_path: Path) -> None:
    root = _project(tmp_path)
    _edit(tmp_path, root, "API/App/Models/Order.RB")
    assert "var/rspec-passed" in _reason(tmp_path, root)


def test_another_session_edit_does_not_hold_this_one(tmp_path: Path) -> None:
    root = _project(tmp_path)
    _edit(tmp_path, root)
    assert _run("stop", {"session_id": "s2", "stop_hook_active": False}, tmp_path, root) == ""


def test_a_stop_already_sent_back_once_goes_through(tmp_path: Path) -> None:
    root = _project(tmp_path)
    _edit(tmp_path, root)
    assert _stop(tmp_path, root, active=True) == ""


def test_a_broken_input_lets_the_stop_through(tmp_path: Path) -> None:
    root = _project(tmp_path)
    assert _run("stop", b"[1, 2]", tmp_path, root) == ""
    assert _run("stop", b"not json", tmp_path, root) == ""


def test_the_green_markers_are_ignored_by_git() -> None:
    assert "var/" in (ROOT / ".gitignore").read_text(encoding="utf-8").splitlines()


def test_settings_register_the_stop_hook() -> None:
    settings = json.loads((ROOT / ".claude" / "settings.json").read_text(encoding="utf-8"))
    commands = [[hook["command"], *hook["args"]] for entry in settings["hooks"]["Stop"] for hook in entry["hooks"]]
    assert commands == [["python", "${CLAUDE_PROJECT_DIR}/scripts/rules_hooks.py", "stop"]]
