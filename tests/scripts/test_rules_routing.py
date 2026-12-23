import importlib.util
import json
import re
from pathlib import Path
from types import ModuleType

import pytest

ROOT = Path(__file__).resolve().parents[2]
ALL = json.loads((ROOT / "tests" / "fixtures" / "rules_eval" / "cases.json").read_text(encoding="utf-8"))
CASES = [case for case in ALL if case["rule"] is not None]
PLANTED = 17


def _scope() -> ModuleType:
    spec = importlib.util.spec_from_file_location("rules_scope", ROOT / "scripts" / "rules_scope.py")
    assert spec is not None
    assert spec.loader is not None
    module = importlib.util.module_from_spec(spec)
    spec.loader.exec_module(module)
    return module


SCOPE = _scope()
RANGE = re.compile(r"(\d+[a-z]?)\.(\d+)\s*[–-]\s*(?:\1\.)?(\d+)")
NUMBER = re.compile(r"\d+[a-z]?\.\d+")


def cited(checklist: str) -> set[str]:
    rules = set(NUMBER.findall(checklist))
    for major, low, high in RANGE.findall(checklist):
        rules |= {f"{major}.{minor}" for minor in range(int(low), int(high) + 1)}
    return rules


@pytest.mark.parametrize("case", CASES, ids=[case["id"] for case in CASES])
def test_each_planted_violation_reaches_the_checklist_line_of_its_rule(case: dict[str, str]) -> None:
    shown, _ = SCOPE.context(case["path"], set(), ROOT / "docs")
    assert case["doc"] in shown
    assert case["rule"] in SCOPE.rule_numbers(ROOT / "docs" / case["doc"])
    assert case["rule"] in cited(SCOPE.checklist(ROOT / "docs" / case["doc"]))


def test_the_planted_set_covers_ruby_and_the_web() -> None:
    assert len(CASES) == PLANTED
    assert {Path(case["path"]).suffix for case in ALL} == {".rb", ".tsx"}
    assert {case["doc"] for case in CASES} == {"ruby.md", "database.md", "data-quality.md", "api.md", "web.md"}


def test_ranges_in_a_checklist_count_every_rule_inside() -> None:
    assert {"12.2", "12.3", "12.4", "12.5"} <= cited("(12.2–12.5)")
    assert {"2.1", "2.2", "2.3"} <= cited("(2.1–2.3)")


def test_clean_cases_reach_a_checklist_too_so_false_alarms_can_be_measured() -> None:
    clean = [case for case in ALL if case["rule"] is None]
    assert len(clean) >= len(CASES) // 2
    assert all(SCOPE.context(case["path"], set(), ROOT / "docs")[0] for case in clean)


def test_the_blind_change_hides_the_answers_and_fences_ruby() -> None:
    blind = SCOPE.blind_change(ALL)
    assert all(case["code"] in blind for case in ALL)
    assert '"rule"' not in blind
    assert "clean-" not in blind
    assert "```ruby" in blind
    assert "```tsx" in blind
