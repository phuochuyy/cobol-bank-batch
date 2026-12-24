#!/usr/bin/env bash
# TXNSORT and ACCTUPDT: sort order, posting rules, totals, RC and restart.
set -euo pipefail
ROOT="$(cd "$(dirname "$0")/../.." && pwd)"
T="$ROOT/work/test-posting"
mkdir -p "$T"
status=0

expect() {  # NAME ACTUAL WANTED
  if [[ $2 == "$3" ]]; then echo "PASS posting: $1"
  else echo "FAIL posting: $1: got"; echo "$2"; echo "wanted"; echo "$3"; status=1; fi
}
same() {  # NAME ACTUAL_FILE WANTED_FILE
  if diff "$2" "$3"; then echo "PASS posting: $1"; else echo "FAIL posting: $1"; status=1; fi
}
# program NAME: runs it on the DD files that are set, prints the RC
program() { local rc=0; "$ROOT/bin/$1" 20261214 >> "$DIR/log" 2>&1 || rc=$?; echo "$rc"; }

# post NAME ACCOUNTS VALID_TXNS: load, sort, post and dump into $T/NAME.
# Prints the RCs of TXNSORT and ACCTUPDT.
post() {
  DIR="$T/$1"; mkdir -p "$DIR"
  : > "$DIR/log"; : > "$DIR/rej"; : > "$DIR/ctl"     # TXNVALID normally creates these
  export DD_ACCTIN="$2" DD_TXNVAL="$3" DD_ACCTMAST="$DIR/mast" DD_SORTWK="$DIR/sortwk" \
    DD_TXNSRT="$DIR/srt" DD_TXNIDWK="$DIR/ids" DD_JOURNAL="$DIR/jrn" DD_TXNREJ="$DIR/rej" \
    DD_CTLTOT="$DIR/ctl" DD_ACCTOUT="$DIR/dump"
  program acctload > /dev/null
  echo "$(program txnsort) $(program acctupdt)"
  program acctdump > /dev/null
}
# Compare everything that post wrote with the independent model
check_model() {
  mkdir -p "$T/$1/model"
  python3 "$ROOT/tests/models/post_model.py" "$2" "$3" "$T/$1/model"
  same "$1: sorted file"    "$T/$1/srt"  "$T/$1/model/sorted.txt"
  same "$1: master"         "$T/$1/dump" "$T/$1/model/master.txt"
  same "$1: journal"        "$T/$1/jrn"  "$T/$1/model/journal.txt"
  same "$1: rejects"        "$T/$1/rej"  "$T/$1/model/rejects.txt"
  same "$1: control totals" "$T/$1/ctl"  "$T/$1/model/totals.txt"
}

# ---- Posting rules ---------------------------------------------------
# account ID BALANCE, txn ID ACCOUNT TYPE AMOUNT TIME
account() { printf '%sHN01%-30sCA%s000100020200101\n' "$1" TEST "$2"; }
txn() { printf 'T2612140%s%s%s%s20261214%sATM\n' "$@"; }
{ account 0000000001 +000000000010000
  account 0000000002 +000000000000500
  account 0000000003 +000000000000000; } > "$T/accounts.txt"
{ txn 0001 0000000002 F 0000000000800 090000    # a fee may overdraw the account
  txn 0002 0000000001 W 0000000015000 100000    # only covered by the 09:00 deposit below
  txn 0003 0000000001 W 0000000000001 110000    # balance is 0: rejected
  txn 0004 0000000001 D 0000000005000 090000
  txn 0005 0000000002 W 0000000000001 100000    # already overdrawn: rejected
  txn 0006 0000000002 D 0000000000300 110000
  txn 0004 0000000002 D 0000000099999 120000    # same id on another account: rejected
  txn 0003 0000000002 D 0000000099999 130000    # an id counts as used even if it was rejected
  txn 0007 0000000001 D 0000000000111 120000    # same time: input order is kept
  txn 0008 0000000001 F 0000000000011 120000; } > "$T/rules.txt"
