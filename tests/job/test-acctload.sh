#!/usr/bin/env bash
# ACCTLOAD: load a file, dump the master with ACCTDUMP, compare the two.
set -euo pipefail
ROOT="$(cd "$(dirname "$0")/../.." && pwd)"
T="$ROOT/work/test-acctload"
mkdir -p "$T"
status=0

# check NAME EXPECTED_RC INPUT EXPECTED_DUMP [EXPECTED_MESSAGE]
check() {
  local name=$1 want_rc=$2 input=$3 want_dump=$4 message=${5:-} rc=0 ok=yes
  export DD_ACCTIN="$input" DD_ACCTMAST="$T/$name.mast" DD_ACCTOUT="$T/$name.dump"
  "$ROOT/bin/acctload" 20261214 >"$T/$name.log" 2>&1 || rc=$?
  (( rc == want_rc )) || { echo "RC=$rc, expected $want_rc"; ok=no; }
  if [[ -n $want_dump ]]; then
    "$ROOT/bin/acctdump" >>"$T/$name.log" 2>&1 || { echo "dump failed"; ok=no; }
    diff "$want_dump" "$DD_ACCTOUT" || ok=no
  fi
  if [[ -n $message ]] && ! grep -q -- "$message" "$T/$name.log"; then
    echo "message not found: $message"; ok=no
  fi
  if [[ $ok == yes ]]; then
    echo "PASS acctload $name"
  else
    cat "$T/$name.log"; echo "FAIL acctload $name"; status=1
  fi
}

SAMPLE="$ROOT/data/accounts.txt"
: > "$T/none"
[[ $(wc -l < "$SAMPLE") -eq 20 ]] || { echo "FAIL sample should have 20 accounts"; status=1; }

check sample 0 "$SAMPLE" "$SAMPLE"

# Input order does not matter: the dump comes back in key order
sort -r "$SAMPLE" > "$T/reversed.txt"
check unsorted 0 "$T/reversed.txt" "$SAMPLE"

# The sign survives the round trip through COMP-3
sed '1s/+/-/' "$SAMPLE" > "$T/negative.txt"
check negative 0 "$T/negative.txt" "$T/negative.txt"

# Duplicate key: the first record wins
{ cat "$SAMPLE"; head -1 "$SAMPLE" | sed 's/+000000/+999999/'; } > "$T/dup.txt"
check duplicate 8 "$T/dup.txt" "$SAMPLE" "1000000001: duplicate account id"

# Each bad record is skipped and the good ones are still loaded
bad() {  # NAME MESSAGE SED_EXPRESSION (applied to the first record)
  { head -1 "$SAMPLE" | sed "$3"; tail -n +2 "$SAMPLE"; } > "$T/$1.txt"
  tail -n +2 "$SAMPLE" > "$T/$1.want"
  check "$1" 8 "$T/$1.txt" "$T/$1.want" "$2"
}
bad bad-id      "missing account id"        's/^.\{10\}/          /'
bad bad-type    "invalid account type"      's/SA+/XA+/'
bad bad-status  "invalid account status"    's/SA+/SX+/'
bad bad-balance "balance not numeric"       's/+0000/+00A0/'
bad bad-sign    "balance not numeric"       's/SA+/SA /'
bad bad-rate    "interest rate not numeric" 's/^\(.\{62\}\)./\1X/'
bad bad-date    "open date not numeric"     's/.$/X/'
bad bad-short   "open date not numeric"     's/.$//'
bad bad-long    "malformed line"            's/$/123/'
bad bad-char    "malformed line"            's/NGUYEN/NG\x01YEN/'

check empty   8  "$T/none" "$T/none"
check missing 12 "$T/does-not-exist" "" "OPEN ACCTIN"
exit $status
