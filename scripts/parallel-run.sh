#!/usr/bin/env bash
# Parallel run (docs/embedded-sql.md): post the business day a second time, in Oracle
# with SQLPOST, and compare the result with what ACCTUPDT did to the files.
#
#   scripts/parallel-run.sh BUSINESS_DATE [--commit N] [--reset]
#
# Runs after the end-of-day job and changes none of its files. The job keeps the
# files that the comparison needs: the STEP25 backup is the state right before
# ACCTUPDT, the STEP35 backup the state right after it.
#
#   --commit N   commit after every N transactions (10)
#   --reset      start the day again. Without it, a day that was interrupted goes
#                on after its last commit, and a day that is finished is refused.
#
# The connection: see scripts/load-db.sh and scripts/run-sql.sh.
# Return codes: 0 the results agree, 4 they agree and there are rejects, 8 they
# differ or the day was refused, 12 SQL error or missing file: run it again.
set -uo pipefail

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
BIN="${BIN_DIR:-$ROOT/bin}"
WORK="${WORK_DIR:-$ROOT/work}"

usage() { echo "usage: $0 BUSINESS_DATE(YYYYMMDD) [--commit N] [--reset]" >&2; exit 2; }
[[ $# -ge 1 && $1 =~ ^[0-9]{8}$ ]] || usage
BUSINESS_DATE=$1; shift
COMMIT=10 RESET=0
while (( $# > 0 )); do
  case $1 in
    --commit) [[ ${2:-} =~ ^[1-9][0-9]{0,4}$ ]] || usage; COMMIT=$2; shift 2 ;;
    --reset)  RESET=1; shift ;;
    *) usage ;;
  esac
done

for step in STEP25 STEP35; do
  if [[ ! -f $WORK/backup/$step/COMPLETE || $(< "$WORK/backup/$step/COMPLETE") != "$BUSINESS_DATE" ]]; then
    echo "PARALLEL: no $step backup of $BUSINESS_DATE in $WORK/backup: run the end-of-day job first" >&2; exit 12
  fi
done

# The master is an indexed file: unload it as text for SQL*Loader
FEED="$WORK/parallel/$BUSINESS_DATE"
rm -rf "$FEED"
mkdir -p "$FEED/before" "$FEED/after"
unload() {  # STEP DIR
  if ! DD_ACCTMAST="$WORK/backup/$1/acctmast.dat" DD_ACCTOUT="$FEED/$2/account.txt" \
       "$BIN/acctdump" > "$FEED/$2/acctdump.log" 2>&1; then
    cat "$FEED/$2/acctdump.log" >&2
    echo "PARALLEL: ACCTDUMP failed" >&2; exit 12
  fi
}
unload STEP25 before
unload STEP35 after
for f in journal.dat txn-reject.txt ctltot.txt; do
  cp "$WORK/backup/STEP35/$f" "$FEED/after/" || { echo "PARALLEL: missing $f" >&2; exit 12; }
done

# DB_RUN runs the Oracle tools somewhere else; it is split into words on purpose
${DB_RUN:-} env PAR_RESET="$RESET" "$ROOT/db/parallel.sh" seed "$FEED/before" "$BUSINESS_DATE" || exit
DD_TXNSRT="$WORK/txn-sorted.dat" "$ROOT/scripts/run-sql.sh" sqlpost "$BUSINESS_DATE $COMMIT"
rc=$?
(( rc <= 4 )) || { echo "PARALLEL: SQLPOST ended with RC $rc" >&2; exit "$rc"; }
${DB_RUN:-} "$ROOT/db/parallel.sh" compare "$FEED/after" "$BUSINESS_DATE" || exit
exit "$rc"
