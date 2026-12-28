#!/usr/bin/env bash
# The programs with embedded SQL (docs/embedded-sql.md). ACCTSQL unloads the same
# file as ACCTDUMP. SQLPOST posts the day in Oracle with the same result as
# ACCTUPDT, for any commit interval, and also when it is killed halfway and
# started again.
#
# Prints SKIP without a database (tests/db/lib.sh) or without Oracle Instant
# Client, which make sql downloads.
set -uo pipefail
NAME=sql
if [[ ! -x $(dirname "$0")/../../.tools/instantclient_19_33/sdk/procob ]]; then
  echo "SKIP sql: no Oracle Instant Client (make sql downloads it)"
  exit 0
fi
. "$(dirname "$0")/lib.sh"
make -s -C "$ROOT" sql > "$T/make.log" 2>&1 || { cat "$T/make.log"; echo "FAIL sql: make sql"; exit 1; }

# par CASE NAME DATE [OPTION...]: the parallel run of $T/NAME, log to $T/CASE.log, print the RC
par() {
  local log="$T/$1.log" dir="$T/$2" rc=0; shift 2
  WORK_DIR="$dir" "$ROOT/scripts/parallel-run.sh" "$@" > "$log" 2>&1 || rc=$?
  echo "$rc"
}
# post [COMMIT]: SQLPOST alone on the sample day
post() { DD_TXNSRT="$T/day/txn-sorted.dat" "$ROOT/scripts/run-sql.sh" sqlpost "20261214 ${1:-10}"; }
checkpoint() { q <<< "SELECT day_status || ' ' || records_done FROM par_checkpoint WHERE post_date = DATE '2026-12-14';"; }
mismatches() { sed -nE 's/^COMPARE: MISMATCH ([^:]*).*/\1/p' "$1" | tr ' ' _ | xargs; }
# result: every row that SQLPOST wrote
result() { q <<'SQL'
SELECT 'A ' || acct_id || ' ' || balance FROM par_account ORDER BY acct_id;
SELECT 'J ' || TO_CHAR(post_date, 'YYYYMMDD') || ' ' || line_no || ' ' || txn_id || ' ' || acct_id || ' ' || branch
       || txn_type || amount || ' ' || balance_before || ' ' || balance_after || ' ' || txn_time
FROM par_journal ORDER BY post_date, line_no;
SELECT 'R ' || TO_CHAR(post_date, 'YYYYMMDD') || ' ' || line_no || ' ' || raw_txn || reason_code
FROM par_reject ORDER BY post_date, line_no;
SELECT 'C ' || TO_CHAR(post_date, 'YYYYMMDD') || day_status || ' ' || records_done || ' ' || records_amount || ' '
       || last_txn_id || ' ' || journal_rows || ' ' || reject_rows
FROM par_checkpoint ORDER BY post_date;
SQL
}
# lock ACCT: another session locks the account and keeps it until unlock
lock() {
  local line
  coproc LOCKER { $DB_RUN sqlplus -s -L /nolog 2>&1; }
  { printf 'CONNECT %s/"%s"@%s\n' "$DB_USER" "$(< "$DB_PASSWORD_FILE")" "$DB_SERVICE"
    echo "UPDATE par_account SET balance = balance WHERE acct_id = '$1';"
    echo "PROMPT LOCKED"; } >&"${LOCKER[1]}"
  while read -r -t 20 line <&"${LOCKER[0]}"; do [[ $line == LOCKED ]] && return 0; done
  echo "FAIL sql: cannot lock account $1"; exit 1
}
unlock() {
  local pid=$LOCKER_PID
  printf 'ROLLBACK;\nEXIT\n' >&"${LOCKER[1]}"
  wait "$pid"
}

