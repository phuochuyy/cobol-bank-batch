#!/usr/bin/env bash
# Replay a recorded debugging session and save what gdb prints.
#
#   scripts/debug-session.sh M1|M2
#
# Each docs-debug-console/M*/ directory has a small input file and session.gdb,
# the commands of the session. The output goes to console.txt next to them.
set -euo pipefail
cd "$(dirname "$0")/.."

W=work/debug-session
mkdir -p "$W"
case ${1:-} in
  M1)
    DIR=docs-debug-console/M1-acctload SOURCES=(src/acctload.cbl)
    export DD_ACCTIN="$DIR/accounts.txt" DD_ACCTMAST="$W/m1-acctmast.dat" ;;
  M2)
    DIR=docs-debug-console/M2-txnvalid SOURCES=(src/txnvalid.cbl src/sub/validtxn.cbl)
    make -s bin/acctload
    DD_ACCTIN=data/accounts.txt DD_ACCTMAST="$W/m2-acctmast.dat" \
      bin/acctload 20261214 > "$W/acctload.log" 2>&1
    export DD_TXNIN="$DIR/transactions.txt" DD_ACCTMAST="$W/m2-acctmast.dat" \
      DD_TXNVAL="$W/txn-valid.dat" DD_TXNREJ="$W/txn-reject.txt" DD_CTLTOT="$W/ctltot.txt" ;;
  *) echo "usage: $0 M1|M2" >&2; exit 2 ;;
esac

# -fdump=ALL makes cobc keep the fields that the program itself hardly uses
pgm="$W/$(basename "${SOURCES[0]}" .cbl)"
cobc -x -g -debug -fdump=ALL -I copybooks -save-temps="$W" -o "$pgm" "${SOURCES[@]}"

# trace-commands echoes each command with a leading "+". The filter drops what
# differs from one machine to the next, so console.txt only changes when the
# program's behaviour does.
gdb -q -batch -nx \
    -ex 'set pagination off' -ex 'set debuginfod enabled off' \
    -ex 'set print frame-arguments none' \
    -ex 'source scripts/cobol-gdb.py' -ex 'set trace-commands on' \
    -x "$DIR/session.gdb" "$pgm" 2>&1 |
  grep -vE 'libxml|libthread_db' |
  sed -E 's/^\+note (.*)/\n# \1/; s/ at 0x[0-9a-f]+: file/: file/; s/0x[0-9a-f]+ in //; s/ \(process [0-9]+\)//; s/[[:space:]]+$//' |
  cat -s > "$DIR/console.txt"
echo "wrote $DIR/console.txt"
