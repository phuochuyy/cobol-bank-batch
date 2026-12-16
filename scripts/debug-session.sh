#!/usr/bin/env bash
# Replay a recorded debugging session and save what gdb prints.
#
#   scripts/debug-session.sh M1|M2|M3|M4|M5-brrpt|M5-recon|M6|M6b [--prepare]
#
# --prepare only creates the input files in work/debug-session, for debugging
# by hand (VS Code runs it before it starts the program).
#
# Each docs-debug-console/M*/ directory has a small input file and session.gdb,
# the commands of the session. The output goes to console.txt next to them.
set -euo pipefail
cd "$(dirname "$0")/.."

W=work/debug-session
mkdir -p "$W"
# earlier_step NAME: run a step that comes before the program in the job
earlier_step() { make -s "bin/$1"; "bin/$1" 20261214 > "$W/$1.log" 2>&1; }

case ${1:-} in
  M1)
    DIR=docs-debug-console/M1-acctload SOURCES=(src/acctload.cbl)
    export DD_ACCTIN="$DIR/accounts.txt" DD_ACCTMAST="$W/m1-acctmast.dat" ;;
  M2)
    DIR=docs-debug-console/M2-txnvalid SOURCES=(src/txnvalid.cbl src/sub/validtxn.cbl)
    export DD_TXNIN="$DIR/transactions.txt" DD_ACCTMAST="$W/m2-acctmast.dat" \
      DD_TXNVAL="$W/m2-txn-valid.dat" DD_TXNREJ="$W/m2-txn-reject.txt" DD_CTLTOT="$W/m2-ctltot.txt"
    DD_ACCTIN=data/accounts.txt earlier_step acctload ;;
  M3)
    DIR=docs-debug-console/M3-acctupdt SOURCES=(src/acctupdt.cbl)
    export DD_ACCTMAST="$W/m3-acctmast.dat" DD_TXNSRT="$W/m3-txn-sorted.dat" \
      DD_TXNIDWK="$W/m3-txnid.tmp" DD_JOURNAL="$W/m3-journal.dat" \
      DD_TXNREJ="$W/m3-txn-reject.txt" DD_CTLTOT="$W/m3-ctltot.txt"
    : > "$DD_TXNREJ"; : > "$DD_CTLTOT"     # ACCTUPDT appends to these
    DD_ACCTIN="$DIR/accounts.txt" earlier_step acctload
    DD_TXNVAL="$DIR/transactions.txt" DD_SORTWK="$W/m3-sortwk.tmp" earlier_step txnsort ;;
  M4)
    DIR=docs-debug-console/M4-intcalc SOURCES=(src/intcalc.cbl)
    export DD_ACCTMAST="$W/m4-acctmast.dat" DD_JOURNAL="$W/m4-journal.dat" DD_CTLTOT="$W/m4-ctltot.txt"
    : > "$DD_JOURNAL"; : > "$DD_CTLTOT"    # INTCALC appends to these
    DD_ACCTIN="$DIR/accounts.txt" earlier_step acctload ;;
  M5-brrpt)
    DIR=docs-debug-console/M5-brrpt SOURCES=(src/brrpt.cbl)
    export DD_ACCTMAST="$W/m5-brrpt-acctmast.dat" DD_JOURNAL="$DIR/journal.txt" \
      DD_EODRPT="$W/m5-eod-report.txt" DD_SORTWK="$W/m5-sortwk.tmp"
    DD_ACCTIN="$DIR/accounts.txt" earlier_step acctload ;;
  M5-recon)
    DIR=docs-debug-console/M5-recon SOURCES=(src/recon.cbl)
    export DD_ACCTMAST="$W/m5-recon-acctmast.dat" DD_CTLTOT="$DIR/ctltot.txt" DD_JOURNAL="$DIR/journal.txt"
    DD_ACCTIN="$DIR/accounts.txt" earlier_step acctload ;;
  M6)
    DIR=docs-debug-console/M6-intcalc SOURCES=(src/intcalc.cbl)
    export DD_ACCTMAST="$W/m6-acctmast.dat" DD_JOURNAL=/dev/full DD_CTLTOT="$W/m6-ctltot.txt"
    : > "$DD_CTLTOT"                       # INTCALC appends to it
    DD_ACCTIN="$DIR/accounts.txt" earlier_step acctload ;;
  M6b)
    DIR=docs-debug-console/M6b-dayctl SOURCES=(src/dayctl.cbl)
    export DD_ACCTMAST="$W/m6b-acctmast.dat" DD_DAYCTL="$W/m6b-dayctl.txt"
    cp "$DIR/dayctl.txt" "$DD_DAYCTL"      # DAYCTL appends to it
    DD_ACCTIN="$DIR/accounts.txt" earlier_step acctload ;;
  *) echo "usage: $0 M1|M2|M3|M4|M5-brrpt|M5-recon|M6|M6b [--prepare]" >&2; exit 2 ;;
esac
if [[ ${2:-} == --prepare ]]; then exit 0; fi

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
