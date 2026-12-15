#!/usr/bin/env bash
# run-eod.sh: backup, restart and return codes. Small fake programs stand in
# for the COBOL steps, so this tests only the job runner.
set -euo pipefail
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
T="$ROOT/work/test-restart"
mkdir -p "$T/bin"
export BIN_DIR="$T/bin" WORK_DIR
status=0

# fake NAME: reads its shell commands from stdin, then exits with the RC in
# NAME.rc. It changes files before failing, like a real abend.
fake() {
  echo 0 > "$T/$1.rc"
  { echo '#!/usr/bin/env bash'; cat; echo "exit \$(cat '$T/$1.rc')"; } > "$BIN_DIR/$1"
  chmod +x "$BIN_DIR/$1"
}
fake acctload <<< 'echo load > "$DD_ACCTMAST"'
fake txnvalid <<< 'echo invalid > "$DD_TXNREJ"; echo step10 > "$DD_CTLTOT"'
fake txnsort  <<< ':'
fake acctupdt <<< 'echo post >> "$DD_ACCTMAST"; echo post > "$DD_JOURNAL"; echo funds >> "$DD_TXNREJ"; echo step30 >> "$DD_CTLTOT"'
fake intcalc  <<< 'echo interest >> "$DD_ACCTMAST"; echo interest >> "$DD_JOURNAL"; echo step40 >> "$DD_CTLTOT"'
fake brrpt    <<< 'cat "$DD_JOURNAL" > "$DD_EODRPT"'
fake recon    <<< ':'

run() { local rc=0; "$ROOT/scripts/run-eod.sh" 20261214 "$@" >>"$T/log" 2>&1 || rc=$?; echo "$rc"; }
state() { (cd "$WORK_DIR" && tail -n +1 acctmast.dat txn-reject.txt ctltot.txt journal.dat eod-report.txt); }
expect() {  # NAME ACTUAL WANTED
  if [[ $2 == "$3" ]]; then echo "PASS restart: $1"
  else echo "FAIL restart: $1: got"; echo "$2"; echo "wanted"; echo "$3"; status=1; fi
}

: > "$T/log"
WORK_DIR="$T/clean"
expect "clean run ends with RC 0" "$(run)" 0
clean=$(state)

# failing program, then the steps it must be possible to restart from
while read -r pgm steps; do
  for step in $steps; do
    WORK_DIR="$T/$pgm-$step"
    echo 12 > "$T/$pgm.rc"
    expect "$pgm failure stops the job" "$(run)" 12
    echo 0 > "$T/$pgm.rc"
    expect "$pgm failed, restart at $step" "$(run --restart "$step")" 0
    expect "$pgm failed, restart at $step: same files as a clean run" "$(state)" "$clean"
  done
done <<'END'
txnvalid STEP00 STEP10
acctupdt STEP10 STEP20 STEP25 STEP30
intcalc STEP30 STEP35 STEP40
brrpt STEP40 STEP50
END

# STEP30 fails: there is nothing valid to restart STEP40 from, even though
# the earlier clean run in this directory left its own STEP35 backup behind
WORK_DIR="$T/clean"
echo 12 > "$T/acctupdt.rc"
expect "acctupdt failure stops the job" "$(run)" 12
echo 0 > "$T/acctupdt.rc"
expect "refuses to skip a failed update" "$(run --restart STEP40)" 2
expect "unknown step" "$(run --restart STEP99)" 2

echo 4 > "$T/txnvalid.rc"
expect "RC 4 does not stop the job" "$(run)" 4
echo 0 > "$T/txnvalid.rc"

# A crashed program ends with RC 1 (GnuCOBOL runtime error) or 139 (SIGSEGV)
for crash in 1 139; do
  echo $crash > "$T/brrpt.rc"
  expect "exit code $crash is an abend" "$(run)" 16
  expect "exit code $crash stops the job at that step" "$(tail -1 "$T/log")" \
    "=== EODBATCH ABENDED at STEP50 (RC=16). Fix and rerun with --restart STEP50"
done
exit $status
