import json
import logging
import os
import sys
from collections.abc import Iterator
from contextlib import contextmanager
from pathlib import Path

from pyspark.sql import SparkSession

from handoff.batch import InvalidBatchError, load, read_manifest
from handoff.merge import (
    ConflictError,
    Lake,
    MismatchError,
    Outcome,
    apply,
    ensure_tables,
    previous,
    quarantine,
    source_checksum,
)
from handoff.session import spark

log = logging.getLogger("handoff")


@contextmanager
def exclusive(lake: Lake) -> Iterator[None]:
    lake.root.mkdir(parents=True, exist_ok=True)
    lock = lake.root / ".handoff.lock"
    try:
        handle = os.open(lock, os.O_CREAT | os.O_EXCL | os.O_WRONLY)
    except FileExistsError:
        msg = f"another handoff holds {lock}; remove it only if no runner is alive"
        raise SystemExit(msg) from None
    try:
        os.write(handle, str(os.getpid()).encode())
        yield
    finally:
        os.close(handle)
        lock.unlink(missing_ok=True)


def ordered(lake: Lake) -> list[Path]:
    found = []
    for path in lake.exports.glob("*.manifest.json"):
        try:
            found.append((int(str(read_manifest(path)["applied_seq"])), path))
        except InvalidBatchError:
            found.append((0, path))
    return [path for _, path in sorted(found)]


def loaded_before(session: SparkSession, lake: Lake, path: Path) -> bool:
    manifest = read_manifest(path)
    seen = previous(session, lake, int(str(manifest["import_id"])))
    return seen is not None and seen == str(manifest["checksum"])


def run(root: Path) -> int:
    lake = Lake(root)
    session = spark()
    ensure_tables(session, lake)
    failures = 0
    with exclusive(lake):
        for path in ordered(lake):
            try:
                if loaded_before(session, lake, path):
                    continue
                outcome = apply(session, lake, load(session, path))
            except (InvalidBatchError, ConflictError) as error:
                quarantine(lake, path, str(error))
                outcome, failures = Outcome(0, f"quarantined: {error}"), failures + 1
            except MismatchError as error:
                log.exception("handoff.mismatch", extra={"batch": path.name})
                outcome, failures = Outcome(0, f"mismatch: {error}"), failures + 1
            sys.stdout.write(json.dumps({"batch": path.name, **outcome.__dict__}) + "\n")
    return 1 if failures else 0


def main(argv: list[str]) -> int:
    logging.basicConfig(level=logging.INFO, format="%(asctime)s %(levelname)s %(message)s")
    match argv:
        case ["run", root]:
            return run(Path(root))
        case ["checksum", root, source_id]:
            rows, total = source_checksum(spark(), Lake(Path(root)), int(source_id))
            sys.stdout.write(json.dumps({"rows": rows, "checksum": str(total)}) + "\n")
            return 0
    sys.stderr.write("usage: python -m handoff run LAKE | checksum LAKE SOURCE_ID\n")
    return 2


if __name__ == "__main__":
    raise SystemExit(main(sys.argv[1:]))
