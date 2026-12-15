"""gdb commands for COBOL programs built with cobc -g -fdump=ALL.

  cob-break FILE TEXT   stop at the first source line that contains TEXT
  cob-show NAME...      print COBOL fields by name, decoded (COMP-3 included)
  note TEXT             do nothing: the echoed command is a comment in the log

cobc turns every field into a C variable such as f_80, which says nothing in a
debugging session. The generated PROGRAM.c.l.h holds the original names, so
cob-show looks them up there and lets the GnuCOBOL runtime format the value.
Only working-storage and file fields are known, not LINKAGE parameters.
"""
import re
from pathlib import Path

import gdb


class CobBreak(gdb.Command):
    def __init__(self):
        super().__init__("cob-break", gdb.COMMAND_BREAKPOINTS)

    def invoke(self, arg, from_tty):
        file, text = arg.split(" ", 1)
        for number, line in enumerate(Path(file).read_text().splitlines(), 1):
            if text in line and line[6:7] != "*":
                gdb.execute(f"break {Path(file).name}:{number}")
                return
        raise gdb.GdbError(f"not found in {file}: {text}")


class CobShow(gdb.Command):
    FIELD = re.compile(r"cob_field (f_\d+)\s.*/\* (.+?) \*/")

    def __init__(self):
        super().__init__("cob-show", gdb.COMMAND_DATA)

    def invoke(self, arg, from_tty):
        program = Path(gdb.selected_frame().find_sal().symtab.filename).stem
        header = Path(gdb.current_progspace().filename).parent / f"{program}.c.l.h"
        names = {m[2]: m[1] for m in self.FIELD.finditer(header.read_text())}
        for name in arg.split():
            if name not in names:
                raise gdb.GdbError(f"no field {name} in {header.name}")
            value = gdb.parse_and_eval(f"(char *)cob_get_field_str_buffered(&{names[name]})")
            print(f"    {name:<20} [{value.string()}]")


class Note(gdb.Command):
    def __init__(self):
        super().__init__("note", gdb.COMMAND_USER)

    def invoke(self, arg, from_tty):
        pass


CobBreak()
CobShow()
Note()
