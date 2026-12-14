#!/usr/bin/env bash
# Regression test: run the full job on the sample data and compare outputs
# with the golden files in tests/expected/. Golden files are added from
# milestone M5 on (see docs/PLAN.md); until then this only checks the job runs.
set -euo pipefail
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
export WORK_DIR="$ROOT/work/test"
rm -rf "$WORK_DIR"

"$ROOT/scripts/run-eod.sh" 20261214

status=0
for expected in "$ROOT"/tests/expected/*; do
  [[ -e $expected ]] || continue
  name=$(basename "$expected")
  if diff -u "$expected" "$WORK_DIR/$name"; then
    echo "PASS $name"
  else
    echo "FAIL $name"; status=1
  fi
done
exit $status
