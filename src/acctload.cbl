      *================================================================*
      * ACCTLOAD - initial load, scripts/init-master.sh
      * Load the account text file into the indexed account master.
      *
      * Input : ACCTIN   (LINE SEQUENTIAL, copybook ACCTIN)
      * Output: ACCTMAST (INDEXED, key ACCT-ID, copybook ACCTREC)
      * RC    : 0  all records loaded
      *         8  bad or duplicate records skipped, or nothing loaded
      *         12 unexpected FILE STATUS
      *================================================================*
       IDENTIFICATION DIVISION.
       PROGRAM-ID. ACCTLOAD.

       ENVIRONMENT DIVISION.
       INPUT-OUTPUT SECTION.
       FILE-CONTROL.
           SELECT ACCTIN-FILE ASSIGN TO "ACCTIN"
               ORGANIZATION IS LINE SEQUENTIAL
               FILE STATUS IS WS-ACCTIN-STATUS.
      *    RANDOM access lets the input arrive in any key order;
      *    SEQUENTIAL would fail with status 21 on unsorted input.
           SELECT ACCTMAST-FILE ASSIGN TO "ACCTMAST"
               ORGANIZATION IS INDEXED
               ACCESS MODE IS RANDOM
               RECORD KEY IS ACCT-ID
               FILE STATUS IS WS-ACCTMAST-STATUS.

       DATA DIVISION.
       FILE SECTION.
       FD  ACCTIN-FILE.
           COPY ACCTIN.
       FD  ACCTMAST-FILE.
           COPY ACCTREC.

       WORKING-STORAGE SECTION.
       01  WS-BUSINESS-DATE            PIC X(8).

       01  WS-FILE-STATUSES.
           05  WS-ACCTIN-STATUS        PIC X(2).
               88  ACCTIN-OK                     VALUE "00".
               88  ACCTIN-EOF                    VALUE "10".
      *        06 = line longer than the record, 09 = invalid character
               88  ACCTIN-BAD-LINE               VALUE "06" "09".
           05  WS-ACCTMAST-STATUS      PIC X(2).
               88  ACCTMAST-OK                   VALUE "00".
               88  ACCTMAST-DUPLICATE            VALUE "22".

       01  WS-ERROR-TEXT               PIC X(30).
           88  RECORD-VALID                      VALUE SPACES.

       01  WS-ABORT-INFO.
           05  WS-ABORT-ACTION         PIC X(16).
           05  WS-ABORT-STATUS         PIC X(2).

       01  WS-COUNTERS.
           05  WS-READ-COUNT           PIC 9(7)      COMP-3 VALUE 0.
           05  WS-LOADED-COUNT         PIC 9(7)      COMP-3 VALUE 0.
           05  WS-SKIPPED-COUNT        PIC 9(7)      COMP-3 VALUE 0.
           05  WS-TOTAL-BALANCE        PIC S9(15)V99 COMP-3 VALUE 0.

       01  WS-EDIT-FIELDS.
           05  WS-EDIT-COUNT           PIC Z,ZZZ,ZZ9.
           05  WS-EDIT-BALANCE         PIC ZZZ,ZZZ,ZZZ,ZZZ,ZZ9.99-.

       PROCEDURE DIVISION.
       0000-MAIN.
           PERFORM 1000-INIT
           PERFORM 2000-PROCESS UNTIL ACCTIN-EOF
           PERFORM 9000-TERM
           GOBACK.

       1000-INIT.
           ACCEPT WS-BUSINESS-DATE FROM COMMAND-LINE
           DISPLAY "ACCTLOAD: business date " WS-BUSINESS-DATE

           OPEN INPUT ACCTIN-FILE
           IF NOT ACCTIN-OK
               MOVE "OPEN ACCTIN" TO WS-ABORT-ACTION
               MOVE WS-ACCTIN-STATUS TO WS-ABORT-STATUS
               PERFORM 9900-ABORT
           END-IF

      *    OPEN OUTPUT replaces any master left by an earlier run
           OPEN OUTPUT ACCTMAST-FILE
           IF NOT ACCTMAST-OK
               MOVE "OPEN ACCTMAST" TO WS-ABORT-ACTION
               MOVE WS-ACCTMAST-STATUS TO WS-ABORT-STATUS
               PERFORM 9900-ABORT
           END-IF

      *    Priming read: the main loop always has a record in hand
           PERFORM 8000-READ-ACCTIN.

       2000-PROCESS.
           PERFORM 2100-VALIDATE
           IF RECORD-VALID
               PERFORM 2200-BUILD-MASTER
               PERFORM 2300-WRITE-MASTER
           END-IF
           IF NOT RECORD-VALID
               ADD 1 TO WS-SKIPPED-COUNT
               MOVE WS-READ-COUNT TO WS-EDIT-COUNT
               DISPLAY "ACCTLOAD: skipped record " WS-EDIT-COUNT
                       " account " ACCTIN-ID ": " WS-ERROR-TEXT
           END-IF
           PERFORM 8000-READ-ACCTIN.

       2100-VALIDATE.
      *    Numeric fields are tested before any MOVE to COMP-3: using
      *    non-numeric data as packed decimal abends (S0C7) on z/OS.
           SET RECORD-VALID TO TRUE
           EVALUATE TRUE
               WHEN ACCTIN-BAD-LINE
                   MOVE "malformed line" TO WS-ERROR-TEXT
               WHEN ACCTIN-ID = SPACES
                   MOVE "missing account id" TO WS-ERROR-TEXT
               WHEN ACCTIN-TYPE NOT = "S" AND NOT = "C"
                   MOVE "invalid account type" TO WS-ERROR-TEXT
               WHEN ACCTIN-STATUS NOT = "A" AND NOT = "F"
                                  AND NOT = "C"
                   MOVE "invalid account status" TO WS-ERROR-TEXT
               WHEN ACCTIN-BALANCE IS NOT NUMERIC
                   MOVE "balance not numeric" TO WS-ERROR-TEXT
               WHEN ACCTIN-INT-RATE IS NOT NUMERIC
                   MOVE "interest rate not numeric" TO WS-ERROR-TEXT
               WHEN ACCTIN-OPEN-DATE IS NOT NUMERIC
                   MOVE "open date not numeric" TO WS-ERROR-TEXT
           END-EVALUATE.

       2200-BUILD-MASTER.
      *    Clear the whole record first so FILLER never holds old data
           MOVE SPACES           TO ACCT-REC
           MOVE ACCTIN-ID        TO ACCT-ID
           MOVE ACCTIN-BRANCH    TO ACCT-BRANCH
           MOVE ACCTIN-NAME      TO ACCT-NAME
           MOVE ACCTIN-TYPE      TO ACCT-TYPE
           MOVE ACCTIN-STATUS    TO ACCT-STATUS
      *    MOVE converts display digits to packed decimal (COMP-3)
           MOVE ACCTIN-BALANCE   TO ACCT-BALANCE
           MOVE ACCTIN-INT-RATE  TO ACCT-INT-RATE
           MOVE ACCTIN-OPEN-DATE TO ACCT-OPEN-DATE
      *    Zero means "no transaction posted yet"
           MOVE ZERO             TO ACCT-LAST-TXN-DATE.

       2300-WRITE-MASTER.
           WRITE ACCT-REC
           EVALUATE TRUE
               WHEN ACCTMAST-OK
                   ADD 1 TO WS-LOADED-COUNT
      *            The input record, not ACCT-REC: after a WRITE the
      *            record area no longer holds the record
                   ADD ACCTIN-BALANCE TO WS-TOTAL-BALANCE
               WHEN ACCTMAST-DUPLICATE
      *            The first record for a key wins
                   MOVE "duplicate account id" TO WS-ERROR-TEXT
               WHEN OTHER
                   MOVE "WRITE ACCTMAST" TO WS-ABORT-ACTION
                   MOVE WS-ACCTMAST-STATUS TO WS-ABORT-STATUS
                   PERFORM 9900-ABORT
           END-EVALUATE.

       8000-READ-ACCTIN.
           READ ACCTIN-FILE
           EVALUATE TRUE
               WHEN ACCTIN-OK
               WHEN ACCTIN-BAD-LINE
                   ADD 1 TO WS-READ-COUNT
               WHEN ACCTIN-EOF
                   CONTINUE
               WHEN OTHER
                   MOVE "READ ACCTIN" TO WS-ABORT-ACTION
                   MOVE WS-ACCTIN-STATUS TO WS-ABORT-STATUS
                   PERFORM 9900-ABORT
           END-EVALUATE.

       9000-TERM.
           CLOSE ACCTIN-FILE
           CLOSE ACCTMAST-FILE
           IF NOT ACCTMAST-OK
               MOVE "CLOSE ACCTMAST" TO WS-ABORT-ACTION
               MOVE WS-ACCTMAST-STATUS TO WS-ABORT-STATUS
               PERFORM 9900-ABORT
           END-IF

           MOVE WS-READ-COUNT TO WS-EDIT-COUNT
           DISPLAY "ACCTLOAD: records read    " WS-EDIT-COUNT
           MOVE WS-LOADED-COUNT TO WS-EDIT-COUNT
           DISPLAY "ACCTLOAD: accounts loaded " WS-EDIT-COUNT
           MOVE WS-SKIPPED-COUNT TO WS-EDIT-COUNT
           DISPLAY "ACCTLOAD: records skipped " WS-EDIT-COUNT
           MOVE WS-TOTAL-BALANCE TO WS-EDIT-BALANCE
           DISPLAY "ACCTLOAD: total balance   " WS-EDIT-BALANCE

           IF WS-SKIPPED-COUNT > 0 OR WS-LOADED-COUNT = 0
               MOVE 8 TO RETURN-CODE
           ELSE
               MOVE 0 TO RETURN-CODE
           END-IF.

       9900-ABORT.
      *    GOBACK here ends the program even inside a PERFORM
           DISPLAY "ACCTLOAD: " WS-ABORT-ACTION
                   " failed, FILE STATUS " WS-ABORT-STATUS
           MOVE 12 TO RETURN-CODE
           GOBACK.
