# Testing

| Level | What it shows |
|-------|---------------|
| Unit ([`tests/unit/`](../tests/unit/)) | Single paragraphs with [COBOL Check](https://github.com/openmainframeproject/cobol-check): rounding, overflow, who earns interest, and every reject rule. The tests also have to fail on deliberately broken copies of the programs. |
| Program ([`tests/job/`](../tests/job/)) | Each step with real files: return codes, FILE STATUS errors, and results compared with independent Python models |
| Job ([`tests/job/test-job.sh`](../tests/job/test-job.sh)) | Empty input, too many rejects, a transaction file that was cut, a disk that fills up while transactions are being posted, and three days in a row. After a restart, all files must equal those of a run without the failure. |
| Regression ([`tests/expected/`](../tests/expected/)) | The report and the reject file of the sample day, compared byte for byte |
| z/OS ([`tests/zos/test-zos.sh`](../tests/zos/test-zos.sh)) | The z/OS copies of the programs are up to date and valid IBM COBOL, give the same results as the normal job when they run under GnuCOBOL on fixed-length files, and match their JCL (DD names, record lengths) |
| Database ([`tests/db/test-db.sh`](../tests/db/test-db.sh)) | The files of a day load into Oracle and reconcile in SQL; the tables give back the files byte for byte; a reload changes nothing; three days in a row. A changed balance, a missing journal record, a wrong or unknown reject code, an amount that is not numeric and an account missing from the unload each end with RC 8 and leave the tables as they were. |
| Embedded SQL ([`tests/db/test-sql.sh`](../tests/db/test-sql.sh)) | ACCTSQL writes the same file as ACCTDUMP. SQLPOST gives the same rows as ACCTUPDT with commit intervals of 1, 7, 10 and 1000, on three days in a row, and after a `kill -9` in the middle of a unit of work. A lock timeout, a second run at the same time, a changed input file and a wrong password end with their return code and keep the checkpoint. The comparison finds a balance that differs by 0.01 and a missing journal row |

The full-disk test found a real bug: interest records could be missing from the journal while the job ended normally.
GnuCOBOL returns FILE STATUS 00 from CLOSE even when the last buffer could not be written. RECON now detects the loss,
and a second full-disk test shows that it also finds a report that lost its last page.

The database tests need an Oracle database. With `DB_SERVICE`, `DB_USER` and `DB_PASSWORD_FILE` set, they use that
database and the local sqlplus and sqlldr (CI does this with Oracle Database Free as a service container and Instant
Client from `tools/get-instant-client.sh`). Otherwise each starts a throwaway Oracle Free container when the image is
already on the machine, and prints SKIP when it is not: `make db-test` pulls the image (about 1 GB) and runs them.

The embedded SQL test also needs Instant Client, which `make sql` downloads, and prints SKIP without it. It kills
SQLPOST at a chosen place without a test hook in the program: another session locks an account in the middle of the file, and
SQLPOST is killed while it waits for that row.
