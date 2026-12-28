#!/usr/bin/env bash
# The whole job with the real programs on unusual days: no transactions, a bad
# input file, and a disk that fills up. After every failure, a restart must end
# with exactly the files of a run without the failure.
set -euo pipefail
ROOT="$(cd "$(dirname "$0")/../.." && pwd)"
T="$ROOT/work/test-job"
rm -rf "${T:?}"
mkdir -p "$T"
status=0

expect() {  # NAME ACTUAL WANTED
  if [[ $2 == "$3" ]]; then echo "PASS job: $1"
  else echo "FAIL job: $1: got"; echo "$2"; echo "wanted"; echo "$3"; status=1; fi
}
# eod NAME DATE [--restart STEPnn]: run in $T/NAME, log to $T/NAME.log, print the RC
eod() {
  local rc=0
  WORK_DIR="$T/$1" "$ROOT/scripts/run-eod.sh" "${@:2}" > "$T/$1.log" 2>&1 || rc=$?
  echo "$rc"
}
# job NAME [--restart STEPnn]: the sample day. A new NAME starts with a new master.
job() {
  if [[ ! -e $T/$1 ]]; then init "$1" 20261213; fi
  eod "$1" 20261214 "${@:2}"
}
init() { WORK_DIR="$T/$1" "$ROOT/scripts/init-master.sh" "$2" > "$T/$1-init.log" 2>&1; }
# dump NAME: the master as text; result NAME: everything the job leaves behind
dump() { DD_ACCTMAST="$T/$1/acctmast.dat" DD_ACCTOUT="$T/$1/dump.txt" "$ROOT/bin/acctdump" > /dev/null 2>&1; cat "$T/$1/dump.txt"; }
result() { dump "$1"; (cd "$T/$1" && tail -n +1 txn-reject.txt ctltot.txt journal.dat eod-report.txt); }
steps() { sed -nE 's/^--- (STEP[0-9]+) .*RC=([0-9]+)$/\1=\2/p' "$T/$1.log" | xargs; }
total() { grep "^$2" "$T/$1/ctltot.txt" | cut -c25-33; }
# input NAME: an input directory with the sample accounts
input() { mkdir -p "$T/$1"; cp "$ROOT/data/accounts.txt" "$T/$1/"; export DATA_DIR="$T/$1"; }

# ---- A day without transactions --------------------------------------
input no-txns-data
: > "$DATA_DIR/transactions.txt"
"$ROOT/tools/txnctl.py" 20261214 "$DATA_DIR/transactions.txt" "$DATA_DIR/transactions.ctl"
expect "no transactions: only a warning" "$(job no-txns)" 4
expect "no transactions: every step runs" "$(steps no-txns)" \
  "STEP05=0 STEP10=4 STEP20=0 STEP25=0 STEP30=0 STEP35=0 STEP40=0 STEP50=0 STEP60=0 STEP65=0 STEP70=0"
expect "no transactions: interest is still paid" \
  "$(cut -c27 "$T/no-txns/journal.dat" | sort -u) $(wc -l < "$T/no-txns/journal.dat")" \
  "I $(( 10#$(total no-txns 'INTCALC INTEREST') ))"
expect "no transactions: nothing posted or rejected" \
  "$(total no-txns ACCTUPDTREAD) $(wc -c < "$T/no-txns/txn-reject.txt")" "000000000 0"

# ---- Too many rejects ------------------------------------------------
# The sample has 7 bad transactions in 109. Five more make it 12 in 114: 10.5%
unset DATA_DIR
expect "sample: clean run" "$(job clean)" 4
input bad-data
{ cat "$ROOT/data/transactions.txt"
  for i in 1 2 3 4 5; do head -1 "$ROOT/data/transactions.txt" | sed -E "s/^.{12}(.{10})./T2612149990$i\1X/"; done
} > "$DATA_DIR/transactions.txt"
"$ROOT/tools/txnctl.py" 20261214 "$DATA_DIR/transactions.txt" "$DATA_DIR/transactions.ctl"
expect "12 rejects in 114: the job stops" "$(job bad)" 8
expect "12 rejects in 114: TXNVALID is the last step" "$(steps bad)" "STEP05=0 STEP10=8"
expect "12 rejects in 114: the rejects are listed" "$(wc -l < "$T/bad/txn-reject.txt")" 12
expect "12 rejects in 114: no account was changed" "$(dump bad)" "$(cat "$ROOT/data/accounts.txt")"
# The sender delivers a corrected file
cp "$ROOT"/data/transactions.* "$DATA_DIR/"
expect "corrected file: restart at STEP10" "$(job bad --restart STEP10)" 4
expect "corrected file: same result as a clean run" "$(result bad)" "$(result clean)"

