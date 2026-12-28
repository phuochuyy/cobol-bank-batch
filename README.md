# cobol-bank-batch

[![ci](https://github.com/phuochuyy/cobol-bank-batch/actions/workflows/ci.yml/badge.svg)](https://github.com/phuochuyy/cobol-bank-batch/actions/workflows/ci.yml)

The end-of-day batch of a small bank in COBOL, built the way it is done on a mainframe. It validates and posts the day's
transactions, pays interest, prints the branch report and reconciles every total before the day is closed.

The same source runs on Linux with **GnuCOBOL 3.2** and on **z/OS with Enterprise COBOL 6.5** (IBM Z Xplore), with equal
results.

```mermaid
flowchart LR
    s05["DAYCTL<br/>open day"] --> s10["TXNVALID<br/>validate"] --> s20["TXNSORT<br/>sort"] --> s30["ACCTUPDT<br/>post"]
    s30 --> s40["INTCALC<br/>interest"] --> s50["BRRPT<br/>report"] --> s60["RECON<br/>reconcile"] --> s70["DAYCTL<br/>close day"]

    txn[/transactions/] --> s10
    s10 -.-> rej[/rejects/]
    s30 -.-> rej
    master[(account<br/>master)] <--> s30
    master <--> s40
    s30 --> jrn[/journal/]
    s40 --> jrn
    jrn --> s50
    s50 --> report[/report/]
    s70 ==> load["load-db.sh<br/>SQL*Loader"] --> ora[("Oracle<br/>SQL recon")]
    s20 ==> sqlpost["SQLPOST<br/>post in Oracle"] --> cmp{"compare<br/>with ACCTUPDT"}
```

## What it shows

- **Batch design:** one program per step, return codes, control totals, and restart from any step with backups.
- **COBOL:** indexed files (VSAM KSDS on z/OS), `SORT`, control breaks, `COMP-3` money, banker's rounding written by hand.
- **z/OS:** JCL, IDCAMS, generation data groups, Zowe CLI.
- **Oracle:** SQL\*Loader and reconciliation in SQL, also run on a 19c RAC with Data Guard.
- **Embedded SQL:** a second posting program in Pro\*COBOL with commit intervals and checkpoints. Killed halfway and
  started again, it gives the same rows as the file version.
- **Testing:** COBOL Check unit tests, whole-job tests with simulated failures, golden files, CI with an Oracle container.

## Run it

On Debian or Ubuntu:

```sh
sudo apt install gnucobol3 python3
make          # compile
make eod      # load 20 sample accounts and run the day 2026-12-14; output goes to work/
```

The job ends with RC 4, a warning: the sample data contains bad transactions on purpose.

```sh
make test                                      # all tests (needs Java and curl)
scripts/run-eod.sh 20261214 --restart STEP30   # restart at a step
make init                                      # back to the sample balances, to run the day again
make db-test                                   # the Oracle tests (needs Docker)
```

A part of the [report](tests/expected/eod-report.txt):

```
ACCOUNT     NAME / TRANSACTION              TYPE            STATUS/AMOUNT               BALANCE    NOTE
1000000014  HO HOANG TRANG                  SAVINGS             ACTIVE             2,952,289.14
              T26121400075  05:19:06        DEPOSIT             38,440.85          2,932,053.14
              T26121400089  09:16:14        WITHDRAWAL          90,914.46-         2,841,138.68
              T26121400046  19:20:42        DEPOSIT            110,806.74          2,951,945.42
                                            INTEREST               343.72          2,952,289.14
```

## Problems found along the way

- On a full disk, GnuCOBOL can report a clean `CLOSE` although records are lost. RECON now reads back every file that the
  job writes ([testing](docs/testing.md)).
- After a `WRITE`, Enterprise COBOL no longer keeps the record in the record area. GnuCOBOL hid that bug
  ([z/OS notes](docs/zos-notes.md)).
- Pro\*COBOL sends a `PIC X` field with its trailing spaces, so a duplicate key was not seen as one
  ([embedded SQL](docs/embedded-sql.md)).

## Documentation

| Document | Contents |
|----------|----------|
| [Job overview](docs/job-overview.md) | Steps, files, restart |
| [Business rules](docs/business-rules.md) | Reject codes, posting, interest, return codes, control totals |
| [Design decisions](docs/decisions.md) | Why it is built this way |
| [Testing](docs/testing.md), [interest check](docs/interest-check.md) | Test levels, and interest calculated by hand |
| [z/OS notes](docs/zos-notes.md) | Running on z/OS, GnuCOBOL and Enterprise COBOL compared |
| [Data mapping](docs/db-mapping.md), [embedded SQL](docs/embedded-sql.md), [Oracle run](docs/oracle-run.md) | The database part |
| [Roadmap](docs/ROADMAP.md), [changelog](CHANGELOG.md) | What comes next, what was done |

Programs are in `src/`, record layouts in `copybooks/`, jobs in `scripts/`, the z/OS version in `zos/` and SQL in `db/`.

The companion project [cobol-bank-modernization](https://github.com/phuochuyy/cobol-bank-modernization) (in progress)
puts an online API in front of this batch.
