import logging
import shutil
from dataclasses import dataclass
from pathlib import Path

from delta.tables import DeltaTable
from pyspark.sql import DataFrame, SparkSession
from pyspark.sql import functions as F
from pyspark.sql import types as T

from handoff.batch import AMOUNT, Batch, checksum

log = logging.getLogger("handoff")

SILVER = T.StructType(
    [
        T.StructField("source_id", T.LongType(), nullable=False),
        T.StructField("external_id", T.StringType(), nullable=False),
        T.StructField("customer_key", T.StringType(), nullable=False),
        T.StructField("ordered_on", T.DateType(), nullable=False),
        T.StructField("amount", AMOUNT, nullable=False),
        T.StructField("currency", T.StringType(), nullable=False),
        T.StructField("digest", T.StringType(), nullable=False),
        T.StructField("import_id", T.LongType(), nullable=False),
        T.StructField("line", T.IntegerType(), nullable=False),
        T.StructField("applied_seq", T.LongType(), nullable=False),
    ]
)
LOG = T.StructType(
    [
        T.StructField("import_id", T.LongType(), nullable=False),
        T.StructField("source_id", T.LongType(), nullable=False),
        T.StructField("checksum", T.StringType(), nullable=False),
        T.StructField("rows", T.LongType(), nullable=False),
        T.StructField("inserted", T.LongType(), nullable=False),
        T.StructField("updated", T.LongType(), nullable=False),
        T.StructField("table_version", T.LongType(), nullable=False),
    ]
)


class ConflictError(Exception):
    pass


class MismatchError(Exception):
    pass


@dataclass(frozen=True)
class Lake:
    root: Path

    @property
    def exports(self) -> Path:
        return self.root / "exports"

    @property
    def orders(self) -> str:
        return str(self.root / "silver" / "orders")

    @property
    def handoff_log(self) -> str:
        return str(self.root / "silver" / "handoff_log")

    @property
    def quarantine(self) -> Path:
        return self.root / "quarantine"


@dataclass(frozen=True)
class Outcome:
    import_id: int
    status: str
    inserted: int = 0
    updated: int = 0


def ensure_tables(spark: SparkSession, lake: Lake) -> None:
    for path, schema in ((lake.orders, SILVER), (lake.handoff_log, LOG)):
        DeltaTable.createIfNotExists(spark).location(path).addColumns(schema).execute()


def previous(spark: SparkSession, lake: Lake, import_id: int) -> str | None:
    found = spark.read.format("delta").load(lake.handoff_log).filter(F.col("import_id") == import_id).first()
    return None if found is None else str(found["checksum"])


def merge(spark: SparkSession, lake: Lake, rows: DataFrame) -> tuple[int, int, int]:
    table = DeltaTable.forPath(spark, lake.orders)
    (
        table.alias("t")
        .merge(rows.alias("s"), "t.source_id = s.source_id AND t.external_id = s.external_id")
        .whenMatchedUpdateAll(condition="s.applied_seq > t.applied_seq")
        .whenNotMatchedInsertAll()
        .execute()
    )
    last = table.history(1).select("version", "operation", "operationMetrics").first()
    if last is None or last["operation"] != "MERGE":
        return 0, 0, -1
    metrics = last["operationMetrics"]
    return (
        int(metrics.get("numTargetRowsInserted", 0)),
        int(metrics.get("numTargetRowsUpdated", 0)),
        int(last["version"]),
    )


def mismatches(spark: SparkSession, lake: Lake, rows: DataFrame) -> int:
    stored = (
        spark.read.format("delta")
        .load(lake.orders)
        .select(
            "source_id", "external_id", F.col("digest").alias("t_digest"), F.col("applied_seq").alias("t_applied_seq")
        )
    )
    joined = rows.join(stored, ["source_id", "external_id"], "left")
    newer = F.col("t_applied_seq") > F.col("applied_seq")
    same = (F.col("t_applied_seq") == F.col("applied_seq")) & (F.col("t_digest") == F.col("digest"))
    return joined.filter(F.col("t_digest").isNull() | ~(newer | same)).count()


def apply(spark: SparkSession, lake: Lake, batch: Batch) -> Outcome:
    ensure_tables(spark, lake)
    seen = previous(spark, lake, batch.import_id)
    if seen is not None:
        if seen != batch.checksum:
            msg = f"import {batch.import_id} was loaded before with another checksum"
            raise ConflictError(msg)
        return Outcome(batch.import_id, "skipped")
    inserted, updated, version = merge(spark, lake, batch.rows)
    wrong = mismatches(spark, lake, batch.rows)
    if wrong:
        msg = f"{wrong} rows of import {batch.import_id} are not in the lake as exported"
        raise MismatchError(msg)
    record(spark, lake, batch, inserted, updated, version)
    return Outcome(batch.import_id, "merged", inserted, updated)


def record(spark: SparkSession, lake: Lake, batch: Batch, inserted: int, updated: int, version: int) -> None:
    row = (
        batch.import_id,
        int(str(batch.manifest["source_id"])),
        batch.checksum,
        int(str(batch.manifest["rows"])),
        inserted,
        updated,
        version,
    )
    spark.createDataFrame([row], LOG).write.format("delta").mode("append").save(lake.handoff_log)


def quarantine(lake: Lake, manifest_path: Path, reason: str) -> Path:
    target = lake.quarantine / manifest_path.name.removesuffix(".manifest.json")
    target.mkdir(parents=True, exist_ok=True)
    data = manifest_path.with_name(manifest_path.name.replace(".manifest.json", ".ndjson.gz"))
    for path in (manifest_path, data):
        if path.exists():
            shutil.move(path, target / path.name)
    (target / "reason.txt").write_text(reason + "\n", encoding="utf-8")
    log.error("handoff.quarantined", extra={"batch": manifest_path.name, "reason": reason})
    return target


def source_checksum(spark: SparkSession, lake: Lake, source_id: int) -> tuple[int, int]:
    return checksum(spark.read.format("delta").load(lake.orders).filter(F.col("source_id") == source_id))
