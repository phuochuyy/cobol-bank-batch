# Data mapping: COBOL records to Oracle tables

Every field of the files of a business day, the column it goes to,
and the rules for converting it. The DDL is in `db/schema.sql`, and the SQL\*Loader control files are in `db/*.ctl`.

## How the files reach the tables

```
EODBATCH files ──► scripts/load-db.sh ──► feed: work/dbfeed/YYYYMMDD/ ──► db/load-feed.sh
                   (ACCTDUMP unloads         account.txt dayctl.txt         sqlldr  → STG_* tables
                    the master)              journal.dat txn-reject.txt     load.sql → real tables ┐ one
                                             ctltot.txt                     recon.sql → checks     ┘ transaction
```

- The master is an indexed file in a runtime format (Berkeley DB under GnuCOBOL, VSAM on z/OS) that SQL\*Loader
  cannot read. ACCTDUMP unloads it in the ACCTIN layout, the way an unload utility would feed a load on a mainframe.
- The other four files are fixed-length text already. The control files cut them by position, the same positions as
  the copybooks.
- SQL\*Loader fills the staging tables (`TRUNCATE`, `ERRORS=0`). `db/load.sql` moves the day into the real tables,
  `db/recon.sql` checks it in the same session, and the session commits only when every check is OK.

Return codes of `scripts/load-db.sh`: 0 loaded and reconciled; 8 refused date, rejected record or reconciliation
mismatch; 12 missing feed file or no connection. Only the last day that EODBATCH closed can be loaded. A reload gives
the same tables, and a failed load changes nothing.

`db/recon.sql` repeats the checks of RECON on the tables, and adds those that need several files or several days: the
rows of every feed file, the opening balance against the close of the day before, every movement against its amount, and
the balance chain of every account across days (`LAG`).

## General rules

| COBOL | Oracle | SQL Server | PostgreSQL | Rule |
|-------|--------|------------|------------|------|
| `PIC S9(p-s)V9(s)` `COMP-3`, or display with `SIGN LEADING SEPARATE` | `NUMBER(p,s)` | `DECIMAL(p,s)` | `NUMERIC(p,s)` | Same digits on both sides; never `FLOAT`/`BINARY_DOUBLE`. The format mask reads the digits (`'S000000000000000'`), and dividing by 100 places the implied decimal point (`V99`). |
| `PIC 9(n)` count | `NUMBER(n)` | `DECIMAL(n)` or `INT` | `NUMERIC(n)` or `INTEGER` | Mask `'000000000'`: a digit missing or a letter rejects the record. |
| `PIC 9(8)` date `YYYYMMDD` | `DATE` | `DATE` | `DATE` | `TO_DATE(..., 'FXYYYYMMDD')`: `FX` asks for the exact format, so `2026121` or `20261340` is refused. |
| `PIC 9(6)` time `HHMMSS` | `CHAR(6)` | `CHAR(6)` (or `TIME(0)`) | `CHAR(6)` (or `TIME(0)`) | Oracle has no time-only type. A `DATE` would need a day, and the journal already has `JRN_DATE`. |
| `PIC X(n)` | `VARCHAR2(n)` | `VARCHAR(n)` | `VARCHAR(n)` | Trailing spaces removed (SQL\*Loader does it). Oracle stores `''` as `NULL`: a field of spaces becomes `NULL`, so a field that may be blank needs a nullable column. |
| `PIC X` with 88 levels | `CHAR(1)` + `CHECK (... IN (...))` | same | same | The 88 levels become the check constraint. A code that is not in it is refused (ORA-02290) and rolls the day back. |

Text is ASCII on Linux. On z/OS the same files are EBCDIC (code page 1047) and the transfer converts them; the
packed fields never travel, because ACCTDUMP writes display numbers.

## ACCOUNT ← ACCTIN (ACCTDUMP unload of ACCTREC, 77 bytes)

| Pos | Field | Column | Type | Note |
|-----|-------|--------|------|------|
| 1–10 | `ACCTIN-ID` X(10) | `ACCT_ID` | `VARCHAR2(10)` | primary key |
| 11–14 | `ACCTIN-BRANCH` X(4) | `BRANCH` | `VARCHAR2(4)` | |
| 15–44 | `ACCTIN-NAME` X(30) | `ACCT_NAME` | `VARCHAR2(30)` | trailing spaces removed |
| 45 | `ACCTIN-TYPE` X | `ACCT_TYPE` | `CHAR(1)` | `CHECK IN ('S','C')`: 88 `ACCT-SAVINGS`, `ACCT-CHECKING` |
| 46 | `ACCTIN-STATUS` X | `ACCT_STATUS` | `CHAR(1)` | `CHECK IN ('A','F','C')`: active, frozen, closed |
| 47–62 | `ACCTIN-BALANCE` S9(13)V99 sign leading separate | `BALANCE` | `NUMBER(15,2)` | `ACCT-BALANCE` is `COMP-3` in the master |
| 63–69 | `ACCTIN-INT-RATE` 9(3)V9(4) | `INT_RATE` | `NUMBER(7,4)` | ÷ 10000 |
| 70–77 | `ACCTIN-OPEN-DATE` 9(8) | `OPEN_DATE` | `DATE` | |
| – | – | `AS_OF_DATE` | `DATE` | the business day of the load: the table is the state after that day |

`ACCT-LAST-TXN-DATE` of ACCTREC is not in the unload, so the table has no such column. The journal has the dates
(`MAX(JRN_DATE)` per account). An account is never deleted (it is closed), so an account that is missing from the
unload stops the load.

