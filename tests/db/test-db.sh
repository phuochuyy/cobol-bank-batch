#!/usr/bin/env bash
# The database load (docs/PLAN.md M9): the files of a business day load into
# Oracle, give the same files back, and reconcile in SQL. A damaged feed or a
# changed row ends with RC 8, and a failed load leaves the tables as they were.
#
# The database:
#   - DB_SERVICE set (CI): that database, with DB_USER, DB_PASSWORD_FILE and
#     the local sqlldr and sqlplus
#   - otherwise a throwaway Oracle Free container, when the image is already
#     pulled (make db-test pulls it); the client tools run inside it
#   - otherwise the test prints SKIP, so make test never downloads an image
set -uo pipefail
ROOT="$(cd "$(dirname "$0")/../.." && pwd)"
IMAGE="${DB_IMAGE:-gvenzl/oracle-free:23-slim-faststart}"
T="$ROOT/work/test-db"
rm -rf "${T:?}"
mkdir -p "$T"
status=0

expect() {  # NAME ACTUAL WANTED
  if [[ $2 == "$3" ]]; then echo "PASS db: $1"
  else echo "FAIL db: $1: got"; echo "$2"; echo "wanted"; echo "$3"; status=1; fi
}

# ---- The database ----------------------------------------------------
if [[ -n ${DB_SERVICE:-} ]]; then
  : "${DB_USER:?DB_USER is needed with DB_SERVICE}" "${DB_PASSWORD_FILE:?DB_PASSWORD_FILE is needed with DB_SERVICE}"
  export DB_RUN=""
elif command -v docker > /dev/null && docker image inspect "$IMAGE" > /dev/null 2>&1; then
  CONTAINER="bank-db-test-$$"
  trap 'docker rm -f "$CONTAINER" > /dev/null 2>&1' EXIT
  export DB_USER=BANK DB_SERVICE=localhost:1521/FREEPDB1 DB_PASSWORD_FILE="$T/db-password"
  (umask 077 && head -c 18 /dev/urandom | base64 | tr -dc 'A-Za-z0-9' > "$DB_PASSWORD_FILE")
  chmod 644 "$DB_PASSWORD_FILE"   # the container runs the tools as this user, the file stays in work/
  # The repository is mounted at the same path, so the paths of the feed are the same inside
  docker run -d --name "$CONTAINER" -e ORACLE_RANDOM_PASSWORD=yes -e APP_USER="$DB_USER" \
    -e APP_USER_PASSWORD="$(< "$DB_PASSWORD_FILE")" -v "$ROOT:$ROOT" "$IMAGE" > /dev/null || exit 1
  for _ in $(seq 150); do
    docker logs "$CONTAINER" 2>&1 | grep -q "DATABASE IS READY TO USE" && break
    sleep 2
  done
  export DB_RUN="docker exec -i -u $(id -u):$(id -g) -e DB_USER -e DB_SERVICE -e DB_PASSWORD_FILE $CONTAINER"
else
  echo "SKIP db: no DB_SERVICE and no $IMAGE image (make db-test pulls it)"
  exit 0
fi

