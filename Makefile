# Build every src/*.cbl into an executable in bin/
COBC      ?= cobc
COBCFLAGS ?= -x -g -Wall -debug -I copybooks -save-temps=bin
SRC       := $(wildcard src/*.cbl)
BIN       := $(patsubst src/%.cbl,bin/%,$(SRC))
CPY       := $(wildcard copybooks/*.cpy)
BUSINESS_DATE ?= 20261214
# The balances in data/accounts.txt are those at the close of this day
OPENING_DATE  ?= 20261213

.PHONY: all clean data init eod test unit zos db db-test sql parallel
all: $(BIN)

# $< is the main program; any other .cbl prerequisite is a subprogram that is
# linked into the same executable (a static CALL, like a z/OS link-edit).
bin/%: src/%.cbl $(CPY) | bin
	$(COBC) $(COBCFLAGS) -o $@ $< $(filter-out $<,$(filter %.cbl,$^))

# Subprograms live in src/sub/ because they have no executable of their own.
# Name them as extra prerequisites of each caller.
bin/txnvalid: src/sub/validtxn.cbl

bin bin/sql:
	mkdir -p $@

# Programs with embedded SQL (docs/embedded-sql.md): procob, the Oracle precompiler,
# turns src/sql/*.pco into COBOL that calls the Oracle client, then cobc compiles it.
# A separate target, because it needs Oracle Instant Client (downloaded to .tools/):
# the batch itself builds and runs without it.
#   end_of_fetch=100  SQLCODE 100 at the end of the data as in DB2, not 1403
#   picx=varchar2     a PIC X host variable is sent without its trailing spaces; the
#                     default keeps them, and 'A1   ' is not equal to 'A1' in a VARCHAR2
IC          := $(CURDIR)/.tools/instantclient_19_33
PROCOBFLAGS ?= end_of_fetch=100 picx=varchar2
SQLPGM      := $(patsubst src/sql/%.pco,bin/sql/%,$(wildcard src/sql/*.pco))
sql: $(SQLPGM)

$(IC)/sdk/procob:
	tools/get-instant-client.sh > /dev/null

# procob writes its messages to stdout: show them only when it fails
bin/sql/%.cob: src/sql/%.pco | bin/sql $(IC)/sdk/procob
	$(PROCOB)
bin/sql/dbconn.cob: src/sql/sub/dbconn.pco | bin/sql $(IC)/sdk/procob
	$(PROCOB)
define PROCOB
@echo procob $<
@LD_LIBRARY_PATH=$(IC) $(IC)/sdk/procob iname=$< oname=$@ lname=$(@:.cob=.lis) $(PROCOBFLAGS) \
  > $(@:.cob=.log) || { cat $(@:.cob=.log); rm -f $@; exit 1; }
endef
.PRECIOUS: bin/sql/%.cob

SQLCOBCFLAGS := -fixed -g -Wall -debug -I $(CURDIR)/copybooks
# In bin/sql, because cobc -c -g leaves the generated C in the current directory
bin/sql/dbconn.o: bin/sql/dbconn.cob
	cd bin/sql && $(COBC) -c $(SQLCOBCFLAGS) dbconn.cob

# cobsqlintf.o maps the upper-case CALLs of the generated code to the C client.
# The rpath lets the programs find the client without LD_LIBRARY_PATH.
$(SQLPGM): bin/sql/%: bin/sql/%.cob bin/sql/dbconn.o $(CPY)
	$(COBC) -x $(SQLCOBCFLAGS) -save-temps=bin/sql -o $@ $< bin/sql/dbconn.o $(IC)/cobsqlintf.o -L$(IC) -lclntsh \
	  -Q "-Wl,--disable-new-dtags,-rpath,$(IC)"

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

# Load the business day into Oracle and reconcile it there (docs/db-mapping.md). The
# connection comes from DB_USER, DB_SERVICE and DB_PASSWORD_FILE; DB_RUN runs the
# Oracle client somewhere else (see scripts/load-db.sh).
db: all
	scripts/load-db.sh $(BUSINESS_DATE)

# Post the business day again in Oracle with SQLPOST and compare it with ACCTUPDT
# (docs/embedded-sql.md). Same connection variables as make db, and SQL_SERVICE when the
# programs reach the database at another address than DB_RUN does.
parallel: all sql
	scripts/parallel-run.sh $(BUSINESS_DATE) || [ $$? -eq 4 ]

# The database tests in a throwaway Oracle Free container (downloads the image the
# first time). make test runs them too, but only when the image is already there.
DB_IMAGE ?= gvenzl/oracle-free:23-slim-faststart
db-test: all sql
	docker image inspect $(DB_IMAGE) > /dev/null 2>&1 || docker pull $(DB_IMAGE)
	DB_IMAGE=$(DB_IMAGE) tests/db/test-db.sh
	DB_IMAGE=$(DB_IMAGE) tests/db/test-sql.sh

# The z/OS copies of the programs (see docs/zos-notes.md). tests/zos/test-zos.sh fails
# when they are out of date.
zos:
	tools/zos-port.py

clean:
	rm -rf bin work
