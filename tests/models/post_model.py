#!/usr/bin/env python3
"""Independent model of STEP20 and STEP30, to check the COBOL programs against.

    post_model.py ACCOUNTS VALID_TXNS OUT_DIR

Writes the expected sorted.txt, master.txt (ACCTIN layout), journal.txt,
rejects.txt and totals.txt to OUT_DIR. Amounts are integer cents.
"""
import sys
from pathlib import Path


def signed(cents: int, digits: int) -> str:
    return f"{'-' if cents < 0 else '+'}{abs(cents):0{digits}d}"


accounts_path, txns_path, out = sys.argv[1], sys.argv[2], Path(sys.argv[3])
accounts = {line[:10]: line for line in Path(accounts_path).read_text().splitlines()}
balance = {a: int(line[46:62]) for a, line in accounts.items()}
opening = sum(balance.values())

# sorted() is stable, like WITH DUPLICATES IN ORDER
txns = sorted(Path(txns_path).read_text().splitlines(), key=lambda t: (t[12:22], t[36:44], t[44:50]))

journal, rejects, seen = [], [], set()
totals = {name: [0, 0] for name in ("READ", "D", "W", "F", "REJECTED")}


def count(name: str, amount: int) -> None:
    totals[name][0] += 1
    totals[name][1] += amount


for t in txns:
    txn_id, acct, kind, amount = t[:12], t[12:22], t[22], int(t[23:36])
    count("READ", amount)
    before = balance[acct]
    after = before + amount if kind == "D" else before - amount
    reason = None
    if txn_id in seen:
        reason = "R007DUPLICATE TRANSACTION ID"
    elif kind == "W" and after < 0:
        reason = "R006INSUFFICIENT FUNDS"
    seen.add(txn_id)
    if reason:
        count("REJECTED", amount)
        rejects.append(f"{t:<53}{reason}")
        continue
    count(kind, amount)
    balance[acct] = after
    journal.append(f"{txn_id}{acct}{accounts[acct][10:14]}{kind}{amount:013d}"
                   f"{signed(before, 15)}{signed(after, 15)}{t[36:50]}")

rows = [("OPENING-BALANCE", (len(accounts), opening)), ("READ", totals["READ"]), ("DEPOSITS", totals["D"]),
        ("WITHDRAWALS", totals["W"]), ("FEES", totals["F"]), ("REJECTED", totals["REJECTED"])]
result = {
    "sorted.txt": txns,
    "master.txt": [a[:46] + signed(balance[k], 15) + a[62:] for k, a in sorted(accounts.items())],
    "journal.txt": journal,
    "rejects.txt": rejects,
    "totals.txt": [f"ACCTUPDT{name:<16}{n:09d}{signed(amount, 17)}" for name, (n, amount) in rows],
}
for name, lines in result.items():
    (out / name).write_text("".join(line + "\n" for line in lines))
