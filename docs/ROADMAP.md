# Roadmap: cobol-bank-batch

What comes next for this project, in what order, and how each part is known to be finished. Last updated 2026-12-28.

This file is only about work that has not started or is not finished. Finished work is in the
[changelog](../CHANGELOG.md), the rules are in [business-rules.md](business-rules.md), and the reasons behind the design are
in [decisions.md](decisions.md).

## Where the project stands

The daily job is complete. It runs on Linux and on z/OS with the same results, its data loads into Oracle and reconciles
there, and a second posting program with embedded SQL gives the same rows as the first. Three
smaller things are still open (section 1).

What a real bank batch has and this one does not:

| Gap | Today | Closed by |
|-----|-------|-----------|
| Proof that the input is complete | The job accepts a transaction file with half of its records missing | Input control |
| Changes to accounts | Accounts are loaded once. No program opens, closes or freezes one | Account maintenance |
| Db2, the usual database next to COBOL on a mainframe | Embedded SQL has run on Oracle only | Posting in Db2 |
| Weekends and holidays | Every calendar day is a business day | Business calendar |
| Month end | Interest is added to the balance every day, and customers get no statement | Month end |
| Accounting | The movements never reach a general ledger | Ledger extract |
| Known limits under load | The tests use 20 accounts and about 100 transactions a day | Volume |

## Order

| Order | Work | Size | Depends on |
|-------|------|------|------------|
| 1 | Finish what is open: reject limit in STEP30, the parallel run on the RAC lab, an article | Small | The lab, for the parallel run |
| 2 | Input control | Small | Nothing |
| 3 | Post the day in Db2 | Medium | A short trial that decides if it goes ahead |
| 4 | Account maintenance | Medium | Nothing |
| 5 | Business calendar | Medium | Nothing |
| 6 | Month end: accrued interest and statements | Large | Business calendar, account maintenance |
| 7 | Ledger extract | Small | Nothing; includes accrued interest if month end is done |
| 8 | Volume | Medium | Nothing; more useful after Db2 and month end |

The reject limit and input control come first: they are small, and both close a way for a bad file to end in a closed day.
Db2 follows because it is the largest gap in technique and changes no rule. The calendar and month end change how interest
is calculated, which the companion project also uses, so they come later and together.

The work can stop after any row and leave a complete system. Rows 1 to 4 are the most useful ones.

## 1. Finish what is open

### Reject limit in STEP30

TXNVALID stops the job when more than 10 % of the input is rejected. ACCTUPDT has no such limit: its rejects (R006, R007)
are never more than RC 4. A trial with 200,009 transactions showed what that means. The data generator writes only five
digits of sequence number into an id, so about half of the ids were duplicates. ACCTUPDT rejected 100,737 transactions
as R006 or R007, and the job still closed the day with RC 4.

- Give ACCTUPDT a limit of its own, with RC 8 above it. To decide: the percentage, and whether R006 counts. A customer
  without enough money is normal business; many duplicate ids mean a file was sent twice or built wrongly.
- The master is already updated when the limit is reached. The restart must go back to the STEP25 backup, as it does for
  every other failure in STEP30.
- Let `tools/gen_data.py` refuse more transactions than its ids can number.
- **Done when:** a file with too many duplicates ends with RC 8, the day stays open, and a restart with a good file gives
  the same result as a run without the failure.

### The parallel run on the RAC lab

- Run the parallel run on Oracle 19c RAC and abort the instance that serves SQLPOST while it holds an uncommitted unit
  of work.
- **Done when:** SQLPOST ends with RC 12, the service moves to the other instance, the restart continues from the
  checkpoint without a difference from ACCTUPDT, and the result is in [oracle-run.md](oracle-run.md).

### An article

- A short post about one problem and its solution. Candidates: the record area after `WRITE` on z/OS, records lost with
  a clean FILE STATUS on a full disk, or the restart after `kill -9` in the middle of a unit of work.
- **Done when:** it is published and linked from the README.

## 2. Input control

