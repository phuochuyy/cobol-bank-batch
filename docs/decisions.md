# Design decisions

Why the system is built the way it is. One entry per decision; when a decision changes, the entry is marked as replaced
and a new one is added.

## 1. One source for Linux and z/OS
`src/` is the only source. `tools/zos-port.py` writes the z/OS copies, and a test fails when they are out of date.
**Why:** two copies kept by hand drift apart. **Cost:** nothing in `src/` may use a feature that Enterprise COBOL lacks,
such as `ROUNDED MODE`.

## 2. Validation rules in a subprogram without files
Rules R001 to R005 are in `VALIDTXN`. TXNVALID looks up the account and passes its status in.
**Why:** the rules can be unit tested, and another program can call them; the companion project does so from a REST API.

## 3. Sort with input and output procedures
`SORT ... USING ... GIVING` gives the same file in fewer lines. **Why not:** only the procedures can check each FILE
STATUS and count the records.

## 4. The master carries the balances from day to day
Loading the master is a job of its own that runs once. DAYCTL makes sure that each day follows the last closed one.
**Why:** a job that reloads the master every day would never show a wrong opening balance or a day that ran twice.

## 5. Back up before a step that updates files in place
A restart restores the backup and repeats the whole step. SQLPOST uses a checkpoint instead, because a database can
commit a part of the work and a file cannot.

## 6. RECON reads back every output file
**Why:** GnuCOBOL can return FILE STATUS 00 from `CLOSE` although the last buffer was not written. A return code of 0
from a step does not prove that its file is complete.

## 7. COBOL Check, although it is archived
Version 0.2.19 is the last one and is pinned by commit and checksum. **Why:** it is the best-known free unit test tool for
COBOL. If it stops working, the `.cut` files are close enough to COBOL to become a test driver program.

## 8. The batch does not need the database
The load into Oracle is a separate job after EODBATCH, and the programs with embedded SQL are a separate build target.
**Why:** a database that is down must not stop the end of day, and the project builds without Oracle.

## 9. Staging tables, and one transaction for load and reconciliation
SQL\*Loader fills staging tables. The move to the real tables and the checks run in one transaction.
**Why:** a day that does not reconcile is never visible in the real tables.

## 10. SQL that runs on Oracle 19c and 23ai
No `BOOLEAN` columns and no `IF EXISTS`. **Why:** the tests use Oracle Free (23ai), the recorded run used 19c.

## 11. Pro\*COBOL with GnuCOBOL
Oracle supports the precompiler only with Micro Focus COBOL. It works with GnuCOBOL and the settings in
[embedded-sql.md](embedded-sql.md). **Risk accepted:** a later version may stop working, so 19.33 is pinned.

## 12. The control record is a file of its own
A trailer record inside the transaction file is also common. **Why not:** it would change `TXNREC`, which the companion
project shares, and every program that reads the file would have to skip it.

## Out of scope
Online transactions (CICS) and a user interface belong to the companion project. Transfers between accounts and several
currencies are not planned ([ROADMAP.md](ROADMAP.md)).
