# Plan: cobol-bank-batch

An end-of-day (EOD) batch system for a small bank, written in COBOL in mainframe style.
This is **project 1 of 2** in a portfolio. Project 2 (`cobol-bank-modernization`) reuses this system and modernizes it.

## 1. Goals

- Demonstrate enterprise-style COBOL: indexed files, packed decimal, SORT, control break reports, error handling, return codes, restart.
- Have automated tests and CI, like a real project.
- Run part of the system on real z/OS (IBM Z Xplore), since GnuCOBOL is not a mainframe.
- Estimated duration: **5–6 weeks**.

**CV story:** "Built an end-of-day batch system in COBOL: 8 programs, indexed files, packed decimal, restart after failure, automated regression tests in CI, and runnable on z/OS with JCL."

## 2. EODBATCH job flow

| Step   | Program | Purpose | Input (DD) | Output (DD) |
|--------|---------|---------|------------|-------------|
| STEP05 | DAYCTL `OPEN` | Open the business day: it must follow the last closed day, with the same balance | DAYCTL, ACCTMAST | DAYCTL |
| STEP10 | TXNVALID | Validate transactions, split them into valid and reject files | TXNIN, ACCTMAST | TXNVAL, TXNREJ, CTLTOT |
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
day to day (section 3.7).

**Restart:** `--restart STEPnn` first undoes what the failed run changed. Restarting at STEP10–STEP30 restores
the STEP25 backup, and at STEP35–STEP40 the STEP35 backup. STEP50 and STEP60 do not change those files, so
nothing is restored. When RECON reports a mismatch, restart at the step that caused it, not at STEP60:
for example STEP40 when interest is missing from the journal.

A restart can go back but cannot skip the step that failed, so a day that RECON could not reconcile cannot be closed.
Backups carry the business date, and the backup of another day is never restored.

`ACCTDUMP` is a utility outside the job. It unloads the master to text in the ACCTIN layout, for checks and tests.

## 3. Business rules

### 3.1 Reject reason codes

| Code | Meaning | Detected by |
|------|---------|-------------|
| R001 | Invalid transaction type (not D, W or F) | TXNVALID |
| R002 | Amount is not numeric, or is zero | TXNVALID |
| R003 | Account not found | TXNVALID |
| R004 | Account not active (frozen or closed) | TXNVALID |
| R005 | Transaction date differs from the business date | TXNVALID |
| R006 | Withdrawal exceeds the balance | ACCTUPDT |
| R007 | Duplicate transaction ID | ACCTUPDT |

`tools/gen_data.py` generates at least one bad record for each code.

A transaction gets one code only. The rules are checked in code order and the first failure is reported.

### 3.2 Posting

- **D (deposit):** add to the balance.
- **W (withdrawal):** subtract from the balance. Reject with R006 if the resulting balance would be below 0.
- **F (fee):** always subtract, even if the balance becomes negative (the bank still collects its fee). Note this in the report.
- Update `ACCT-LAST-TXN-DATE` for every account with a posted transaction.
- Transactions are posted in the order account, date, time. Equal keys keep their input order.
- **R007:** the first record in that order keeps the ID and every later one is rejected, on any account. An ID counts as
  used even if its first transaction was rejected with R006. R007 is checked before R006, so a duplicate is never
  evaluated. Only IDs within one run are compared.
- Every posted transaction writes one JOURNAL record (copybook `JRNREC`) with the balance before and after.

### 3.3 Interest calculation (INTCALC)

- Applies only to savings accounts (`S`) that are active (`A`) and have a positive balance.
- Daily interest = balance × annual rate (%) / 100 / 365.
- Round to 2 decimal places with **banker's rounding** (round half to even). This rule must be explicit because project 2 compares results byte for byte.
  INTCALC rounds by hand (`2110-ROUND-HALF-EVEN`) instead of with `ROUNDED MODE IS NEAREST-EVEN`: Enterprise COBOL for z/OS
  has no rounding modes, and its `ROUNDED` always rounds a half up. The two forms gave the same results on 400,000 test
  accounts, 100,000 of them exact halves (see `docs/zos-notes.md`).
