#!/usr/bin/env bash
# Database load job: runs after the end-of-day job, like a downstream feed, and
# loads the files of the business day into Oracle (docs/db-mapping.md).
#
#   scripts/load-db.sh BUSINESS_DATE
#
# Builds the feed in $WORK/dbfeed/BUSINESS_DATE: the master unloaded by ACCTDUMP
# (the master is an indexed file that SQL*Loader cannot read) and copies of
# DAYCTL, JOURNAL, TXNREJ and CTLTOT. Then db/load-feed.sh loads and reconciles it.
# Only the last business day that the end-of-day job closed can be loaded: the
# other files of $WORK belong to that day.
#
#   FEED_ONLY=1   build the feed and stop (to carry it to a database server)
#   DB_RUN        prefix for db/load-feed.sh, for a client that is somewhere else,
#                 e.g. "docker exec -i <container>" when the files are mounted
#                 at the same path; empty runs the local sqlldr and sqlplus
# The connection: DB_USER, DB_SERVICE, DB_PASSWORD_FILE (see db/load-feed.sh).
# Return codes: 0 ok, 8 refused or rejected or out of balance, 12 missing file.
set -uo pipefail

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
BIN="${BIN_DIR:-$ROOT/bin}"
WORK="${WORK_DIR:-$ROOT/work}"

[[ $# -eq 1 && $1 =~ ^[0-9]{8}$ ]] || { echo "usage: $0 BUSINESS_DATE(YYYYMMDD)" >&2; exit 2; }
BUSINESS_DATE=$1

[[ -r $WORK/dayctl.txt ]] || { echo "LOAD-DB: no business day history in $WORK" >&2; exit 12; }
last=$(grep -E '^[0-9]{8}C' "$WORK/dayctl.txt" | tail -1 | cut -c1-8)
if [[ $last != "$BUSINESS_DATE" ]]; then
  echo "LOAD-DB: $BUSINESS_DATE is not the last closed business day (${last:-none})" >&2; exit 8
fi

FEED="$WORK/dbfeed/$BUSINESS_DATE"
rm -rf "$FEED"
mkdir -p "$FEED"
if ! DD_ACCTMAST="$WORK/acctmast.dat" DD_ACCTOUT="$FEED/account.txt" "$BIN/acctdump" > "$FEED/acctdump.log" 2>&1; then
  cat "$FEED/acctdump.log" >&2
  echo "LOAD-DB: ACCTDUMP failed" >&2; exit 12
fi
for f in dayctl.txt journal.dat txn-reject.txt ctltot.txt; do
  cp "$WORK/$f" "$FEED/" || { echo "LOAD-DB: missing $f" >&2; exit 12; }
done
echo "LOAD-DB: feed for $BUSINESS_DATE in $FEED"
[[ ${FEED_ONLY:-0} == 1 ]] && exit 0

# shellcheck disable=SC2086 # DB_RUN is a command prefix of several words
${DB_RUN:-} "$ROOT/db/load-feed.sh" "$FEED" "$BUSINESS_DATE"
rc=$?
echo "LOAD-DB: $BUSINESS_DATE ended with RC=$rc"
exit $rc
