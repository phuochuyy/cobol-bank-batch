# Build every src/*.cbl into an executable in bin/
COBC      ?= cobc
COBCFLAGS ?= -x -g -Wall -debug -I copybooks -save-temps=bin
SRC       := $(wildcard src/*.cbl)
BIN       := $(patsubst src/%.cbl,bin/%,$(SRC))
CPY       := $(wildcard copybooks/*.cpy)
BUSINESS_DATE ?= 20261214

.PHONY: all clean data eod test unit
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
	python3 scripts/gen_data.py --date $(BUSINESS_DATE) --out data

# Run the whole end-of-day job (like submitting the JCL).
# RC 4 is a warning, not a failure, so it must not stop make or CI.
eod: all
	scripts/run-eod.sh $(BUSINESS_DATE) || [ $$? -eq 4 ]

# Unit tests of single paragraphs with COBOL Check. Needs Java, and the network
# the first time (the tool is stored in .tools/).
unit:
	scripts/unit-test.sh VALIDTXN
	scripts/unit-test.sh INTCALC

test: all
	tests/run-tests.sh

clean:
	rm -rf bin work