# ---- A file that was cut on the way ----------------------------------
input cut-data
cp "$ROOT/data/transactions.ctl" "$DATA_DIR/"
head -60 "$ROOT/data/transactions.txt" > "$DATA_DIR/transactions.txt"
expect "cut file: the job stops" "$(job cut)" 8
expect "cut file: TXNVALID is the last step" "$(steps cut)" "STEP05=0 STEP10=8"
expect "cut file: no account was changed" "$(dump cut)" "$(cat "$ROOT/data/accounts.txt")"
cp "$ROOT/data/transactions.txt" "$DATA_DIR/"
expect "cut file: restart with the whole file" "$(job cut --restart STEP10)" 4
expect "cut file: same result as a clean run" "$(result cut)" "$(result clean)"

# ---- The disk fills up -----------------------------------------------
# full_disk PROGRAM KB: from now on no file of PROGRAM can grow beyond KB.
# Ignoring SIGXFSZ turns the limit into an ordinary write error.
full_disk() {
  export BIN_DIR="$T/bin"
  rm -rf "${T:?}/bin"; mkdir "$BIN_DIR"
  for program in acctload dayctl txnvalid txnsort acctupdt intcalc brrpt recon; do
    ln -s "$ROOT/bin/$program" "$BIN_DIR/$program"
  done
  rm "${T:?}/bin/$1"
  printf '#!/usr/bin/env bash\ntrap "" XFSZ\nulimit -f %s\nexec "%s" "$@"\n' "$2" "$ROOT/bin/$1" > "$BIN_DIR/$1"
  chmod +x "$BIN_DIR/$1"
}

# ACCTUPDT fails in the middle of posting. 300 transactions need 27 KB of
# journal, so that part of it is written to disk while the program runs.
python3 "$ROOT/tools/gen_data.py" --date 20261214 --txns 300 --out "$T/many-data" > /dev/null
export DATA_DIR="$T/many-data"
expect "300 transactions: clean run" "$(job many)" 4
full_disk acctupdt 16
expect "disk full in ACCTUPDT: the job stops" "$(job posting)" 12
expect "disk full in ACCTUPDT: the reason is logged" "$(grep -c 'WRITE JOURNAL *failed, FILE STATUS 3[04]' "$T/posting.log")" 1
# Without this, the test would not show that the restart has to undo something
before=$(dump posting)
expect "disk full in ACCTUPDT: the master is half updated" \
  "$([[ $before != "$(cat "$DATA_DIR/accounts.txt")" && $before != "$(dump many)" ]] && echo yes)" yes
unset BIN_DIR
expect "disk full in ACCTUPDT: restart at STEP30" "$(job posting --restart STEP30)" 4
expect "disk full in ACCTUPDT: same result as a clean run" "$(result posting)" "$(result many)"

# INTCALC loses its journal records when it closes the file. GnuCOBOL reports
# no error there, so only RECON can notice.
unset DATA_DIR
full_disk intcalc 8
expect "disk full in INTCALC: RECON stops the job" "$(job interest)" 8
expect "disk full in INTCALC: INTCALC itself saw no error" "$(steps interest)" \
  "STEP05=0 STEP10=4 STEP20=0 STEP25=0 STEP30=4 STEP35=0 STEP40=0 STEP50=0 STEP60=8"
expect "disk full in INTCALC: RECON names the files that differ" \
  "$(sed -nE 's/^RECON: MISMATCH (.*[^ ]) *$/\1/p' "$T/interest.log")" "JOURNAL INTEREST = INTCALC INTEREST"
