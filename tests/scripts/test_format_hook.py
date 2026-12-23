import importlib.util
import json
import subprocess
import sys
from pathlib import Path
from types import ModuleType

import pytest

ROOT = Path(__file__).resolve().parents[2]
SCRIPT = ROOT / "scripts" / "format_hook.py"


def _load() -> ModuleType:
    spec = importlib.util.spec_from_file_location("format_hook", SCRIPT)
    assert spec is not None
    assert spec.loader is not None
    module = importlib.util.module_from_spec(spec)
    sys.modules["format_hook"] = module
    spec.loader.exec_module(module)
    return module


FORMAT = _load()
TOOLS = {"ruby": "/usr/bin/ruby", FORMAT.NPX: "/usr/bin/npx"}


def _project(tmp: Path) -> Path:
    for tool in ("api/bin/rubocop", "web/node_modules/.bin/prettier"):
        (tmp / tool).parent.mkdir(parents=True, exist_ok=True)
        (tmp / tool).write_text("x\n", encoding="utf-8")
    return tmp


def test_a_ruby_file_is_formatted_alone_with_rubocop_in_api(tmp_path: Path) -> None:
    root = _project(tmp_path)
    argv, cwd = FORMAT.command(str(root / "api/app/models/order.rb"), root, TOOLS.get)
    assert argv[:3] == ["/usr/bin/ruby", "bin/rubocop", "-a"]
    assert "--force-exclusion" in argv
    assert argv[-1] == str(root / "api/app/models/order.rb")
    assert cwd == root / "api"


def test_a_tsx_file_is_formatted_alone_with_prettier(tmp_path: Path) -> None:
    root = _project(tmp_path)
    argv, cwd = FORMAT.command(str(root / "web/src/App.tsx"), root, TOOLS.get)
    assert argv[0] == "/usr/bin/npx"
    assert argv[-3:] == ["prettier", "--write", str(root / "web/src/App.tsx")]
    assert cwd == root


@pytest.mark.parametrize(
    "path", ["docs/ruby.md", "api/db/schema.rb", "web/src/generated/schema.d.ts", "scripts/x.py", "web/package.json"]
)
def test_other_and_generated_files_are_left_alone(tmp_path: Path, path: str) -> None:
    root = _project(tmp_path)
    assert FORMAT.command(str(root / path), root, TOOLS.get) is None


def test_a_missing_tool_means_no_formatting(tmp_path: Path) -> None:
    root = _project(tmp_path)
    assert FORMAT.command(str(root / "api/app/x.rb"), root, {}.get) is None
    assert FORMAT.command(str(tmp_path / "elsewhere.rb"), root / "api", TOOLS.get) is None
    (root / "web/node_modules/.bin/prettier").unlink()
    assert FORMAT.command(str(root / "web/src/a.ts"), root, TOOLS.get) is None


@pytest.mark.parametrize("stdin", [b"{not json", b"[1]", json.dumps({"tool_input": {"file_path": "x.rb"}}).encode()])
def test_the_hook_never_fails_the_edit(tmp_path: Path, stdin: bytes) -> None:
    env = {"FORMAT_ROOT": str(tmp_path), "SYSTEMROOT": "C:\\Windows", "PATH": ""}
    done = subprocess.run([sys.executable, str(SCRIPT)], input=stdin, capture_output=True, env=env, check=False)
    assert done.returncode == 0
    assert done.stdout == b""


def test_settings_run_the_formatter_after_each_edit_only() -> None:
    settings = json.loads((ROOT / ".claude" / "settings.json").read_text(encoding="utf-8"))
    found = [
        entry["matcher"]
        for entry in settings["hooks"]["PostToolUse"]
        for hook in entry["hooks"]
        if hook["args"][0].endswith("/format_hook.py")
    ]
    assert found == ["Edit|Write|MultiEdit"]