In a trial, the transaction file was cut from 109 records to 60. The job posted the 60, RECON reported that all control
totals agree, and the day was closed. RECON proves that no step lost a record; nothing proves that the file was complete when
it arrived.

- The sender delivers a small control file next to the transactions: business date, number of records and total amount. A
  hash total of the account numbers, the sum of a field that is never summed otherwise, also catches a changed account.
- It is a file of its own, with a new copybook. A trailer record inside the transaction file would change `TXNREC`, which is
  a contract with the companion project.
- TXNVALID compares the control file with what it read. A difference is RC 8, before anything is posted.
- The control file is required. If it were optional, a lost control file would switch the check off.
- `tools/gen_data.py` writes it, and the z/OS job gets the DD statement.
- **Done when:** a cut file, a file of another day, a changed amount and a changed account each end with RC 8 in STEP10 with
  the master unchanged, and a missing control file ends with RC 12.

## 3. Post the day in Db2

SQLPOST again, on Db2. The comparison between Oracle and Db2 in [embedded-sql.md](embedded-sql.md) comes from the
documentation today; this work replaces it with results.

- **Trial first.** Db2 for Linux has a precompiler for COBOL (`db2 prep`), with targets for IBM COBOL, Micro Focus COBOL
  and ANSI COBOL. GnuCOBOL is not one of them. One small program with a cursor and one `UPDATE` decides whether the output
  compiles and links with GnuCOBOL.
- **If the trial works:**
  - Db2 Community Edition in a container, as the Oracle tests do with Oracle Free. `make` and `make test` still work without it.
  - A Db2 version of the tables and of SQLPOST, with the same checkpoint and the same return codes.
  - The precompile and `BIND` steps as separate targets, because they are separate steps on a mainframe too.
  - The kill, lock timeout and changed input tests of the Oracle version, run against Db2.
- **If it does not:** write down why in embedded-sql.md and stop. A second COBOL compiler is not worth it for this alone.
- **On z/OS:** Db2 for z/OS differs from Db2 for Linux in `BIND`, plans, locking and connection. If the IBM Z Xplore
  account can use a Db2 subsystem (not checked yet), add the JCL for precompile, bind and run. If not, the documents must
  say that only Db2 for Linux was tested.
- **Done when:** the parallel run on Db2 ends without a difference, also after a kill, and the Db2 column of the
  comparison table says which lines were seen in a test.

## 4. Account maintenance

The master is loaded once and then only its balances change. A bank opens, closes and freezes accounts every day. This is
also the classic master file update: add, change and close records of an indexed file from a file of requests.

- A new program, ACCTMNT, runs after the day is opened and before TXNVALID, so an account opened today can receive a deposit
  today.
- Requests: open an account, freeze it, release it, close it, change its interest rate.
- Rules to add to [business-rules.md](business-rules.md), with their own reason codes: an account id exists only once; an
  account closes only with a balance of zero; a closed account never opens again and is never deleted.
- Every accepted request writes an audit record with the values before and after.
- The step updates the master in place, so it needs a backup before it and its place in the restart rules, on Linux and in
  the JCL. RECON checks: accounts at the open + opened today = accounts at the close.
- The daily load into Oracle already adds and updates accounts. The audit file gets a table of its own.
- **Done when:** one account is opened, used, frozen, released, emptied and closed over several days; every refused request
  has its reason code; and a failure in the middle of the step, after a restart, ends with the same files as a run without it.

## 5. Business calendar

Today a day can be neither skipped nor repeated, and every date is a business day. A bank does not run its posting on
Sunday, but it pays interest for Sunday.

- A calendar file with the holidays, described by a new copybook. Without the file every day is a business day, so the
  existing results do not change.
- DAYCTL accepts the next *business* day instead of the next calendar day, and still refuses every other date.
- INTCALC pays for all calendar days up to the next business day. A Friday run pays three days on the balance after
  Friday's posting, which is the balance the customer has over the weekend. The amount is rounded once, not once per day.