- The result is rounded once, at the end. If it rounds to 0.00, the account is left alone and nothing is recorded.
- Interest is calculated on the balance after the day's transactions are posted.
- Each payment writes one JOURNAL record: type `I`, `JRN-TXN-ID` = `INTEREST`, time 000000. `ACCT-LAST-TXN-DATE` does not
  change, because interest is not a customer transaction.
- Simplification: interest is added directly to the balance every day. Real banks usually accrue interest and pay it at month end; that can be added if time allows.

### 3.4 Return codes

| RC | Meaning | Example |
|----|---------|---------|
| 0  | Normal | |
| 4  | Warning, the job continues | Some transactions were rejected |
| 8  | Error, the job stops | Reject rate > 10%, or reconciliation mismatch |
| 12 | Severe error | Unexpected FILE STATUS when opening or reading a file |
| 16 | Abend | A program crashed |

Every OPEN, READ, WRITE and REWRITE must check FILE STATUS.

The runner turns any other exit code into RC = 16. A fatal GnuCOBOL runtime error ends with exit code 1, which would
otherwise pass as less than a warning.

The reject rate is checked by TXNVALID only: rejected / read in STEP10, and RC = 8 when it is above 10%.
Many invalid records mean the input file itself is suspect. Rejects in ACCTUPDT (R006, R007) are RC = 4 at most.

TXNVALID ends with RC = 4 when the input is empty: a day without transactions is unusual, but interest must still be
calculated. A line that is too long or contains an invalid character (FILE STATUS 06 or 09) is RC = 12, because the
file is damaged.

ACCTLOAD skips invalid and duplicate accounts (the first record for an ID wins), lists them, and ends with RC = 8.
It also ends with RC = 8 when no account was loaded: the batch must not run on an incomplete master.

### 3.5 Control totals and reconciliation

Each step writes its record counts and amount totals to CTLTOT (copybook `CTLREC`), one record per total.
TXNVALID creates the file and the later steps append to it. Totals so far:

| Program | Total | Meaning |
|---------|-------|---------|
| TXNVALID | READ | Transactions read |
| TXNVALID | VALID | Written to TXNVAL |
| TXNVALID | REJECTED | Written to TXNREJ; a non-numeric amount counts as 0 |
| ACCTUPDT | OPENING-BALANCE | Accounts and their total balance before posting |
| ACCTUPDT | READ | Transactions read from TXNSRT |
| ACCTUPDT | DEPOSITS, WITHDRAWALS, FEES | Posted transactions by type |
| ACCTUPDT | REJECTED | Rejected with R006 or R007 |
| INTCALC | READ | Accounts and their total balance before interest |
| INTCALC | INTEREST | Accounts that received interest, and the total paid |

TXNSORT writes no totals, but it fails if it reads and writes different counts. RECON can also compare ACCTUPDT READ
with TXNVALID VALID. BRRPT writes no totals either: the report ends with a trailer line instead (section 3.6).

RECON checks that:

- Transactions read = valid + rejected (STEP10).
- Opening balance + deposits − withdrawals − fees + interest = closing balance (bank-wide total).
- Any mismatch results in RC = 8.

In detail, RECON compares both the record counts and the amounts of:

1. TXNVALID: READ = VALID + REJECTED
2. TXNVALID VALID = ACCTUPDT READ (the sort lost nothing)
3. ACCTUPDT: READ = DEPOSITS + WITHDRAWALS + FEES + REJECTED
4. INTCALC READ = OPENING-BALANCE + DEPOSITS − WITHDRAWALS − FEES
5. The balances now on the master = the right side of check 4 + INTEREST
6. JOURNAL records of type D, W and F = DEPOSITS + WITHDRAWALS + FEES
7. JOURNAL records of type I = INTCALC INTEREST
8. TXNREJ records with R001 to R005 = TXNVALID REJECTED (a non-numeric amount counts as 0)
9. TXNREJ records with R006 or R007 = ACCTUPDT REJECTED
10. The pages of EODRPT (headings counted) = the page count in its trailer

