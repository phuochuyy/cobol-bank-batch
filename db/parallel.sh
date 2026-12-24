#!/bin/bash
# db/parallel.sh seed|compare FEED_DIR BUSINESS_DATE
# The database side of scripts/parallel-run.sh, with only bash, sqlldr and sqlplus, like db/load-feed.sh.
#   seed     load the master from before STEP30 (account.txt) as the opening balances of SQLPOST; PAR_RESET=1
#            starts a day again that SQLPOST has already posted, in full or in part
#   compare  load the files from right after STEP30 into the staging tables and compare them with the result
# The connection: see db/lib.sh. Return code: 0 ok, 8 differences or a rejected record, 12 missing file or SQL error.
set -u
MODE=${1:?usage: parallel.sh seed|compare FEED_DIR BUSINESS_DATE}
FEED=${2:?usage: parallel.sh seed|compare FEED_DIR BUSINESS_DATE}
DATE=${3:?usage: parallel.sh seed|compare FEED_DIR BUSINESS_DATE}
DB=$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)
JOB=PARALLEL
. "$DB/lib.sh"

case $MODE in
  seed)    FILES="account.txt:account.ctl" ;;
  compare) FILES="account.txt:account.ctl journal.dat:journal.ctl txn-reject.txt:txnrej.ctl ctltot.txt:ctltot.ctl" ;;
  *) say "unknown mode $MODE"; exit 12 ;;
esac
for f in $FILES; do
  [[ -r $FEED/${f%%:*} ]] || { say "missing file ${f%%:*}"; exit 12; }
done

tables=$(sql <<< "SET HEADING OFF FEEDBACK OFF PAGESIZE 0
SELECT table_name FROM user_tables WHERE table_name IN ('STG_ACCOUNT', 'PAR_CHECKPOINT');") || {
  echo "$tables" | grep -E '^(ORA|SP2)-' | head -3
  say "cannot connect to the database"; exit 12
}
if [[ $tables != *STG_ACCOUNT* ]]; then
  sql < "$DB/schema.sql" || { say "schema failed"; exit 12; }
fi
if [[ $tables != *PAR_CHECKPOINT* ]]; then
  sql < "$DB/parallel.sql" || { say "schema of the parallel run failed"; exit 12; }
  say "tables created"
fi

for f in $FILES; do
  load_file "${f%%:*}" "${f##*:}"
done
if [[ $MODE == seed ]]; then
  sql <<< "@$DB/seed.sql $DATE ${PAR_RESET:-0}"
else
  sql <<< "@$DB/compare.sql $DATE"
fi