## BUSINESS_DAY ← DAYREC (36 bytes)

| Pos | Field | Column | Type | Note |
|-----|-------|--------|------|------|
| 1–8 | `DAY-DATE` 9(8) | `DAY_DATE` | `DATE` | key with `DAY_STATUS` |
| 9 | `DAY-STATUS` X | `DAY_STATUS` | `CHAR(1)` | `CHECK IN ('O','C')`: opened, closed |
| 10–18 | `DAY-ACCT-COUNT` 9(9) | `ACCT_COUNT` | `NUMBER(9)` | |
| 19–36 | `DAY-BALANCE` S9(15)V99 sign leading separate | `TOTAL_BALANCE` | `NUMBER(17,2)` | |

The file is the whole history, so it is merged, not replaced by day.

## JOURNAL ← JRNREC (86 bytes)

| Pos | Field | Column | Type | Note |
|-----|-------|--------|------|------|
| – | line number in the file | `LINE_NO` | `NUMBER(9)` | `RECNUM`; the order of the postings, unique per day |
| 1–12 | `JRN-TXN-ID` X(12) | `TXN_ID` | `VARCHAR2(12)` | `INTEREST` for interest rows |
| 13–22 | `JRN-ACCT-ID` X(10) | `ACCT_ID` | `VARCHAR2(10)` | foreign key to `ACCOUNT` |
| 23–26 | `JRN-BRANCH` X(4) | `BRANCH` | `VARCHAR2(4)` | |
| 27 | `JRN-TYPE` X | `TXN_TYPE` | `CHAR(1)` | `CHECK IN ('D','W','F','I')` |
| 28–40 | `JRN-AMOUNT` 9(11)V99 | `AMOUNT` | `NUMBER(13,2)` | `CHECK (AMOUNT >= 0)` |
| 41–56 | `JRN-BALANCE-BEFORE` S9(13)V99 sign leading separate | `BALANCE_BEFORE` | `NUMBER(15,2)` | |
| 57–72 | `JRN-BALANCE-AFTER` S9(13)V99 sign leading separate | `BALANCE_AFTER` | `NUMBER(15,2)` | |
| 73–80 | `JRN-DATE` 9(8) | `JRN_DATE` | `DATE` | must be the business day of the load |
| 81–86 | `JRN-TIME` 9(6) | `TXN_TIME` | `CHAR(6)` | `000000` for interest |

Key: `JRN_DATE, TXN_ID, ACCT_ID`. The id `INTEREST` repeats for every account and every day, so `TXN_ID` alone is
not unique.

## TXN_REJECT ← REJREC (97 bytes)

A reject keeps the transaction exactly as it arrived, next to the fields that could be read from it. The amount or
the date may be the reason for the reject, so a value that cannot be converted becomes `NULL` there
(`VALIDATE_CONVERSION`, Oracle 12.2 and later), and the record is still loaded.

| Pos | Field | Column | Type | Note |
|-----|-------|--------|------|------|
| – | line number in the file | `LINE_NO` | `NUMBER(9)` | key with `REJ_DATE` |
| 1–53 | `REJ-TXN` X(53) (TXNREC) | `RAW_TXN` | `CHAR(53)` | as received |
| 1–12 | `TXN-ID` | `TXN_ID` | `VARCHAR2(12)` | |
| 13–22 | `TXN-ACCT-ID` | `ACCT_ID` | `VARCHAR2(10)` | no foreign key: R003 is an account that does not exist |
| 23 | `TXN-TYPE` | `TXN_TYPE` | `CHAR(1)` | no check: R001 is an unknown type |
| 24–36 | `TXN-AMOUNT` 9(11)V99 | `AMOUNT` | `NUMBER(13,2)` | `NULL` when not numeric (R002 `00000ABC00000`) |
| 37–44 | `TXN-DATE` 9(8) | `TXN_DATE` | `DATE` | `NULL` when not a date |
| 45–50 | `TXN-TIME` 9(6) | `TXN_TIME` | `CHAR(6)` | |
| 51–53 | `TXN-CHANNEL` X(3) | `CHANNEL` | `VARCHAR2(3)` | |
| 54–57 | `REJ-REASON-CODE` X(4) | `REASON_CODE` | `CHAR(4)` | `CHECK IN ('R001',…,'R007')` (business rules, section 1) |
| 58–97 | `REJ-REASON-TEXT` X(40) | `REASON_TEXT` | `VARCHAR2(40)` | |
| – | – | `REJ_DATE` | `DATE` | the business day of the load |

## CONTROL_TOTAL ← CTLREC (51 bytes)

| Pos | Field | Column | Type | Note |
|-----|-------|--------|------|------|
| 1–8 | `CTL-PROGRAM` X(8) | `PROGRAM` | `VARCHAR2(8)` | `INTCALC ` → `INTCALC` |
| 9–24 | `CTL-TOTAL-NAME` X(16) | `TOTAL_NAME` | `VARCHAR2(16)` | |
| 25–33 | `CTL-COUNT` 9(9) | `TXN_COUNT` | `NUMBER(9)` | |
| 34–51 | `CTL-AMOUNT` S9(15)V99 sign leading separate | `AMOUNT` | `NUMBER(17,2)` | |
| – | – | `CTL_DATE` | `DATE` | the business day of the load |

## Proof that nothing is lost

`tests/db/test-db.sh` writes the five files back from the tables with `TO_CHAR` and the same masks, and compares
them with the feed. They are equal byte for byte, apart from the trailing spaces that LINE SEQUENTIAL drops anyway.