# ---- The sample day --------------------------------------------------
init day
expect "the sample day runs" "$(eod day 20261214)" 4
expect "SQLPOST and ACCTUPDT agree, RC 4 for the rejects" "$(par first day 20261214 --reset)" 4
expect "every comparison is OK" "$(grep -c 'COMPARE: OK' "$T/first.log") $(grep -c MISMATCH "$T/first.log")" "18 0"
expect "102 transactions in units of 10: 11 commits" "$(grep 'commits in' "$T/first.log" | awk '{print $NF}')" 11
wanted=$(result)
expect "a day that is posted is refused" "$(par again day 20261214)" 8
expect "a refused day changes nothing" "$(result)" "$wanted"
for n in 1 7 1000; do
  expect "commit every $n: SQLPOST and ACCTUPDT agree" "$(par "commit$n" day 20261214 --reset --commit "$n")" 4
  expect "commit every $n: the same rows" "$(result)" "$wanted"
done

rc=0; WORK_DIR="$T/day" DB_RESET=1 "$ROOT/scripts/load-db.sh" 20261214 > "$T/load.log" 2>&1 || rc=$?
expect "the batch result loads" "$rc" 0
rc=0; DD_ACCTOUT="$T/acctsql.txt" "$ROOT/scripts/run-sql.sh" acctsql > "$T/acctsql.log" 2>&1 || rc=$?
expect "ACCTSQL ends with RC 0" "$rc" 0
expect "ACCTSQL unloads 20 accounts" "$(wc -l < "$T/acctsql.txt")" 20
expect "ACCTSQL and ACCTDUMP write the same file" \
  "$(cmp "$T/acctsql.txt" "$T/day/dbfeed/20261214/account.txt" 2>&1 && echo same)" same

# ---- The comparison finds a difference -------------------------------
compare() {  # CASE: compare the tables as they are with the files of ACCTUPDT
  local rc=0
  $DB_RUN "$ROOT/db/parallel.sh" compare "$T/day/parallel/20261214/after" 20261214 > "$T/$1.log" 2>&1 || rc=$?
  echo "$rc"
}
q <<< "UPDATE par_account SET balance = balance + 0.01 WHERE acct_id = '1000000005';
COMMIT;"
expect "a balance that differs by 0.01 ends with RC 8" "$(compare cent)" 8
expect "a balance that differs by 0.01: the checks that see it" "$(mismatches "$T/cent.log")" \
  "ACCOUNTS_ONLY_IN_SQLPOST ACCOUNTS_ONLY_IN_ACCTUPDT"
q <<< "UPDATE par_account SET balance = balance - 0.01 WHERE acct_id = '1000000005';
DELETE FROM par_journal WHERE line_no = 5;
COMMIT;"
expect "a missing journal row ends with RC 8" "$(compare row)" 8
expect "a missing journal row: the row check sees it" "$(mismatches "$T/row.log" | grep -c JOURNAL_ROWS_ONLY_IN_ACCTUPDT)" 1

# ---- Killed halfway --------------------------------------------------
# Another session locks an account in the middle of the file. SQLPOST stops there, after some commits and inside an
# open unit of work, and is killed at that point: always the same one, without a test hook in the program.
sorted="$T/day/txn-sorted.dat"
account=$(sed -n 58p "$sorted" | cut -c13-22)
first=$(grep -n -m1 "^.\{12\}$account" "$sorted" | cut -d: -f1)
committed=$(( (first - 1) / 10 * 10 ))
expect "the open unit has postings that are not committed" "$(( first - 1 > committed ))" 1
seed() {  # the opening balances again, without posting
  $DB_RUN env PAR_RESET=1 "$ROOT/db/parallel.sh" seed "$T/day/parallel/20261214/before" 20261214 > "$T/seed.log" 2>&1
  echo $?
}
expect "the day starts again" "$(seed) $(checkpoint)" "0 R 0"
lock "$account"
# Not post: the function would be one more process between this script and the program
DD_TXNSRT="$sorted" "$ROOT/scripts/run-sql.sh" sqlpost "20261214 10" > "$T/killed.log" 2>&1 &
runner=$!
for _ in $(seq 50); do [[ $(checkpoint) == "R $committed" ]] && break; sleep 0.2; done
sleep 1    # from the last commit to the locked account
expect "SQLPOST waits for the locked account" "$(checkpoint)" "R $committed"
expect "SQLPOST is killed" "$(pkill -9 -P "$runner" -x sqlpost && echo yes)" yes
wait "$runner"
expect "a killed program is RC 16" "$?" 16
unlock
expect "only whole units are in the tables" \
  "$(q <<< "SELECT (SELECT COUNT(*) FROM par_journal) + (SELECT COUNT(*) FROM par_reject) || ' '
            || (SELECT COUNT(*) FROM par_txnid) FROM dual;" | awk -v n="$committed" '{print $1 == n, $2 <= n}')" "1 1"

