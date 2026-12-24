# tests/db/lib.sh: the database of the tests, sourced by tests/db/test-*.sh. The caller sets NAME: the work directory
# is work/test-NAME ($T) and the messages start with PASS NAME.
#
# The database:
#   - DB_SERVICE set (CI): that database, with DB_USER, DB_PASSWORD_FILE and
#     the local sqlldr and sqlplus
#   - otherwise a throwaway Oracle Free container, when the image is already
#     pulled (make db-test pulls it); the client tools run inside it, and
#     SQL_SERVICE is its address for the programs that run outside
#   - otherwise the test prints SKIP, so make test never downloads an image
ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)"
IMAGE="${DB_IMAGE:-gvenzl/oracle-free:23-slim-faststart}"
T="$ROOT/work/test-$NAME"
rm -rf "${T:?}"
mkdir -p "$T"
status=0

expect() {  # WHAT ACTUAL WANTED
  if [[ $2 == "$3" ]]; then echo "PASS $NAME: $1"
  else echo "FAIL $NAME: $1: got"; echo "$2"; echo "wanted"; echo "$3"; status=1; fi
}

if [[ -n ${DB_SERVICE:-} ]]; then
  : "${DB_USER:?DB_USER is needed with DB_SERVICE}" "${DB_PASSWORD_FILE:?DB_PASSWORD_FILE is needed with DB_SERVICE}"
  export DB_RUN="${DB_RUN:-}"
elif command -v docker > /dev/null && docker image inspect "$IMAGE" > /dev/null 2>&1; then
  CONTAINER="bank-$NAME-test-$$"
  trap 'docker rm -f "$CONTAINER" > /dev/null 2>&1' EXIT
  export DB_USER=BANK DB_SERVICE=localhost:1521/FREEPDB1 DB_PASSWORD_FILE="$T/db-password"
  (umask 077 && head -c 18 /dev/urandom | base64 | tr -dc 'A-Za-z0-9' > "$DB_PASSWORD_FILE")
  chmod 644 "$DB_PASSWORD_FILE"   # the container runs the tools as this user, the file stays in work/
  # The repository is mounted at the same path, so the paths of the feed are the same inside. Docker picks a free port.
  docker run -d --name "$CONTAINER" -e ORACLE_RANDOM_PASSWORD=yes -e APP_USER="$DB_USER" \
    -e APP_USER_PASSWORD="$(< "$DB_PASSWORD_FILE")" -v "$ROOT:$ROOT" -p 127.0.0.1::1521 "$IMAGE" > /dev/null || exit 1
  for _ in $(seq 150); do
    docker logs "$CONTAINER" 2>&1 | grep -q "DATABASE IS READY TO USE" && break
    sleep 2
  done
  SQL_SERVICE="$(docker port "$CONTAINER" 1521/tcp | head -1)/FREEPDB1"
  export SQL_SERVICE
  export DB_RUN="docker exec -i -u $(id -u):$(id -g) -e DB_USER -e DB_SERVICE -e DB_PASSWORD_FILE $CONTAINER"
else
  echo "SKIP $NAME: no DB_SERVICE and no $IMAGE image (make db-test pulls it)"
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
# init NAME, eod NAME DATE: load the master and run the end-of-day job in the work directory $T/NAME
init() { WORK_DIR="$T/$1" "$ROOT/scripts/init-master.sh" 20261213 > "$T/$1-init.log" 2>&1; }
eod() { WORK_DIR="$T/$1" "$ROOT/scripts/run-eod.sh" "$2" > "$T/$1-eod-$2.log" 2>&1; echo $?; }
