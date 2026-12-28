#!/bin/bash
# db/load-feed.sh FEED_DIR BUSINESS_DATE
# Loads the feed of one business day (built by scripts/load-db.sh) into Oracle and reconciles it there.
# Needs only bash, sqlldr and sqlplus, so the same file runs on a workstation, in a container or on a database
# server. The connection comes from the environment:
#   DB_USER, DB_SERVICE, DB_PASSWORD_FILE  see db/lib.sh
#   DB_RESET=1        recreate the tables first (db/schema.sql); they are created anyway when they do not exist
# Return code (docs/business-rules.md, section 4): 0 loaded and reconciled, 8 rejected records or a reconciliation mismatch (the tables
# are unchanged when the load failed), 12 missing feed file or no connection.
set -u
FEED=${1:?usage: load-feed.sh FEED_DIR BUSINESS_DATE}
DATE=${2:?usage: load-feed.sh FEED_DIR BUSINESS_DATE}
DB=$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)

JOB=DBLOAD
. "$DB/lib.sh"

# feed file : control file : staging table
FILES="account.txt:account.ctl dayctl.txt:dayctl.ctl journal.dat:journal.ctl txn-reject.txt:txnrej.ctl
       ctltot.txt:ctltot.ctl"
for f in $FILES; do
  [[ -r $FEED/${f%%:*} ]] || { say "missing feed file ${f%%:*}"; exit 12; }
done
records() { local n; n=$(wc -l < "$FEED/$1"); echo $((n)); }

# Schema
tables=$(sql <<< "SET HEADING OFF FEEDBACK OFF PAGESIZE 0
SELECT COUNT(*) FROM user_tables WHERE table_name = 'ACCOUNT';")
rc=$?
if (( rc != 0 )); then
  echo "$tables" | grep -E '^(ORA|SP2)-' | head -3
  say "cannot connect to the database"; exit 12
fi
if [[ ${DB_RESET:-0} == 1 || $(echo $tables) == 0 ]]; then
  sql < "$DB/schema.sql" || { say "schema failed"; exit 12; }
  say "schema created"
fi

# Load the staging tables. ERRORS=0: the first record that does not convert stops the load (sqlldr RC 2), and
# nothing reaches the tables, because db/load.sql does not run.
for f in $FILES; do
  load_file "${f%%:*}" "${f##*:}"
done

# Move the day into the tables and reconcile it, in one transaction: COMMIT only when every check is OK
counts="$(records account.txt) $(records dayctl.txt) $(records journal.dat) $(records txn-reject.txt)"
counts+=" $(records ctltot.txt)"
sql <<SQL
@$DB/load.sql $DATE
@$DB/recon.sql $DATE $counts
COMMIT;
SQL
rc=$?
(( rc == 0 )) || { say "$DATE rolled back, the tables are unchanged (RC $rc)"; exit 8; }
say "$DATE committed"
exit 0
