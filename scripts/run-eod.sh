#!/usr/bin/env bash
# End-of-day batch job runner - the shell equivalent of the EODBATCH JCL.
#
#   scripts/run-eod.sh BUSINESS_DATE [--restart STEPnn]
#
# Each step is one COBOL program. Files are bound to programs through
# DD_<name> environment variables, the way JCL DD statements bind datasets.
# Return codes: 0 ok, 4 warning, 8 error, 12 severe, 16 abend.
# The job stops at the first step with RC >= 8 (like COND=(8,LE)).
set -euo pipefail

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
BIN="$ROOT/bin"
WORK="${WORK_DIR:-$ROOT/work}"
DATA="${DATA_DIR:-$ROOT/data}"
MAXRC_ALLOWED=4

usage() { echo "usage: $0 BUSINESS_DATE(YYYYMMDD) [--restart STEPnn]" >&2; exit 2; }
[[ $# -ge 1 && $1 =~ ^[0-9]{8}$ ]] || usage
BUSINESS_DATE=$1; shift
RESTART_FROM=""
if [[ $# -gt 0 ]]; then
  [[ $1 == --restart && $# -eq 2 ]] || usage
  RESTART_FROM=$2
fi

mkdir -p "$WORK"

# ---- DD statements ---------------------------------------------------
export DD_ACCTIN="$DATA/accounts.txt"
export DD_TXNIN="$DATA/transactions.txt"
export DD_ACCTMAST="$WORK/acctmast.dat"
export DD_TXNVAL="$WORK/txn-valid.dat"
export DD_TXNREJ="$WORK/txn-reject.txt"
export DD_TXNSRT="$WORK/txn-sorted.dat"
export DD_SORTWK="$WORK/sortwk.tmp"
export DD_JOURNAL="$WORK/journal.dat"
export DD_CTLTOT="$WORK/ctltot.txt"
export DD_EODRPT="$WORK/eod-report.txt"

STEPS=(STEP00:acctload STEP10:txnvalid STEP20:txnsort STEP25:@backup
       STEP30:acctupdt STEP40:intcalc STEP50:brrpt STEP60:recon)

job_rc=0
started=$([[ -z $RESTART_FROM ]] && echo yes || echo no)
echo "=== EODBATCH  business date $BUSINESS_DATE  $(date '+%F %T')"

for entry in "${STEPS[@]}"; do
  step=${entry%%:*}; pgm=${entry#*:}
  if [[ $started == no ]]; then
    [[ $step == "$RESTART_FROM" ]] || { echo "--- $step skipped (restart)"; continue; }
    started=yes
    # Restarting at or after the master update: put the master back first.
    if [[ $step > STEP25 && -f "$WORK/acctmast.bak" ]]; then
      cp "$WORK/acctmast.bak" "$DD_ACCTMAST"
      echo "--- master restored from backup"
    fi
  fi

  if [[ $pgm == @backup ]]; then
    # Like IDCAMS REPRO before an in-place update
    [[ -f "$DD_ACCTMAST" ]] && cp "$DD_ACCTMAST" "$WORK/acctmast.bak"
    rc=0
  else
    set +e
    "$BIN/$pgm" "$BUSINESS_DATE"
    rc=$?
    set -e
  fi
  echo "--- $step ${pgm#@} RC=$rc" | tr a-z A-Z
  (( rc > job_rc )) && job_rc=$rc
  if (( rc > MAXRC_ALLOWED )); then
    echo "=== EODBATCH ABENDED at $step (RC=$rc). Fix and rerun with --restart $step" >&2
    exit "$rc"
  fi
done

if [[ $started == no ]]; then
  echo "unknown restart step: $RESTART_FROM" >&2; exit 2
fi
echo "=== EODBATCH ended, max RC=$job_rc"
exit "$job_rc"
