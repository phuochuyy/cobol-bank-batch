#!/usr/bin/env python3
"""Write the control record (copybook TXNCTL) of a transaction file.

    tools/txnctl.py BUSINESS_DATE TRANSACTIONS CONTROL_FILE

A field that is not numeric counts as 0, as in TXNVALID.
"""
import sys
from pathlib import Path


def number(field: str) -> int:
    return int(field) if field.isascii() and field.isdigit() else 0


def control_record(date: str, lines: list[str]) -> str:
    amount = sum(number(x[23:36]) for x in lines)
    hash_total = sum(number(x[12:22]) for x in lines)
    return f"{date}{len(lines):09d}{amount:017d}{hash_total:018d}\n"


if __name__ == "__main__":
    date, source, target = sys.argv[1:]
    Path(target).write_text(control_record(date, Path(source).read_text("latin-1").split("\n")[:-1]))
