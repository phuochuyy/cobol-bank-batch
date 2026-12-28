# Business rules

What the batch must do, whatever the platform: the programs in `src/`, their z/OS copies and SQLPOST follow the same
rules. Change a rule here first, then in the code and the tests.

These rules and the record layouts in `copybooks/` are also the contract with the companion project,
[cobol-bank-modernization](https://github.com/phuochuyy/cobol-bank-modernization), which reads the copybooks and
rewrites INTCALC in Java.

## 1. Reject reason codes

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

## 2. Posting

- **D (deposit):** add to the balance.
- **W (withdrawal):** subtract from the balance. Reject with R006 if the resulting balance would be below 0.
- **F (fee):** always subtract, even if the balance becomes negative (the bank still collects its fee). Note this in the report.
- Update `ACCT-LAST-TXN-DATE` for every account with a posted transaction.
- Transactions are posted in the order account, date, time. Equal keys keep their input order.
- **R007:** the first record in that order keeps the ID and every later one is rejected, on any account. An ID counts as
  used even if its first transaction was rejected with R006. R007 is checked before R006, so a duplicate is never
  evaluated. Only IDs within one run are compared.
- Every posted transaction writes one JOURNAL record (copybook `JRNREC`) with the balance before and after.

## 3. Interest calculation (INTCALC)

- Applies only to savings accounts (`S`) that are active (`A`) and have a positive balance.
- Daily interest = balance × annual rate (%) / 100 / 365.
- Round to 2 decimal places with **banker's rounding** (round half to even). This rule must be explicit because the companion project compares its results byte for byte.
  INTCALC rounds by hand (`2110-ROUND-HALF-EVEN`) instead of with `ROUNDED MODE IS NEAREST-EVEN`: Enterprise COBOL for z/OS
  has no rounding modes, and its `ROUNDED` always rounds a half up. The two forms gave the same results on 400,000 test
  accounts, 100,000 of them exact halves (see [zos-notes.md](zos-notes.md)).
- The result is rounded once, at the end. If it rounds to 0.00, the account is left alone and nothing is recorded.
- Interest is calculated on the balance after the day's transactions are posted.
- Each payment writes one JOURNAL record: type `I`, `JRN-TXN-ID` = `INTEREST`, time 000000. `ACCT-LAST-TXN-DATE` does not
  change, because interest is not a customer transaction.
- Simplification: interest is added directly to the balance every day. Real banks usually accrue interest and pay it at month end (planned, see [ROADMAP.md](ROADMAP.md)).

## 4. Return codes

| RC | Meaning | Example |
|----|---------|---------|
| 0  | Normal | |
| 4  | Warning, the job continues | Some transactions were rejected |
| 8  | Error, the job stops | Reject rate > 10%, input that differs from its control record, or reconciliation mismatch |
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

## 5. Control totals and reconciliation

### Input control

The sender delivers a control record (copybook `TXNCTL`) with the transaction file: business date, number of records,
total amount, and the sum of the account numbers. That last one is a *hash total*: it means nothing by itself, but it
changes when an account number changes. A field that is not numeric counts as 0.

TXNVALID compares it with the business date and with what it read. Any difference is RC = 8 in STEP10, before anything is
posted. A control file that is missing, empty or not numeric is RC = 12: it is required, because a lost control file must
not switch the check off. Two transactions that swap their accounts are not detected, since every total stays the same.

### Totals of the steps

Each step writes its record counts and amount totals to CTLTOT (copybook `CTLREC`), one record per total.
TXNVALID creates the file and the later steps append to it. The totals:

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
with TXNVALID VALID. BRRPT writes no totals either: the report ends with a trailer line instead (section 6).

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

Checks 6 and 7 exist because of a test with a full disk. GnuCOBOL returns FILE STATUS 00 from CLOSE even when
the last buffer could not be written, so a step can lose records and still end with RC = 0 (found by stepping
through INTCALC with gdb). Check 2 finds the same loss in TXNVAL and TXNSRT, checks 8 and 9 in TXNREJ.
The report has no control totals, so BRRPT ends it with a trailer. A loss on CLOSE always takes the end of a file, so
a report that does not end with the trailer is incomplete. Check 10 shows that the trailer belongs to this report.
A full-disk test showed that BRRPT can lose the last page and still end with RC = 0.

## 6. End-of-day report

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

## 7. Business days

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
  on another business day (planned, see [ROADMAP.md](ROADMAP.md)).
