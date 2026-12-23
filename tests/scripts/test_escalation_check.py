import importlib.util
import os
import subprocess
import sys
from pathlib import Path
from types import ModuleType

import pytest

ROOT = Path(__file__).resolve().parents[2]
SCRIPT = ROOT / "scripts" / "escalation_check.py"
MIGRATE = "api/db/migrate"
NEW_MIGRATION = f"{MIGRATE}/20261222120000_add_note_to_orders.rb"
APPLIED = f"{MIGRATE}/20261201090000_create_orders.rb"
ADD_NOTE = "def change\n  add_column :orders, :note, :text\nend\n"


def _load() -> ModuleType:
    spec = importlib.util.spec_from_file_location("escalation_check", SCRIPT)
    assert spec is not None
    assert spec.loader is not None
    module = importlib.util.module_from_spec(spec)
    sys.modules["escalation_check"] = module
    spec.loader.exec_module(module)
    return module


CHECK = _load()


def _review(changes: list[tuple[str, str]], source: str = "") -> list[tuple[str, bool]]:
    found = CHECK.review([CHECK.Change(status, path) for status, path in changes], lambda _path: source)
    return [(f.path, f.blocking) for f in found]


def test_no_applied_migration_would_be_flagged() -> None:
    flagged = {
        path.name: CHECK.destructive_statements(path.read_text(encoding="utf-8"))
        for path in sorted((ROOT / "api" / "db" / "migrate").glob("[0-9]*_*.rb"))
    }
    assert {name: words for name, words in flagged.items() if words} == {}


def _changing(up: str, down: str) -> str:
    return (
        "class Widen < ActiveRecord::Migration[8.1]\n  def up\n    change_table :customers do |t|\n"
        f"      {up}\n    end\n  end\n\n  def down\n    change_table :customers do |t|\n      {down}\n"
        "    end\n  end\nend\n"
    )


def test_raising_a_string_limit_that_the_rollback_lowers_again_is_not_flagged() -> None:
    source = _changing(
        "t.change :email, :string, limit: 2048, null: false", "t.change :email, :string, limit: 510, null: false"
    )

    assert CHECK.destructive_statements(source) == []


@pytest.mark.parametrize(
    ("up", "down"),
    [
        ("t.change :email, :string, limit: 100", "t.change :email, :string, limit: 510"),
        ("t.change :email, :string, limit: 2048", "t.change :email, :string, limit: 2048"),
        ("t.change :email, :integer, limit: 8", "t.change :email, :string, limit: 510"),
        ("t.change :email, :string, limit: 2048, null: false", "t.change :email, :string, limit: 510"),
        ("t.change :email, :string, limit: 2048", "t.change :name, :string, limit: 510"),
        ("t.change :email, :string, limit: 2048", "t.remove :email"),
    ],
)
def test_any_other_change_of_a_column_is_still_flagged(up: str, down: str) -> None:
    assert "t.change" in CHECK.destructive_statements(_changing(up, down))


def test_a_widening_without_a_rollback_is_still_flagged() -> None:
    source = (
        "class Widen < ActiveRecord::Migration[8.1]\n  def change\n    change_table :customers do |t|\n"
        "      t.change :email, :string, limit: 2048\n    end\n  end\nend\n"
    )

    assert CHECK.destructive_statements(source) == ["t.change"]


@pytest.mark.parametrize("status", ["M", "D"])
def test_editing_or_deleting_an_applied_migration_blocks(status: str) -> None:
    assert _review([(status, APPLIED)]) == [(APPLIED, True)]


def test_a_new_migration_blocks_only_when_it_loses_data() -> None:
    assert _review([("A", NEW_MIGRATION)], ADD_NOTE) == []
    assert _review([("A", NEW_MIGRATION)], "remove_column :orders, :note, :text") == [(NEW_MIGRATION, True)]


@pytest.mark.parametrize(
    "path",
    [f"{MIGRATE}/2026_drop.rb", f"{MIGRATE}/20261222120000_x.sql", "api/db/schema.rb", "api/db/seeds.rb"],
)
def test_files_that_are_not_timestamped_migrations_are_not_migrations(path: str) -> None:
    assert _review([("M", path)]) == []


