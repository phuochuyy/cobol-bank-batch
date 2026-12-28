# cobol-bank-batch

[![ci](https://github.com/phuochuyy/cobol-bank-batch/actions/workflows/ci.yml/badge.svg)](https://github.com/phuochuyy/cobol-bank-batch/actions/workflows/ci.yml)

The end-of-day batch of a small bank, written in COBOL the way it is done on a mainframe: one program per job step,
fixed-length records described by copybooks, an indexed account master, packed decimal money, return codes, control
totals and restart.

It runs in two places from the same source:

- on Linux with **GnuCOBOL 3.2**, where a shell script plays the role of JCL;
- on **z/OS with IBM Enterprise COBOL 6.5** (IBM Z Xplore), with real JCL, VSAM, DFSORT and generation data groups.
  The results on z/OS equal the Linux results byte for byte.

After each day, a separate job loads the files of the day into **Oracle** with SQL\*Loader and reconciles them there
in SQL, the step that migration projects take after the code. A COBOL program with **embedded SQL** then posts the same
day directly in Oracle, and the two results are compared row by row.

## What it shows

| Area | In this project |
|------|-----------------|
| Batch design | 10 job steps, return codes 0/4/8/12/16, the job stops at RC ≥ 8, restart from any step with backups of the updated files |
| Files | Indexed master (VSAM KSDS on z/OS), sequential files from copybooks, `SORT` with input and output procedures |
| Money | `COMP-3` amounts, no floating point, banker's rounding written by hand (Enterprise COBOL has no `ROUNDED MODE`) |
| Controls | Each step writes control totals; RECON checks them against each other, the master, the journal and the rejects, and checks the report's trailer line. A day control file stops a day from running twice or out of order |
| Reporting | Paginated branch report with control breaks, page headings and totals; ASA carriage control on z/OS |
| z/OS | JCL for allocation, compile (IGYWCL), VSAM definition (IDCAMS), the daily job and restart; submitted and checked with Zowe CLI |
| Database | Oracle schema from the copybooks with a mapping document, SQL\*Loader control files by position, a PL/SQL load and a SQL reconciliation in one transaction (window functions for the balance chain) |
| Embedded SQL | Pro\*COBOL with GnuCOBOL: cursor, `SELECT ... FOR UPDATE`, commit intervals, checkpoint and restart. Killed halfway and started again, SQLPOST gives the same rows as ACCTUPDT |
| Testing | 31 unit test cases with COBOL Check, about 490 checks in program, job and database tests, golden files, CI on every push with an Oracle container |

## The job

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

| Step | Program | What it does |
|------|---------|--------------|
| STEP05 | DAYCTL | Opens the business day: it must follow the last closed day, and the master must hold that day's closing balance |
| STEP10 | TXNVALID | Validates the transactions (reason codes R001–R005) and writes the rejects |
| STEP20 | TXNSORT | Sorts the valid transactions by account, date and time |
| STEP30 | ACCTUPDT | Posts them to the master and writes the journal; rejects insufficient funds (R006) and duplicate ids (R007) |
| STEP40 | INTCALC | Adds a day of interest to every active savings account with a positive balance |
| STEP50 | BRRPT | Prints the report by branch and account |
| STEP60 | RECON | Reconciles the control totals with each other and with every file that the job wrote |
| STEP70 | DAYCTL | Closes the day and records the closing balance |

Backups before STEP30 and STEP40 make a restart possible; STEP65 archives the day's files. Details:
[docs/job-overview.md](docs/job-overview.md).

## Run it

On Debian or Ubuntu:

```sh
sudo apt install gnucobol3 python3
make          # compile the programs into bin/
make eod      # load 20 sample accounts and run the day 2026-12-14; output goes to work/
```

The job log ends like this:

```
--- STEP50 BRRPT RC=0
RECON: OK       MASTER = OPENING + ALL MOVEMENTS + INTEREST
RECON: OK       JOURNAL POSTED = DEPOSITS + WITHDR + FEES
RECON: OK       JOURNAL INTEREST = INTCALC INTEREST
RECON: OK       TXNREJ R001-R005 = TXNVALID REJECTED
RECON: OK       TXNREJ R006-R007 = ACCTUPDT REJECTED
RECON: OK       EODRPT PAGES = PAGES IN THE TRAILER
RECON: closing balance          20 accounts          62,211,993.83
RECON: all control totals agree
--- STEP60 RECON RC=0
--- STEP65 ARCHIVE RC=0
DAYCTL: CLOSE    business date 20261214
DAYCTL: closing balance          20 accounts          62,211,993.83
--- STEP70 DAYCTL RC=0
=== EODBATCH ended, max RC=4
```

RC 4 is expected: the sample data contains bad transactions on purpose, and rejecting them is a warning.

A part of the report (`work/eod-report.txt`, [full report](tests/expected/eod-report.txt)):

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
```

More commands:

```sh
make test                                      # all tests (needs Java and curl for COBOL Check)
scripts/run-eod.sh 20261214 --restart STEP30   # restart at a step after a failure
make init                                      # back to the sample balances, to run 2026-12-14 again
make db-test                                   # the Oracle tests in a throwaway container (needs Docker)

# the next day, on the balances that the first day left behind
tools/gen_data.py --date 20261215 --seed 43 --out work/day2
DATA_DIR=work/day2 scripts/run-eod.sh 20261215
```

## On z/OS

`zos/` holds the z/OS version: the programs for Enterprise COBOL, generated from `src/` by `tools/zos-port.py`, and
six JCL jobs (ALLOC, COMPILE, INITMAST, EODBATCH, RESTORE, UNLOAD). On IBM Z Xplore, EODBATCH ends with RC 4, and the
master, journal, rejects, control totals and report equal those of the GnuCOBOL run.

The first run on z/OS found a bug that GnuCOBOL hides. After a `WRITE`, Enterprise COBOL no longer keeps the record in
the record area, so the control total records that were built across several writes lost their program name. More in
[docs/zos-notes.md](docs/zos-notes.md).

## In Oracle

`scripts/load-db.sh 20261214` unloads the master with ACCTDUMP, and SQL\*Loader cuts the five files by the positions
of the copybooks into staging tables (`db/*.ctl`). A PL/SQL step then replaces the rows of the business day, and 25
reconciliation checks in SQL run in the same transaction (`db/recon.sql`). The checks are those of RECON again, plus
the ones that need several days: the opening balance against the close of the day before, and the balance chain of
every account across days with `LAG`. The day is committed only when every check is OK, so a damaged feed or a day
out of balance leaves the tables as they were.

```
DBLOAD: journal.dat loaded                     112
...
DBRECON: OK       OPENING + D - W - F + I = BALANCE AT THE CLOSE
DBRECON: OK       JOURNAL ROWS THAT BREAK THE BALANCE CHAIN
DBRECON: all checks OK for 20261214
```

The tests and CI use Oracle Database Free in a container. The same files also ran on an Oracle 19c two-node RAC with
a Data Guard standby and TDE, in a new PDB with a RAC service. The day loaded with all checks OK, a damaged feed was
rolled back, and the standby has the same rows ([docs/oracle-run.md](docs/oracle-run.md)). The mapping of every field
(`COMP-3` to `NUMBER(15,2)`, dates, blanks and `NULL`, 88 levels to check constraints) is in
[docs/db-mapping.md](docs/db-mapping.md).

### Posting in the database

SQLPOST does the work of ACCTUPDT with embedded SQL, on the same sorted transactions. `scripts/parallel-run.sh` runs it
next to the batch, like the parallel run of a migration, and compares every account, journal row and reject. It
commits every 10 transactions and updates a checkpoint row in the same transaction. This run was killed with `kill -9`
in the middle of a unit of work and started again:

```
SQLPOST: restart after record          50
SQLPOST: transactions read             102
SQLPOST: posted                        100
SQLPOST: rejected                        2
SQLPOST: commits in this run             6
...
COMPARE: SQLPOST and ACCTUPDT agree on 20261214
```

How it is built and restarted, and what is different on DB2: [docs/embedded-sql.md](docs/embedded-sql.md).

## Problems found along the way

- **Banker's rounding.** Rounding every half up makes the bank pay slightly too much over many accounts. GnuCOBOL
  has `ROUNDED MODE IS NEAREST-EVEN`, Enterprise COBOL does not, so INTCALC rounds by hand and gives the same result on
  both ([docs/interest-check.md](docs/interest-check.md)).
- **Lost records with a clean return code.** On a full disk GnuCOBOL returns FILE STATUS 00 from `CLOSE` even when the
  last buffer was not written. Full-disk tests found it in INTCALC and BRRPT. RECON now reads back every file that the
  job writes: the journal and the rejects against the control totals, and the report against its trailer line.
- **The record area after `WRITE`** on z/OS, described above.
- **Trailing spaces in embedded SQL.** By default Pro\*COBOL sends a `PIC X` field with its trailing spaces, and Oracle
  does not find `'A1   '` in a `VARCHAR2` column that holds `'A1'`: a duplicate key was not a duplicate. The programs
  are precompiled with `picx=varchar2`.

## Project structure

```
src/              one COBOL program per job step, plus the ACCTDUMP utility
src/sub/          subprograms, such as VALIDTXN with the validation rules
src/sql/          programs with embedded SQL (Pro*COBOL): ACCTSQL, SQLPOST
copybooks/        record layouts shared by all programs
zos/cobol/        the programs for Enterprise COBOL, generated from src/
zos/jcl/          the JCL of the z/OS version
scripts/          the jobs: end of day, master load, database load, parallel run
db/               Oracle schema, SQL*Loader control files, load, reconciliation and comparison SQL
tools/            data generator, z/OS port, COBOL Check and Instant Client download, gdb helper
data/             sample input
tests/job/        each step and the whole job, with real files
tests/unit/       COBOL Check suites for single paragraphs
tests/zos/        checks of the z/OS version that run on Linux
tests/db/         the Oracle load with damaged feeds, and SQLPOST killed and restarted
tests/models/     independent Python models of posting, interest and the report
tests/expected/   golden files for the regression test
docs/             business rules, design decisions, job overview, testing, z/OS and database notes, roadmap
```

## Documentation

- [docs/job-overview.md](docs/job-overview.md): the job steps and data flow
- [docs/business-rules.md](docs/business-rules.md): reason codes, posting, interest, return codes, control totals
- [docs/decisions.md](docs/decisions.md): why the system is built this way
- [docs/interest-check.md](docs/interest-check.md): interest calculated by hand, and why banker's rounding matters
- [docs/testing.md](docs/testing.md): the test levels
- [docs/zos-notes.md](docs/zos-notes.md): running on z/OS, and how GnuCOBOL and Enterprise COBOL differ
- [docs/db-mapping.md](docs/db-mapping.md): every field of the files mapped to an Oracle column, and the conversion rules
- [docs/embedded-sql.md](docs/embedded-sql.md): the programs with embedded SQL, checkpoint and restart, Oracle and DB2
- [docs/oracle-run.md](docs/oracle-run.md): the run on Oracle 19c RAC with Data Guard and TDE
- [docs/ROADMAP.md](docs/ROADMAP.md): what comes next, in what order, and why
- [CHANGELOG.md](CHANGELOG.md): what was added, by date
- [cobol-bank-modernization](https://github.com/phuochuyy/cobol-bank-modernization): the companion project that parses
  the copybooks, wraps the logic in a REST API, rewrites interest calculation in Java and runs the batch on Kubernetes