A total that is missing, unknown, invalid or present twice (a step ran twice on the same files) is also RC = 8, and so
are an invalid journal record, a reject with an unknown reason code, and a report whose last line that is not blank is
not the trailer.

Checks 6 and 7 were added in M6, after a test with a full disk. GnuCOBOL returns FILE STATUS 00 from CLOSE even when
the last buffer could not be written, so a step can lose records and still end with RC = 0 (found by stepping
through INTCALC with gdb). Check 2 finds the same loss in TXNVAL and TXNSRT, checks 8 and 9 in TXNREJ.
The report has no control totals, so BRRPT ends it with a trailer. A loss on CLOSE always takes the end of a file, so
a report that does not end with the trailer is incomplete. Check 10 shows that the trailer belongs to this report.
A full-disk test showed that BRRPT can lose the last page and still end with RC = 0.

### 3.6 End-of-day report

- 55 lines per page, with a heading and page number on each page. A form feed starts every page.
- Each branch starts on a new page and lists all its accounts by ID, also those without movements. An account line shows
  the closing balance; the day's movements follow in posting order, interest last.
- Totals for each branch, and for the bank on the last page: deposits, withdrawals, fees, interest, net change, closing
  balance and overdrawn accounts. Money that leaves an account is printed as negative (trailing minus).
- A fee that leaves the balance below 0 is marked `OVERDRAWN BY FEE`. An account with a negative closing balance is
  marked `OVERDRAWN`.
- When an account continues on the next page, its line is repeated and marked `CONTINUED`. The totals are never split.
- The last line is the trailer, after a blank line: `*** END OF REPORT ***` and the number of pages
  (`*** END OF REPORT ***     7 PAGES`). RECON uses it to see that the report is complete.

### 3.7 Business days

DAYCTL keeps the history of the business days in the file DAYCTL (copybook `DAYREC`). Records are only added, never
changed: `O` when a day is opened and `C` when it is closed, with the number of accounts and the total balance of the
master. The last record is the current state.

- Every calendar day is a business day and is processed once, in order. The same day twice would pay interest twice; a
  skipped day would pay none. A day without transactions runs with an empty file (RC = 4).
- **OPEN** is refused (RC = 8) when the last day is still open, when the date is not the day after it, or when the
  master no longer has the closing balance of the last day.
- **RESTART** is for the last day only, because later days build on its balances. If that day is already closed, it is
  opened again.
- **CLOSE** runs after RECON, so a closed day is always a reconciled day.
- A missing, empty or damaged history is RC = 12. It is never taken for a fresh start.
- Simplification: there is no calendar of weekends and holidays. A real bank has one, and pays the interest of those days
  on the next business day.

## 4. Milestones

Each milestone is one or more small commits, with tests.

### M0. Project skeleton (done)
Directory structure, copybooks, stub programs, `run-eod.sh` with restart, data generator, CI.

### M1. Data load: ACCTLOAD (done)
- Read ACCTIN, convert to ACCTREC (balance to COMP-3), write to the indexed file.
- Handle duplicate keys and FILE STATUS.
- **Done when:** a small check program reads the master back and finds exactly 20 accounts with the correct balances (`ACCTDUMP`, run by `tests/job/test-acctload.sh`).

### M2. Transaction validation: TXNVALID (done)
- Apply R001–R005, looking up accounts with a keyed READ.
- Put rules R001–R005 in a subprogram, `VALIDTXN` (TXNVALID invokes it with `CALL` and exchanges data through the `LINKAGE SECTION`). Project 2 will call this same subprogram from a REST API, so it must not open files itself: TXNVALID looks up the account and passes the account status in. The source is `src/sub/validtxn.cbl`, its parameters are in copybook `VALIDPRM`, and the Makefile links it into TXNVALID.
- Write TXNVAL, TXNREJ and control totals.
- **Done when:** each of the codes R001–R005 appears in TXNREJ, and RC = 4.

