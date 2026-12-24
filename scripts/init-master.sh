#!/usr/bin/env bash
# Load the account master once, before the first end-of-day job. After that the
# master itself carries the balances from day to day.
#
#   scripts/init-master.sh OPENING_DATE [--force]
#
# OPENING_DATE is the day the balances in accounts.txt belong to, at close of
# business. The first business date of run-eod.sh is the day after.
# --force throws away an existing master with all its history.
set -euo pipefail

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
BIN="${BIN_DIR:-$ROOT/bin}"
WORK="${WORK_DIR:-$ROOT/work}"
DATA="${DATA_DIR:-$ROOT/data}"

if ! [[ $# -ge 1 && $1 =~ ^[0-9]{8}$ && ( $# -eq 1 || ( $# -eq 2 && $2 == --force ) ) ]]; then
  echo "usage: $0 OPENING_DATE(YYYYMMDD) [--force]" >&2; exit 2
fi
export DD_ACCTIN="$DATA/accounts.txt" DD_ACCTMAST="$WORK/acctmast.dat" DD_DAYCTL="$WORK/dayctl.txt"
mkdir -p "$WORK"
if [[ -e $DD_DAYCTL ]]; then
  if [[ ${2:-} != --force ]]; then
    echo "$WORK already has a master in use. --force replaces it and its history" >&2; exit 8
  fi
  rm -rf "${WORK:?}/dayctl.txt" "${WORK:?}/progress" "${WORK:?}/backup" "${WORK:?}/archive" "${WORK:?}/dbfeed"
fi

"$BIN/acctload" "$1"
"$BIN/dayctl" "$1 INIT"