expect "rules: return codes" "$(post rules "$T/accounts.txt" "$T/rules.txt")" "0 4"
expect "rules: balances" "$(cut -c1-10,47-62 "$T/rules/dump")" \
"0000000001+000000000000100
0000000002+000000000000000
0000000003+000000000000000"
expect "rules: reject codes" "$(cut -c9-12,54-57 "$T/rules/rej")" \
"0003R006
0005R006
0004R007
0003R007"
check_model rules "$T/accounts.txt" "$T/rules.txt"
# The last transaction date follows the opening date in the master record
dates() { grep -ao "20200101$1" "$T/rules/mast" | wc -l; }
expect "both posted accounts get the business date" "$(dates 20261214)" 2
expect "the untouched account keeps date zero" "$(dates 00000000)" 1

# ---- Edge cases ------------------------------------------------------
: > "$T/empty.txt"
expect "empty input" "$(post empty "$T/accounts.txt" "$T/empty.txt")" "0 0"
check_model empty "$T/accounts.txt" "$T/empty.txt"
expect "missing input" "$(post missing "$T/accounts.txt" "$T/does-not-exist")" "12 12"
{ head -1 "$T/rules.txt"; head -1 "$T/rules.txt" | sed 's/$/extra/'; } > "$T/long.txt"
expect "damaged input stops the sort" "$(post long "$T/accounts.txt" "$T/long.txt" | cut -d' ' -f1)" 12
txn 0001 0000000009 D 0000000000100 090000 > "$T/unknown.txt"
expect "unknown account is severe here" "$(post unknown "$T/accounts.txt" "$T/unknown.txt")" "0 12"
account 0000000001 +999999999999999 > "$T/rich.txt"
txn 0001 0000000001 D 0000000000001 090000 > "$T/overflow.txt"
expect "balance overflow" "$(post overflow "$T/rich.txt" "$T/overflow.txt")" "0 12"
expect "balance overflow leaves the balance alone" "$(cut -c47-62 "$T/overflow/dump")" "+999999999999999"

# ---- Sample data, and restart with the real programs -----------------
# BDB files differ in page details, so the master is compared as a dump.
job() { local rc=0; WORK_DIR="$T/$1" "$ROOT/scripts/run-eod.sh" 20261214 "${@:2}" >> "$T/job.log" 2>&1 || rc=$?; echo "$rc"; }
snapshot() {
  DD_ACCTMAST="$T/$1/acctmast.dat" DD_ACCTOUT="$T/$1/dump.txt" "$ROOT/bin/acctdump" >> "$T/job.log" 2>&1
  (cd "$T/$1" && tail -n +1 dump.txt txn-reject.txt ctltot.txt journal.dat)
}
: > "$T/job.log"
for name in once fail; do WORK_DIR="$T/$name" "$ROOT/scripts/init-master.sh" 20261213 --force >> "$T/job.log" 2>&1; done
expect "sample job" "$(job once)" 4
once=$(snapshot once)
expect "sample: return codes" "$(post sample "$ROOT/data/accounts.txt" "$T/once/txn-valid.dat")" "0 4"
check_model sample "$ROOT/data/accounts.txt" "$T/once/txn-valid.dat"

expect "rerun from STEP30" "$(job once --restart STEP30)" 4
expect "rerun from STEP30 gives the same files" "$(snapshot once)" "$once"

# The real ACCTUPDT posts half of the file and then fails on a damaged line
expect "job for the failure test" "$(job fail)" 4
cp "$T/fail/txn-sorted.dat" "$T/good-sorted.dat"
sed '50s/$/extra/' "$T/good-sorted.dat" > "$T/fail/txn-sorted.dat"
expect "failure halfway through posting" "$(job fail --restart STEP30)" 12
expect "failure left a changed master" "$([[ $(snapshot fail) != "$once" ]] && echo yes)" yes
cp "$T/good-sorted.dat" "$T/fail/txn-sorted.dat"
expect "restart after the failure" "$(job fail --restart STEP30)" 4
expect "restart after the failure gives the same files" "$(snapshot fail)" "$once"
exit $status
