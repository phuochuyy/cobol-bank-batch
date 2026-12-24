# db/lib.sh: the connection and the SQL*Loader step, sourced by db/load-feed.sh and db/parallel.sh. The caller sets
# JOB (the prefix of the messages), DB (this directory) and FEED (the directory with the files). The environment:
#   DB_USER           schema owner
#   DB_SERVICE        easy connect string, host:port/service
#   DB_PASSWORD_FILE  file that holds the password; it is never put on a command line (ps would show it):
#                     sqlldr reads it from a parameter file only this user can read, sqlplus from its standard input
say() { echo "$JOB: $*"; }
for v in DB_USER DB_SERVICE DB_PASSWORD_FILE; do
  [[ -n ${!v:-} ]] || { say "$v is not set"; exit 12; }
done
[[ -r $DB_PASSWORD_FILE ]] || { say "cannot read DB_PASSWORD_FILE"; exit 12; }
command -v sqlldr > /dev/null && command -v sqlplus > /dev/null || { say "sqlldr or sqlplus not found"; exit 12; }

PW=$(< "$DB_PASSWORD_FILE")
TMP=$(umask 077 && mktemp -d)
trap 'rm -rf "$TMP"' EXIT
umask 077
printf 'userid=%s/"%s"@%s\n' "$DB_USER" "$PW" "$DB_SERVICE" > "$TMP/userid.par"
LOG=$FEED/log
mkdir -p "$LOG"

# sql: run SQL*Plus commands from stdin in the schema; its return code is that of the script
sql() {
  { echo "WHENEVER SQLERROR EXIT 12 ROLLBACK"
    printf 'CONNECT %s/"%s"@%s\n' "$DB_USER" "$PW" "$DB_SERVICE"
    cat
    echo "EXIT 0"
  } | sqlplus -s -L /nolog
}

# load_file DATA CTL: load one file of the feed into its staging table. ERRORS=0: the first record that does not
# convert stops the load (sqlldr RC 2) and the job (RC 8).
load_file() {
  local data=$1 ctl=$2 name=${1%.*} rc loaded
  sqlldr parfile="$TMP/userid.par" control="$DB/$ctl" data="$FEED/$data" log="$LOG/$name.log" \
         bad="$LOG/$name.bad" errors=0 silent=all > /dev/null 2>&1
  rc=$?
  loaded=$(grep -m1 -oE '^ *[0-9]+ Rows? successfully loaded' "$LOG/$name.log" | grep -oE '[0-9]+')
  case $rc in
    0) say "$(printf '%-32s%10d' "$data loaded" "${loaded:-0}")" ;;
    2) say "$data: a record was rejected, see $LOG/$name.log"
       grep -m3 -E '^(Record|ORA-)' "$LOG/$name.log"
       exit 8 ;;
    *) say "$data: SQL*Loader failed (RC $rc), see $LOG/$name.log"
       grep -m3 -E '^(SQL\*Loader-|ORA-)' "$LOG/$name.log"
       exit 12 ;;
  esac
}
