import importlib.util
import shutil
import sys
from pathlib import Path
from types import ModuleType

ROOT = Path(__file__).resolve().parents[2]


def _load() -> ModuleType:
    spec = importlib.util.spec_from_file_location("sync_rules", ROOT / "scripts" / "sync_rules.py")
    assert spec is not None
    assert spec.loader is not None
    module = importlib.util.module_from_spec(spec)
    sys.modules["sync_rules"] = module
    spec.loader.exec_module(module)
    return module


SYNC = _load()


def test_the_committed_path_rules_match_the_doc_checklists() -> None:
    assert SYNC.stale(ROOT) == []


def test_a_checklist_edit_makes_the_path_rule_stale(tmp_path: Path) -> None:
    shutil.copytree(ROOT / "docs", tmp_path / "docs")
    shutil.copytree(ROOT / ".claude" / "rules", tmp_path / ".claude" / "rules")
    doc = tmp_path / "docs" / "pii.md"
    doc.write_text(
        doc.read_text(encoding="utf-8").replace("## Checklist", "## Checklist\n\n- A new check?", 1), encoding="utf-8"
    )
    assert SYNC.stale(tmp_path) == ["pii"]
    SYNC.write(tmp_path)
    assert SYNC.stale(tmp_path) == []


def test_every_path_rule_fits_in_forty_lines() -> None:
    for name, (doc, paths, only) in SYNC.TOPICS.items():
        assert SYNC.render(ROOT, doc, paths, only).count("\n") <= SYNC.MAX_LINES, name
