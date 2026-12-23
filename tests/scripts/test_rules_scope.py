import importlib.util
import re
import subprocess
import sys
from pathlib import Path
from types import ModuleType

import pytest

ROOT = Path(__file__).resolve().parents[2]
SCRIPT = ROOT / "scripts" / "rules_scope.py"


def _run(*files: str) -> str:
    done = subprocess.run([sys.executable, str(SCRIPT), *files], capture_output=True, text=True, check=True)
    return done.stdout


def _module() -> ModuleType:
    spec = importlib.util.spec_from_file_location("rules_scope", SCRIPT)
    assert spec is not None
    assert spec.loader is not None
    module = importlib.util.module_from_spec(spec)
    spec.loader.exec_module(module)
    return module


SCOPE = _module()


@pytest.mark.parametrize(
    ("path", "docs"),
    [
        ("api/app/services/pricing/order_total.rb", {"ruby.md"}),
        ("api/app/models/order.rb", {"ruby.md", "database.md", "pii.md"}),
        ("api/packs/orders/app/models/order.rb", {"ruby.md", "database.md", "pii.md"}),
        ("api/db/migrate/20261222120000_add_note.rb", {"ruby.md", "database.md", "pii.md"}),
        ("api/packs/orders/app/imports/orders_csv.rb", {"ruby.md", "data-quality.md"}),
        ("api/app/parsers/wind_parser.rb", {"ruby.md", "data-quality.md"}),
        ("api/app/controllers/orders_controller.rb", {"ruby.md", "api.md", "pii.md"}),
        ("api/config/routes.rb", {"ruby.md", "api.md", "pii.md"}),
        ("api/app/jobs/order_digest_job.rb", {"ruby.md", "database.md", "performance.md"}),
        ("api/config/initializers/filter_parameter_logging.rb", {"ruby.md", "pii.md"}),
        ("api/app/serializers/order_serializer.rb", {"ruby.md", "api.md", "pii.md"}),
        ("api/Gemfile", {"ruby.md"}),
        ("api/packs/orders/package.yml", {"ruby.md"}),
        ("web/src/orders.tsx", {"web.md"}),
        ("web/src/generated/schema.d.ts", {"web.md", "api.md"}),
        ("web/e2e/orders.spec.ts", {"web.md"}),
        ("web/vite.config.ts", {"web.md", "performance.md"}),
        ("docs/ruby.md", {"ruby.md", "research.md"}),
        ("api/packs/orders/app/policies/order_policy.rb", {"ruby.md", "api.md"}),
        ("api/packs/orders/app/contracts/order_contract.rb", {"ruby.md", "data-quality.md"}),
        ("api/spec/requests/orders_spec.rb", {"ruby.md", "api.md"}),
        ("api/spec/factories/users.rb", {"ruby.md", "pii.md"}),
        ("api/db/seeds.rb", {"ruby.md", "database.md", "pii.md"}),
        ("api/config/recurring.yml", {"performance.md"}),
        ("api/sorbet/config", {"ruby.md"}),
    ],
)
def test_scopes_map_paths_to_their_docs(path: str, docs: set[str]) -> None:
    assert set(SCOPE.docs_for(path)) == docs


def _rule_globs() -> list[tuple[str, str, str]]:
    found = []
    for rule in sorted((ROOT / ".claude" / "rules").glob("*.md")):
        text = rule.read_text(encoding="utf-8")
        head, body = text.split("---", 2)[1:]
        doc = re.search(r"^# (\S+\.md) checklist", body, re.MULTILINE)
        assert doc is not None, rule.name
        globs = re.findall(r'^\s+- "([^"]+)"', head, re.MULTILINE)
        found += [(rule.name, glob, doc.group(1)) for glob in globs]
    return found


RULE_GLOBS = _rule_globs()


@pytest.mark.parametrize(("rule", "glob", "doc"), RULE_GLOBS, ids=[f"{r}:{g}" for r, g, _ in RULE_GLOBS])
def test_every_path_rule_loads_the_same_doc_the_scope_check_names(rule: str, glob: str, doc: str) -> None:
    sample = glob.replace("**", "x").replace("*", "x")
    assert doc in SCOPE.docs_for(sample), (rule, sample)


def test_every_rules_file_has_paths() -> None:
    assert {rule for rule, _, _ in RULE_GLOBS} == {path.name for path in (ROOT / ".claude" / "rules").glob("*.md")}


def test_an_optional_doc_binds_only_once_it_exists(tmp_path: Path, monkeypatch: pytest.MonkeyPatch) -> None:
    monkeypatch.setattr(SCOPE, "DOCS", tmp_path)
    assert "e2e.md" not in SCOPE.docs_for("web/e2e/orders.spec.ts")
    (tmp_path / "e2e.md").write_text("# e2e\n", encoding="utf-8")
    assert "e2e.md" in SCOPE.docs_for("web/e2e/orders.spec.ts")


