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
# The account master carries the balances from day to day. It is loaded once, by
# scripts/init-master.sh. STEP05 opens the business date, which must be the day
# after the last one that STEP70 closed.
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
export DD_DAYCTL="$WORK/dayctl.txt"
export DD_TXNIN="$DATA/transactions.txt"
export DD_TXNCTL="$DATA/transactions.ctl"
export DD_ACCTMAST="$WORK/acctmast.dat"
export DD_TXNVAL="$WORK/txn-valid.dat"
export DD_TXNREJ="$WORK/txn-reject.txt"
export DD_TXNSRT="$WORK/txn-sorted.dat"
export DD_SORTWK="$WORK/sortwk.tmp"
export DD_TXNIDWK="$WORK/txnid.tmp"
export DD_JOURNAL="$WORK/journal.dat"
export DD_CTLTOT="$WORK/ctltot.txt"
export DD_EODRPT="$WORK/eod-report.txt"

# step:program, and the rest of the PARM after the business date if there is any
STEPS=(STEP05:dayctl:OPEN STEP10:txnvalid STEP20:txnsort STEP25:@backup
       STEP30:acctupdt STEP35:@backup STEP40:intcalc STEP50:brrpt STEP60:recon
       STEP65:@archive STEP70:dayctl:CLOSE)

# run_program NAME [PARM]: sets rc. The programs end with 0, 4, 8, 12 or 16.
run_program() {
  rc=0
  "$BIN/$1" "$BUSINESS_DATE${2:+ $2}" || rc=$?
  case $rc in
    0|4|8|12|16) ;;
    *) echo "$1: crashed with exit code $rc" >&2; rc=16 ;;
  esac
}

# ---- Backup and restore ----------------------------------------------
# Every file that STEP30 or STEP40 updates or appends to
UPDATED_FILES=("$DD_ACCTMAST" "$DD_TXNREJ" "$DD_CTLTOT" "$DD_JOURNAL")
BACKUP="$WORK/backup"

# Like IDCAMS REPRO before an in-place update. The COMPLETE marker is written
# last, so a backup that was interrupted halfway is never restored. It holds the
# business date: restoring the backup of another day would undo that day.
backup_files() {
  local dir="$BACKUP/$1" f
  mkdir -p "$dir"
  rm -f "${dir:?}/COMPLETE"
  for f in "${UPDATED_FILES[@]}"; do
    if [[ -f $f ]]; then cp "$f" "$dir/"; else rm -f "${dir:?}/${f##*/}"; fi
  done
  echo "$BUSINESS_DATE" > "$dir/COMPLETE"
}

has_backup() { [[ -f $BACKUP/$1/COMPLETE && $(< "$BACKUP/$1/COMPLETE") == "$BUSINESS_DATE" ]]; }
drop_backup() { rm -f "${BACKUP:?}/${1:?}/COMPLETE"; }

restore_files() {
  local dir="$BACKUP/$1" f
  for f in "${UPDATED_FILES[@]}"; do
    if [[ -f $dir/${f##*/} ]]; then cp "$dir/${f##*/}" "$f"; else rm -f "${f:?}"; fi
  done
  echo "--- files restored from the $1 backup"
}

# The next day overwrites these files, and the journal is the only record of each
# movement (on z/OS they would be generation data groups).
archive_files() {
  mkdir -p "$WORK/archive/$BUSINESS_DATE"
  cp "$DD_EODRPT" "$DD_JOURNAL" "$DD_TXNREJ" "$DD_CTLTOT" "$WORK/archive/$BUSINESS_DATE/"
}

# The last step that ended well, with the business date. A restart may go back,
# but not skip the step that failed: STEP70 must not close a day that STEP60
# could not reconcile.
PROGRESS="$WORK/progress"
completed() { echo "$BUSINESS_DATE $1" > "$PROGRESS"; }

# step_before STEPnn, step_after STEPnn
step_before() { local e previous=""; for e in "${STEPS[@]}"; do [[ ${e%%:*} == "$1" ]] && break; previous=${e%%:*}; done; echo "$previous"; }
step_after() { local e; for e in "${STEPS[@]}"; do [[ ${e%%:*} > $1 ]] && { echo "${e%%:*}"; return; }; done; echo "$1"; }

# Undo whatever the failed run changed at or after the restart step.
prepare_restart() {
  local backup="" date="" last="" next
  case $1 in
    STEP10|STEP20|STEP25|STEP30) backup=STEP25 ;;
    STEP35|STEP40) backup=STEP35 ;;
    STEP50|STEP60|STEP65|STEP70) ;;    # these steps do not change the updated files
    *) echo "unknown restart step: $1" >&2; exit 2 ;;
  esac
  run_program dayctl RESTART
  if (( rc > MAXRC_ALLOWED )); then
    echo "=== EODBATCH cannot restart $BUSINESS_DATE (RC=$rc)" >&2; exit "$rc"
  fi
  if [[ -f $PROGRESS ]]; then read -r date last < "$PROGRESS"; fi
  if [[ $date != "$BUSINESS_DATE" ]]; then last=STEP05; fi     # opened, nothing more
  next=$(step_after "$last")
  if [[ $1 > $next ]]; then
    echo "cannot restart at $1: $next has not ended well yet" >&2; exit 2
  fi
  if [[ $1 == STEP30 || $1 == STEP40 ]] && ! has_backup "$backup"; then
    echo "cannot restart at $1: no $backup backup of $BUSINESS_DATE in $BACKUP" >&2; exit 2
  fi
  # Without a backup, the failed run had not yet changed anything
  if [[ -n $backup ]] && has_backup "$backup"; then restore_files "$backup"; fi
  if [[ $backup == STEP25 ]]; then drop_backup STEP35; fi
  completed "$(step_before "$1")"
}

job_rc=0
started=$([[ -z $RESTART_FROM ]] && echo yes || echo no)
echo "=== EODBATCH  business date $BUSINESS_DATE  $(date '+%F %T')"
if [[ -n $RESTART_FROM ]]; then prepare_restart "$RESTART_FROM"; fi

for entry in "${STEPS[@]}"; do
  IFS=: read -r step pgm parm <<< "$entry"
  if [[ $started == no ]]; then
    [[ $step == "$RESTART_FROM" ]] || { echo "--- $step skipped (restart)"; continue; }
    started=yes
  fi

  rc=0
  case $pgm in
    @backup)  backup_files "$step" ;;
    @archive) archive_files ;;
    *)        run_program "$pgm" "$parm" ;;
  esac
  echo "--- $step ${pgm#@} RC=$rc" | tr a-z A-Z
  (( rc > job_rc )) && job_rc=$rc
  if (( rc > MAXRC_ALLOWED )); then
    if [[ $step == STEP05 ]]; then
      echo "=== EODBATCH ended at STEP05 (RC=$rc). The day was not opened, nothing was changed" >&2
    else
      echo "=== EODBATCH ABENDED at $step (RC=$rc). Fix and rerun with --restart $step" >&2
    fi
    exit "$rc"
  fi
  completed "$step"
done

echo "=== EODBATCH ended, max RC=$job_rc"
exit "$job_rc"
