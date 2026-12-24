#!/usr/bin/env bash
# TXNVALID and VALIDTXN: reject codes, output files, control totals and RC.
set -euo pipefail
ROOT="$(cd "$(dirname "$0")/../.." && pwd)"
T="$ROOT/work/test-txnvalid"
mkdir -p "$T"
status=0

export DD_ACCTIN="$ROOT/data/accounts.txt" DD_ACCTMAST="$T/acctmast.dat"
"$ROOT/bin/acctload" 20261214 > "$T/acctload.log" 2>&1

# run NAME INPUT [BUSINESS_DATE]: prints the return code
run() {
  local rc=0
  export DD_TXNIN="$2" DD_TXNVAL="$T/$1.val" DD_TXNREJ="$T/$1.rej" DD_CTLTOT="$T/$1.ctl"
  "$ROOT/bin/txnvalid" "${3-20261214}" > "$T/$1.log" 2>&1 || rc=$?
  echo "$rc"
}
expect() {  # NAME ACTUAL WANTED
  if [[ $2 == "$3" ]]; then echo "PASS txnvalid: $1"
  else echo "FAIL txnvalid: $1: got"; echo "$2"; echo "wanted"; echo "$3"; status=1; fi
}
# txn ACCOUNT TYPE AMOUNT DATE: one transaction record
txn() { printf 'T26121499999%-10s%s%-13s%s120000ATM\n' "$1" "$2" "$3" "$4"; }
good() { txn 1000000001 D 0000000010000 20261214; }
repeat() { local i; for ((i = 0; i < $1; i++)); do "${@:2}"; done; }
codes() { cut -c54-57 "$1"; }

# ---- Sample data -----------------------------------------------------
expect "sample RC" "$(run sample "$ROOT/data/transactions.txt")" 4
expect "sample reject codes" "$(codes "$T/sample.rej" | sort | uniq -c | awk '{print $2 "=" $1}' | xargs)" \
  "R001=1 R002=2 R003=1 R004=2 R005=1"
# Valid and rejected records together are exactly the input
expect "sample records all accounted for" \
  "$({ cat "$T/sample.val"; cut -c1-53 "$T/sample.rej"; } | sort)" \
  "$(sort "$ROOT/data/transactions.txt")"

# ---- One case per rule -----------------------------------------------
# 1000000007 is frozen, 1000000013 is closed. The last cases break several
# rules at once: the lowest code must win.
OLD=20200101 NOW=20261214
while read -r want acct type amount date; do
  txn "$acct" "$type" "${amount//_/ }" "$date" > "$T/rule.txt"
  run rule "$T/rule.txt" > /dev/null
  expect "$acct $type $amount $date is ${want}" "$(codes "$T/rule.rej" | sed 's/^$/none/')" "${want#valid}"
done <<END
valid 1000000001 D 0000000000001 $NOW
valid 1000000001 W 9999999999999 $NOW
valid 1000000001 F 0000001100000 $NOW
R001 1000000001 X 0000000010000 $NOW
R001 1000000001 d 0000000010000 $NOW
R002 1000000001 D 00000ABC00000 $NOW
R002 1000000001 D -000000010000 $NOW
R002 1000000001 D _____________ $NOW
R002 1000000001 D 0000000000000 $NOW
R003 9999999999 D 0000000010000 $NOW
R004 1000000007 D 0000000010000 $NOW
R004 1000000013 W 0000000010000 $NOW
R005 1000000001 D 0000000010000 $OLD
R005 1000000001 D 0000000010000 20261215
R005 1000000001 D 0000000010000 2026121X
R001 9999999999 X 0000000000000 $OLD
R002 9999999999 D 0000000000000 $OLD
R003 9999999999 D 0000000010000 $OLD
R004 1000000007 D 0000000010000 $OLD
END

# ---- Control totals --------------------------------------------------
{ repeat 18 good; txn 1000000001 X 0000000000050 $NOW; txn 1000000001 D 00000ABC00000 $NOW; } > "$T/totals.txt"
expect "reject rate of exactly 10% is a warning" "$(run totals "$T/totals.txt")" 4
expect "control totals" "$(cat "$T/totals.ctl")" \
"TXNVALIDREAD            000000020+00000000000180050
TXNVALIDVALID           000000018+00000000000180000
TXNVALIDREJECTED        000000002+00000000000000050"

# ---- Return codes ----------------------------------------------------
repeat 3 good > "$T/allgood.txt"
expect "no rejects" "$(run allgood "$T/allgood.txt")" 0
{ repeat 17 good; repeat 2 txn 1000000001 X 0000000010000 $NOW; } > "$T/toomany.txt"
expect "reject rate above 10%" "$(run toomany "$T/toomany.txt")" 8
: > "$T/empty.txt"
expect "empty input" "$(run empty "$T/empty.txt")" 4
expect "missing input" "$(run missing "$T/does-not-exist")" 12
{ good; good | sed 's/$/extra/'; } > "$T/long.txt"
expect "line too long" "$(run long "$T/long.txt")" 12
{ good; good | sed 's/ATM/A\x01M/'; } > "$T/badchar.txt"
expect "invalid character" "$(run badchar "$T/badchar.txt")" 12
expect "missing business date" "$(run nodate "$T/allgood.txt" "")" 12
DD_ACCTMAST="$T/does-not-exist"
expect "missing master" "$(run nomaster "$T/allgood.txt")" 12
exit $status
