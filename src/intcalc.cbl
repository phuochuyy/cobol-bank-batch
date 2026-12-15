      *================================================================*
      * INTCALC - STEP40
      * Add one day of interest to active savings accounts.
      *
      *   interest = balance * annual rate (%) / 100 / 365
      *
      * rounded to 2 decimals with banker's rounding: an exact half
      * goes to the even neighbour (0.025 -> 0.02, 0.015 -> 0.02), so
      * the rounding errors cancel out over many accounts.
      *
      * Update: ACCTMAST (INDEXED, key ACCT-ID, copybook ACCTREC)
      * Output: JOURNAL  (LINE SEQUENTIAL, copybook JRNREC), appended
      *         CTLTOT   (LINE SEQUENTIAL, copybook CTLREC), appended
      * RC    : 0  ok
      *         12 unexpected FILE STATUS, or an amount overflow
      *
      * Running it twice on the same master pays the interest twice:
      * rerun it only with run-eod.sh --restart STEP40.
      *================================================================*
       IDENTIFICATION DIVISION.
       PROGRAM-ID. INTCALC.

       ENVIRONMENT DIVISION.
       INPUT-OUTPUT SECTION.
       FILE-CONTROL.
      *    SEQUENTIAL access: every account is read once in key order,
      *    and REWRITE replaces the record that was just read
           SELECT ACCTMAST-FILE ASSIGN TO "ACCTMAST"
               ORGANIZATION IS INDEXED
               ACCESS MODE IS SEQUENTIAL
               RECORD KEY IS ACCT-ID
               FILE STATUS IS WS-ACCTMAST-STATUS.
           SELECT JOURNAL-FILE ASSIGN TO "JOURNAL"
               ORGANIZATION IS LINE SEQUENTIAL
               FILE STATUS IS WS-JOURNAL-STATUS.
           SELECT CTLTOT-FILE ASSIGN TO "CTLTOT"
               ORGANIZATION IS LINE SEQUENTIAL
               FILE STATUS IS WS-CTLTOT-STATUS.

       DATA DIVISION.
       FILE SECTION.
       FD  ACCTMAST-FILE.
           COPY ACCTREC.
       FD  JOURNAL-FILE.
           COPY JRNREC.
       FD  CTLTOT-FILE.
           COPY CTLREC.

       WORKING-STORAGE SECTION.
       01  WS-BUSINESS-DATE            PIC X(8).

       01  WS-FILE-STATUSES.
           05  WS-ACCTMAST-STATUS      PIC X(2).
               88  ACCTMAST-OK                   VALUE "00".
               88  ACCTMAST-EOF                  VALUE "10".
           05  WS-JOURNAL-STATUS       PIC X(2).
               88  JOURNAL-OK                    VALUE "00".
           05  WS-CTLTOT-STATUS        PIC X(2).
               88  CTLTOT-OK                     VALUE "00".

       01  WS-ABORT-INFO.
           05  WS-ABORT-ACTION         PIC X(16).
           05  WS-ABORT-STATUS         PIC X(2).

       01  WS-AMOUNTS.
           05  WS-INTEREST             PIC S9(11)V99 COMP-3.
           05  WS-NEW-BALANCE          PIC S9(13)V99 COMP-3.

       01  WS-TOTALS.
           05  WS-READ-COUNT           PIC 9(9)      COMP-3 VALUE 0.
           05  WS-READ-AMOUNT          PIC S9(15)V99 COMP-3 VALUE 0.
           05  WS-INTEREST-COUNT       PIC 9(9)      COMP-3 VALUE 0.
           05  WS-INTEREST-AMOUNT      PIC S9(15)V99 COMP-3 VALUE 0.

       01  WS-EDIT-COUNT               PIC ZZZ,ZZZ,ZZ9.

       PROCEDURE DIVISION.
       0000-MAIN.
           PERFORM 1000-INIT
           PERFORM 2000-PROCESS UNTIL ACCTMAST-EOF
           PERFORM 3000-WRITE-TOTALS
           PERFORM 9000-TERM
           GOBACK.

       1000-INIT.
           ACCEPT WS-BUSINESS-DATE FROM COMMAND-LINE
           DISPLAY "INTCALC: business date " WS-BUSINESS-DATE
           IF WS-BUSINESS-DATE IS NOT NUMERIC
               DISPLAY "INTCALC: business date must be YYYYMMDD"
               MOVE 12 TO RETURN-CODE
               GOBACK
           END-IF

           MOVE "OPEN ACCTMAST" TO WS-ABORT-ACTION
           OPEN I-O ACCTMAST-FILE
           PERFORM 8100-CHECK-ACCTMAST
           MOVE "OPEN JOURNAL" TO WS-ABORT-ACTION
           OPEN EXTEND JOURNAL-FILE
           PERFORM 8200-CHECK-JOURNAL
           MOVE "OPEN CTLTOT" TO WS-ABORT-ACTION
           OPEN EXTEND CTLTOT-FILE
           PERFORM 8300-CHECK-CTLTOT

           PERFORM 8000-READ-ACCTMAST.

       2000-PROCESS.
           ADD ACCT-BALANCE TO WS-READ-AMOUNT
           IF ACCT-SAVINGS AND ACCT-ACTIVE AND ACCT-BALANCE > 0
               PERFORM 2100-CALCULATE-INTEREST
      *        Interest below half a cent rounds to zero: no change to
      *        the account, so nothing to record
               IF WS-INTEREST > 0
                   PERFORM 2200-WRITE-JOURNAL
                   PERFORM 2300-UPDATE-ACCOUNT
               END-IF
           END-IF
           PERFORM 8000-READ-ACCTMAST.

       2100-CALCULATE-INTEREST.
      *    One COMPUTE, rounded once at the end: rounding an
      *    intermediate result as well could change the last cent.
      *    The divisor 36500 is 100 (percent) * 365 (days).
           COMPUTE WS-INTEREST ROUNDED MODE IS NEAREST-EVEN
               = ACCT-BALANCE * ACCT-INT-RATE / 36500
               ON SIZE ERROR PERFORM 9800-ABORT-OVERFLOW
           END-COMPUTE
           ADD WS-INTEREST ACCT-BALANCE GIVING WS-NEW-BALANCE
               ON SIZE ERROR PERFORM 9800-ABORT-OVERFLOW
           END-ADD.

       2200-WRITE-JOURNAL.
      *    Interest has no transaction of its own, hence the fixed id
           MOVE "INTEREST"       TO JRN-TXN-ID
           MOVE ACCT-ID          TO JRN-ACCT-ID
           MOVE ACCT-BRANCH      TO JRN-BRANCH
           SET JRN-INTEREST      TO TRUE
           MOVE WS-INTEREST      TO JRN-AMOUNT
           MOVE ACCT-BALANCE     TO JRN-BALANCE-BEFORE
           MOVE WS-NEW-BALANCE   TO JRN-BALANCE-AFTER
           MOVE WS-BUSINESS-DATE TO JRN-DATE
           MOVE ZERO             TO JRN-TIME
           MOVE "WRITE JOURNAL" TO WS-ABORT-ACTION
           WRITE JRN-REC
           PERFORM 8200-CHECK-JOURNAL.

       2300-UPDATE-ACCOUNT.
      *    ACCT-LAST-TXN-DATE stays: interest is not a customer
      *    transaction
           MOVE WS-NEW-BALANCE   TO ACCT-BALANCE
           REWRITE ACCT-REC
           MOVE "REWRITE ACCTMAST" TO WS-ABORT-ACTION
           PERFORM 8100-CHECK-ACCTMAST
           ADD 1 TO WS-INTEREST-COUNT
           ADD WS-INTEREST TO WS-INTEREST-AMOUNT.

       3000-WRITE-TOTALS.
           MOVE "INTCALC" TO CTL-PROGRAM
           MOVE "READ" TO CTL-TOTAL-NAME
           MOVE WS-READ-COUNT TO CTL-COUNT
           MOVE WS-READ-AMOUNT TO CTL-AMOUNT
           PERFORM 3100-WRITE-CTLTOT
           MOVE "INTEREST" TO CTL-TOTAL-NAME
           MOVE WS-INTEREST-COUNT TO CTL-COUNT
           MOVE WS-INTEREST-AMOUNT TO CTL-AMOUNT
           PERFORM 3100-WRITE-CTLTOT.

       3100-WRITE-CTLTOT.
           MOVE "WRITE CTLTOT" TO WS-ABORT-ACTION
           WRITE CTL-REC
           PERFORM 8300-CHECK-CTLTOT
           MOVE CTL-COUNT TO WS-EDIT-COUNT
           DISPLAY "INTCALC: " CTL-TOTAL-NAME WS-EDIT-COUNT.

       8000-READ-ACCTMAST.
           READ ACCTMAST-FILE NEXT RECORD
           IF NOT ACCTMAST-EOF
               MOVE "READ ACCTMAST" TO WS-ABORT-ACTION
               PERFORM 8100-CHECK-ACCTMAST
               ADD 1 TO WS-READ-COUNT
           END-IF.

       8100-CHECK-ACCTMAST.
           IF NOT ACCTMAST-OK
               MOVE WS-ACCTMAST-STATUS TO WS-ABORT-STATUS
               PERFORM 9900-ABORT
           END-IF.

       8200-CHECK-JOURNAL.
           IF NOT JOURNAL-OK
               MOVE WS-JOURNAL-STATUS TO WS-ABORT-STATUS
               PERFORM 9900-ABORT
           END-IF.

       8300-CHECK-CTLTOT.
           IF NOT CTLTOT-OK
               MOVE WS-CTLTOT-STATUS TO WS-ABORT-STATUS
               PERFORM 9900-ABORT
           END-IF.

       9000-TERM.
           MOVE "CLOSE ACCTMAST" TO WS-ABORT-ACTION
           CLOSE ACCTMAST-FILE
           PERFORM 8100-CHECK-ACCTMAST
           MOVE "CLOSE JOURNAL" TO WS-ABORT-ACTION
           CLOSE JOURNAL-FILE
           PERFORM 8200-CHECK-JOURNAL
           MOVE "CLOSE CTLTOT" TO WS-ABORT-ACTION
           CLOSE CTLTOT-FILE
           PERFORM 8300-CHECK-CTLTOT
           MOVE 0 TO RETURN-CODE.

       9800-ABORT-OVERFLOW.
           DISPLAY "INTCALC: amount overflow, account " ACCT-ID
           MOVE 12 TO RETURN-CODE
           GOBACK.

       9900-ABORT.
           DISPLAY "INTCALC: " WS-ABORT-ACTION
                   " failed, FILE STATUS " WS-ABORT-STATUS
           MOVE 12 TO RETURN-CODE
           GOBACK.