def test_a_web_change_reads_only_the_web_checklist() -> None:
    out = _run("web/src/orders.ts")
    assert "- web.md: 1 files" in out
    assert "## web.md" in out
    assert "ruby.md" not in out


def test_a_model_change_reads_ruby_database_and_pii_checklists_only() -> None:
    out = _run("api/app/models/order.rb")
    for doc in ("database.md", "ruby.md", "pii.md"):
        assert f"- {doc}: 1 files" in out
    assert "## Primary sources" not in out
    assert "| 1.1 |" not in out


def test_a_rule_doc_change_matches_its_own_doc() -> None:
    assert "- api.md: 1 files" in _run("docs/api.md")


def test_an_unmatched_file_is_named() -> None:
    assert "no doc (state why in the report): README.md" in _run("README.md")


def test_the_share_read_is_reported_and_no_digest_for_explicit_files() -> None:
    out = _run("api/app/services/pricing/order_total.rb")
    assert "rules-scope: checklists ~" in out
    assert "rules-check " not in out


def test_a_large_change_over_several_docs_asks_for_parallel_review() -> None:
    files = [f"api/app/models/m{i}.rb" for i in range(15)] + [f"web/src/f{i}.ts" for i in range(10)]
    assert "review each doc in its own subagent" in _run(*files)


def test_every_rule_doc_has_a_checklist_and_a_scope() -> None:
    docs = sorted(p.name for p in (ROOT / "docs").glob("*.md") if "## Checklist for a plan" in p.read_text("utf-8"))
    out = _run(*(f"docs/{name}" for name in docs))
    assert all(f"- {name}: 1 files" in out for name in docs if name != "research.md")
    assert f"- research.md: {len(docs)} files" in out
    assert out.count("## Checklist") == len(docs)
    assert set(docs) <= set(SCOPE.RULE_DOCS)


def test_a_ruby_change_points_at_the_examples() -> None:
    out = _run("api/app/services/pricing/order_total.rb")
    assert "Avoid/use pairs by rule number: docs/ruby-examples.md" in out
    assert "examples" not in _run("web/src/orders.ts")


def test_an_edit_gets_each_doc_once_per_session() -> None:
    shown, text = SCOPE.context("api/app/models/order.rb", set(), ROOT / "docs")
    assert set(shown) == {"database.md", "ruby.md", "pii.md"}
    assert "## database.md" in text
    assert SCOPE.context("api/app/models/item.rb", set(shown), ROOT / "docs") == ([], "")


NO_FACTS = "\nFacts checked: none - only repo code is read"
DIGEST = "abc123def456"
REVIEWED = f"independent-review {DIGEST}: subagent, 2 findings, 2 fixed\n"


def test_a_plan_must_name_a_rule_or_say_why_none_applies() -> None:
    assert SCOPE.plan_problem("Fix the parser; keeps ruby 4.1." + NO_FACTS) is not None
    assert SCOPE.plan_problem("Fix the parser.\nRules: ruby 4.1, data-quality 2.1" + NO_FACTS) is None
    assert SCOPE.plan_problem("Rules: pii 3.6, database 6b.1, decisions D2" + NO_FACTS) is None
    assert SCOPE.plan_problem("Rules: decisions D99" + NO_FACTS) is not None
    assert SCOPE.plan_problem("Rules: none - only a typo in the README" + NO_FACTS) is None
    assert SCOPE.plan_problem("Rules: none xxxxxxxxxxxx" + NO_FACTS) is not None


def test_the_report_needs_the_digest_a_fresh_review_and_one_counted_line_per_doc() -> None:
    files = ["web/src/orders.ts"]
    docs = ROOT / "docs"
    lines = SCOPE.checklist_lines(docs / "web.md")
    complete = f"## Review\n- web.md ({lines} lines): all pass\n{REVIEWED}rules-check {DIGEST}\n"
    assert SCOPE.report_problems(complete, files, DIGEST, docs) == []
    missing = SCOPE.report_problems(f"## Review\n{REVIEWED}rules-check {DIGEST}\n", files, DIGEST, docs)
    assert missing == [f"no `- web.md ({lines} lines): <verdicts that were not pass>` line"]
    unreviewed = SCOPE.report_problems(complete.replace(REVIEWED, ""), files, DIGEST, docs)
    assert [problem.split(":")[0] for problem in unreviewed] == [f"no `independent-review {DIGEST}"]
    assert len(SCOPE.report_problems(complete, files, "000000000000", docs)) == 3


def test_lines_of_an_older_report_do_not_count_for_the_staged_digest() -> None:
    files = ["web/src/orders.ts"]
    docs = ROOT / "docs"
    lines = SCOPE.checklist_lines(docs / "web.md")
    older = f"## Review\n- web.md ({lines} lines): all pass\nrules-check 000000000000\n"
    problems = SCOPE.report_problems(f"{older}{REVIEWED}rules-check {DIGEST}\n", files, DIGEST, docs)
    assert problems == [f"no `- web.md ({lines} lines): <verdicts that were not pass>` line"]