unset BIN_DIR
expect "disk full in INTCALC: restart at STEP40" "$(job interest --restart STEP40)" 0
expect "disk full in INTCALC: same result as a clean run" "$(result interest)" "$(result clean)"

# BRRPT loses the end of the report in the same way. The report has no
# control totals: RECON sees that its last line is not the trailer.
full_disk brrpt 16
expect "disk full in BRRPT: RECON stops the job" "$(job report)" 8
expect "disk full in BRRPT: BRRPT itself saw no error" "$(steps report)" \
  "STEP05=0 STEP10=4 STEP20=0 STEP25=0 STEP30=4 STEP35=0 STEP40=0 STEP50=0 STEP60=8"
expect "disk full in BRRPT: RECON names the report" \
  "$(sed -nE 's/^RECON: (invalid report.*[^ ]) *$/\1/p' "$T/report.log")" \
  "invalid report, it does not end with the END OF REPORT trailer"
unset BIN_DIR
expect "disk full in BRRPT: restart at STEP50" "$(job report --restart STEP50)" 0
expect "disk full in BRRPT: same result as a clean run" "$(result report)" "$(result clean)"

# ---- Three days in a row ---------------------------------------------
# Day 3 is a Wednesday without transactions
for day in 20261215 20261216; do
  python3 "$ROOT/tools/gen_data.py" --date $day --seed "$day" --out "$T/$day" > /dev/null
done
: > "$T/20261216/transactions.txt"
"$ROOT/tools/txnctl.py" 20261216 "$T/20261216/transactions.txt" "$T/20261216/transactions.ctl"
balance() { grep "^$2$3" "$T/$1/dayctl.txt" | tail -1 | cut -c10-; }   # NAME DATE O|C
expect "three days: day 1" "$(job days)" 4
dump days > "$T/day1.txt"
expect "three days: day 1 cannot run again" "$(eod days 20261214)" 8
expect "three days: day 2 cannot be skipped" "$(DATA_DIR="$T/20261216" eod days 20261216)" 8
expect "three days: the refused runs changed nothing" "$(result days)" "$(result clean)"
expect "three days: day 2" "$(DATA_DIR="$T/20261215" eod days 20261215)" 4
expect "three days: day 2 opens with the closing balance of day 1" "$(balance days 20261215 O)" "$(balance days 20261214 C)"
day2=$(result days)
expect "three days: day 2, repeated from STEP30" "$(DATA_DIR="$T/20261215" eod days 20261215 --restart STEP30)" 4
expect "three days: the repeat gives the same result" "$(result days)" "$day2"
expect "three days: day 3" "$(DATA_DIR="$T/20261216" eod days 20261216)" 4
expect "three days: day 1 is archived" "$(cat "$T"/days/archive/20261214/*)" \
  "$(cd "$T/clean" && cat ctltot.txt eod-report.txt journal.dat txn-reject.txt)"
expect "three days: no day is missing from the archive" "$(ls "$T/days/archive" | xargs)" "20261214 20261215 20261216"
# The balance chain in the journals: every movement of an account starts with
# the balance that the movement before it left behind, also across days
expect "three days: no gap in any account" "$(cat "$T"/days/archive/*/journal.dat | awk '
  { id = substr($0, 13, 10); before = substr($0, 41, 16)
    if (id in after && after[id] != before) print "gap before", $0
    after[id] = substr($0, 57, 16) }')" ""

# Day 2 on its own, started from the balances that day 1 left behind
mkdir "$T/from-day1"; cp "$T/day1.txt" "$T/from-day1/accounts.txt"
DATA_DIR="$T/from-day1" init split 20261214
expect "day 2 from unloaded balances" "$(DATA_DIR="$T/20261215" eod split 20261215)" 4
expect "day 2 from unloaded balances: same result" "$(result split)" "$day2"

# Somebody replaces the master between two days
cp "$T/split/acctmast.dat" "$T/days/acctmast.dat"
expect "a changed master stops the next day" "$(DATA_DIR="$T/20261216" eod days 20261217)" 8
expect "a changed master: no step ran" "$(steps days)" "STEP05=8"
expect "init does not replace a master in use" "$(init days 20261213 || echo refused)" refused
exit $status
