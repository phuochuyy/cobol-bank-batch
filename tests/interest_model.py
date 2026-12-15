#!/usr/bin/env python3
"""Independent model of STEP40, to check INTCALC against.

    interest_model.py MASTER BUSINESS_DATE OUT_DIR

MASTER is the account master before INTCALC, in the ACCTIN layout. Writes the
expected master.txt, journal.txt and totals.txt to OUT_DIR. Everything is
integer arithmetic: balances in cents, rates in 1/10000 percent.
"""
import sys
from pathlib import Path


def signed(cents: int, digits: int) -> str:
    return f"{'-' if cents < 0 else '+'}{abs(cents):0{digits}d}"


def interest(balance: int, rate: int) -> int:
    """Cents of interest for one day, an exact half goes to the even cent."""
    cents, rest = divmod(balance * rate, 10_000 * 36_500)
    half = 10_000 * 36_500 // 2
    return cents + (rest > half or (rest == half and cents % 2 == 1))


accounts = Path(sys.argv[1]).read_text().splitlines()
date, out = sys.argv[2], Path(sys.argv[3])
master, journal, total_read, total_interest = [], [], 0, 0
for a in accounts:
    balance, rate = int(a[46:62]), int(a[62:69])
    total_read += balance
    amount = interest(balance, rate) if a[44:46] == "SA" and balance > 0 else 0
    if amount:
        journal.append(f"{'INTEREST':<12}{a[:14]}I{amount:013d}{signed(balance, 15)}{signed(balance + amount, 15)}"
                       f"{date}000000")
        total_interest += amount
    master.append(a[:46] + signed(balance + amount, 15) + a[62:])

(out / "master.txt").write_text("".join(x + "\n" for x in master))
(out / "journal.txt").write_text("".join(x + "\n" for x in journal))
(out / "totals.txt").write_text(
    f"INTCALC READ            {len(accounts):09d}{signed(total_read, 17)}\n"
    f"INTCALC INTEREST        {len(journal):09d}{signed(total_interest, 17)}\n")
