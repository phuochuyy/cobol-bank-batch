#!/usr/bin/env bash
# BRRPT: report contents, control breaks and paging. RECON: every check.
set -euo pipefail
ROOT="$(cd "$(dirname "$0")/../.." && pwd)"
T="$ROOT/work/test-report"
mkdir -p "$T"
status=0

expect() {  # NAME ACTUAL WANTED
  if [[ $2 == "$3" ]]; then echo "PASS report: $1"
  else echo "FAIL report: $1: got"; echo "$2"; echo "wanted"; echo "$3"; status=1; fi
}
program() { local rc=0; "$ROOT/bin/$1" 20261214 > "$DIR/$1.log" 2>&1 || rc=$?; echo "$rc"; }
check() { python3 "$ROOT/tests/models/check_report.py" "$DIR/report" "$DIR/dump" "$DD_JOURNAL" 2>&1 | tail -1 || true; }

# report NAME ACCOUNTS JOURNAL: sets DIR, the DD names, and RC from BRRPT. Not
# for use in $(...), where those variables would be lost.
report() {
  DIR="$T/$1"; mkdir -p "$DIR"
  export DD_ACCTIN="$2" DD_JOURNAL="$3" DD_ACCTMAST="$DIR/mast" DD_ACCTOUT="$DIR/dump" \
    DD_EODRPT="$DIR/report" DD_SORTWK="$DIR/sortwk"
  program acctload > /dev/null; program acctdump > /dev/null
  RC=$(program brrpt)
}
account() { printf '%s%s%-30s%s%s%s003500020200101\n' "$1" "$2" "NAME $1" "$3" "$4" "$5"; }
# move ID ACCOUNT BRANCH TYPE AMOUNT BEFORE AFTER
move() { printf '%-12s%s%s%s%s%s%s20261214093015\n' "$@"; }

# ---- Layout rules ----------------------------------------------------
# AA01 has no movements. BB02 has 60 movements on one account, so it must
# continue on a second page. CC03 is overdrawn by a fee.
{ account 0000000001 BB02 S A +000000000006000
  account 0000000002 AA01 C F +000000000000500
  account 0000000003 CC03 C A -000000000000100
  account 0000000004 BB02 S C +000000000000000; } > "$T/accounts.txt"
{ for i in $(seq 60); do
    move "$(printf 'T26121401%03d' "$i")" 0000000001 BB02 D 0000000000100 \
      "$(printf '+%015d' $(((i - 1) * 100)))" "$(printf '+%015d' $((i * 100)))"
  done
  move T26121400900 0000000003 CC03 F 0000000000300 +000000000000200 -000000000000100; } > "$T/journal.txt"
report rules "$T/accounts.txt" "$T/journal.txt"
expect "rules: return code" "$RC" 0
expect "rules: contents" "$(check)" "5 pages, 4 accounts, 61 movements"
expect "rules: branch of each page" "$(grep -a 'BUSINESS DATE' "$DIR/report" | cut -c1-12 | xargs)" \
  "BRANCH AA01 BRANCH BB02 BRANCH BB02 BRANCH CC03 ALL BRANCHES"
expect "rules: account continued once" "$(grep -c CONTINUED "$DIR/report")" 1
expect "rules: fee note" "$(grep -c 'OVERDRAWN BY FEE' "$DIR/report")" 1

# Every position of a page break: 1 to 60 movements before a second account
paging=ok
for n in $(seq 60); do
  head -n "$n" "$T/journal.txt" > "$T/paging.txt"
  report paging "$T/accounts.txt" "$T/paging.txt"
  if [[ $RC != 0 || $(check) != *" $n movements" ]]; then
    paging="broken with $n movements: $(check)"; break
  fi
done
expect "page breaks at every position" "$paging" ok

: > "$T/empty.txt"
report quiet "$T/accounts.txt" "$T/empty.txt"
expect "no movements" "$RC $(check)" "0 4 pages, 4 accounts, 0 movements"
move T26121400001 0000000009 AA01 D 0000000000100 +000000000000000 +000000000000100 > "$T/unknown.txt"
report unknown "$T/accounts.txt" "$T/unknown.txt"
expect "journal account not on the master" "$RC" 12
report missing "$T/accounts.txt" "$T/does-not-exist"
expect "missing journal" "$RC" 12