# q: SQL*Plus commands from stdin in the test schema, values only
q() {
  { echo "SET HEADING OFF FEEDBACK OFF PAGESIZE 0 LINESIZE 300 TRIMOUT ON TAB OFF"
    printf 'CONNECT %s/"%s"@%s\n' "$DB_USER" "$(< "$DB_PASSWORD_FILE")" "$DB_SERVICE"
    cat
    echo "EXIT"
  } | $DB_RUN sqlplus -s -L /nolog 2>&1 | awk 'NF' | grep -v libxml
}
# load NAME DATE: the load job for the work directory $T/NAME, log to $T/NAME-DATE.log, print the RC
load() {
  local rc=0
  WORK_DIR="$T/$1" "$ROOT/scripts/load-db.sh" "$2" > "$T/$1-$2.log" 2>&1 || rc=$?
  echo "$rc"
}
# feed CASE: load the edited feed of the sample day again, without rebuilding it; log to $T/feed-CASE.log
feed() {
  local rc=0
  $DB_RUN "$ROOT/db/load-feed.sh" "$F" 20261214 > "$T/feed-$1.log" 2>&1 || rc=$?
  echo "$rc"
}
eod() { WORK_DIR="$T/$1" "$ROOT/scripts/run-eod.sh" "$2" > "$T/$1-eod-$2.log" 2>&1; echo $?; }
init() { WORK_DIR="$T/$1" "$ROOT/scripts/init-master.sh" 20261213 > "$T/$1-init.log" 2>&1; }
# snapshot: every row of every table, to prove that a load changed nothing
snapshot() { q <<'SQL'
SELECT 'A ' || acct_id || ' ' || balance || ' ' || acct_status || ' ' || TO_CHAR(as_of_date, 'YYYYMMDD')
FROM account ORDER BY acct_id;
SELECT 'D ' || TO_CHAR(day_date, 'YYYYMMDD') || day_status || ' ' || acct_count || ' ' || total_balance
FROM business_day ORDER BY day_date, day_status;
SELECT 'J ' || TO_CHAR(jrn_date, 'YYYYMMDD') || ' ' || line_no || ' ' || txn_id || ' ' || acct_id || ' '
       || amount || ' ' || balance_before || ' ' || balance_after
FROM journal ORDER BY jrn_date, line_no;
SELECT 'R ' || TO_CHAR(rej_date, 'YYYYMMDD') || ' ' || line_no || ' ' || raw_txn || reason_code
FROM txn_reject ORDER BY rej_date, line_no;
SELECT 'C ' || TO_CHAR(ctl_date, 'YYYYMMDD') || ' ' || program || ' ' || total_name || ' ' || amount
FROM control_total ORDER BY ctl_date, program, total_name;
SQL
}
# unload NAME DATE: the five files of the day written back from the tables in their record layouts. The lines
# without trailing spaces (LINE SEQUENTIAL drops them); the day history and the totals sorted (no line number).
unload() { q <<SQL
SELECT 'account.txt ' || RPAD(acct_id, 10) || RPAD(branch, 4) || RPAD(acct_name, 30) || acct_type || acct_status
       || TO_CHAR(balance * 100, 'FMS000000000000000') || TO_CHAR(int_rate * 10000, 'FM0000000')
       || TO_CHAR(open_date, 'YYYYMMDD')
FROM account ORDER BY acct_id;
SELECT 'ctltot.txt ' || RPAD(program, 8) || RPAD(total_name, 16) || TO_CHAR(txn_count, 'FM000000000')
       || TO_CHAR(amount * 100, 'FMS00000000000000000')
FROM control_total WHERE ctl_date = DATE '${2:0:4}-${2:4:2}-${2:6:2}' ORDER BY 1;
SELECT 'dayctl.txt ' || TO_CHAR(day_date, 'YYYYMMDD') || day_status || TO_CHAR(acct_count, 'FM000000000')
       || TO_CHAR(total_balance * 100, 'FMS00000000000000000')
FROM business_day ORDER BY 1;
SELECT 'journal.dat ' || RPAD(txn_id, 12) || RPAD(acct_id, 10) || RPAD(branch, 4) || txn_type
       || TO_CHAR(amount * 100, 'FM0000000000000') || TO_CHAR(balance_before * 100, 'FMS000000000000000')
       || TO_CHAR(balance_after * 100, 'FMS000000000000000') || TO_CHAR(jrn_date, 'YYYYMMDD') || txn_time
FROM journal WHERE jrn_date = DATE '${2:0:4}-${2:4:2}-${2:6:2}' ORDER BY line_no;
SELECT 'txn-reject.txt ' || RTRIM(raw_txn || reason_code || reason_text)
FROM txn_reject WHERE rej_date = DATE '${2:0:4}-${2:4:2}-${2:6:2}' ORDER BY line_no;
SQL
}
files() {  # NAME DATE: the same five files of the feed, in the same form
  local f d="$T/$1/dbfeed/$2"
  for f in account.txt ctltot.txt dayctl.txt journal.dat txn-reject.txt; do
    if [[ $f == ctltot.txt || $f == dayctl.txt || $f == account.txt ]]; then
      sed 's/ *$//' "$d/$f" | sort
    else
      sed 's/ *$//' "$d/$f"
    fi | sed "s/^/$f /"
  done
}
# recon NAME DATE: db/recon.sql alone on the tables as they are, print the RC and keep the output
recon() {
  local d="$T/$1/dbfeed/$2" counts f
  for f in account.txt dayctl.txt journal.dat txn-reject.txt ctltot.txt; do counts+=" $(wc -l < "$d/$f")"; done
  q <<< "@$ROOT/db/recon.sql $2 $counts" > "$T/$1-recon.log"
  grep -q "all checks OK" "$T/$1-recon.log" && echo 0 || echo 8
}
# mismatches LOG: the names of the failed checks, one word each
mismatches() { sed -nE 's/^DBRECON: MISMATCH ([^:]*).*/\1/p' "$1" | tr ' ' _ | xargs; }

