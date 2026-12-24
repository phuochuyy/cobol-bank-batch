#!/usr/bin/env bash
# run-eod.sh: backup, restart and return codes. Small fake programs stand in
# for the COBOL steps, so this tests only the job runner.
set -euo pipefail
ROOT="$(cd "$(dirname "$0")/../.." && pwd)"
T="$ROOT/work/test-restart"
rm -rf "${T:?}"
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
# Only CLOSE can fail, test-dayctl.sh has the rules of the real program
fake dayctl   <<< '[[ $1 == *CLOSE ]] || exit 0'
fake txnvalid <<< 'echo invalid > "$DD_TXNREJ"; echo step10 > "$DD_CTLTOT"'
fake txnsort  <<< ':'
fake acctupdt <<< 'echo post >> "$DD_ACCTMAST"; echo post > "$DD_JOURNAL"; echo funds >> "$DD_TXNREJ"; echo step30 >> "$DD_CTLTOT"'
fake intcalc  <<< 'echo interest >> "$DD_ACCTMAST"; echo interest >> "$DD_JOURNAL"; echo step40 >> "$DD_CTLTOT"'
fake brrpt    <<< 'cat "$DD_JOURNAL" > "$DD_EODRPT"'
fake recon    <<< ':'

DATE=20261214
run() { local rc=0; "$ROOT/scripts/run-eod.sh" "$DATE" "$@" >>"$T/log" 2>&1 || rc=$?; echo "$rc"; }
new() { WORK_DIR="$T/$1"; mkdir -p "$WORK_DIR"; echo load > "$WORK_DIR/acctmast.dat"; }
state() { (cd "$WORK_DIR" && tail -n +1 acctmast.dat txn-reject.txt ctltot.txt journal.dat eod-report.txt); }
expect() {  # NAME ACTUAL WANTED
  if [[ $2 == "$3" ]]; then echo "PASS restart: $1"
  else echo "FAIL restart: $1: got"; echo "$2"; echo "wanted"; echo "$3"; status=1; fi
}

: > "$T/log"
new clean
expect "clean run ends with RC 0" "$(run)" 0
clean=$(state)

# failing program, then the steps it must be possible to restart from
while read -r pgm steps; do
  for step in $steps; do
    new "$pgm-$step"
    echo 12 > "$T/$pgm.rc"
    expect "$pgm failure stops the job" "$(run)" 12
    echo 0 > "$T/$pgm.rc"
    expect "$pgm failed, restart at $step" "$(run --restart "$step")" 0
    expect "$pgm failed, restart at $step: same files as a clean run" "$(state)" "$clean"
  done
done <<'END'
txnvalid STEP10
acctupdt STEP10 STEP20 STEP25 STEP30
intcalc STEP10 STEP30 STEP35 STEP40
brrpt STEP40 STEP50
recon STEP30 STEP40 STEP60
dayctl STEP40 STEP70
END

# A restart cannot skip the step that failed. The clean run before it in the
# same directory left backups of its own, they must not help.
while read -r pgm steps; do
  new "skip-$pgm"
  run > /dev/null
  echo 12 > "$T/$pgm.rc"
  DATE=20261215
  expect "next day: $pgm failure stops the job" "$(run)" 12
  echo 0 > "$T/$pgm.rc"
  for step in $steps; do expect "$pgm failed, refuses to skip to $step" "$(run --restart "$step")" 2; done
  DATE=20261214
done <<'END'
txnvalid STEP20 STEP30
acctupdt STEP35 STEP40
recon STEP65 STEP70
END
expect "unknown step" "$(run --restart STEP99)" 2
expect "the load is not a step of the daily job" "$(run --restart STEP00)" 2

# The second day fails before it has a backup. The first day's backup is still
# there, and restoring it would take back the first day.
new two-days
run > /dev/null
expect "two days: master after day 1" "$(xargs < "$WORK_DIR/acctmast.dat")" "load post interest"
DATE=20261215
echo 12 > "$T/txnvalid.rc"
expect "two days: day 2 fails" "$(run)" 12
echo 0 > "$T/txnvalid.rc"
expect "two days: restart of day 2" "$(run --restart STEP10)" 0
expect "two days: day 1 is not lost" "$(xargs < "$WORK_DIR/acctmast.dat")" "load post interest post interest"
expect "two days: both are archived" "$(ls "$WORK_DIR/archive" | xargs)" "20261214 20261215"

new return-codes
DATE=20261214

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