# ---- Sample job ------------------------------------------------------
job() { local rc=0; WORK_DIR="$T/job" "$ROOT/scripts/run-eod.sh" 20261214 "$@" > "$T/job.log" 2>&1 || rc=$?; echo "$rc"; }
WORK_DIR="$T/job" "$ROOT/scripts/init-master.sh" 20261213 --force > "$T/init.log" 2>&1
expect "sample job" "$(job)" 4
DIR="$T/sample"; mkdir -p "$DIR"
cp "$T/job/eod-report.txt" "$DIR/report"
export DD_ACCTMAST="$T/job/acctmast.dat" DD_ACCTOUT="$DIR/dump" DD_JOURNAL="$T/job/journal.dat"
program acctdump > /dev/null
expect "sample: contents" "$(check)" "7 pages, 20 accounts, 112 movements"
expect "restart at STEP50" "$(job --restart STEP50)" 0
expect "restart at STEP50 gives the same report" "$(cmp "$T/job/eod-report.txt" "$DIR/report" && echo same)" same

# ---- RECON -----------------------------------------------------------
export DD_TXNREJ="$T/job/txn-reject.txt" DD_EODRPT="$T/job/eod-report.txt"
# recon SED_EXPRESSION: change the control totals, print the RC and what failed
recon() {
  export DD_CTLTOT="$DIR/ctltot"
  sed -E "$1" "$T/job/ctltot.txt" > "$DD_CTLTOT"
  echo "$(program recon) $(sed -nE 's/^RECON: (MISMATCH|missing|repeated|unknown|invalid)/\1/p' "$DIR/recon.log" | sed -E 's/ +/ /g; s/ $//' | paste -sd'|')"
}
ALL_READ="MISMATCH TXNVALID: READ = VALID + REJECTED"
SORTED="MISMATCH TXNVALID VALID = ACCTUPDT READ"
POSTED="MISMATCH ACCTUPDT: READ = POSTED + REJECTED"
OPENING="MISMATCH INTCALC READ = OPENING + DEPOSITS - WITHDR - FEES"
MASTER="MISMATCH MASTER = OPENING + ALL MOVEMENTS + INTEREST"
JOURNAL="MISMATCH JOURNAL POSTED = DEPOSITS + WITHDR + FEES"
PAID="MISMATCH JOURNAL INTEREST = INTCALC INTEREST"
REJ_VALID="MISMATCH TXNREJ R001-R005 = TXNVALID REJECTED"
REJ_POST="MISMATCH TXNREJ R006-R007 = ACCTUPDT REJECTED"
expect "recon: totals agree" "$(recon '')" "0 "
# Each expression adds 1 cent or 1 record to a single total
cent() { echo "/^$1/s/[0-9]\$/$2/"; }
last() { grep "^$1" "$T/job/ctltot.txt" | tail -c 2; }
bump() { recon "$(cent "$1" "$(( ($(last "$1") + 1) % 10 ))")"; }
expect "recon: TXNVALID READ"      "$(bump 'TXNVALIDREAD')"     "8 $ALL_READ"
expect "recon: TXNVALID VALID"     "$(bump 'TXNVALIDVALID')"    "8 $ALL_READ|$SORTED"
expect "recon: TXNVALID REJECTED"  "$(bump 'TXNVALIDREJECTED')" "8 $ALL_READ|$REJ_VALID"
expect "recon: ACCTUPDT READ"      "$(bump 'ACCTUPDTREAD')"     "8 $SORTED|$POSTED"
expect "recon: ACCTUPDT REJECTED"  "$(bump 'ACCTUPDTREJECTED')" "8 $POSTED|$REJ_POST"
expect "recon: OPENING-BALANCE"    "$(bump 'ACCTUPDTOPENING')"  "8 $OPENING|$MASTER"
expect "recon: DEPOSITS"           "$(bump 'ACCTUPDTDEPOSITS')" "8 $POSTED|$OPENING|$MASTER|$JOURNAL"
expect "recon: WITHDRAWALS"        "$(bump 'ACCTUPDTWITHDR')"   "8 $POSTED|$OPENING|$MASTER|$JOURNAL"
expect "recon: FEES"               "$(bump 'ACCTUPDTFEES')"     "8 $POSTED|$OPENING|$MASTER|$JOURNAL"
expect "recon: INTCALC READ"       "$(bump 'INTCALC READ')"     "8 $OPENING"
expect "recon: INTEREST"           "$(bump 'INTCALC INTEREST')" "8 $MASTER|$PAID"
expect "recon: record count only"  "$(recon '/^TXNVALIDREAD/s/000000109/000000110/')" "8 $ALL_READ"
expect "recon: missing total"      "$(recon '/^ACCTUPDTFEES/d')" "8 missing total ACCTUPDTFEES"
expect "recon: step ran twice"     "$(recon '/^INTCALC/p')" "8 repeated total INTCALC READ|repeated total INTCALC INTEREST"
expect "recon: unknown total"      "$(recon '$s/$/\nTXNSORT READ            000000001+00000000000000001/')" "8 unknown total TXNSORT READ"
expect "recon: damaged total"      "$(recon '/^ACCTUPDTFEES/s/000000009/00000000X/')" "8 invalid total ACCTUPDTFEES"
# The totals are right, but the journal is not
journal() { sed -E "$1" "$T/job/journal.dat" > "$DIR/journal"; DD_JOURNAL="$DIR/journal"; }
journal '1d'
expect "recon: posting not in the journal"  "$(recon '')" "8 $JOURNAL"
journal '$d'
expect "recon: interest not in the journal" "$(recon '')" "8 $PAID"
journal '1p'
expect "recon: journal record twice"        "$(recon '')" "8 $JOURNAL"
journal '1s/^(.{26})./\1X/'
expect "recon: unknown journal type"        "$(recon '')" "8 invalid journal record $(cut -c1-12 "$DIR/journal" | head -1)"
DD_JOURNAL="$T/does-not-exist"
expect "recon: missing journal"             "$(recon '')" "12 "
DD_JOURNAL="$T/job/journal.dat"
# The totals are right, but the reject file is not. TXNVALID writes the
# first rejects, ACCTUPDT adds its own at the end.
rejects() { sed -E "$1" "$T/job/txn-reject.txt" > "$DIR/rejects"; DD_TXNREJ="$DIR/rejects"; }
rejects '1d'
expect "recon: TXNVALID reject lost"  "$(recon '')" "8 $REJ_VALID"
rejects '$d'
expect "recon: ACCTUPDT reject lost"  "$(recon '')" "8 $REJ_POST"
rejects '1s/^(.{53})R00./\1R999/'
expect "recon: unknown reason code"   "$(recon '')" "8 invalid reject record $(head -c 12 "$T/job/txn-reject.txt")"
DD_TXNREJ="$T/does-not-exist"
expect "recon: missing reject file"   "$(recon '')" "12 "
DD_TXNREJ="$T/job/txn-reject.txt"
# The report: its trailer must be the last line that is not blank, and its
# page count must be the number of pages
NO_TRAILER="invalid report, it does not end with the END OF REPORT trailer"
printed() { DD_EODRPT="$DIR/printed"; }
sed '$d' "$T/job/eod-report.txt" > "$DIR/printed"; printed
expect "recon: report without its trailer" "$(recon '')" "8 $NO_TRAILER"
head -c 19000 "$T/job/eod-report.txt" > "$DIR/printed"; printed
expect "recon: report cut off"             "$(recon '')" "8 $NO_TRAILER"
sed '$s/7 PAGES/8 PAGES/' "$T/job/eod-report.txt" > "$DIR/printed"; printed
expect "recon: page count in the trailer"  "$(recon '')" "8 MISMATCH EODRPT PAGES = PAGES IN THE TRAILER"
{ cat "$T/job/eod-report.txt"; echo; echo; } > "$DIR/printed"; printed
expect "recon: blank lines after the trailer" "$(recon '')" "0 "
DD_EODRPT="$T/does-not-exist"
expect "recon: missing report"             "$(recon '')" "12 "
DD_EODRPT="$T/job/eod-report.txt"
# The totals are right, but somebody changed the master afterwards
DD_ACCTMAST="$T/rules/mast"
expect "recon: different master"   "$(recon '')" "8 $MASTER"
DD_ACCTMAST="$T/does-not-exist"
expect "recon: missing master"     "$(recon '')" "12 "
exit $status
