#!/usr/bin/env bash
# Run all tests: the tests/test-*.sh scripts, then a regression test that runs
# the full job on the sample data and compares its outputs with the golden
# files in tests/expected/ (added from milestone M5 on, see docs/PLAN.md).
set -euo pipefail
ROOT="$(cd "$(dirname "$0")/.." && pwd)"

# Max RC of the job on the sample data. Becomes 4 in M2, when TXNVALID
# starts rejecting the deliberately bad transactions.
EXPECTED_RC=0

status=0
for script in "$ROOT"/tests/test-*.sh; do
  echo "### $(basename "$script")"
  "$script" || status=1
done

echo "### full job"
export WORK_DIR="$ROOT/work/test"
rm -rf "${WORK_DIR:?}"
rc=0
"$ROOT/scripts/run-eod.sh" 20261214 || rc=$?
if (( rc == EXPECTED_RC )); then
  echo "PASS job max RC=$rc"
else
  echo "FAIL job max RC=$rc, expected $EXPECTED_RC"; status=1
fi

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
