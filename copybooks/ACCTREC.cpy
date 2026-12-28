      *================================================================*
      * ACCTREC  - Account master record (INDEXED, key ACCT-ID)
      *            File: ACCTMAST                    Length: 75 bytes
      *            Shared contract with cobol-bank-modernization:
      *            change it only together with docs/business-rules.md.
      *================================================================*
       01  ACCT-REC.
           05  ACCT-ID                 PIC X(10).
           05  ACCT-BRANCH             PIC X(4).
           05  ACCT-NAME               PIC X(30).
           05  ACCT-TYPE               PIC X(1).
               88  ACCT-SAVINGS                  VALUE "S".
               88  ACCT-CHECKING                 VALUE "C".
           05  ACCT-STATUS             PIC X(1).
               88  ACCT-ACTIVE                   VALUE "A".
               88  ACCT-FROZEN                   VALUE "F".
               88  ACCT-CLOSED                   VALUE "C".
      *    Balance in VND-style units with 2 decimals, packed decimal
           05  ACCT-BALANCE            PIC S9(13)V99  COMP-3.
      *    Annual interest rate in percent, e.g. 0035000 = 3.5000 %
           05  ACCT-INT-RATE           PIC S9(3)V9(4) COMP-3.
           05  ACCT-OPEN-DATE          PIC 9(8).
           05  ACCT-LAST-TXN-DATE      PIC 9(8).
           05  FILLER                  PIC X(1).
