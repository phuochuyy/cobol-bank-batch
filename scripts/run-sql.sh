#!/usr/bin/env bash
# Run a program with embedded SQL (make sql) with its connection.
#
#   scripts/run-sql.sh PROGRAM [PARM]      e.g. DD_ACCTOUT=out.txt scripts/run-sql.sh acctsql
#
# DB_USER, DB_PASSWORD_FILE and DB_SERVICE as for scripts/load-db.sh. SQL_SERVICE
# replaces DB_SERVICE when the program, which runs here, reaches the database at
# another address than DB_RUN does (a container with a published port).
# The program reads the connection from the file DD_DBCONN, which only this user
# can read and which is removed afterwards. The other DD_ names come from the caller.
# Return codes: those of the program; 12 without a connection, 16 after a crash.
set -uo pipefail
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
BIN="${BIN_DIR:-$ROOT/bin}"

[[ $# -eq 1 || $# -eq 2 ]] || { echo "usage: $0 PROGRAM [PARM]" >&2; exit 2; }
for v in DB_USER DB_SERVICE DB_PASSWORD_FILE; do
  [[ -n ${!v:-} ]] || { echo "RUN-SQL: $v is not set" >&2; exit 12; }
done
[[ -r $DB_PASSWORD_FILE ]] || { echo "RUN-SQL: cannot read DB_PASSWORD_FILE" >&2; exit 12; }
[[ -x $BIN/sql/$1 ]] || { echo "RUN-SQL: no program $BIN/sql/$1 (make sql builds it)" >&2; exit 12; }

DD_DBCONN=$(umask 077 && mktemp)
export DD_DBCONN
trap 'rm -f "$DD_DBCONN"' EXIT
printf '%s\n' "$DB_USER" "${SQL_SERVICE:-$DB_SERVICE}" "$(< "$DB_PASSWORD_FILE")" > "$DD_DBCONN"

rc=0
"$BIN/sql/$1" ${2:+"$2"} || rc=$?
case $rc in
  0|4|8|12|16) ;;
  *) echo "$1: crashed with exit code $rc" >&2; rc=16 ;;
esac
exit "$rc"
