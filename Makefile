# Build every src/*.cbl into an executable in bin/
COBC      ?= cobc
COBCFLAGS ?= -x -g -Wall -debug -I copybooks -save-temps=bin
SRC       := $(wildcard src/*.cbl)
BIN       := $(patsubst src/%.cbl,bin/%,$(SRC))
CPY       := $(wildcard copybooks/*.cpy)
BUSINESS_DATE ?= 20261214
# The balances in data/accounts.txt are those at the close of this day
OPENING_DATE  ?= 20261213

.PHONY: all clean data init eod test unit zos db db-test
all: $(BIN)

# $< is the main program; any other .cbl prerequisite is a subprogram that is
# linked into the same executable (a static CALL, like a z/OS link-edit).
bin/%: src/%.cbl $(CPY) | bin
	$(COBC) $(COBCFLAGS) -o $@ $< $(filter-out $<,$(filter %.cbl,$^))

# Subprograms live in src/sub/ because they have no executable of their own.
# Name them as extra prerequisites of each caller.
bin/txnvalid: src/sub/validtxn.cbl

bin:
	mkdir -p bin

# Regenerate deterministic sample input in data/
data:
	python3 tools/gen_data.py --date $(BUSINESS_DATE) --out data

# Start again from the sample balances: throws away the master and its history.
init: all
	scripts/init-master.sh $(OPENING_DATE) --force

# The first "make eod" loads the master itself
work/dayctl.txt: | $(BIN)
	scripts/init-master.sh $(OPENING_DATE)

# Run the whole end-of-day job (like submitting the JCL). A business date can be
# processed once: run "make init" first to repeat it.
# RC 4 is a warning, not a failure, so it must not stop make or CI.
eod: all | work/dayctl.txt
	scripts/run-eod.sh $(BUSINESS_DATE) || [ $$? -eq 4 ]

# Unit tests of single paragraphs with COBOL Check. Needs Java, and the network
# the first time (the tool is stored in .tools/).
unit:
	tools/unit-test.sh VALIDTXN
	tools/unit-test.sh INTCALC

test: all
	tests/run-tests.sh

# Load the business day into Oracle and reconcile it there (docs/PLAN.md M9). The
# connection comes from DB_USER, DB_SERVICE and DB_PASSWORD_FILE; DB_RUN runs the
# Oracle client somewhere else (see scripts/load-db.sh).
db: all
	scripts/load-db.sh $(BUSINESS_DATE)

# The database tests in a throwaway Oracle Free container (downloads the image the
# first time). make test runs them too, but only when the image is already there.
DB_IMAGE ?= gvenzl/oracle-free:23-slim-faststart
db-test: all
	docker image inspect $(DB_IMAGE) > /dev/null 2>&1 || docker pull $(DB_IMAGE)
	DB_IMAGE=$(DB_IMAGE) tests/db/test-db.sh

# The z/OS copies of the programs (see docs/zos-notes.md). tests/zos/test-zos.sh fails
# when they are out of date.
zos:
	tools/zos-port.py

clean:
	rm -rf bin work
