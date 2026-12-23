import hashlib
import json
from dataclasses import dataclass
from pathlib import Path
from typing import NoReturn

from pyspark.sql import Column, DataFrame, SparkSession
from pyspark.sql import functions as F
from pyspark.sql import types as T

SCHEMA_VERSION = 1
SEPARATOR = "\u001f"
FIELDS = (
    "source_id",
    "external_id",
    "customer_key",
    "ordered_on",
    "amount",
    "currency",
    "digest",
    "import_id",
    "line",
    "applied_seq",
)
MANIFEST_KEYS = frozenset(
    {
        "schema_version",
        "import_id",
        "source_id",
        "applied_seq",
        "rows",
        "checksum",
        "created",
        "updated",
        "data",
        "data_sha256",
        "reconciled",
    }
)
RAW = T.StructType(
    [
        T.StructField("source_id", T.LongType()),
        T.StructField("external_id", T.StringType()),
        T.StructField("customer_key", T.StringType()),
        T.StructField("ordered_on", T.StringType()),
        T.StructField("amount", T.StringType()),
        T.StructField("currency", T.StringType()),
        T.StructField("digest", T.StringType()),
        T.StructField("import_id", T.LongType()),
        T.StructField("line", T.IntegerType()),
        T.StructField("applied_seq", T.LongType()),
    ]
)
AMOUNT = T.DecimalType(15, 4)


class InvalidBatchError(Exception):
    pass


def refuse(message: str) -> NoReturn:
    raise InvalidBatchError(message)


@dataclass(frozen=True)
class Batch:
    manifest_path: Path
    manifest: dict[str, object]
    rows: DataFrame

    @property
    def import_id(self) -> int:
        return int(str(self.manifest["import_id"]))

    @property
    def checksum(self) -> str:
        return str(self.manifest["checksum"])


def row_hash(external_id: Column, digest: Column) -> Column:
    hexed = F.sha2(F.concat_ws(SEPARATOR, external_id, digest), 256)
    return F.conv(F.substring(hexed, 1, 15), 16, 10).cast(T.DecimalType(38, 0))


def checksum(rows: DataFrame) -> tuple[int, int]:
    found = rows.agg(F.count(F.lit(1)).alias("n"), F.sum(row_hash(F.col("external_id"), F.col("digest"))).alias("s"))
    total = found.first()
    if total is None:
        return 0, 0
    return int(total["n"]), int(total["s"] or 0)


def read_manifest(path: Path) -> dict[str, object]:
    try:
        manifest = json.loads(path.read_text(encoding="utf-8"))
    except (OSError, ValueError) as error:
        msg = f"manifest unreadable: {error}"
        raise InvalidBatchError(msg) from error
    missing = MANIFEST_KEYS - manifest.keys()
    if missing:
        refuse(f"manifest lacks {sorted(missing)}")
    if manifest["schema_version"] != SCHEMA_VERSION:
        refuse(f"schema_version {manifest['schema_version']} is not {SCHEMA_VERSION}")
    return manifest


def file_sha256(path: Path) -> str:
    digest = hashlib.sha256()
    with path.open("rb") as handle:
        for chunk in iter(lambda: handle.read(1 << 20), b""):
            digest.update(chunk)
    return digest.hexdigest()


def parse(spark: SparkSession, data: Path) -> DataFrame:
    expected = F.array_sort(F.array(*[F.lit(name) for name in FIELDS]))
    parsed = spark.read.text(str(data)).select(
        F.from_json(F.col("value"), RAW).alias("r"),
        (F.array_sort(F.json_object_keys(F.col("value"))) == expected).alias("keys_ok"),
    )
    typed = {"ordered_on": T.DateType(), "amount": AMOUNT}
    return parsed.select(
        "keys_ok",
        *[
            F.col(f"r.{name}").try_cast(typed[name]).alias(name) if name in typed else F.col(f"r.{name}")
            for name in FIELDS
        ],
        F.col("r.ordered_on").alias("ordered_on_text"),
        F.col("r.amount").alias("amount_text"),
    )


def bad_lines() -> Column:
    exact = (F.date_format("ordered_on", "yyyy-MM-dd") == F.col("ordered_on_text")) & (
        F.col("amount").cast("string") == F.col("amount_text")
    )
    present = F.lit(True)
    for name in FIELDS:
        present = present & F.col(name).isNotNull()
    return ~(F.coalesce(F.col("keys_ok"), F.lit(False)) & present & F.coalesce(exact, F.lit(False)))


def load(spark: SparkSession, manifest_path: Path) -> Batch:
    manifest = read_manifest(manifest_path)
    data = manifest_path.parent / str(manifest["data"])
    if not data.is_file():
        refuse(f"data file {data.name} is missing")
    if file_sha256(data) != manifest["data_sha256"]:
        refuse("data file does not match its sha256")
    parsed = parse(spark, data).localCheckpoint(eager=True)
    rows = parsed.select(*FIELDS)
    check(manifest, parsed, rows)
    return Batch(manifest_path, manifest, rows)


def check(manifest: dict[str, object], parsed: DataFrame, rows: DataFrame) -> None:
    bad = parsed.filter(bad_lines()).count()
    if bad:
        refuse(f"{bad} lines do not match the schema")
    count, total = checksum(rows)
    if count != manifest["rows"]:
        refuse(f"{count} rows, manifest says {manifest['rows']}")
    if str(total) != str(manifest["checksum"]):
        refuse("row checksum differs from the manifest")
    foreign = rows.filter(
        (F.col("import_id") != F.lit(manifest["import_id"]))
        | (F.col("source_id") != F.lit(manifest["source_id"]))
        | (F.col("applied_seq") != F.lit(manifest["applied_seq"]))
    ).count()
    if foreign:
        refuse(f"{foreign} rows belong to another import, source or apply time")
    repeated = rows.groupBy("source_id", "external_id").count().filter("count > 1").count()
    if repeated:
        refuse(f"{repeated} order ids appear more than once")