### M3. Sort and posting: TXNSORT, ACCTUPDT (done)
- TXNSORT uses the COBOL `SORT` statement (try both USING/GIVING and INPUT/OUTPUT PROCEDURE). Both
  give the same file; the procedure form is used because it can check each FILE STATUS and count records.
- ACCTUPDT updates the master with READ/REWRITE, writes JOURNAL, and rejects R006 and R007.
- **Done when:** rerunning with `--restart STEP30` gives the same result as a single run (thanks to the backup; `tests/job/test-posting.sh`).

### M4. Interest: INTCALC (done)
- Follow section 3.3 exactly.
- **Done when:** a hand-calculated table for 3 accounts matches the program's results
  ([interest-check.md](interest-check.md), checked by `tests/job/test-interest.sh`).

### M5. Report and reconciliation: BRRPT, RECON (done)
- The report has headings, page numbers, a page break every 55 lines, branch totals and a bank-wide total. Numbers use thousands separators (edited pictures).
- RECON follows section 3.5.
- **Done when:** `eod-report.txt` and `txn-reject.txt` are saved in `tests/expected/` and `make test` passes.

### M6. Testing (done)
- Golden-file regression tests (`tests/run-tests.sh`) run in CI.
- Unit tests for the important logic (interest calculation, transaction validation) with **COBOL Check** from the Open
  Mainframe Project: `tests/unit/`, run by `tools/unit-test.sh`.
  - COBOL Check is archived since May 2026, and 0.2.19 is the last version. It is still the best-known free unit test
    tool for COBOL, and it is pinned by commit and checksum, so it cannot change. If it stops working, the `.cut` files
    are close enough to COBOL to turn into a test driver program.
  - Code under test must be in a paragraph without `GOBACK`, hence `2000-CHECK-RULES` in VALIDTXN.
- Whole-job tests (`tests/job/test-job.sh`): empty input file, high reject rate (RC = 8), restart after a mid-job failure.
  The failure is a full disk, simulated with a file size limit.
- **Done when:** the unit tests fail on deliberately broken copies of the programs (`tests/unit/test-unit.sh`), and every
  restart ends with the same files as a run without the failure.

### M6b. Balances carried from day to day: DAYCTL (done)
- Until M6 every run reloaded the master, so each day started from the same sample balances. The load is now a separate
  job, and the rules of section 3.7 apply.
- **Done when:** three days run in a row, each opens with the closing balance of the day before, the balances of every
  account join up across the archived journals, and a repeated, skipped or out-of-order day is refused
  (`tests/job/test-dayctl.sh`, `tests/job/test-job.sh`).

### M7. Run on z/OS (week 5)
- Sign up for IBM Z Xplore (free, with Credly badges).
- Port at least TXNVALID and ACCTUPDT to z/OS, create the VSAM KSDS with IDCAMS, and write real JCL for the job.
- Save the JCL in `zos/` and record the differences between GnuCOBOL and Enterprise COBOL in `docs/zos-notes.md`.
- Decided while preparing (done without a mainframe):
  - All programs are ported, not only two. `src/` stays the only source: `tools/zos-port.py` writes the z/OS copies to
    `zos/cobol/` (fixed-length data sets instead of line sequential files, the PARM instead of the command line).
  - The JCL is in `zos/jcl/`: ALLOC, COMPILE, INITMAST, EODBATCH, RESTORE and UNLOAD. GDGs keep the files of each day.
  - `tests/zos/test-zos.sh` checks that `zos/cobol/` is up to date and is valid IBM COBOL (`cobc -std=ibm-strict`), runs the
    z/OS copies under GnuCOBOL on fixed-length files and compares every output with the normal job, and checks the JCL
    against the programs and copybooks.
- **Done when:** EODBATCH ends with RC 4 on z/OS, and the downloaded master, journal, rejects and control totals equal
  those of the GnuCOBOL run.
