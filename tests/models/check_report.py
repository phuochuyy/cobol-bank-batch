#!/usr/bin/env python3
"""Read the end-of-day report back and check it against its sources.

    check_report.py REPORT MASTER JOURNAL

MASTER is an ACCTDUMP of the master. Every account and journal record must be
printed once, under the right branch and account, with the right amounts; the
totals must add up; the pages must be complete; and the last line must be the
trailer with the number of pages. Amounts are integer cents.
"""
import re
import sys
from collections import defaultdict
from pathlib import Path

PAGE_SIZE = 55
KINDS = {"DEPOSIT": "D", "WITHDRAWAL": "W", "FEE": "F", "INTEREST": "I"}
LABELS = ["DEPOSITS", "WITHDRAWALS", "FEES", "INTEREST", "NET CHANGE", "CLOSING BALANCE", "OVERDRAWN ACCOUNTS"]


def cents(text: str) -> int:
    value = int(re.sub(r"[ ,.-]", "", text))
    return -value if "-" in text else value


report = Path(sys.argv[1]).read_text()
master = {a[:10]: a for a in Path(sys.argv[2]).read_text().splitlines()}
journal = Path(sys.argv[3]).read_text().splitlines()

assert report.startswith("\f"), "the report must start with a form feed"
pages = [p.rstrip("\n").split("\n") for p in report[1:].split("\f")]
# The trailer: a blank line and the page count, at the very end
trailer = f"*** END OF REPORT *** {len(pages):5d} PAGES"
assert pages[-1][-2:] == ["", trailer], "the report must end with the trailer"
assert len(pages[-1]) <= PAGE_SIZE, f"page {len(pages)} has {len(pages[-1])} lines"
pages[-1] = pages[-1][:-2]
accounts, moves, totals = {}, defaultdict(list), {}
for number, page in enumerate(pages, 1):
    assert len(page) <= PAGE_SIZE, f"page {number} has {len(page)} lines"
    assert page[0].startswith("BRRPT") and int(page[0].split()[-1]) == number, f"page number on page {number}"
    branch = page[1][:48].strip().removeprefix("BRANCH ")
    assert page[1].endswith("BUSINESS DATE 2026-12-14")
    assert page[3].startswith("ACCOUNT ") and set(page[4]) == {"-"}
    account = title = None
    for line in page[5:]:
        if re.match(r"\d{10}  ", line):
            account, note = line[:10], line[99:].strip()
            row = (line[12:44].strip(), line[44:64].strip(), line[64:75].strip(), cents(line[75:96]), branch)
            if note == "CONTINUED":
                assert accounts[account] == row, f"continued {account}"
            else:
                assert account not in accounts, f"{account} printed twice"
                accounts[account] = row
                assert note == ("OVERDRAWN" if row[3] < 0 else ""), f"note of {account}"
                last_line = line is page[-1]
                assert not (last_line and any(j[12:22] == account for j in journal)), \
                    f"{account} is separated from its movements on page {number}"
        elif line.startswith("TOTAL "):
            title, account = line[:44].strip().removeprefix("TOTAL ").removeprefix("BRANCH "), None
            totals[title] = {}
        elif line and title:
            totals[title][line[14:44].strip()] = (int(line[44:55].replace(",", "")), cents(line[73:96]))
        elif line:
            assert account, f"movement without an account on page {number}"
            moves[account].append((line[14:28].strip(), line[28:44].strip(), KINDS[line[44:56].strip()],
                                   cents(line[56:74]), cents(line[75:96]), line[99:].strip()))

# Accounts and movements against the files
types, states = {"S": "SAVINGS", "C": "CHECKING"}, {"A": "ACTIVE", "F": "FROZEN", "C": "CLOSED"}
assert accounts == {k: (a[14:44].strip(), types[a[44]], states[a[45]], int(a[46:62]), a[10:14])
                    for k, a in master.items()}, "accounts differ from the master"
expected = defaultdict(list)
sums = defaultdict(lambda: {label: [0, 0] for label in LABELS})
for j in journal:
    kind, amount, after, time = j[26], int(j[27:40]), int(j[56:72]), j[80:86]
    signed = amount if kind in "DI" else -amount
    interest = kind == "I"
    expected[j[12:22]].append(("" if interest else j[:12], "" if interest else f"{time[:2]}:{time[2:4]}:{time[4:]}",
                               kind, signed, after, "OVERDRAWN BY FEE" if kind == "F" and after < 0 else ""))
    for where in (j[22:26], "BANK"):
        for label in (LABELS["DWFI".index(kind)], "NET CHANGE"):
            sums[where][label][0] += 1
            sums[where][label][1] += signed
assert moves == expected, "movements differ from the journal"
sums["BANK"]
for a in master.values():
    balance = int(a[46:62])
    for where in (a[10:14], "BANK"):
        for label in ["CLOSING BALANCE"] + (["OVERDRAWN ACCOUNTS"] if balance < 0 else []):
            sums[where][label][0] += 1
            sums[where][label][1] += balance
assert totals == {w: {k: tuple(v) for k, v in s.items()} for w, s in sums.items()}, "totals differ"
print(f"{len(pages)} pages, {len(accounts)} accounts, {len(journal)} movements")
