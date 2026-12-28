# The EODBATCH job

The `EODBATCH` job runs these steps in order, once for every business day:

```
once:       accounts.txt ─► ACCTLOAD ─► ACCTMAST (indexed master, carries the balances from day to day)

every day:  DAYCTL ─► TXNVALID ─► TXNSORT ─► ACCTUPDT ─► INTCALC ─► BRRPT ─► RECON ─► DAYCTL
            (open)     ▲    │                   │                     │               (close)
        transactions.txt    └───── TXNREJ ◄─────┘              eod-report.txt
```

- **DAYCTL** opens and closes the business day. A day is processed exactly once, in order, and must start with the
  closing balance of the day before.
- **TXNVALID** validates the day's transactions and writes rejects with reason codes.
- **TXNSORT** sorts the valid transactions with the COBOL `SORT` verb.
- **ACCTUPDT** posts them to the indexed account master and writes a journal.
- **INTCALC** accrues daily interest on savings accounts, using packed decimal and banker's rounding.
- **BRRPT** prints a paginated report with control breaks per branch.
- **RECON** reconciles the control totals of all steps with each other, the master, the journal and the reject file,
  and checks that the report ends with its trailer line.

## Steps and files

| Step   | Program | Purpose | Input (DD) | Output (DD) |
|--------|---------|---------|------------|-------------|
| STEP05 | DAYCTL `OPEN` | Open the business day: it must follow the last closed day, with the same balance | DAYCTL, ACCTMAST | DAYCTL |
| STEP10 | TXNVALID | Validate transactions, check the file against its control record, split it into valid and reject files | TXNIN, TXNCTL, ACCTMAST | TXNVAL, TXNREJ, CTLTOT |
| STEP20 | TXNSORT | Sort transactions by account, date, time (SORT statement) | TXNVAL | TXNSRT |
| STEP25 | (backup) | Back up the files STEP30 updates in place, like IDCAMS REPRO | ACCTMAST, TXNREJ, CTLTOT, JOURNAL | `backup/STEP25/` |
| STEP30 | ACCTUPDT | Post transactions to the master, reject insufficient funds and duplicate IDs | TXNSRT, ACCTMAST | ACCTMAST, JOURNAL, TXNREJ, CTLTOT |
| STEP35 | (backup) | Same backup again, before STEP40 updates the files | ACCTMAST, TXNREJ, CTLTOT, JOURNAL | `backup/STEP35/` |
| STEP40 | INTCALC | Calculate daily interest for active savings accounts | ACCTMAST | ACCTMAST, JOURNAL, CTLTOT |
| STEP50 | BRRPT | End-of-day report with branch totals and a bank-wide total | JOURNAL, ACCTMAST | EODRPT |
| STEP60 | RECON | Reconcile the control totals of all steps | CTLTOT, ACCTMAST, JOURNAL | (return code) |
| STEP65 | (archive) | Keep the files that the next day overwrites, like generation data groups | EODRPT, JOURNAL, TXNREJ, CTLTOT | `archive/<date>/` |
| STEP70 | DAYCTL `CLOSE` | Close the business day and record its closing balance | DAYCTL, ACCTMAST | DAYCTL |

Files are bound through `DD_<name>` environment variables in `scripts/run-eod.sh`, similar to DD statements in JCL.
The business date is passed on the command line (`ACCEPT ... FROM COMMAND-LINE`), similar to `PARM=` in JCL.

**Loading the master** is a separate job, `scripts/init-master.sh OPENING_DATE`, that runs once: ACCTLOAD loads the text
account file and `DAYCTL INIT` records the opening balance. From then on the master itself carries the balances from
day to day ([business-rules.md](business-rules.md), section 7).

**Restart:** `--restart STEPnn` first undoes what the failed run changed. Restarting at STEP10–STEP30 restores
the STEP25 backup, and at STEP35–STEP40 the STEP35 backup. STEP50 and STEP60 do not change those files, so
nothing is restored. When RECON reports a mismatch, restart at the step that caused it, not at STEP60:
for example STEP40 when interest is missing from the journal.

A restart can go back but cannot skip the step that failed, so a day that RECON could not reconcile cannot be closed.
Backups carry the business date, and the backup of another day is never restored.

`ACCTDUMP` is a utility outside the job. It unloads the master to text in the ACCTIN layout, for checks and tests.

## The report

A page of the report looks like this ([full report](../tests/expected/eod-report.txt)):

```
BRRPT                                           BANK END-OF-DAY REPORT                                        PAGE     1
BRANCH DN01                                     BUSINESS DATE 2026-12-14

ACCOUNT     NAME / TRANSACTION              TYPE            STATUS/AMOUNT               BALANCE    NOTE
------------------------------------------------------------------------------------------------------------------------

1000000014  HO HOANG TRANG                  SAVINGS             ACTIVE             2,952,289.14
              T26121400075  05:19:06        DEPOSIT             38,440.85          2,932,053.14
              T26121400089  09:16:14        WITHDRAWAL          90,914.46-         2,841,138.68
              T26121400046  19:20:42        DEPOSIT            110,806.74          2,951,945.42
                                            INTEREST               343.72          2,952,289.14

...
TOTAL BRANCH DN01                                 COUNT                                  AMOUNT
              DEPOSITS                               14                            1,475,299.80
              WITHDRAWALS                             3                              314,577.49-
              FEES                                    2                               22,000.00-
              INTEREST                                4                                1,729.01
              NET CHANGE                             23                            1,140,451.32
              CLOSING BALANCE                         4                           13,143,029.52
              OVERDRAWN ACCOUNTS                      0                                    0.00
```

## The runner

`scripts/run-eod.sh` plays the role of the JCL:
- It binds files to programs through `DD_<name>` environment variables.
- It passes the business date as the `PARM`.
- It stops on RC ≥ 8 and can restart from any step, restoring the updated files from the last backup.

To run the next day on the balances that the first day left behind:

```sh
tools/gen_data.py --date 20261215 --seed 43 --out work/day2
DATA_DIR=work/day2 scripts/run-eod.sh 20261215
```
