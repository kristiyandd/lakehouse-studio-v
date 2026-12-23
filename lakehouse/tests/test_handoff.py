import json
from decimal import Decimal

import pytest
from handoff.__main__ import run
from handoff.batch import InvalidBatchError, load
from handoff.batch import row_hash as row_hash_column
from handoff.merge import ConflictError, MismatchError, apply, ensure_tables, merge, source_checksum
from pyspark.sql import functions as F

from tests.conftest import order, row_hash, write_batch


def stored(spark, lake) -> dict[str, tuple[str, str]]:
    rows = spark.read.format("delta").load(lake.orders).collect()
    return {r["external_id"]: (str(r["amount"]), r["digest"]) for r in rows}


def test_merges_a_batch_and_skips_it_when_run_again(spark, lake):
    path = write_batch(lake, 1, 100, [order("E-1"), order("Ж-2", "0.1000")])
    first = apply(spark, lake, load(spark, path))
    again = apply(spark, lake, load(spark, path))

    assert (first.status, first.inserted, again.status) == ("merged", 2, "skipped")
    assert stored(spark, lake)["Ж-2"][0] == "0.1000"


def test_keeps_amounts_exact(spark, lake):
    path = write_batch(lake, 1, 100, [order("A", "0.1000"), order("B", "99999999999.9999"), order("C", "-12.3400")])
    apply(spark, lake, load(spark, path))

    amounts = {r["external_id"]: r["amount"] for r in spark.read.format("delta").load(lake.orders).collect()}
    assert amounts == {"A": Decimal("0.1000"), "B": Decimal("99999999999.9999"), "C": Decimal("-12.3400")}


def test_converges_after_a_crash_between_merge_and_log(spark, lake):
    path = write_batch(lake, 1, 100, [order("E-1"), order("E-2")])
    batch = load(spark, path)
    ensure_tables(spark, lake)
    merge(spark, lake, batch.rows)

    outcome = apply(spark, lake, load(spark, path))
    log_rows = spark.read.format("delta").load(lake.handoff_log).count()
    assert (outcome.status, outcome.inserted, outcome.updated, log_rows) == ("merged", 0, 0, 1)
    assert len(stored(spark, lake)) == 2


def test_a_late_older_batch_does_not_overwrite_a_newer_one(spark, lake):
    first = write_batch(lake, 1, 100, [order("E-1", "1.0000")])
    reverted = write_batch(lake, 3, 300, [order("E-1", "1.0000", digest="a" * 64)])
    late = write_batch(lake, 2, 200, [order("E-1", "2.0000")])
    for path in (first, reverted, late):
        apply(spark, lake, load(spark, path))

    assert stored(spark, lake)["E-1"] == ("1.0000", "a" * 64)


def truncate_data(path):
    data = path.with_name("import-1.ndjson.gz")
    data.write_bytes(data.read_bytes()[:-3] + b"\x00\x00\x00")


def edit_manifest(old, new):
    return lambda path: path.write_text(path.read_text().replace(old, new))


@pytest.mark.parametrize(
    ("change", "reason"),
    [
        (truncate_data, "sha256"),
        (edit_manifest('"rows": 2', '"rows": 3'), "manifest says 3"),
        (edit_manifest('"schema_version": 1', '"schema_version": 2'), "schema_version"),
    ],
)
def test_refuses_a_damaged_batch(spark, lake, change, reason):
    path = write_batch(lake, 1, 100, [order("E-1"), order("E-2")])
    change(path)

    with pytest.raises(InvalidBatchError, match=reason):
        load(spark, path)


@pytest.mark.parametrize(
    ("rows", "reason"),
    [
        ([order("E-1", email="a@b.co")], "do not match the schema"),
        ([order("E-1", "1.5")], "do not match the schema"),
        ([order("E-1", ordered_on="2025-02-29")], "do not match the schema"),
        ([order("E-1"), order("E-1")], "more than once"),
    ],
)
def test_refuses_rows_outside_the_contract(spark, lake, rows, reason):
    path = write_batch(lake, 1, 100, rows)

    with pytest.raises(InvalidBatchError, match=reason):
        load(spark, path)


def test_refuses_rows_that_do_not_add_up_to_the_checksum(spark, lake):
    path = write_batch(lake, 1, 100, [order("E-1")], checksum="1")

    with pytest.raises(InvalidBatchError, match="checksum"):
        load(spark, path)


def test_refuses_a_second_load_of_an_import_with_other_rows(spark, lake):
    apply(spark, lake, load(spark, write_batch(lake, 1, 100, [order("E-1")])))
    changed = write_batch(lake, 1, 100, [order("E-1", "5.0000")])

    with pytest.raises(ConflictError):
        apply(spark, lake, load(spark, changed))


def forget(spark, lake) -> None:
    spark.sql(f"DELETE FROM delta.`{lake.handoff_log}`")


def test_loading_a_batch_again_restores_rows_the_lake_lost(spark, lake):
    path = write_batch(lake, 1, 100, [order("E-1"), order("E-2")])
    apply(spark, lake, load(spark, path))
    spark.sql(f"DELETE FROM delta.`{lake.orders}` WHERE external_id = 'E-2'")
    forget(spark, lake)

    outcome = apply(spark, lake, load(spark, path))
    assert (outcome.inserted, set(stored(spark, lake))) == (1, {"E-1", "E-2"})


def test_reports_a_row_changed_in_the_lake_behind_the_handoff(spark, lake):
    path = write_batch(lake, 1, 100, [order("E-1"), order("E-2")])
    apply(spark, lake, load(spark, path))
    spark.sql(f"UPDATE delta.`{lake.orders}` SET digest = repeat('0', 64) WHERE external_id = 'E-2'")
    forget(spark, lake)

    with pytest.raises(MismatchError, match="1 rows"):
        apply(spark, lake, load(spark, path))


def test_runner_quarantines_a_bad_batch_and_loads_the_rest(spark, lake, capsys):
    write_batch(lake, 1, 100, [order("E-1")])
    bad = write_batch(lake, 2, 200, [order("E-2")])
    bad.write_text(bad.read_text().replace('"rows": 1', '"rows": 9'))

    assert run(lake.root) == 1
    assert (lake.quarantine / "import-2" / "reason.txt").read_text().startswith("1 rows, manifest says 9")
    assert set(stored(spark, lake)) == {"E-1"}
    assert run(lake.root) == 0
    lines = [json.loads(line) for line in capsys.readouterr().out.splitlines()]
    assert [line["status"] for line in lines][:1] == ["merged"]


def test_source_checksum_matches_the_rows(spark, lake):
    rows = [order("E-1"), order("E-2", "3.0000")]
    apply(spark, lake, load(spark, write_batch(lake, 1, 100, rows)))

    assert source_checksum(spark, lake, 1) == (2, sum(row_hash(str(r["external_id"]), str(r["digest"])) for r in rows))
    assert spark.read.format("delta").load(lake.orders).filter(F.col("customer_key").isNull()).count() == 0


def test_hashes_a_row_the_same_way_as_the_app(spark):
    found = spark.createDataFrame([("Ж-ä1", "a" * 64)], "external_id string, digest string")
    value = found.select(row_hash_column(F.col("external_id"), F.col("digest")).alias("h")).first()["h"]

    assert int(value) == row_hash("Ж-ä1", "a" * 64) == 487_027_192_546_277_264
