#!/usr/bin/env bash
# The whole job with the real programs on unusual days: no transactions, a bad
# input file, and a disk that fills up. After every failure, a restart must end
# with exactly the files of a run without the failure.
set -euo pipefail
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
T="$ROOT/work/test-job"
rm -rf "${T:?}"
mkdir -p "$T"
status=0

expect() {  # NAME ACTUAL WANTED
  if [[ $2 == "$3" ]]; then echo "PASS job: $1"
  else echo "FAIL job: $1: got"; echo "$2"; echo "wanted"; echo "$3"; status=1; fi
}
# job NAME [--restart STEPnn]: run in $T/NAME, log to $T/NAME.log, print the RC
job() {
  local rc=0
  WORK_DIR="$T/$1" "$ROOT/scripts/run-eod.sh" 20261214 "${@:2}" > "$T/$1.log" 2>&1 || rc=$?
  echo "$rc"
}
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
expect "no transactions: only a warning" "$(job no-txns)" 4
expect "no transactions: every step runs" "$(steps no-txns)" \
  "STEP00=0 STEP10=4 STEP20=0 STEP25=0 STEP30=0 STEP35=0 STEP40=0 STEP50=0 STEP60=0"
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
expect "12 rejects in 114: the job stops" "$(job bad)" 8
expect "12 rejects in 114: TXNVALID is the last step" "$(steps bad)" "STEP00=0 STEP10=8"
expect "12 rejects in 114: the rejects are listed" "$(wc -l < "$T/bad/txn-reject.txt")" 12
expect "12 rejects in 114: no account was changed" "$(dump bad)" "$(cat "$ROOT/data/accounts.txt")"
# The sender delivers a corrected file
cp "$ROOT/data/transactions.txt" "$DATA_DIR/"
expect "corrected file: restart at STEP10" "$(job bad --restart STEP10)" 4
expect "corrected file: same result as a clean run" "$(result bad)" "$(result clean)"

# ---- The disk fills up -----------------------------------------------
# full_disk PROGRAM KB: from now on no file of PROGRAM can grow beyond KB.
# Ignoring SIGXFSZ turns the limit into an ordinary write error.
full_disk() {
  export BIN_DIR="$T/bin"
  rm -rf "${T:?}/bin"; mkdir "$BIN_DIR"
  for program in acctload txnvalid txnsort acctupdt intcalc brrpt recon; do
    ln -s "$ROOT/bin/$program" "$BIN_DIR/$program"
  done
  rm "${T:?}/bin/$1"
  printf '#!/usr/bin/env bash\ntrap "" XFSZ\nulimit -f %s\nexec "%s" "$@"\n' "$2" "$ROOT/bin/$1" > "$BIN_DIR/$1"
  chmod +x "$BIN_DIR/$1"
}

# ACCTUPDT fails in the middle of posting. 300 transactions need 27 KB of
# journal, so that part of it is written to disk while the program runs.
python3 "$ROOT/scripts/gen_data.py" --date 20261214 --txns 300 --out "$T/many-data" > /dev/null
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
  "STEP00=0 STEP10=4 STEP20=0 STEP25=0 STEP30=4 STEP35=0 STEP40=0 STEP50=0 STEP60=8"
expect "disk full in INTCALC: RECON names the files that differ" \
  "$(sed -nE 's/^RECON: MISMATCH (.*[^ ]) *$/\1/p' "$T/interest.log")" "JOURNAL INTEREST = INTCALC INTEREST"
unset BIN_DIR
expect "disk full in INTCALC: restart at STEP40" "$(job interest --restart STEP40)" 0
expect "disk full in INTCALC: same result as a clean run" "$(result interest)" "$(result clean)"
exit $status