- To decide before the start: what happens to a transaction dated on a Saturday. R005 rejects it now.
- **Done when:** two weeks with a weekend and a holiday run in a row, the interest of a Friday matches a calculation by
  hand, and a run on a holiday is refused with RC 8.

## 6. Month end

Two jobs that most banks run once a month, and the first use of the archived files of several days.

**Accrued interest**
- INTCALC adds the interest of the day to an accrued amount with more than two decimals. The last business day of the
  month rounds it, posts it to the balance and starts again from zero.
- The accrued amount goes into its own indexed file. The master record has one spare byte, and its layout is a contract
  with the companion project.
- When the month ends on a weekend, the Friday run must split the days between the two months.
- RECON gets a new check: accrued before + interest of the day − paid = accrued after.

**Statements**
- A new job after the last business day. It merges the archived journals of the month (`MERGE`; on z/OS, all generations
  of the data set) and prints one statement per account: opening balance, movements, interest, closing balance.
- **Done when:** a simulated month runs from the first to the last day; every statement opens with the closing balance of
  the month before and closes with the balance on the master; and the interest paid agrees with an independent Python
  model.

## 7. Ledger extract

Every movement of a customer account has another side in the books of the bank. This job hands the day over to a general
ledger, the way batch systems usually feed each other.

- A new program reads the journal and writes one line per branch, ledger account and side:

  | Movement | Debit | Credit |
  |----------|-------|--------|
  | Deposit | Cash | Customer deposits |
  | Withdrawal | Customer deposits | Cash |
  | Fee | Customer deposits | Fee income |
  | Interest | Interest expense | Customer deposits |

- The file has a header with the business date and a trailer with the count and the totals, so that its reader can do what
  section 2 does for our own input.
- **Done when:** debits equal credits for every branch, and the net change of customer deposits equals the change of the
  total balance of the master.

## 8. Volume

The question is where the time goes and which limit is reached first, not a record.

A single trial run of the whole job on a workstation, with 100,000 accounts and 99,009 transactions, took 2.3 seconds
and reconciled. The file programs therefore need much larger input before they show anything. SQLPOST, with a round trip to
the database for every statement, is the more interesting one.

- Measure each step with 1 and 5 million accounts. Record time, memory and file size.
- Compare keyed reads of the master with a sequential match of two sorted files in ACCTUPDT, the classic choice in batch
  design.
- Measure SQLPOST with several commit intervals, then with host arrays, and note what a long unit of work costs in locks.
- **Done when:** a document gives the numbers, the machine and the commands to repeat them, and one change is justified by
  a measurement before and after. No timing test goes into CI, because shared runners are too uneven.

## Effect on the companion project

[cobol-bank-modernization](https://github.com/phuochuyy/cobol-bank-modernization) uses the copybooks and rules of this
project and rewrites INTCALC in Java.

- It is fixed to one commit of this repository, so nothing changes there until it is updated on purpose.
- Input control needs a second file from whoever delivers the transactions, so the companion project must write it before it
  moves to that version.
- Account maintenance adds accounts and changes their status during the day. The companion project loads them from the
  master, so its layout stays the same.
- Db2, volume, the ledger extract and the limit in STEP30 do not change a layout or an amount. A day that ends with RC 4 today could end with
  RC 8 after the limit.
- The calendar and month end change how interest is calculated. The Java version should first be proven equal to today's INTCALC. The
  new rules then go into both, and the same comparison is run again.

## Ideas without a place in the order

- **Reversal of a posted transaction**, with a link to the original. It needs a new transaction type.
- **Dormant accounts:** a report of accounts without a customer transaction for a year (`ACCT-LAST-TXN-DATE` is there).
- **Parameters in a file:** the reject limits are constants in the programs, so a change needs a compile.

## Not planned

- **CICS and online screens:** online access belongs to the companion project.
- **Transfers between accounts and several currencies:** both need a new transaction layout, and neither shows a batch
  technique that is missing here.
- **A job scheduler:** the runner and the JCL already show step order, return codes and restart.
- **A second port of the batch to another COBOL compiler:** two are enough to show that the source is portable.
