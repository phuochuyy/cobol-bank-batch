#!/usr/bin/env bash
# Unit tests with COBOL Check (tests/unit/), and proof that they can fail.
set -euo pipefail
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
T="$ROOT/work/test-unit"
mkdir -p "$T"
status=0

for pgm in VALIDTXN INTCALC; do
  if "$ROOT/scripts/unit-test.sh" "$pgm" > "$T/$pgm.log" 2>&1; then
    echo "PASS unit: $pgm, $(sed -nE 's/^ *([0-9]+) PASSED.*/\1 checks/p' "$T/$pgm.log")"
  else
    echo "FAIL unit: $pgm"; cat "$T/$pgm.log"; status=1
  fi
done

# broken NAME PROGRAM FILE SED_SCRIPT WANTED_LINE: a broken copy of the program
# must fail, and for the expected reason
broken() {
  local rc=0
  sed "$4" "$ROOT/$3" > "$T/broken.cbl"
  if cmp -s "$ROOT/$3" "$T/broken.cbl"; then echo "FAIL unit: $1: nothing was changed"; status=1; return; fi
  SOURCE="$T/broken.cbl" "$ROOT/scripts/unit-test.sh" "$2" > "$T/broken.log" 2>&1 || rc=$?
  if (( rc != 0 )) && grep -q "$5" "$T/broken.log"; then
    echo "PASS unit: $1 is detected"
  else
    echo "FAIL unit: $1 is not detected, RC=$rc"; cat "$T/broken.log"; status=1
  fi
}
broken "ordinary rounding" INTCALC src/intcalc.cbl \
  's/WS-REMAINDER > 182.5/WS-REMAINDER >= 182.5/' 'FAIL: .*Exactly 0.025'
broken "interest for frozen accounts" INTCALC src/intcalc.cbl \
  's/ACCT-SAVINGS AND ACCT-ACTIVE/ACCT-SAVINGS/' 'FAIL: .*VERIFY'
broken "a rule in the wrong order" VALIDTXN src/sub/validtxn.cbl \
  's/WHEN NOT TXN-TYPE-VALID/WHEN NOT TXN-TYPE-VALID AND VALID-ACCT-EXISTS/' 'FAIL: .*lowest code wins'
# Without this check, a run that stops early would look like a success
broken "a GOBACK that ends the tests early" VALIDTXN src/sub/validtxn.cbl \
  's/END-EVALUATE\./END-EVALUATE GOBACK./' 'of 19 checks were executed'
exit $status
