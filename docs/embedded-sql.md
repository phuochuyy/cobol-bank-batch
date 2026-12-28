# COBOL with embedded SQL

Two programs work directly on Oracle tables: ACCTSQL unloads the accounts with a cursor, and SQLPOST posts the
transactions of the day. This page explains how they are built, how SQLPOST restarts, and
what is different on DB2 for z/OS, where most COBOL with embedded SQL runs.

## Build
A COBOL compiler does not know SQL. The precompiler `procob` turns every `EXEC SQL ... END-EXEC` into `CALL`s to the
database client, and the result is ordinary COBOL:

```
src/sql/sqlpost.pco  --procob-->  bin/sql/sqlpost.cob  --cobc-->  bin/sql/sqlpost
```

`make sql` does both. It downloads Oracle Instant Client 19.33 with Pro\*COBOL to `.tools/` the first time. Oracle
supports Pro\*COBOL only with Micro Focus COBOL, but the generated code compiles with GnuCOBOL. What it needs:

| Setting | Why |
|---------|-----|
| `end_of_fetch=100` | At the end of a cursor, SQLCODE is 100 as in the SQL standard and DB2. The default of Oracle is 1403 |
| `picx=varchar2` | A `PIC X` field is sent without its trailing spaces. The default keeps them, and `'A1   '` is not equal to `'A1'` in a `VARCHAR2` column |
| `cobsqlintf.o` | A file of the Pro\*COBOL package. The generated code calls `SQLBEX`, the C client has `sqlbex` |

`procob` does not expand `COPY`, so the host variables are declared in the program and not taken from the copybooks.

## Run
```sh
export DB_USER=... DB_SERVICE=host:1521/service DB_PASSWORD_FILE=...
make eod          # the files of the day; ACCTUPDT posts it to the master
make parallel     # SQLPOST posts it again in Oracle, then both results are compared
```

The backups that EODBATCH takes around STEP30 give both ends of the comparison. The master of STEP25 is the opening
balance of SQLPOST, and the files of STEP35 are what ACCTUPDT made of it. `db/compare.sql` compares every account, journal
row and reject in both directions (`MINUS`), and the control totals. The tables (`db/parallel.sql`) are apart from those
of the daily load.

| RC of SQLPOST | Meaning |
|---------------|---------|
| 0, 4 | Posted; 4 when there are rejects |
| 8 | The day is already posted, has no opening balances, or the input is not the file of the first run |
| 12 | SQL error, lost connection or lock timeout. Rolled back to the last commit: run it again to go on |

## Commit, checkpoint and restart
A batch program that commits only at the end holds all its locks until then, and a failure loses all its work. One
that commits after every row is slow. So it commits after every N transactions, and must know after a failure where it was.

SQLPOST keeps one row per day in `PAR_CHECKPOINT`: how many records of the input are done. The row is updated in the
same transaction as the postings that it counts:

```
unit 5   lock the checkpoint row
         transactions 41 to 50: insert the id, lock and update the account, insert the journal row or the reject
         checkpoint: 50 records done
         COMMIT                                  <- all of it, or nothing
unit 6   ... killed here: the database rolls the unit back
restart  checkpoint says 50: read past 50 records, go on with 51
```

- **The input is a file**, outside the transaction. The restart reads past the committed records and compares their
  number, amount and last id with the checkpoint, to refuse another file.
- **The output is only tables.** A line written to a file stays there after a rollback, and the restart would write it
  again.
- **A connection lost during COMMIT** leaves the program without an answer. The restart does not need one: the
  checkpoint row shows if the commit happened.

## Oracle and DB2

| Event | Oracle | DB2 for z/OS |
|-------|--------|--------------|
| No row, end of the cursor | 1403, or 100 with `end_of_fetch=100` | 100 |
| Duplicate key | -1 | -803 |
| Deadlock | -60: only the statement is rolled back | -911: the unit of work is rolled back, or -913: it is not |
| Lock timeout | -54 (23ai) or -30006 (19c), only with `WAIT n`; without it the wait has no end | -911 or -913, after a time set for the whole subsystem |
| `NULL` without an indicator variable | -1405 | -305 |
| Error text | `SQLERRMC` holds the message | `SQLERRMC` holds only the parameters, `DSNTIAR` builds the message |
| Cursor after a COMMIT | Stays open, except one with `FOR UPDATE` | Closed, unless declared `WITH HOLD` |
| Connection | `CONNECT` in the program | From the JCL: subsystem and plan |
| The SQL after the precompiler | In the program, parsed when it runs | In a DBRM. `BIND` makes a package with the access path; a program that does not match it gets -818 |

The -54 and -1 of Oracle were seen in the tests against Oracle Free (23ai). The -30006 of 19c and the DB2 column are
from the documentation: these programs have not run on DB2.
