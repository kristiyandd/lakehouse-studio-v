import subprocess
import sys
from pathlib import Path

import pytest

ROOT = Path(__file__).resolve().parents[2]
SCRIPT = ROOT / "scripts" / "check_file_length.py"


def _run(*paths: Path) -> subprocess.CompletedProcess[str]:
    return subprocess.run([sys.executable, str(SCRIPT), *map(str, paths)], capture_output=True, text=True, check=False)


def test_flags_file_over_limit(tmp_path: Path) -> None:
    long_file = tmp_path / "long.rb"
    long_file.write_text("x = 1\n" * 401, encoding="utf-8")
    result = _run(long_file)
    assert result.returncode == 1
    assert "long.rb" in result.stdout


def test_passes_short_file(tmp_path: Path) -> None:
    short_file = tmp_path / "short.rb"
    short_file.write_text("x = 1\n" * 400, encoding="utf-8")
    assert _run(short_file).returncode == 0


@pytest.mark.parametrize(
    "relative",
    [
        "api/db/schema.rb",
        "api/db/queue_schema.rb",
        "api/db/structure.sql",
        "api/sorbet/rbi/gems/rails@8.1.4.rbi",
        "web/src/generated/schema.d.ts",
        "api/Gemfile.lock",
        "web/package-lock.json",
        "web/test-results/orders/trace.txt",
        "web/playwright-report/index.html",
        "web/blob-report/report.jsonl",
    ],
)
def test_generated_files_are_not_counted(tmp_path: Path, relative: str) -> None:
    generated = tmp_path / relative
    generated.parent.mkdir(parents=True, exist_ok=True)
    generated.write_text("x\n" * 5000, encoding="utf-8")
    assert _run(generated).returncode == 0


def test_a_hand_written_file_beside_the_schema_is_counted(tmp_path: Path) -> None:
    seeds = tmp_path / "api" / "db" / "seeds.rb"
    seeds.parent.mkdir(parents=True)
    seeds.write_text("x\n" * 401, encoding="utf-8")
    assert _run(seeds).returncode == 1
