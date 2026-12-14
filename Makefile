# Build every src/*.cbl into an executable in bin/
COBC      ?= cobc
COBCFLAGS ?= -x -g -Wall -debug -I copybooks -save-temps=bin
SRC       := $(wildcard src/*.cbl)
BIN       := $(patsubst src/%.cbl,bin/%,$(SRC))
CPY       := $(wildcard copybooks/*.cpy)
BUSINESS_DATE ?= 20261214

.PHONY: all clean data eod test
all: $(BIN)

bin/%: src/%.cbl $(CPY) | bin
	$(COBC) $(COBCFLAGS) -o $@ $<

bin:
	mkdir -p bin

# Regenerate deterministic sample input in data/
data:
	python3 scripts/gen_data.py --date $(BUSINESS_DATE) --out data

# Run the whole end-of-day job (like submitting the JCL)
eod: all
	scripts/run-eod.sh $(BUSINESS_DATE)

test: all
	tests/run-tests.sh

clean:
	rm -rf bin work