# ---- The sample day --------------------------------------------------
F="$T/day/dbfeed/20261214"
init day
expect "the sample day runs" "$(eod day 20261214)" 4
expect "the sample day loads and reconciles" "$(DB_RESET=1 load day 20261214)" 0
expect "the schema is created" "$(grep -c 'schema created' "$T/day-20261214.log")" 1
expect "every record is loaded" "$(grep -E 'DBLOAD: [a-z-]+\.(txt|dat) loaded' "$T/day-20261214.log" | awk '{print $2, $4}' | xargs)" \
  "account.txt 20 dayctl.txt 3 journal.dat 112 txn-reject.txt 9 ctltot.txt 11"
expect "every check is OK" "$(grep -c 'DBRECON: OK' "$T/day-20261214.log")" 25
expect "no check fails" "$(grep -c 'MISMATCH' "$T/day-20261214.log")" 0
expect "the tables give back the files of the day" "$(unload day 20261214)" "$(files day 20261214)"
expect "a reject with an amount that is not numeric keeps the line and a NULL amount" \
  "$(q <<< "SELECT reason_code || ' ' || NVL(TO_CHAR(amount), 'NULL') || ' ' || SUBSTR(raw_txn, 24, 13)
            FROM txn_reject WHERE raw_txn LIKE '%ABC%';")" "R002 NULL 00000ABC00000"
before=$(snapshot)
expect "a reload reconciles" "$(load day 20261214)" 0
expect "a reload changes nothing" "$(snapshot)" "$before"
expect "a day that is not the last closed one is refused" "$(load day 20261213)" 8

# ---- Changed rows and damaged feeds ----------------------------------
printf '%s\n' "UPDATE account SET balance = balance + 0.01 WHERE acct_id = '1000000005';" "COMMIT;" | q
expect "a changed balance ends with RC 8" "$(recon day 20261214)" 8
expect "a changed balance: the checks that see it" "$(mismatches "$T/day-recon.log")" \
  "SUM_OF_BALANCES_=_BALANCE_AT_THE_CLOSE ACCOUNTS_WHOSE_LAST_MOVEMENT_<>_THEIR_BALANCE"
expect "a reload repairs the changed balance" "$(load day 20261214)" 0
expect "the repaired tables are the tables before" "$(snapshot)" "$before"

cp -r "$F" "$T/feed.orig"
sed -i '5d' "$F/journal.dat"
expect "a missing journal record ends with RC 8" "$(feed nojournal)" 8
expect "a missing journal record: the checks that see it" "$(mismatches "$T/feed-nojournal.log")" \
  "OPENING_+_D_-_W_-_F_+_I_=_BALANCE_AT_THE_CLOSE JOURNAL_W_COUNT_=_ACCTUPDT_WITHDRAWALS JOURNAL_W_AMOUNT_=_ACCTUPDT_WITHDRAWALS JOURNAL_D+W+F_=_ACCTUPDT_READ_-_REJECTED JOURNAL_ROWS_THAT_BREAK_THE_BALANCE_CHAIN"
expect "a missing journal record changes nothing" "$(snapshot)" "$before"