- Done on IBM Z Xplore (Enterprise COBOL 6.5): EODBATCH ends with RC 4, and the master, journal, rejects, control totals
  and report equal those of the GnuCOBOL run. The first run found three problems, now fixed (`docs/zos-notes.md`):
  libraries allocated without `DSORG=PO`, compiler listings over the site's SYSOUT limit (now in `&HLQ..LISTING`), and
  control total records built in the record area across several `WRITE`s, which Enterprise COBOL does not keep.

### M8. Final polish for the CV (week 6)
- README: job flow diagram, sample report, how to run in 3 commands.
  - Done: the README opens with what the project shows (a table by area), a Mermaid diagram of the job with a table of
    the steps, the commands to run it with the end of the job log and a part of the report, the z/OS results, and the
    problems found along the way. The repository is already public.
- Write a short post (blog or LinkedIn) about what was learned.
- ~~Tag `v1.0`~~: dropped by the owner. The repo is already public.

### M9. Move the data to a relational database: Oracle (done)
Goal: the step that most migration projects take after the code, from files to an RDBMS. The batch keeps its files;
after each day, a separate job loads them into Oracle and reconciles them there with SQL. As in M7, the automated
tests run without the real system, and one recorded run on the real system proves the result.

- **Two Oracle targets, one SQL dialect:**
  - Tests and CI: Oracle Database Free in a container (`gvenzl/oracle-free`, a community image made for CI).
  - The real run: a new PDB `BANK` on an Oracle 19c two-node RAC database with Data Guard (the owner's DBA lab).
  - Oracle Free is version 23ai (it reports itself as 26ai): the scripts use only what 19c has (no `BOOLEAN`
    columns, no `IF EXISTS`), so that the same files run on both. The client in CI is Instant Client 19.33.
- **Schema** (`db/schema.sql`), one table per file, built from the copybooks:

  | Table | From | Key |
  |-------|------|-----|
  | `ACCOUNT` | ACCTREC (master, unloaded by ACCTDUMP); the state after the last loaded day | `ACCT_ID` |
  | `BUSINESS_DAY` | DAYREC | `DAY_DATE`, `DAY_STATUS` |
  | `JOURNAL` | JRNREC | `JRN_DATE`, `TXN_ID`, `ACCT_ID` (the id INTEREST repeats for every account, every day); foreign key to `ACCOUNT`; `LINE_NO` keeps the order of the file |
  | `TXN_REJECT` | REJREC | business date and line number in the file |
  | `CONTROL_TOTAL` | CTLREC | business date, `PROGRAM`, `TOTAL_NAME` |

- **Type mapping**, written down in `docs/db-mapping.md` (the mapping document of a migration):
  - A number keeps its digits: `PIC S9(13)V99 COMP-3` and display amounts → `NUMBER(15,2)`, `S9(15)V99` totals →
    `NUMBER(17,2)`, the rate `S9(3)V9(4)` → `NUMBER(7,4)`. Never `BINARY_DOUBLE` or `FLOAT`. The document also names
    the SQL Server and PostgreSQL types (`DECIMAL`, `NUMERIC`).
  - `PIC 9(8)` dates → `DATE`, `PIC 9(6)` times kept as `CHAR(6)` (Oracle has no time-only type). A date that
    cannot be a date (in a reject) → `NULL`.
  - `ACCT-LAST-TXN-DATE` is not in the unload of ACCTDUMP (the ACCTIN layout), and the master is an indexed file
    that SQL\*Loader cannot read, so `ACCOUNT` has no such column: the journal has the dates. The copybooks stay as
    they are (contract with project 2).
  - `PIC X(n)` → `VARCHAR2(n)` without the trailing spaces. Oracle stores an empty string as `NULL`: a field of
    spaces becomes `NULL`, so a column that may be blank must allow it. Codes keep their meaning through `CHECK`
    constraints (`ACCT_TYPE IN ('S','C')`), the 88 levels of the copybooks.
  - A reject keeps the transaction exactly as it was received (`RAW_TXN`, 53 characters) next to the columns that
    could be read: its amount or date may be the reason it was rejected, so they may be `NULL`.
- **Load with SQL\*Loader** (`scripts/load-db.sh BUSINESS_DATE`): runs after EODBATCH, like a downstream feed. A
  control file per file (`db/*.ctl`) cuts the fixed-length records by position (`POSITION(1:10)`), the way copybook
  layouts are usually loaded. The rows go to staging tables first (`ERRORS=0`: a record that does not convert stops
  the load); a PL/SQL step (`db/load.sql`) then replaces the rows of that business date in the real tables, and the
  reconciliation runs in the same transaction, which commits only when every check is OK. A reload gives the same
  tables, and a failed load or a day out of balance changes nothing. Only the last day that EODBATCH closed can be
  loaded: the other files of the work directory belong to it. The batch does not need the database.
  - `db/load-feed.sh` needs only bash, sqlldr and sqlplus, so the same file runs on a workstation, in a container
    or on the database server. The password comes from a file and never appears on a command line.
  - Return codes: 0 loaded and reconciled; 8 refused date, rejected record or reconciliation mismatch; 12 missing
    feed file or no connection.
- **Reconciliation in SQL** (`db/recon.sql`): the checks of RECON again, in SQL against the tables, plus those that
  need more than one file or more than one day. Rows = records of every feed file; sum of balances = closing balance
  of the day; opening + movements = closing; journal by type = control totals; rejects by step = control totals;
  every movement changes the balance by its amount; the day opens with the close of the day before; the balance chain
  of every account across days (`LAG`); the last movement of every account = its balance. A mismatch ends the job with
  RC 8, like RECON (`WHENEVER SQLERROR EXIT 8 ROLLBACK` in SQL\*Plus).
- **Tests** (`tests/db/test-db.sh`): the sample day loads and reconciles; the tables give back the five files byte
  for byte; a reload changes nothing; three days in a row; a changed balance, a missing journal record, a reject code
  of the wrong step, an unknown reject code, an amount that is not numeric and an account missing from the unload each
  end with RC 8 and leave the tables as they were; a missing feed file ends with RC 12. Without a database the test
  prints SKIP: it uses `DB_SERVICE` when set, otherwise a throwaway container when the image is already pulled
  (`make db-test` pulls it). CI runs it in a second job with Oracle Free as a service container and Instant Client
  in the job container (`tools/get-instant-client.sh`, checksums pinned).
- **The run on the lab** (new PDB `BANK` on the RAC database): the lab has its own change process, so the work there
  is a change request of the lab and is recorded in the lab, not in this repository. Points to plan in it:
  - PDB created from the seed on the primary; the physical standby creates it from redo.
  - TDE: new tablespaces are encrypted (`ENCRYPT_NEW_TABLESPACES=ALWAYS`), so the PDB needs its master key, and the
    standby stops applying redo until it has a copy of the keystore with that key (the lab's keystore copy procedure).
  - A RAC service for the PDB (`bank_svc`, preferred on instance 1, available on instance 2) for SQL\*Loader and
    SQL\*Plus to connect to.
  - Space: the fast recovery area was near its 80 % warning; check it first. The data is a few KB.
  - The repository gets only the result: the commands, the row counts and the reconciliation output, without host
    names or passwords.
- Done on 24/12/2026: the container part (tests in CI with Oracle Free) and the run on the lab, recorded in
  `docs/oracle-run.md`:
  - PDB `BANK` on the 19c RAC, with the standby by redo, a TDE key and a RAC service.
  - The sample day loaded with RC 0 and all 25 checks OK.
  - A reload changed nothing, and a damaged feed was rolled back with RC 8.
  - The standby has the same rows.

  Found on the way: the redo of `SET KEY` stops the standby's redo apply until it has the keystore copy (23 s), and
  with a `DB_DOMAIN` the service needs its full name in an easy connect string.
- **Done when:** in the container and on the lab, the sample day loads and reconciles in SQL with RC 0; in the
  container, three days in a row do too, and every damaged case ends with RC 8 without changing the tables; CI runs
  the database tests.

### M10. Post the day in the database: embedded SQL (container done, lab run open)
Goal: COBOL that works on the database itself, as most batch programs on DB2 or Oracle do. M9 only copies the result of
the batch. Here a second posting program runs in parallel with the old one on the same input, and the results are
compared: the *parallel run* of a migration project. The job EODBATCH and its programs do not change.

- **ACCTSQL** (`src/sql/acctsql.pco`): unloads the table `ACCOUNT` with a cursor. The file equals that of ACCTDUMP.
- **SQLPOST** (`src/sql/sqlpost.pco`): the posting of ACCTUPDT (section 3.2) on tables. It reads the same `TXNSRT`.
  - It commits after every N transactions (10 by default). The checkpoint row (records done, their amount, the last id,
    the row counts) is updated in the same transaction as the postings, so after a failure both are there or neither
    is. Run again, SQLPOST reads past the committed records and goes on.
  - All output is in tables. A file could not be rolled back with the unit of work.
  - A duplicate id (R007) is found by the primary key of `PAR_TXNID`, which also survives a restart.
  - The checkpoint row is locked in every unit, so two runs cannot post the same day. The account row is locked from
    the read to the commit. A lock is waited for 30 seconds.
  - Return codes: 0; 4 rejects; 8 the day is already posted, has no opening balances, or the input is not the file of
    the first run; 12 SQL error, lost connection or lock timeout (rolled back to the last commit, run it again).
- **DBCONN** (`src/sql/sub/dbconn.pco`): connects for both. User, service and password come from a file that only this
  user can read, never from the PARM.
- **The parallel run** (`scripts/parallel-run.sh DATE [--commit N] [--reset]`, `make parallel`): the backups that
  EODBATCH takes around STEP30 give both ends. The master of STEP25 is the opening balance of SQLPOST, the files of
  STEP35 are what ACCTUPDT made of it. `db/compare.sql` compares every account, journal row and reject in both
  directions (`MINUS`) and the control totals of ACCTUPDT. A difference is RC 8.
- **Tables** (`db/parallel.sql`): `PAR_ACCOUNT` (one day, loaded again for the next), `PAR_JOURNAL`, `PAR_REJECT`,
  `PAR_TXNID`, `PAR_CHECKPOINT`. They are apart from the tables of M9.
- **Precompiler:** Pro\*COBOL 19.33 from Oracle Instant Client. Oracle supports it only with Micro Focus COBOL, but it
  works with GnuCOBOL. `make sql` is a separate target: the batch builds and runs without Oracle. Details, and the
  differences from DB2: `docs/embedded-sql.md`.
- **Tests** (`tests/db/test-sql.sh`): commit intervals of 1, 7, 10 and 1000 give the same rows; three days in a row.
  Another session locks an account in the middle of the file, SQLPOST is killed with `kill -9` while it waits there, and the
  restart gives the same rows as a run without the kill. Also a lock timeout, two runs at the same time, a changed
  input file, a wrong password, and a changed balance and a missing row that the comparison must find.
- **On the lab (open):** the parallel run on the 19c RAC, with the instance that serves it aborted halfway. The service
  moves to the other instance, and the restart must end without a difference.
- **Done when:** the parallel run ends without a difference in the container, also after a kill; CI runs the tests; and
  the lab run is recorded in `docs/oracle-run.md`.

## 5. Out of scope

- User interface and online transactions (CICS): left for project 2 (REST API).
- Multiple currencies and transfers between accounts: only if time allows.

## 6. Link to project 2

The copybooks (`copybooks/*.cpy`) and the rules in section 3 are the **contract** between the two projects. Project 2 will read the copybooks to generate schemas, and will rewrite INTCALC and compare the results. To change a layout or a rule, update this file first.
