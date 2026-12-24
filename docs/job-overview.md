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

`scripts/run-eod.sh` plays the role of the JCL:
- It binds files to programs through `DD_<name>` environment variables.
- It passes the business date as the `PARM`.
- It stops on RC ≥ 8 and can restart from any step, restoring the updated files from the last backup.
