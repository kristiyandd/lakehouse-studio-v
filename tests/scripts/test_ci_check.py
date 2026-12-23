import importlib.util
import sys
from pathlib import Path
from types import ModuleType
from typing import Any

ROOT = Path(__file__).resolve().parents[2]


def _load() -> ModuleType:
    spec = importlib.util.spec_from_file_location("ci_check", ROOT / "scripts" / "ci_check.py")
    assert spec is not None
    assert spec.loader is not None
    module = importlib.util.module_from_spec(spec)
    sys.modules["ci_check"] = module
    spec.loader.exec_module(module)
    return module


CI = _load()


def test_private_settings_are_removed() -> None:
    env = CI.ci_env(
        {
            "ANTHROPIC_API_KEY": "x",
            "GH_TOKEN": "x",
            "DATABASE_URL": "x",
            "RAILS_MASTER_KEY": "x",
            "SECRET_KEY_BASE": "x",
            "app_max_usd": "1",
            "PATH": "p",
        }
    )
    assert env == {"PATH": "p", "CI": "true", "RAILS_ENV": "test"}


def test_the_specs_run_from_the_rails_root_in_a_seeded_random_order(tmp_path: Path, monkeypatch: Any) -> None:
    monkeypatch.setattr(CI.shutil, "which", lambda _name: "ruby")
    [(title, command, cwd)] = CI.checks(tmp_path, 7)
    assert command[1:] == ["bin/rspec", "--order", "rand:7"]
    assert cwd == tmp_path / "api"
    assert "seed 7" in title


def test_without_host_ruby_the_specs_run_in_the_compose_api_container(tmp_path: Path, monkeypatch: Any) -> None:
    monkeypatch.setattr(CI.shutil, "which", lambda _name: None)
    [(title, command, cwd)] = CI.checks(tmp_path, 5)
    assert command == ["docker", "compose", "run", "--rm", "-T", "api", "bin/rspec", "--order", "rand:5"]
    assert cwd == tmp_path
    assert "container" in title


def test_web_unit_tests_run_shuffled_only_when_there_is_a_web_app(tmp_path: Path) -> None:
    (tmp_path / "web").mkdir()
    (tmp_path / "web" / "package.json").write_text("{}", encoding="utf-8")
    title, command, _ = CI.checks(tmp_path, 3)[-1]
    assert command[-3:] == ["--run", "--sequence.shuffle", "--sequence.seed=3"]
    assert "seed 3" in title


def test_the_push_check_never_runs_playwright(tmp_path: Path) -> None:
    (tmp_path / "web").mkdir()
    (tmp_path / "web" / "package.json").write_text("{}", encoding="utf-8")
    commands = " ".join(" ".join(command) for _, command, _ in CI.checks(tmp_path, 1))
    assert "e2e" not in commands
    assert "playwright" not in commands
