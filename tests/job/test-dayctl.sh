#!/usr/bin/env bash
# DAYCTL: which day may be opened, restarted and closed, and a damaged history.
set -euo pipefail
ROOT="$(cd "$(dirname "$0")/../.." && pwd)"
T="$ROOT/work/test-dayctl"
rm -rf "${T:?}"
mkdir -p "$T"
status=0

expect() {  # NAME ACTUAL WANTED
  if [[ $2 == "$3" ]]; then echo "PASS dayctl: $1"
  else echo "FAIL dayctl: $1: got"; echo "$2"; echo "wanted"; echo "$3"; cat "$T/log"; status=1; fi
}
load() { DD_ACCTIN="$1" DD_ACCTMAST="$2" "$ROOT/bin/acctload" 20261213 > /dev/null 2>&1; }
load "$ROOT/data/accounts.txt" "$T/mast"
# One cent more on the first account, and one account less
sed '1s/^\(.\{61\}\)./\18/' "$ROOT/data/accounts.txt" > "$T/cent.txt"; load "$T/cent.txt" "$T/mast-cent"
sed '$d' "$ROOT/data/accounts.txt" > "$T/less.txt"; load "$T/less.txt" "$T/mast-less"
export DD_ACCTMAST="$T/mast" DD_DAYCTL="$T/dayctl"

day() { local rc=0; "$ROOT/bin/dayctl" "$*" > "$T/log" 2>&1 || rc=$?; echo "$rc"; }
days() { cut -c1-9 "$DD_DAYCTL" | xargs; }
TOTALS=000000020+00000005854749269
history() { local d; : > "$DD_DAYCTL"; for d in "$@"; do echo "$d$TOTALS" >> "$DD_DAYCTL"; done; }

# ---- A normal sequence of days ---------------------------------------
expect "open before init"          "$(day 20261214 OPEN)" 12
expect "init"                      "$(day 20261213 INIT)" 0
expect "init stores the balance"   "$(cat "$DD_DAYCTL")" "20261213C$TOTALS"
expect "init twice"                "$(day 20261213 INIT)" 8
expect "nothing to restart yet"    "$(day 20261213 RESTART)" 8
expect "close before open"         "$(day 20261214 CLOSE)" 8
expect "open"                      "$(day 20261214 OPEN)" 0
expect "open twice"                "$(day 20261214 OPEN)" 8
expect "next day while one is open" "$(day 20261215 OPEN)" 8
expect "restart an open day"       "$(day 20261214 RESTART)" 0
expect "close another day"         "$(day 20261215 CLOSE)" 8
expect "close"                     "$(day 20261214 CLOSE)" 0
expect "close twice"               "$(day 20261214 CLOSE)" 8
expect "the same day again"        "$(day 20261214 OPEN)" 8
expect "next day"                  "$(day 20261215 OPEN)" 0
expect "restart the day before"    "$(day 20261214 RESTART)" 8
expect "close the next day"        "$(day 20261215 CLOSE)" 0
expect "restart a closed day"      "$(day 20261215 RESTART)" 0
expect "close it again"            "$(day 20261215 CLOSE)" 0
expect "history" "$(days)" "20261213C 20261214O 20261214C 20261215O 20261215C 20261215O 20261215C"

# ---- The calendar ----------------------------------------------------
while read -r last next rc; do
  history "${last}C"
  expect "$next after $last" "$(day "$next" OPEN)" "$rc"
done <<'END'
20261231 20270101 0
20261130 20261201 0
20270228 20270301 0
20270228 20270229 8
20280228 20280229 0
20280228 20280301 8
20261214 20261216 8
20261214 20261213 8
20261231 20261232 8
END
rm "$DD_DAYCTL"
expect "init with a date that does not exist" "$(day 20261301 INIT)" 8
expect "no history after that" "$([[ -e $DD_DAYCTL ]] || echo none)" none

# ---- The master changed between two days -----------------------------
history 20261214C
expect "one cent more" "$(DD_ACCTMAST="$T/mast-cent" day 20261215 OPEN)" 8
expect "one account less" "$(DD_ACCTMAST="$T/mast-less" day 20261215 OPEN)" 8
expect "missing master" "$(DD_ACCTMAST="$T/none" day 20261215 OPEN)" 12
expect "the day stays closed" "$(days)" 20261214C

# ---- A damaged or missing history ------------------------------------
: > "$DD_DAYCTL"
expect "empty history" "$(day 20261215 OPEN)" 12
history 20261214X
expect "unknown status" "$(day 20261215 OPEN)" 12
history 20261214C; printf '20261215O0000' >> "$DD_DAYCTL"
expect "half a record" "$(day 20261215 OPEN)" 12
history 2026121XC
expect "invalid date" "$(day 20261215 OPEN)" 12
history 20261214C; truncate -s -1 "$DD_DAYCTL"
expect "missing line end" "$(day 20261215 OPEN)" 12
expect "bad function" "$(day 20261215 REOPEN)" 12
expect "bad date" "$(day 2026-12-15 OPEN)" 12
expect "no parameters" "$(day)" 12

# The disk is full: the record is lost, and DAYCTL must notice it
history 20261214C
rc=$( { (trap "" XFSZ; ulimit -f 0; "$ROOT/bin/dayctl" "20261215 OPEN" 2>&1; echo "rc=$?") | cat; } | sed -n 's/^rc=//p')
expect "disk full" "$rc" 12
expect "disk full: the history is intact" "$(days)" 20261214C
exit $status
