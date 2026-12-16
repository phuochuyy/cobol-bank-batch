# cobol-bank-batch

End-of-day batch processing for a small bank, written in COBOL in mainframe style
and built with GnuCOBOL.

> **Status:** work in progress. All job steps are implemented and tested. A port to z/OS is next (see [docs/PLAN.md](docs/PLAN.md)).

## What it does

The `EODBATCH` job runs these steps in order, once for every business day:

```
once:       accounts.txt ─► ACCTLOAD ─► ACCTMAST (indexed master, carries the balances from day to day)

every day:  DAYCTL ─► TXNVALID ─► TXNSORT ─► ACCTUPDT ─► INTCALC ─► BRRPT ─► RECON ─► DAYCTL
            (open)     ▲    │                   │                     │               (close)
        transactions.txt    └───── TXNREJ ◄─────┘              eod-report.txt
```

- **DAYCTL** opens and closes the business day. A day is processed exactly once, in order, and must start with the
  closing balance of the day before.
- **TXNVALID** validates the day's transactions and writes rejects with reason codes.
- **TXNSORT** sorts the valid transactions with the COBOL `SORT` verb.
- **ACCTUPDT** posts them to the indexed account master and writes a journal.
- **INTCALC** accrues daily interest on savings accounts, using packed decimal and banker's rounding.
- **BRRPT** prints a paginated report with control breaks per branch.
- **RECON** reconciles the control totals of all steps with each other, the master and the journal.

A page of the report looks like this ([full report](tests/expected/eod-report.txt)):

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
              OVERDRAWN ACCOUNTS                      0                                    0.00
```

`scripts/run-eod.sh` plays the role of the JCL:
- It binds files to programs through `DD_<name>` environment variables.
- It passes the business date as the `PARM`.
- It stops on RC ≥ 8 and can restart from any step, restoring the updated files from the last backup.

## Quick start

Requires GnuCOBOL 3.2 (`sudo apt install gnucobol3`) and Python 3 for the data generator. The tests also need
Java and curl (`sudo apt install default-jre-headless curl`).

```sh
make            # compile all programs into bin/
make data       # regenerate sample input in data/ (deterministic)
make eod        # load the sample accounts and run the end-of-day job for 2026-12-14; output goes to work/
make unit       # run the unit tests (downloads COBOL Check the first time)
make test       # run all tests, including the unit tests

scripts/run-eod.sh 20261214 --restart STEP30   # restart after a failure

# the next day: new transactions on the balances that the first day left behind
scripts/gen_data.py --date 20261215 --seed 43 --out work/day2
DATA_DIR=work/day2 scripts/run-eod.sh 20261215

make init       # back to the sample balances, to run 2026-12-14 again
```

## Testing

| Level | What it shows |
|-------|---------------|
| Unit ([`tests/unit/`](tests/unit/)) | Single paragraphs with [COBOL Check](https://github.com/openmainframeproject/cobol-check): rounding, overflow, who earns interest, and every reject rule. The tests also have to fail on deliberately broken copies of the programs. |
| Program (`tests/test-*.sh`) | Each step with real files: return codes, FILE STATUS errors, and results compared with independent Python models |
| Job ([`tests/test-job.sh`](tests/test-job.sh)) | Empty input, too many rejects, a disk that fills up while transactions are being posted, and three days in a row. After a restart, all files must equal those of a run without the failure. |
| Regression ([`tests/expected/`](tests/expected/)) | The report and the reject file of the sample day, compared byte for byte |

The full-disk test found a real bug: interest records could be missing from the journal while the job ended normally.
[This debugging session](docs-debug-console/M6-intcalc/console.txt) shows why, and RECON now detects it.

## Layout

| Path | Contents |
|------|----------|
| `src/` | One COBOL program per job step, plus the `ACCTDUMP` utility that unloads the master to text |
| `src/sub/` | Subprograms called by the job steps, such as `VALIDTXN` with the validation rules |
| `copybooks/` | Record layouts shared by all programs |
| `data/` | Sample input generated by `scripts/gen_data.py` |
| `scripts/run-eod.sh` | The job runner (JCL equivalent); `scripts/init-master.sh` is the job that loads the master once |
| `tests/` | Unit, program, job and regression tests |
| [`docs-debug-console/`](docs-debug-console/) | Recorded gdb sessions that follow a few records through each program |
| `docs/PLAN.md` | Business rules, reason codes, return codes and milestones |
| [`docs/interest-check.md`](docs/interest-check.md) | Interest calculated by hand, and why banker's rounding matters |

## Related

The companion project, `cobol-bank-modernization`, takes this system to a modern stack:
- It parses the copybooks.
- It exposes the logic through a REST API.
- It rewrites interest calculation in Java and proves byte-for-byte equivalence.
- It runs the batch as Kubernetes Jobs.

## License

MIT
