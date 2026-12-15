#!/usr/bin/env bash
# End-of-day batch job runner - the shell equivalent of the EODBATCH JCL.
#
#   scripts/run-eod.sh BUSINESS_DATE [--restart STEPnn]
#
# Each step is one COBOL program. Files are bound to programs through
# DD_<name> environment variables, the way JCL DD statements bind datasets.
# Return codes: 0 ok, 4 warning, 8 error, 12 severe, 16 abend.
# The job stops at the first step with RC >= 8 (like COND=(8,LE)). Any other
# code comes from a crash, not from the program: the GnuCOBOL runtime ends with
# RC 1 after a fatal error, a signal gives 128 + n. The step counts as abended.
#
# STEP30 and STEP40 update files in place, so a backup is taken right before
# each of them. A restart puts back the files as they were at that point.
set -euo pipefail

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
BIN="${BIN_DIR:-$ROOT/bin}"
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
export DD_TXNIDWK="$WORK/txnid.tmp"
export DD_JOURNAL="$WORK/journal.dat"
export DD_CTLTOT="$WORK/ctltot.txt"
export DD_EODRPT="$WORK/eod-report.txt"

STEPS=(STEP00:acctload STEP10:txnvalid STEP20:txnsort STEP25:@backup
       STEP30:acctupdt STEP35:@backup STEP40:intcalc STEP50:brrpt STEP60:recon)

# ---- Backup and restore ----------------------------------------------
# Every file that STEP30 or STEP40 updates or appends to
UPDATED_FILES=("$DD_ACCTMAST" "$DD_TXNREJ" "$DD_CTLTOT" "$DD_JOURNAL")
BACKUP="$WORK/backup"

# Like IDCAMS REPRO before an in-place update. The COMPLETE marker is written
# last, so a backup that was interrupted halfway is never restored.
backup_files() {
  local dir="$BACKUP/$1" f
  mkdir -p "$dir"
  rm -f "${dir:?}/COMPLETE"
  for f in "${UPDATED_FILES[@]}"; do
    if [[ -f $f ]]; then cp "$f" "$dir/"; else rm -f "${dir:?}/${f##*/}"; fi
  done
  touch "$dir/COMPLETE"
}

has_backup() { [[ -f $BACKUP/$1/COMPLETE ]]; }
drop_backup() { rm -f "${BACKUP:?}/${1:?}/COMPLETE"; }

restore_files() {
  local dir="$BACKUP/$1" f
  for f in "${UPDATED_FILES[@]}"; do
    if [[ -f $dir/${f##*/} ]]; then cp "$dir/${f##*/}" "$f"; else rm -f "${f:?}"; fi
  done
  echo "--- files restored from the $1 backup"
}

# Undo whatever the failed run changed at or after the restart step.
prepare_restart() {
  case $1 in
    STEP00)
      drop_backup STEP25; drop_backup STEP35 ;;
    STEP10|STEP20|STEP25|STEP30)
      if has_backup STEP25; then
        restore_files STEP25
      elif [[ $1 == STEP30 ]]; then
        echo "cannot restart at $1: no STEP25 backup in $BACKUP" >&2; exit 2
      fi
      drop_backup STEP35 ;;
    STEP35|STEP40)
      if has_backup STEP35; then
        restore_files STEP35
      elif [[ $1 == STEP40 ]]; then
        echo "cannot restart at $1: no STEP35 backup in $BACKUP" >&2; exit 2
      fi ;;
    STEP50|STEP60) ;;     # these steps do not change the updated files
    *) echo "unknown restart step: $1" >&2; exit 2 ;;
  esac
}

job_rc=0
started=$([[ -z $RESTART_FROM ]] && echo yes || echo no)
echo "=== EODBATCH  business date $BUSINESS_DATE  $(date '+%F %T')"
prepare_restart "${RESTART_FROM:-STEP00}"

for entry in "${STEPS[@]}"; do
  step=${entry%%:*}; pgm=${entry#*:}
  if [[ $started == no ]]; then
    [[ $step == "$RESTART_FROM" ]] || { echo "--- $step skipped (restart)"; continue; }
    started=yes
  fi

  if [[ $pgm == @backup ]]; then
    backup_files "$step"
    rc=0
  else
    set +e
    "$BIN/$pgm" "$BUSINESS_DATE"
    rc=$?
    set -e
    case $rc in
      0|4|8|12|16) ;;
      *) echo "$pgm: crashed with exit code $rc" >&2; rc=16 ;;
    esac
  fi
  echo "--- $step ${pgm#@} RC=$rc" | tr a-z A-Z
  (( rc > job_rc )) && job_rc=$rc
  if (( rc > MAXRC_ALLOWED )); then
    echo "=== EODBATCH ABENDED at $step (RC=$rc). Fix and rerun with --restart $step" >&2
    exit "$rc"
  fi
done

echo "=== EODBATCH ended, max RC=$job_rc"
exit "$job_rc"
