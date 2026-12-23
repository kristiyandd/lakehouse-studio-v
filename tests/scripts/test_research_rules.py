import importlib.util
import time
from datetime import date
from pathlib import Path
from types import ModuleType

import pytest

ROOT = Path(__file__).resolve().parents[2]

DOCS = ROOT / "docs"
TODAY = date(2026, 12, 8)
PY = "https://docs.ruby-lang.org/en/4.0/Kernel.html"
NONE = "\nFacts checked: none - only repo code changes"
RULES = "Rules: ruby 4.1\n"


def _scope() -> ModuleType:
    spec = importlib.util.spec_from_file_location("rules_scope", ROOT / "scripts" / "rules_scope.py")
    assert spec is not None
    assert spec.loader is not None
    module = importlib.util.module_from_spec(spec)
    spec.loader.exec_module(module)
    return module


SCOPE = _scope()
PRIMARY = SCOPE.primary_sources(DOCS)


def _facts(plan: str) -> str | None:
    problem: str | None = SCOPE.facts_problem(plan, PRIMARY, TODAY)
    return problem


def test_a_plan_without_a_facts_line_is_refused() -> None:
    problem = SCOPE.plan_problem(RULES, PRIMARY, TODAY)
    assert problem is not None
    assert "Facts checked:" in problem


@pytest.mark.parametrize(
    "plan",
    ["Rules: Ruby 4.0", "Rules: API 2, web 3", "Rules: ruby 99.1", "Keeps ruby 4.1.", "Rules: decisions 2"],
)
def test_a_version_number_or_a_missing_rule_is_not_a_named_rule(plan: str) -> None:
    assert SCOPE.plan_problem(plan + NONE, PRIMARY, TODAY) is not None


def test_existing_rules_of_any_doc_count() -> None:
    plan = "Rules:\n- ruby 4.1\n- database 6b.1 and research r5, pii 3.6, data-quality 2.1, decisions d1"
    assert SCOPE.named_rules(plan, DOCS) == [
        "ruby.md 4.1",
        "database.md 6b.1",
        "research.md R5",
        "pii.md 3.6",
        "data-quality.md 2.1",
        "decisions.md D1",
    ]


@pytest.mark.parametrize(
    "line",
    [
        "Facts checked: none - the change only renames a module",
        "**Facts checked:** none - only repo code",
        "Facts checked: `none` - only repo code",
    ],
)
def test_a_plan_may_say_why_it_relies_on_no_outside_fact(line: str) -> None:
    assert _facts(line) is None


@pytest.mark.parametrize(
    "line",
    [
        "Facts checked: none",
        "Facts checked: none of it is new, see https://medium.com/x as of 2026-12-08",
        "Facts checked: Integer() raises on junk, I remember it",
    ],
)
def test_a_bare_or_disguised_none_is_refused(line: str) -> None:
    assert _facts(line) is not None


def test_every_fact_line_needs_its_own_recent_date() -> None:
    assert _facts(f"Facts checked: Integer() raises on junk {PY} As of 2026-12-08") is None
    assert _facts(f"Facts checked: Integer() raises on junk {PY}") is not None
    assert _facts(f"Facts checked: x {PY} as of 9999-12-31") is not None
    assert _facts(f"Facts checked: x {PY} as of 2026-01-01") is not None
    assert _facts(f"Facts checked: x {PY} as of 2026-13-01") is not None
    dated_and_not = f"Facts checked:\n- a {PY} as of 2026-12-08\n- b https://www.postgresql.org/docs/18/\n"
    assert _facts(dated_and_not) is not None


def test_facts_may_follow_as_bullets_after_one_blank_line() -> None:
    plan = (
        "Facts checked:\n\n"
        "1. RuboCop sets the style https://docs.rubocop.org/rubocop/ as of 2026-12-08\n"
        "2. Puma thread pool https://github.com/puma/puma/blob/master/README.md as of 2026-12-08\n"
        "\nSteps: follow https://docs.rubocop.org/rubocop/\n"
    )
    assert _facts(plan) is None
    assert _facts(plan + "See https://medium.com/not-a-fact\n") is not None
    assert _facts(plan.replace("2. Puma", "2. a tip https://stackoverflow.com/q/1 x")) is not None


