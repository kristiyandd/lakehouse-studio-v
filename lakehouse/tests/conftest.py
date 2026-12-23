import gzip
import hashlib
import json
from collections.abc import Iterator
from pathlib import Path

import pytest
from handoff.merge import Lake
from handoff.session import spark as make_spark
from pyspark.sql import SparkSession

SEPARATOR = "\u001f"


def row_hash(external_id: str, digest: str) -> int:
    return int(hashlib.sha256(f"{external_id}{SEPARATOR}{digest}".encode()).hexdigest()[:15], 16)


def order(external_id: str, amount: str = "10.0000", digest: str | None = None, **extra: object) -> dict[str, object]:
    return {
        "source_id": 1,
        "external_id": external_id,
        "customer_key": "k" * 64,
        "ordered_on": "2026-01-02",
        "amount": amount,
        "currency": "EUR",
        "digest": digest or hashlib.sha256(f"{external_id}{amount}".encode()).hexdigest(),
        "import_id": 0,
        "line": 2,
        "applied_seq": 0,
        **extra,
    }


def write_batch(
    lake: Lake, import_id: int, applied_seq: int, rows: list[dict[str, object]], **manifest_overrides: object
) -> Path:
    lake.exports.mkdir(parents=True, exist_ok=True)
    stamped = [{**row, "import_id": import_id, "applied_seq": applied_seq} for row in rows]
    data = lake.exports / f"import-{import_id}.ndjson.gz"
    with gzip.open(data, "wt", encoding="utf-8") as handle:
        handle.writelines(json.dumps(row, ensure_ascii=False) + "\n" for row in stamped)
    manifest = {
        "schema_version": 1,
        "import_id": import_id,
        "source_id": 1,
        "applied_seq": applied_seq,
        "rows": len(rows),
        "checksum": str(sum(row_hash(str(r["external_id"]), str(r["digest"])) for r in stamped)),
        "created": len(rows),
        "updated": 0,
        "data": data.name,
        "data_sha256": hashlib.sha256(data.read_bytes()).hexdigest(),
        "reconciled": True,
        **manifest_overrides,
    }
    path = lake.exports / f"import-{import_id}.manifest.json"
    path.write_text(json.dumps(manifest), encoding="utf-8")
    return path


@pytest.fixture(scope="session")
def spark() -> Iterator[SparkSession]:
    session = make_spark()
    yield session
    session.stop()


@pytest.fixture
def lake(tmp_path: Path) -> Lake:
    return Lake(tmp_path / "lake")
