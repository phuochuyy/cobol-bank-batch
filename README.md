# cobol-bank-batch

End-of-day batch processing for a small bank, written in COBOL in mainframe style and built with GnuCOBOL.

Status: work in progress. All job steps are implemented and tested; a port to z/OS is next (see [docs/PLAN.md](docs/PLAN.md)).

## Features

- An `EODBATCH` job that runs once per business day: open the day, validate, sort, post, accrue interest, report, reconcile, close the day
- Indexed account master that carries balances from day to day
- Transaction validation with reason codes and a reject file
- Daily interest on savings accounts with packed decimal and banker's rounding
- Paginated branch report with control breaks
- A shell job runner in the role of JCL, with return-code checks and restart from any step

## Tech stack

COBOL (GnuCOBOL 3.2), Bash, Python 3 (data generator and test models), COBOL Check.

## Getting started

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

## Running tests

```sh
make unit       # unit tests with COBOL Check
make test       # all tests: unit, program, job and regression
```

See [docs/testing.md](docs/testing.md) for what each level covers.

## Project structure

```
src/                  one COBOL program per job step, plus the ACCTDUMP utility
src/sub/              subprograms, such as VALIDTXN with the validation rules
copybooks/            record layouts shared by all programs
scripts/              job runner (run-eod.sh), master load job, data generator
data/                 sample input
tests/                unit, program, job and regression tests
docs-debug-console/   recorded gdb sessions that follow records through each program
```

## Documentation

- [docs/job-overview.md](docs/job-overview.md): the job steps, data flow and a sample report page
- [docs/PLAN.md](docs/PLAN.md): business rules, reason codes, return codes and milestones
- [docs/interest-check.md](docs/interest-check.md): interest calculated by hand, and why banker's rounding matters
- [docs/testing.md](docs/testing.md): the test levels
- [cobol-bank-modernization](https://github.com/phuochuyy/cobol-bank-modernization): the companion project that parses the copybooks, wraps the logic in a REST API, rewrites interest calculation in Java and runs the batch on Kubernetes
