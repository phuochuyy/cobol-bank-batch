#!/usr/bin/env bash
# Unit test paragraphs of one program with COBOL Check.
#
#   scripts/unit-test.sh PROGRAM-ID [--build]      e.g. INTCALC, VALIDTXN
#
# COBOL Check copies the program, comments out its file I/O, and puts the test
# cases of tests/unit/PROGRAM-ID/PROGRAM-ID.cut at the start of the PROCEDURE
# DIVISION. The result is an ordinary COBOL program:
# work/unit/PROGRAM-ID-ut.cbl.
# --build stops there, so that it can be run in a debugger.
#
# SOURCE=file tests another version of the program.
set -euo pipefail
cd "$(dirname "$0")/.."

PGM=${1:?usage: $0 PROGRAM-ID [--build]}
W=work/unit
SUITE=tests/unit/$PGM/$PGM.cut
SOURCE=${SOURCE:-$(grep -l "^       PROGRAM-ID\. $PGM\.$" src/*.cbl src/sub/*.cbl)}
jar=$(scripts/get-cobol-check.sh)
mkdir -p "$W/src"

# Expand COPY here. COBOL Check 0.2.19 gets it wrong when a program has several
# FDs: it inserts the first copybook again in place of each of the others.
awk '$1 == "COPY" && NF == 2 && substr($0, 7, 1) != "*" {
       file = "copybooks/" substr($2, 1, length($2) - 1) ".cpy"
       while ((rc = (getline line < file)) > 0) print line
       if (rc < 0) { print "cannot read " file > "/dev/stderr"; exit 1 }
       close(file); next
     }
     { print }' "$SOURCE" > "$W/src/$PGM.cbl"

rm -f "$W/generated.cbl"
if ! java -jar "$jar" -c tests/unit/config.properties -p "$PGM" > "$W/$PGM-generate.log" 2>&1 ||
   [[ ! -f $W/generated.cbl || -s $W/parser-errors.txt ]]; then
  cat "$W/$PGM-generate.log" "$W/parser-errors.txt" >&2
  exit 12
fi
mv -f "$W/generated.cbl" "$W/$PGM-ut.cbl"

# A subprogram has no storage for its LINKAGE SECTION. A driver provides it and
# CALLs the subprogram, as its real caller does.
programs=("$W/$PGM-ut.cbl")
if [[ -f tests/unit/drivers/$PGM.cbl ]]; then programs=("tests/unit/drivers/$PGM.cbl" "${programs[@]}"); fi
cobc -x -g -debug -fdump=ALL -Wno-others -I copybooks -save-temps="$W" -o "$W/$PGM-ut" "${programs[@]}"
if [[ ${2:-} == --build ]]; then exit 0; fi

rc=0
"$W/$PGM-ut" > "$W/$PGM-results.txt" 2> "$W/$PGM-stderr.txt" || rc=$?
sed -E 's/[[:space:]]+$//' "$W/$PGM-results.txt"
grep -v libxml "$W/$PGM-stderr.txt" >&2 || true

# A GOBACK in the code under test would end the run early with RC 0, so also
# check that every Expect and Verify was reached.
written=$(grep -ciE '^ *(expect|verify) ' "$SUITE")
executed=$(sed -nE 's/^ *([0-9]+) TEST CASES WERE EXECUTED.*/\1/p' "$W/$PGM-results.txt")
if [[ ${executed:-0} -ne $written ]]; then
  echo "only ${executed:-some} of $written checks were executed" >&2
  exit 8
fi
exit "$rc"
