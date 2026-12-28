#!/usr/bin/env python3
"""Generate deterministic sample input for the end-of-day batch.

Writes two fixed-width text files whose layouts match the copybooks:
  accounts.txt      -> copybooks/ACCTIN.cpy  (77 bytes per record)
  transactions.txt  -> copybooks/TXNREC.cpy  (53 bytes per record)

The transaction file deliberately contains bad records so that every
reject reason code in docs/business-rules.md is exercised.

    python3 tools/gen_data.py --date 20261214 --out data [--accounts 20 --txns 100]
"""
from __future__ import annotations

import argparse
import random
from decimal import Decimal
from pathlib import Path

from txnctl import control_record

BRANCHES = ["HN01", "HN02", "HCM1", "DN01"]
FIRST = ["NGUYEN", "TRAN", "LE", "PHAM", "HOANG", "VU", "DANG", "BUI", "DO", "HO"]
MIDDLE = ["VAN", "THI", "MINH", "THANH", "NGOC", "DUC", "HOANG", "QUOC"]
LAST = ["AN", "BINH", "CHI", "DUNG", "GIANG", "HUNG", "KHANH", "LINH", "NAM", "TRANG"]
CHANNELS = ["ATM", "BRN", "WEB", "MOB"]


def money(d: Decimal) -> int:
    """Decimal amount -> integer number of cents."""
    return int((d * 100).to_integral_value())


def account_line(acct_id, branch, name, typ, status, balance, rate, open_date) -> str:
    cents = money(balance)
    sign = "-" if cents < 0 else "+"
    line = (
        f"{acct_id:<10.10}{branch:<4.4}{name:<30.30}{typ}{status}"
        f"{sign}{abs(cents):015d}"
        f"{money(rate * 100):07d}"  # 9(3)V9(4): rate * 10000
        f"{open_date}"
    )
    assert len(line) == 77, len(line)
    return line


def txn_line(txn_id, acct_id, typ, amount_field, date, time, channel) -> str:
    line = f"{txn_id:<12.12}{acct_id:<10.10}{typ}{amount_field:>13.13}{date}{time}{channel:<3.3}"
    assert len(line) == 53, len(line)
    return line


def main() -> None:
    ap = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    ap.add_argument("--date", required=True, help="business date YYYYMMDD")
    ap.add_argument("--out", default="data", help="output directory")
    ap.add_argument("--accounts", type=int, default=20)
    ap.add_argument("--txns", type=int, default=100,
                    help="number of good transactions (enough to keep STEP10 rejects under 10%%)")
    ap.add_argument("--seed", type=int, default=42)
    args = ap.parse_args()

    rng = random.Random(args.seed)
    out = Path(args.out)
    out.mkdir(parents=True, exist_ok=True)

    accounts = []
    for i in range(1, args.accounts + 1):
        acct_id = f"{1000000000 + i:010d}"
        typ = "S" if i % 3 else "C"
        # A few non-active accounts to trigger reason code R004
        status = {7: "F", 13: "C"}.get(i, "A")
        balance = Decimal(rng.randrange(0, 500_000_000)) / 100
        rate = Decimal(rng.choice(["3.5000", "4.2500", "5.1000"])) if typ == "S" else Decimal("0.1000")
        name = f"{rng.choice(FIRST)} {rng.choice(MIDDLE)} {rng.choice(LAST)}"
        accounts.append((acct_id, rng.choice(BRANCHES), name, typ, status, balance, rate,
                         f"20{rng.randrange(10, 26):02d}{rng.randrange(1, 13):02d}{rng.randrange(1, 29):02d}"))

    (out / "accounts.txt").write_text("".join(account_line(*a) + "\n" for a in accounts))

    active = [a for a in accounts if a[4] == "A"]
    txns = []
    seq = 0

    def next_id() -> str:
        nonlocal seq
        seq += 1
        return f"T{args.date[2:]}{seq:05d}"

    def t(acct_id, typ, amount: Decimal | str, date=args.date, channel=None):
        amt = amount if isinstance(amount, str) else f"{money(amount):013d}"
        hhmmss = f"{rng.randrange(0, 24):02d}{rng.randrange(0, 60):02d}{rng.randrange(0, 60):02d}"
        txns.append(txn_line(next_id(), acct_id, typ, amt, date, hhmmss, channel or rng.choice(CHANNELS)))

    for _ in range(args.txns):
        acct = rng.choice(active)
        typ = rng.choices(["D", "W", "F"], weights=[5, 4, 1])[0]
        amount = Decimal(rng.randrange(1_000, 20_000_000)) / 100 if typ != "F" else Decimal("11000.00")
        t(acct[0], typ, amount)

    # Deliberately bad records - one per reject reason code
    t(active[0][0], "X", Decimal("100.00"))            # R001 invalid type
    t(active[1][0], "D", "00000ABC00000")              # R002 amount not numeric
    t(active[2][0], "D", Decimal("0"))                 # R002 amount zero
    t("9999999999", "D", Decimal("500.00"))            # R003 account not found
    t(accounts[6][0], "D", Decimal("500.00"))          # R004 account frozen
    t(accounts[12][0], "W", Decimal("500.00"))         # R004 account closed
    t(active[3][0], "D", Decimal("500.00"), date="20200101")  # R005 wrong date
    t(active[4][0], "W", Decimal("999999999.00"))      # R006 insufficient funds (ACCTUPDT)
    txns.append(txns[0][:12] + txns[1][12:])           # R007 duplicate transaction id

    rng.shuffle(txns)
    (out / "transactions.txt").write_text("".join(x + "\n" for x in txns))
    (out / "transactions.ctl").write_text(control_record(args.date, txns))
    print(f"wrote {len(accounts)} accounts and {len(txns)} transactions to {out}/")


if __name__ == "__main__":
    main()