@pytest.mark.parametrize(
    ("url", "primary"),
    [
        ("https://docs.ruby-lang.org/en/4.0/", True),
        ("https://Docs.Ruby-Lang.org:443/en/4.0/", True),
        ("https://github.com/rails/rails/issues/5757", True),
        ("https://guides.rubyonrails.org/active_record_encryption.html", True),
        ("http://docs.ruby-lang.org/en/4.0/", False),
        ("https://docs.ruby-lang.org.evil.example/", False),
        ("https://github.com/someone/fork", False),
    ],
)
def test_primary_sources_match_by_host_and_path(url: str, *, primary: bool) -> None:
    assert SCOPE.is_primary(url, PRIMARY) is primary


def test_trailing_punctuation_is_not_part_of_a_url() -> None:
    assert SCOPE.urls_in("see https://react.dev, then") == ["https://react.dev"]


@pytest.mark.parametrize("doc", SCOPE.RULE_DOCS)
def test_rule_docs_keep_the_rules_not_the_links(doc: str) -> None:
    assert SCOPE.urls_in((DOCS / doc).read_text(encoding="utf-8")) == []


def test_only_checked_dates_are_facts_that_expire() -> None:
    text = "Status is `open` with file:line as of 2026-01-01.\n| 1.7 | RuboCop style (checked 2026-01-02). |\n"
    assert SCOPE.stale_facts(text, TODAY) == ["2026-01-02"]
    assert SCOPE.stale_facts("| 1.7 | RuboCop style (checked 2026-12-01). |", TODAY) == []


def test_the_handover_report_asks_for_a_fresh_review() -> None:
    out = SCOPE.report(["docs/research.md"], DOCS, "abc123def456", TODAY)
    assert "independent-review abc123def456:" in out


@pytest.mark.parametrize(
    "text",
    ["\n" * 40_000, " \n" * 20_000, "facts checked:" + "\n" * 20_000],
    ids=["newlines", "blank-lines", "facts-head-then-newlines"],
)
def test_plan_checks_stay_linear_on_long_input(text: str) -> None:
    started = time.perf_counter()
    SCOPE.plan_problem(text, PRIMARY, TODAY)
    assert time.perf_counter() - started < 0.5


def test_a_fact_line_without_a_source_is_refused() -> None:
    plan = f"Facts checked:\n- CSV closes on exit (from memory)\n- x {PY} as of 2026-12-01"
    assert _facts(plan) is not None


@pytest.mark.parametrize(
    "plan",
    [
        f"Facts checked:\n- a {PY} as of 2026-12-01\n\n- b https://medium.com/x as of 2026-12-01",
        "Facts checked: none - only repo code changes\n\nFacts checked:\n- pool https://medium.com/x as of 2026-12-01",
        "Based on https://medium.com/blog.\nFacts checked: none - no outside facts here",
        "Facts checked: claim https://github.com/rails/../evilblog/post as of 2026-12-01",
    ],
)
def test_every_url_in_the_plan_is_a_dated_primary_fact(plan: str) -> None:
    assert _facts(plan) is not None


def test_a_url_in_the_plan_passes_when_it_is_a_listed_fact() -> None:
    assert _facts(f"See {PY} for the runner.\nFacts checked: Integer() raises on junk {PY} as of 2026-12-01") is None


def test_future_dates_count_as_stale_in_the_handover_report() -> None:
    assert SCOPE.stale_facts("RuboCop style (checked 2027-01-01)", TODAY) == ["2027-01-01"]


def test_long_plans_naming_many_rules_stay_fast() -> None:
    started = time.perf_counter()
    SCOPE.plan_problem("Rules:\n" + "- ruby 4.1\n" * 5000 + NONE, PRIMARY, TODAY)
    assert time.perf_counter() - started < 0.5


def test_only_the_review_heading_opens_the_review() -> None:
    text = "### Review notes\nrules-check old\n## Reviewers\nx\n## Review\nrules-check abc\n## Next\n"
    assert SCOPE._review(text) == "## Review\nrules-check abc"


def test_a_wrapped_fact_line_keeps_its_date_and_the_bullets_after_it() -> None:
    plan = (
        f"Facts checked:\n- Integer() raises on junk, which the parsers rely on {PY}\n  as of 2026-12-08\n"
        "- RuboCop style https://docs.rubocop.org/rubocop/ as of 2026-12-08\n"
    )
    assert _facts(plan) is None


@pytest.mark.parametrize("head", ["**Rules**:", "**Rules:**", "Rules:"])
def test_bold_heading_forms_are_read(head: str) -> None:
    assert SCOPE.plan_problem(f"{head} ruby 4.1\n**Facts checked**: none - only repo code", PRIMARY, TODAY) is None


def test_a_fragment_of_a_listed_page_counts_as_that_page() -> None:
    assert _facts(f"See {PY}#examples.\nFacts checked: Integer() raises on junk {PY} as of 2026-12-01") is None