cp "$T/feed.orig/journal.dat" "$F/"
sed -i '1s/R003/R006/' "$F/txn-reject.txt"
expect "a reject code of the wrong step ends with RC 8" "$(feed wrongstep)" 8
expect "a reject code of the wrong step: the checks that see it" "$(mismatches "$T/feed-wrongstep.log")" \
  "TXN_REJECT_R001-R005_COUNT_=_TXNVALID_REJECTED TXN_REJECT_R001-R005_AMOUNT_=_TXNVALID_REJECTED TXN_REJECT_R006-R007_COUNT_=_ACCTUPDT_REJECTED TXN_REJECT_R006-R007_AMOUNT_=_ACCTUPDT_REJECTED"
expect "a reject code of the wrong step changes nothing" "$(snapshot)" "$before"

sed -i '1s/R006/R009/' "$F/txn-reject.txt"
expect "an unknown reject code ends with RC 8" "$(feed unknowncode)" 8
expect "an unknown reject code: the check constraint refuses it" \
  "$(grep -c 'TXN_REJECT_REASON_CK' "$T/feed-unknowncode.log")" 1
expect "an unknown reject code changes nothing" "$(snapshot)" "$before"

cp "$T/feed.orig/txn-reject.txt" "$F/"
sed -i '7s/^\(.\{30\}\)./\1X/' "$F/journal.dat"
expect "an amount that is not numeric ends with RC 8" "$(feed notnumeric)" 8
expect "an amount that is not numeric: SQL*Loader rejects the record" \
  "$(grep -c 'journal.dat: a record was rejected' "$T/feed-notnumeric.log")" 1
expect "an amount that is not numeric changes nothing" "$(snapshot)" "$before"

cp "$T/feed.orig/journal.dat" "$F/"
sed -i '3s/^.\{10\}/9999999998/' "$F/account.txt"
expect "an account missing from the unload ends with RC 8" "$(feed missingaccount)" 8
expect "an account missing from the unload changes nothing" "$(snapshot)" "$before"

cp "$T/feed.orig/account.txt" "$F/"
rm "$F/ctltot.txt"
expect "a missing feed file ends with RC 12" "$(feed nofile)" 12
cp "$T/feed.orig/ctltot.txt" "$F/"
expect "the repaired feed loads again" "$(feed repaired)" 0
expect "the repaired feed gives the tables before" "$(snapshot)" "$before"

# ---- Three days in a row ---------------------------------------------
# The same days as tests/job/test-job.sh; day 3 is a Wednesday without transactions
for day in 20261215 20261216; do
  python3 "$ROOT/tools/gen_data.py" --date $day --seed "$day" --out "$T/$day" > /dev/null
done
: > "$T/20261216/transactions.txt"
init days
expect "three days: day 1" "$(eod days 20261214)$(DB_RESET=1 load days 20261214)" 40
expect "three days: day 2" "$(DATA_DIR="$T/20261215" eod days 20261215)$(load days 20261215)" 40
expect "three days: day 3" "$(DATA_DIR="$T/20261216" eod days 20261216)$(load days 20261216)" 40
expect "three days: day 2 opens with the close of day 1 in the database" \
  "$(grep -c 'OK       OPENING BALANCE = CLOSE OF THE DAY BEFORE' "$T/days-20261215.log")" 1
expect "three days: the history of every day" \
  "$(q <<< "SELECT TO_CHAR(day_date, 'YYYYMMDD') || day_status FROM business_day ORDER BY 1;" | xargs)" \
  "20261213C 20261214C 20261214O 20261215C 20261215O 20261216C 20261216O"
expect "three days: the journal of every day" \
  "$(q <<< "SELECT TO_CHAR(jrn_date, 'YYYYMMDD') || '=' || COUNT(*) FROM journal GROUP BY jrn_date ORDER BY 1;" | xargs)" \
  "$(for d in 20261214 20261215 20261216; do echo "$d=$(wc -l < "$T/days/dbfeed/$d/journal.dat")"; done | xargs)"
expect "three days: the tables give back the files of day 3" "$(unload days 20261216)" "$(files days 20261216)"
expect "three days: day 2 cannot be loaded after day 3" "$(load days 20261215)" 8
exit $status
