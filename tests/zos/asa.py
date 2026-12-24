#!/usr/bin/env python3
"""Print files with ASA carriage control, as z/OS writes them (RECFM=FBA).

    asa.py to-fba FILE    rewrite FILE in place as records of 121 bytes
    asa.py to-text FILE   print FILE (RECFM=FBA) as GnuCOBOL prints a report

On z/OS, WRITE ... AFTER ADVANCING puts a control byte in front of each
record: 1 = new page, a space = next line, 0 = one blank line first, - = two.
GnuCOBOL writes the same file (ORGANIZATION SEQUENTIAL, 120 bytes a record)
with a form feed or line ends in front of each record instead. to-fba turns
that into the z/OS form, so that a program that reads the report gets the
records that it gets on z/OS. to-text goes back to the form of the line
sequential report, to compare the two versions.
"""
import sys
from pathlib import Path

WIDTH = 120
ADVANCE = {"1": "\f", " ": "\n", "0": "\n\n", "-": "\n\n\n"}


def to_fba(path: Path) -> None:
    data, pos, records = path.read_bytes(), 0, []
    while pos < len(data):
        start = pos
        while pos < len(data) and data[pos] in b"\n\f":
            pos += 1
        control = data[start:pos].decode()
        if pos == len(data):          # the line end that CLOSE adds
            break
        if "\f" in control:
            asa = "1"
        else:
            asa = {"": " ", "\n": " ", "\n\n": "0", "\n\n\n": "-"}[control]
        records.append(asa.encode() + data[pos:pos + WIDTH])
        pos += WIDTH
    path.write_bytes(b"".join(records))


def to_text(path: Path) -> None:
    data = path.read_bytes()
    if len(data) % (WIDTH + 1):
        sys.exit(f"{path}: {len(data)} bytes is not a multiple of {WIDTH + 1}")
    out = []
    for i in range(0, len(data), WIDTH + 1):
        record = data[i:i + WIDTH + 1].decode()
        out.append(ADVANCE[record[0]] + record[1:].rstrip(" "))
    sys.stdout.write("".join(out) + "\n")


if __name__ == "__main__":
    {"to-fba": to_fba, "to-text": to_text}[sys.argv[1]](Path(sys.argv[2]))
