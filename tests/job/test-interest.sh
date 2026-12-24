#!/usr/bin/env bash
# INTCALC: which accounts earn interest, rounding, totals, RC and restart.
set -euo pipefail
ROOT="$(cd "$(dirname "$0")/../.." && pwd)"
T="$ROOT/work/test-interest"
mkdir -p "$T"
status=0

expect() {  # NAME ACTUAL WANTED
  if [[ $2 == "$3" ]]; then echo "PASS interest: $1"
  else echo "FAIL interest: $1: got"; echo "$2"; echo "wanted"; echo "$3"; status=1; fi
}
same() {  # NAME ACTUAL_FILE WANTED_FILE
  if diff "$2" "$3"; then echo "PASS interest: $1"; else echo "FAIL interest: $1"; status=1; fi
}
program() { local rc=0; "$ROOT/bin/$1" 20261214 >> "$DIR/log" 2>&1 || rc=$?; echo "$rc"; }

# accrue NAME ACCOUNTS: load, calculate and dump into $T/NAME, prints the RC
accrue() {
  DIR="$T/$1"; mkdir -p "$DIR"
  : > "$DIR/log"; : > "$DIR/jrn"; : > "$DIR/ctl"     # earlier steps normally create these
  export DD_ACCTIN="$2" DD_ACCTMAST="$DIR/mast" DD_JOURNAL="$DIR/jrn" DD_CTLTOT="$DIR/ctl" DD_ACCTOUT="$DIR/dump"
  program acctload > /dev/null
  program intcalc
  program acctdump > /dev/null
}
check_model() {  # NAME ACCOUNTS (in key order)
  mkdir -p "$T/$1/model"
  python3 "$ROOT/tests/models/interest_model.py" "$2" 20261214 "$T/$1/model"
  same "$1: master"         "$T/$1/dump" "$T/$1/model/master.txt"
  same "$1: journal"        "$T/$1/jrn"  "$T/$1/model/journal.txt"
  same "$1: control totals" "$T/$1/ctl"  "$T/$1/model/totals.txt"
}
# account ID TYPE STATUS BALANCE RATE
account() { printf '%sHN01%-30s%s%s%s%s20200101\n' "$1" TEST "$2" "$3" "$4" "$5"; }

# ---- Rules, with the expected cents written out ----------------------
# Interest at 3.65% is balance / 10000. Each line: the account, then the
# interest in cents.
: > "$T/rules.txt"; : > "$T/rules.want"
n=0
while read -r type state balance rate cents; do
  n=$((n + 1)); id=$(printf '%010d' "$n")
  account "$id" "$type" "$state" "$balance" "$rate" >> "$T/rules.txt"
  if (( cents > 0 )); then printf '%s %013d\n' "$id" "$cents" >> "$T/rules.want"; fi
done <<'END'
S A +000000000005000 0036500 0
S A +000000000015000 0036500 2
S A +000000000025000 0036500 2
S A +000000000035000 0036500 4
S A +000000000025001 0036500 3
S A +000000000024999 0036500 2
S A +000000000000001 0051000 0
S A +000000000000000 0051000 0
S A -000000010000000 0051000 0
S A +000000010000000 0000000 0
S F +000000010000000 0036500 0
S C +000000010000000 0036500 0
C A +000000010000000 0036500 0
S A +000000010000000 0036500 1000
S A +000010000000000 9999999 273972575
END
expect "rules: return code" "$(accrue rules "$T/rules.txt")" 0
expect "rules: interest in cents" "$(sed -E 's/^.{12}(.{10}).{5}(.{13}).*/\1 \2/' "$T/rules/jrn")" "$(cat "$T/rules.want")"
check_model rules "$T/rules.txt"
expect "interest does not change the last transaction date" \
  "$(grep -ao 2020010100000000 "$T/rules/mast" | wc -l)" "$n"

# ---- Errors ----------------------------------------------------------
account 0000000001 S A +999999999999999 0000100 > "$T/rich.txt"
expect "balance overflow" "$(accrue rich "$T/rich.txt")" 12
expect "balance overflow leaves the balance alone" "$(cut -c47-62 "$T/rich/dump")" "+999999999999999"
account 0000000001 S A +900000000000000 9999999 > "$T/rate.txt"
expect "interest overflow" "$(accrue rate "$T/rate.txt")" 12
DIR="$T/rules"
DD_ACCTMAST="$T/does-not-exist" expect "missing master" "$(DD_ACCTMAST="$T/does-not-exist" program intcalc)" 12

# ---- Full job: hand-calculated accounts and restart ------------------
job() { local rc=0; WORK_DIR="$T/job" "$ROOT/scripts/run-eod.sh" 20261214 "$@" >> "$T/job.log" 2>&1 || rc=$?; echo "$rc"; }
dump() { DD_ACCTMAST="$1" DD_ACCTOUT="$2" "$ROOT/bin/acctdump" >> "$T/job.log" 2>&1; }
snapshot() {
  dump "$T/job/acctmast.dat" "$T/job/dump.txt"
  (cd "$T/job" && tail -n +1 dump.txt txn-reject.txt ctltot.txt journal.dat)
}
: > "$T/job.log"
WORK_DIR="$T/job" "$ROOT/scripts/init-master.sh" 20261213 --force >> "$T/job.log" 2>&1
expect "sample job" "$(job)" 4
once=$(snapshot)

# docs/interest-check.md: account, balance before, interest, balance after
expect "the three accounts calculated by hand" \
  "$(sed -nE 's/^INTEREST    (1000000001|1000000002|1000000008).{5}0*([0-9]+)\+0*([0-9]+)\+0*([0-9]+).{14}$/\1 \3 \2 \4/p' "$T/job/journal.dat" |
     sed -E 's/ ([0-9]+)([0-9]{2})( |$)/ \1.\2\3/g; s/ ([0-9]+)([0-9]{2})( |$)/ \1.\2\3/g')" \
"1000000001 3301718.45 316.60 3302035.05
1000000002 3950694.40 552.01 3951246.41
1000000008 1650214.87 192.15 1650407.02"

# The STEP35 backup is the master that INTCALC started from
dump "$T/job/backup/STEP35/acctmast.dat" "$T/before.txt"
mkdir -p "$T/job-model"
python3 "$ROOT/tests/models/interest_model.py" "$T/before.txt" 20261214 "$T/job-model"
same "sample: master" "$T/job/dump.txt" "$T/job-model/master.txt"
grep '^INTEREST' "$T/job/journal.dat" > "$T/job-interest.txt"
same "sample: journal" "$T/job-interest.txt" "$T/job-model/journal.txt"

expect "rerun from STEP40" "$(job --restart STEP40)" 0
expect "rerun from STEP40 does not pay interest twice" "$(snapshot)" "$once"
exit $status
