# The run on Oracle 19c RAC with Data Guard

The tests and CI load the batch into Oracle Database Free in a container ([testing.md](testing.md)). This page records
the run on a real system: the owner's DBA lab, an Oracle 19c two-node RAC database with a physical standby (Active Data
Guard, Fast-Start Failover in zero data loss mode) and TDE in united mode. The work was done on 24/12/2026 as a change
request of the lab, and its full record stays in the lab. This page keeps only the commands and the results; host names,
user names of the lab and passwords are left out.

## The database
- A new PDB `BANK`, created from the seed on the primary. The standby created it from redo and opens it read-only.
- A TDE master key for the PDB, with a copy of the keystore to the standby. The redo of `SET KEY` needs the new key on
  the standby, so redo apply stopped for 23 seconds until the copy was in place; transport never stopped.
- A tablespace for the bank data, encrypted because the CDB encrypts every new tablespace.
- A schema owner with `CREATE SESSION` and `CREATE TABLE` and a quota.
- A RAC service for the PDB: preferred on instance 1, available on instance 2, primary role only. The database has a
  `DB_DOMAIN`, so the connect string needs the full service name (`<scan>:1521/bank_svc.<domain>`). The short name gave
  ORA-12514.

## The load
The feed was built on the workstation by the project's own jobs, from commit `86b2848`:

```sh
WORK_DIR=work/l13 scripts/init-master.sh 20261213
WORK_DIR=work/l13 scripts/run-eod.sh 20261214            # max RC 4
WORK_DIR=work/l13 FEED_ONLY=1 scripts/load-db.sh 20261214
```

The feed and `db/` were then copied to a database node. `db/load-feed.sh` ran there with the `sqlldr` and `sqlplus` of
the 19c database home, through the SCAN and the service. The password came from a file, mode 600, that was deleted
afterwards:

```sh
DB_USER=BANK_OWNER DB_SERVICE=<scan>:1521/bank_svc.<domain> DB_PASSWORD_FILE=<file> DB_RESET=1 \
  db/load-feed.sh <feed> 20261214
```

```
DBLOAD: schema created
DBLOAD: account.txt loaded                      20
DBLOAD: dayctl.txt loaded                        3
DBLOAD: journal.dat loaded                     112
DBLOAD: txn-reject.txt loaded                    9
DBLOAD: ctltot.txt loaded                       11
DBLOAD: ACCOUNT merged                          20
DBLOAD: BUSINESS_DAY merged                      3
DBLOAD: JOURNAL inserted                       112
DBLOAD: TXN_REJECT inserted                      9
DBLOAD: CONTROL_TOTAL inserted                  11
DBRECON: OK       ACCOUNT ROWS = RECORDS IN THE UNLOAD
DBRECON: OK       BUSINESS_DAY ROWS = RECORDS IN DAYCTL
DBRECON: OK       JOURNAL ROWS OF THE DAY = RECORDS IN JOURNAL
DBRECON: OK       TXN_REJECT ROWS OF THE DAY = RECORDS IN TXNREJ
DBRECON: OK       CONTROL_TOTAL ROWS OF THE DAY = RECORDS IN CTLTOT
DBRECON: OK       ACCOUNTS AS OF THE DAY = ACCOUNTS AT THE CLOSE
DBRECON: OK       SUM OF BALANCES = BALANCE AT THE CLOSE
DBRECON: OK       OPENING + D - W - F + I = BALANCE AT THE CLOSE
DBRECON: OK       JOURNAL D COUNT = ACCTUPDT DEPOSITS
DBRECON: OK       JOURNAL D AMOUNT = ACCTUPDT DEPOSITS
DBRECON: OK       JOURNAL W COUNT = ACCTUPDT WITHDRAWALS
DBRECON: OK       JOURNAL W AMOUNT = ACCTUPDT WITHDRAWALS
DBRECON: OK       JOURNAL F COUNT = ACCTUPDT FEES
DBRECON: OK       JOURNAL F AMOUNT = ACCTUPDT FEES
DBRECON: OK       JOURNAL I COUNT = INTCALC INTEREST
DBRECON: OK       JOURNAL I AMOUNT = INTCALC INTEREST
DBRECON: OK       JOURNAL D+W+F = ACCTUPDT READ - REJECTED
DBRECON: OK       TXN_REJECT R001-R005 COUNT = TXNVALID REJECTED
DBRECON: OK       TXN_REJECT R001-R005 AMOUNT = TXNVALID REJECTED
DBRECON: OK       TXN_REJECT R006-R007 COUNT = ACCTUPDT REJECTED
DBRECON: OK       TXN_REJECT R006-R007 AMOUNT = ACCTUPDT REJECTED
DBRECON: OK       JOURNAL ROWS WHERE AFTER - BEFORE <> AMOUNT
DBRECON: OK       OPENING BALANCE = CLOSE OF THE DAY BEFORE
DBRECON: OK       JOURNAL ROWS THAT BREAK THE BALANCE CHAIN
DBRECON: OK       ACCOUNTS WHOSE LAST MOVEMENT <> THEIR BALANCE
DBRECON: all checks OK for 20261214
DBLOAD: 20261214 committed
rc=0
```

## Results
| Check | Result |
|-------|--------|
| First load | RC 0; 20 accounts, 3 business day rows, 112 journal rows, 9 rejects, 11 control totals; 25 of 25 checks OK |
| Reload of the same day | RC 0; row counts and `ORA_HASH` sums of every table identical |
| Damaged feed (one journal record removed) | 5 checks MISMATCH, RC 8, transaction rolled back: tables unchanged |
| Standby | Same row counts and hashes as the primary, apply lag 0 |
| Password left on the four servers | None (scanned after the run) |

The same `db/` files ran on Oracle 23ai in the container and on 19c here without a change: the SQL uses only features
that 19c has.
