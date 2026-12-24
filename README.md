# cobol-bank-batch

End-of-day batch processing for a small bank, written in COBOL in mainframe style and built with GnuCOBOL.

Status: work in progress. All job steps are implemented and tested. The z/OS version (Enterprise COBOL and JCL, in `zos/`)
runs on IBM Z Xplore and gives the same results as GnuCOBOL (see [docs/zos-notes.md](docs/zos-notes.md)).

## Features

- An `EODBATCH` job that runs once per business day: open the day, validate, sort, post, accrue interest, report, reconcile, close the day
- Indexed account master that carries balances from day to day
- Transaction validation with reason codes and a reject file
- Daily interest on savings accounts with packed decimal and banker's rounding
- Paginated branch report with control breaks
- A shell job runner in the role of JCL, with return-code checks and restart from any step
- A z/OS version: the same programs for Enterprise COBOL, with JCL, VSAM files and generation data groups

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
tools/gen_data.py --date 20261215 --seed 43 --out work/day2
DATA_DIR=work/day2 scripts/run-eod.sh 20261215

make init       # back to the sample balances, to run 2026-12-14 again
make zos        # write the z/OS copies of the programs to zos/cobol/
```

## Running tests

```sh
make unit       # unit tests with COBOL Check
make test       # all tests: unit, program, job and regression
```

See [docs/testing.md](docs/testing.md) for what each level covers.

## Project structure

```
src/              one COBOL program per job step, plus the ACCTDUMP utility
src/sub/          subprograms, such as VALIDTXN with the validation rules
copybooks/        record layouts shared by all programs
zos/cobol/        the programs for Enterprise COBOL, generated from src/
zos/jcl/          the JCL of the z/OS version
scripts/          the jobs: end of day (run-eod.sh) and master load (init-master.sh)
tools/            data generator, z/OS port, COBOL Check runner, gdb helper
data/             sample input
tests/job/        each step and the whole job, with real files
tests/unit/       COBOL Check suites for single paragraphs
tests/zos/        checks of the z/OS version that run on Linux
tests/models/     independent Python models of posting, interest and the report
tests/expected/   golden files for the regression test
docs/             plan, job overview, testing, z/OS notes
```

## Documentation

- [docs/job-overview.md](docs/job-overview.md): the job steps, data flow and a sample report page
- [docs/PLAN.md](docs/PLAN.md): business rules, reason codes, return codes and milestones
- [docs/interest-check.md](docs/interest-check.md): interest calculated by hand, and why banker's rounding matters
- [docs/testing.md](docs/testing.md): the test levels
- [docs/zos-notes.md](docs/zos-notes.md): running on z/OS, and how GnuCOBOL and Enterprise COBOL differ
- [cobol-bank-modernization](https://github.com/phuochuyy/cobol-bank-modernization): the companion project that parses the copybooks, wraps the logic in a REST API, rewrites interest calculation in Java and runs the batch on Kubernetes