cp "$sorted" "$T/sorted.orig"
partial=$(result)
sed -i '3s/^\(.\{35\}\)./\19/' "$sorted"
expect "another input file is refused" "$(post > "$T/changed.log" 2>&1; echo $?)" 8
expect "another input file is refused for that reason" "$(grep -c 'not the file of the first run' "$T/changed.log")" 1
head -5 "$T/sorted.orig" > "$sorted"
expect "a shorter input file is refused" "$(post > "$T/shorter.log" 2>&1; echo $?)" 8
expect "a refused file changes nothing" "$(result)" "$partial"
cp "$T/sorted.orig" "$sorted"

expect "the restart goes on and agrees with ACCTUPDT" "$(par restart day 20261214)" 4
expect "the restart skips what is committed" "$(grep 'restart after' "$T/restart.log" | awk '{print $NF}')" "$committed"
expect "after the restart: the same rows as without the kill" "$(result)" "$wanted"

# ---- A lock that is not released, a wrong password -------------------
expect "the day starts once more" "$(seed) $(checkpoint)" "0 R 0"
lock "$account"
expect "a lock held for 30 seconds ends with RC 12" "$(post > "$T/timeout.log" 2>&1; echo $?)" 12
expect "a lock held for 30 seconds: the message" "$(grep -c 'another session holds the lock' "$T/timeout.log")" 1
expect "a lock held for 30 seconds keeps the checkpoint" "$(checkpoint)" "R $committed"
unlock
expect "after the lock: the same rows" "$(par unlocked day 20261214) $(result)" "4 $wanted"
echo wrong > "$T/wrong-password"
expect "a wrong password ends with RC 12" \
  "$(DB_PASSWORD_FILE="$T/wrong-password" post > "$T/password.log" 2>&1; echo $?)" 12
expect "a wrong password: the message" "$(grep -c 'DBCONN: ORA-01017' "$T/password.log")" 1

# ---- Two runs at the same time ---------------------------------------
# The first one waits for the account and holds the checkpoint row, the second one waits for the checkpoint row
expect "the day starts for two runs" "$(seed) $(checkpoint)" "0 R 0"
lock "$account"
post > "$T/run1.log" 2>&1 & run1=$!
for _ in $(seq 50); do [[ $(checkpoint) == "R $committed" ]] && break; sleep 0.2; done
post > "$T/run2.log" 2>&1 & run2=$!
sleep 2
unlock
wait "$run1"; rc1=$?
wait "$run2"; rc2=$?
expect "two runs: the first posts the day, the second ends with RC 12" "$rc1 $rc2" "4 12"
expect "two runs: the message of the second" "$(grep -c 'another run is posting this day' "$T/run2.log")" 1
expect "two runs: the same rows as one run" "$(result)" "$wanted"

# ---- Three days in a row ---------------------------------------------
# The same days as test-db.sh; day 3 has no transactions
for day in 20261215 20261216; do
  python3 "$ROOT/tools/gen_data.py" --date $day --seed "$day" --out "$T/$day" > /dev/null
done
: > "$T/20261216/transactions.txt"
"$ROOT/tools/txnctl.py" 20261216 "$T/20261216/transactions.txt" "$T/20261216/transactions.ctl"
init days
expect "three days: day 1" "$(eod days 20261214) $(par day1 days 20261214 --reset)" "4 4"
expect "three days: day 2" "$(DATA_DIR="$T/20261215" eod days 20261215) $(par day2 days 20261215)" "4 4"
expect "three days: day 3, nothing to post" "$(DATA_DIR="$T/20261216" eod days 20261216) $(par day3 days 20261216)" "4 0"
expect "three days: a day that is over is refused" "$(par over days 20261215)" 12
exit $status