@pytest.mark.parametrize(
    "path",
    [
        "api/Gemfile",
        "api/Gemfile.lock",
        "web/package.json",
        "web/package-lock.json",
        "api/config/credentials.yml.enc",
        "api/config/credentials/production.yml.enc",
        "api/config/initializers/filter_parameter_logging.rb",
        "api/.rubocop.yml",
        "api/packs/orders/package.yml",
        "api/packs/billing/invoices/package.yml",
        "lefthook.yml",
        ".github/workflows/ci.yml",
        "scripts/rules_hooks.py",
        "scripts/ci_check.py",
        ".claude/settings.json",
        ".claude/context/critical.md",
        "docker-compose.yml",
    ],
)
def test_protected_paths_are_reported_without_blocking(path: str) -> None:
    assert _review([("M", path)]) == [(path, False)]


@pytest.mark.parametrize(
    "path", ["api/config/master.key", "api/config/credentials/production.key", ".env", "api/.env.local", "x/a.pem"]
)
def test_a_key_or_secret_file_blocks(path: str) -> None:
    [finding] = CHECK.review([CHECK.Change("A", path)], lambda _path: "")
    assert finding.blocking
    assert "must never reach git" in finding.reason


def test_the_env_example_and_a_deleted_key_do_not_block() -> None:
    assert _review([("A", ".env.example")]) == []
    assert _review([("D", "api/config/master.key")]) == [("api/config/master.key", False)]


def test_deleted_file_is_reported_without_blocking() -> None:
    old = "api/app/models/old.rb"
    assert _review([("D", old)]) == [(old, False)]


def test_ordinary_change_is_silent() -> None:
    assert _review([("M", "api/app/models/order.rb"), ("A", "api/spec/models/order_spec.rb")]) == []


def test_parse_name_status_reads_nul_separated_output() -> None:
    changes = CHECK.parse_name_status("M\0a b.rb\0R097\0old.rb\0new.rb\0D\0c.rb\0")
    assert changes == [CHECK.Change("M", "a b.rb"), CHECK.Change("R097", "new.rb", "old.rb"), CHECK.Change("D", "c.rb")]


def test_moving_a_migration_with_changes_or_a_new_name_blocks() -> None:
    edited = CHECK.Change("R097", APPLIED, "db/migrate/20261201090000_create_orders.rb")
    renamed = CHECK.Change("R100", f"{MIGRATE}/20261201090000_make_orders.rb", APPLIED)
    moved_out = CHECK.Change("R100", "old/20261201090000_create_orders.rb", APPLIED)
    found = CHECK.review([edited, renamed, moved_out], lambda _path: "")
    assert [f.blocking for f in found] == [True, True, True]


def test_moving_a_migration_unchanged_into_the_migrations_folder_does_not_block() -> None:
    moved = CHECK.Change("R100", APPLIED, "db/migrate/20261201090000_create_orders.rb")
    [finding] = CHECK.review([moved], lambda _path: "")
    assert not finding.blocking
    assert finding.reason == "migration moved unchanged (from db/migrate/20261201090000_create_orders.rb)"


def test_moving_a_lossy_file_into_the_migrations_folder_blocks() -> None:
    moved = CHECK.Change("R100", f"{MIGRATE}/20261222120000_drop.rb", "scratch/20261222120000_drop.rb")
    [finding] = CHECK.review([moved], lambda _path: "drop_table :orders")
    assert finding.blocking
    assert "loses data: drop_table" in finding.reason


def test_moving_an_ordinary_file_is_silent_and_a_protected_one_is_one_line() -> None:
    plain = CHECK.Change("R", "api/app/models/new.rb", "api/app/models/old.rb")
    protected = CHECK.Change("R", "docs/ci.yml", ".github/workflows/ci.yml")
    found = CHECK.review([plain, protected], lambda _path: "")
    assert [(f.path, f.blocking) for f in found] == [("docs/ci.yml", False)]
    assert "moved from .github/workflows/ci.yml" in found[0].reason


def test_deleting_a_protected_file_is_one_finding() -> None:
    [finding] = CHECK.review([CHECK.Change("D", "api/Gemfile")], lambda _path: "")
    assert finding.reason == "deleted, protected path (dependencies)"


ISOLATED = ("-c", "core.hooksPath=.no-hooks", "-c", "commit.gpgsign=false", "-c", "user.name=t")
INITIAL = "class CreateOrders < ActiveRecord::Migration[8.1]\n  def change\n    create_table :orders\n  end\nend\n"


