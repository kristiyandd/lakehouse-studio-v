import json
from pathlib import Path

ROOT = Path(__file__).resolve().parents[2]
SETTINGS = ROOT / ".claude" / "settings.json"


def _sandbox() -> dict[str, object]:
    sandbox = json.loads(SETTINGS.read_text(encoding="utf-8"))["sandbox"]
    assert isinstance(sandbox, dict)
    return sandbox


def test_the_shell_runs_sandboxed_without_auto_approval() -> None:
    sandbox = _sandbox()
    assert sandbox["enabled"] is True
    assert "autoAllowBashIfSandboxed" not in sandbox
    assert "excludedCommands" not in sandbox


def test_the_network_allowlist_names_only_package_and_git_hosts() -> None:
    network = _sandbox()["network"]
    assert isinstance(network, dict)
    assert set(network["allowedDomains"]) == {
        "rubygems.org",
        "index.rubygems.org",
        "registry.npmjs.org",
        "github.com",
        "*.githubusercontent.com",
    }


def test_writes_outside_the_project_are_only_the_tool_caches() -> None:
    filesystem = _sandbox()["filesystem"]
    assert isinstance(filesystem, dict)
    assert filesystem["allowWrite"] == ["~/.bundle", "~/.gem", "~/.npm", "~/.cache/rubocop_cache"]
