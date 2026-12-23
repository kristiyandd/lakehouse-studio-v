#!/usr/bin/env bash
set -euo pipefail
cd "$(dirname "$0")/.."
export MSYS_NO_PATHCONV=1

seconds() { "${PYTHON:-python}" -c 'import time; print(time.time())'; }
elapsed() { "${PYTHON:-python}" -c "print(f'{$(seconds) - $1:.1f}s')"; }

start=$(seconds)
docker compose exec -T api bin/rails lake:export
echo "export $(elapsed "$start")"

start=$(seconds)
status=0
docker compose --profile lakehouse run --rm lakehouse python -m handoff run /lake 2>"${LOG:-/dev/null}" || status=$?
echo "spark merge $(elapsed "$start") exit=$status"

sources=$(docker compose exec -T api bin/rails lake:sources)
for source in $sources; do
  app=$(docker compose exec -T api bin/rails "lake:checksum[$source]")
  lake=$(docker compose --profile lakehouse run --rm lakehouse python -m handoff checksum /lake "$source" 2>/dev/null)
  if "${PYTHON:-python}" -c 'import json, sys; sys.exit(json.loads(sys.argv[1]) != json.loads(sys.argv[2]))' "$app" "$lake"; then
    echo "source $source match $app"
  else
    echo "source $source MISMATCH app=$app lake=$lake"
    status=1
  fi
done
exit "$status"