def outside_git() -> dict[str, str]:
    return {k: v for k, v in os.environ.items() if not k.startswith("GIT_")}


def _git(repo: Path, *args: str) -> None:
    command = ["git", "-C", str(repo), *ISOLATED, "-c", "user.email=t@example.invalid", *args]
    subprocess.run(command, check=True, capture_output=True, env=outside_git())


def _repo_with_migration(tmp_path: Path) -> Path:
    migrations = tmp_path / "api" / "db" / "migrate"
    migrations.mkdir(parents=True)
    (migrations / "20261201090000_create_orders.rb").write_text(INITIAL, encoding="utf-8")
    _git(tmp_path, "init", "-q")
    _git(tmp_path, "add", ".")
    _git(tmp_path, "commit", "-qm", "init")
    return migrations


def _run(repo: Path, *args: str) -> subprocess.CompletedProcess[str]:
    command = [sys.executable, str(SCRIPT), *args]
    return subprocess.run(command, cwd=repo, capture_output=True, text=True, check=False, env=outside_git())


def test_hook_blocks_a_staged_edit_of_an_applied_migration(tmp_path: Path) -> None:
    migrations = _repo_with_migration(tmp_path)
    (migrations / "20261201090000_create_orders.rb").write_text(INITIAL.replace(":orders", ":carts"), "utf-8")
    _git(tmp_path, "add", ".")
    blocked = _run(tmp_path, "--block")
    assert blocked.returncode == 1
    assert "BLOCK" in blocked.stdout
    assert "changes an applied migration" in blocked.stdout
    assert _run(tmp_path).returncode == 0


def test_hook_reports_a_staged_new_lossy_migration(tmp_path: Path) -> None:
    migrations = _repo_with_migration(tmp_path)
    (migrations / "20261222120000_drop_orders.rb").write_text("def change\n  drop_table :orders\nend\n", "utf-8")
    (tmp_path / "api" / "Gemfile.lock").write_text("x\n", encoding="utf-8")
    _git(tmp_path, "add", ".")
    result = _run(tmp_path, "--block")
    assert result.returncode == 1
    assert "loses data: drop_table" in result.stdout
    assert "LOOK   api/Gemfile.lock" in result.stdout


def test_hook_passes_a_clean_staged_change(tmp_path: Path) -> None:
    migrations = _repo_with_migration(tmp_path)
    (migrations / "20261222120000_add_note.rb").write_text(ADD_NOTE, encoding="utf-8")
    _git(tmp_path, "add", ".")
    result = _run(tmp_path, "--block")
    assert result.returncode == 0
    assert "nothing for the owner" in result.stdout


def test_base_mode_reads_the_branch_and_reports_an_unknown_base_cleanly(tmp_path: Path) -> None:
    migrations = _repo_with_migration(tmp_path)
    (migrations / "20261201090000_create_orders.rb").write_text(INITIAL.replace(":orders", ":carts"), "utf-8")
    _git(tmp_path, "commit", "-qam", "edit")
    assert _run(tmp_path, "--base", "HEAD~1", "--block").returncode == 1
    unknown = _run(tmp_path, "--base", "no-such-ref")
    assert unknown.returncode == 2
    assert "could not read the changes" in unknown.stdout
    assert "Traceback" not in unknown.stderr


def test_a_migration_that_is_not_utf8_does_not_crash(tmp_path: Path) -> None:
    migrations = _repo_with_migration(tmp_path)
    (migrations / "20261222120000_latin.rb").write_bytes(b"# caf\xe9\ndef change\n  drop_table :orders\nend\n")
    _git(tmp_path, "add", ".")
    result = _run(tmp_path, "--block")
    assert result.returncode == 1
    assert "loses data: drop_table" in result.stdout


def test_the_helpers_never_touch_the_index_of_a_commit_that_runs_them(
    tmp_path: Path, monkeypatch: pytest.MonkeyPatch
) -> None:
    outer = tmp_path / "outer"
    outer.mkdir()
    _git(outer, "init", "-q")
    monkeypatch.setenv("GIT_INDEX_FILE", str(outer / ".git" / "index"))
    _repo_with_migration(tmp_path / "inner")
    monkeypatch.delenv("GIT_INDEX_FILE")
    listed = subprocess.run(["git", "-C", str(outer), "ls-files"], capture_output=True, text=True, check=True)  # noqa: S607
    assert listed.stdout == ""
