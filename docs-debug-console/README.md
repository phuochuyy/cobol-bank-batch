# Debug sessions

Each session follows a handful of records through one program in gdb, and shows
the COBOL fields that explain the result.

| Session | Question | What the fields show |
|---------|----------|----------------------|
| [M1 ACCTLOAD](M1-acctload/console.txt) | Why are 2 of 5 accounts skipped? | Record 4 fails the `NUMERIC` test because its balance contains `A`. Record 5 is valid, but its `WRITE` returns FILE STATUS 22 (duplicate key). |
| [M2 TXNVALID](M2-txnvalid/console.txt) | How does each transaction get its reason code, and why is the RC 8? | `VALIDTXN` returns the first rule that fails, so transaction 5 breaks three rules but gets only R001. 4 of 5 rejected is above the 10% limit, hence RC 8. |
| [M3 ACCTUPDT](M3-acctupdt/console.txt) | Why does the posting order matter, and what is rejected? | The 09:00 deposit is posted before the 10:00 withdrawal that needs it. A withdrawal that would leave -700.00 is rejected (R006), a fee that leaves -100.00 is not. The reused id gives FILE STATUS 22 (R007). |
| [M4 INTCALC](M4-intcalc/console.txt) | How is interest rounded, and who gets none? | Exact halves go to the even cent: 0.015 and 0.025 both become 0.02. The rest of the division (182.5 = half a cent) and whether the cent is odd decide it. The frozen account and the checking account are skipped, so 3 of 5 are paid. |
| [M5 BRRPT](M5-brrpt/console.txt) | When does a branch end, and who prints the last one? | The break happens when `SORT-BRANCH` differs from `WS-CURRENT-BRANCH`. No record follows the last branch, so it is finished after the loop. |
| [M5 RECON](M5-recon/console.txt) | The job is out of balance: where did 0.10 come from? | Checks 1 to 4 agree, so every step before the interest is proven. Only the master itself differs: it changed after INTCALC read it, without a record. |
| [M6 INTCALC](M6-intcalc/console.txt) | INTCALC ended with RC 0, so why is its interest not in the journal? | A real bug, found by the full-disk test. The operating system refuses the data with error 28 (no space left), but only during `CLOSE`, and GnuCOBOL still returns FILE STATUS 00. RECON now compares the journal with the control totals. |
| [M6b DAYCTL](M6b-dayctl/console.txt) | The day before was closed normally, so why is the next day refused? | The date is right, also across the end of the year. But the master has 0.50 more than at the close, on account 1000000001. |

Each directory contains:

- the input: a few records, one per case
- `session.gdb`: the debugger commands, with the reason for each step
- `console.txt`: what gdb printed

`M1-debug5line-debug-console.txt` is the first M1 session, run by hand.

## Replay a session

Requires gdb (`sudo apt install gdb`).

```sh
scripts/debug-session.sh M1     # or M2, M3, M4, M5-brrpt, M5-recon, M6, M6b
                                # builds, runs session.gdb, rewrites console.txt
git diff docs-debug-console     # empty unless the program behaves differently
```

To step through the same input by hand, open the program in VS Code, choose its
configuration under Run and Debug, and press F5. A VS Code task
prepares the files of the earlier steps, such as the loaded account master.

## Reading the log

- Lines that start with `+` are the commands; lines that start with `#` are notes.
- `cob-break` and `cob-show` come from [`scripts/cobol-gdb.py`](../scripts/cobol-gdb.py).
  cobc translates COBOL to C and renames every field (`WS-READ-COUNT` becomes `f_80`).
  `cob-show` finds the field by its COBOL name and decodes it, including packed decimal.
- gdb prints the exit code in octal: `exited with code 010` is RC 8.
