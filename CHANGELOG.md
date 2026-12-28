# Changelog

What was added, by date. The project has no numbered releases. Planned work is in [docs/ROADMAP.md](docs/ROADMAP.md).

## 2026-12-28
- Input control: TXNVALID compares the transaction file with a control record from its sender, and stops the job when a
  record is missing, added or changed.

## 2026-12-25
- Embedded SQL: ACCTSQL and SQLPOST, with commit intervals, checkpoint and restart.
- The parallel run, which compares SQLPOST with ACCTUPDT row by row.

## 2026-12-24
- The job runs on z/OS with Enterprise COBOL 6.5, with results equal to those on Linux.
- Load into Oracle with SQL\*Loader and reconciliation in SQL, also run on Oracle 19c RAC with Data Guard.
- RECON checks the reject file and the report too.

## 2026-12-17
- DAYCTL: balances carried from day to day, and no day runs twice or out of order.

## 2026-12-16
- INTCALC (daily interest), BRRPT (end-of-day report) and RECON (reconciliation).
- Unit tests with COBOL Check, and tests of the whole job.

## 2026-12-15
- ACCTLOAD (master load), TXNVALID with VALIDTXN (validation), TXNSORT and ACCTUPDT (posting).

## 2026-12-14
- Project skeleton: copybooks, job runner with restart, data generator, CI.
