      *================================================================*
      * DAYCTL - STEP05 and STEP70
      * Open and close the business day.
      *
      * The account master carries the balances from one day to the
      * next, so the job must run exactly once for every calendar day:
      * twice would pay interest twice, and a skipped day would pay
      * none. DAYCTL keeps the history of the days and refuses
      * anything that does not follow from it.
      *
      * PARM  : YYYYMMDD function
      *         INIT     first record: the loaded balances are those
      *                  at the close of this day
      *         OPEN     the day after the last closed day, with the
      *                  same total balance as at that close
      *         RESTART  the day of the last record, open or closed; a
      *                  closed day is opened again
      *         CLOSE    the day that is open
      * Input : ACCTMAST (INDEXED, key ACCT-ID, copybook ACCTREC)
      * Update: DAYCTL   (LINE SEQUENTIAL, copybook DAYREC), appended
      * RC    : 0  ok
      *         8  refused: the function does not fit the last record,
      *            or the master changed after the last close
      *         12 unexpected FILE STATUS, damaged DAYCTL, bad PARM
      *================================================================*
       IDENTIFICATION DIVISION.
       PROGRAM-ID. DAYCTL.

       ENVIRONMENT DIVISION.
       INPUT-OUTPUT SECTION.
       FILE-CONTROL.
           SELECT ACCTMAST-FILE ASSIGN TO "ACCTMAST"
               ORGANIZATION IS INDEXED
               ACCESS MODE IS SEQUENTIAL
               RECORD KEY IS ACCT-ID
               FILE STATUS IS WS-ACCTMAST-STATUS.
           SELECT DAYCTL-FILE ASSIGN TO "DAYCTL"
               ORGANIZATION IS LINE SEQUENTIAL
               FILE STATUS IS WS-DAYCTL-STATUS.

       DATA DIVISION.
       FILE SECTION.
       FD  ACCTMAST-FILE.
           COPY ACCTREC.
       FD  DAYCTL-FILE.
           COPY DAYREC.

       WORKING-STORAGE SECTION.
       01  WS-PARM.
           05  WS-BUSINESS-DATE        PIC X(8).
           05  FILLER                  PIC X(1).
           05  WS-FUNCTION             PIC X(8).
               88  FUNCTION-INIT                 VALUE "INIT".
               88  FUNCTION-OPEN                 VALUE "OPEN".
               88  FUNCTION-RESTART              VALUE "RESTART".
               88  FUNCTION-CLOSE                VALUE "CLOSE".
               88  FUNCTION-VALID                VALUE "INIT" "OPEN"
                                                 "RESTART" "CLOSE".
       01  WS-BUSINESS-DATE-N REDEFINES WS-PARM
                                       PIC 9(8).

       01  WS-FILE-STATUSES.
           05  WS-ACCTMAST-STATUS      PIC X(2).
               88  ACCTMAST-OK                   VALUE "00".
               88  ACCTMAST-EOF                  VALUE "10".
           05  WS-DAYCTL-STATUS        PIC X(2).
               88  DAYCTL-OK                     VALUE "00".
               88  DAYCTL-EOF                    VALUE "10".
               88  DAYCTL-MISSING                VALUE "35".

       01  WS-ABORT-INFO.
           05  WS-ABORT-ACTION         PIC X(16).
           05  WS-ABORT-STATUS         PIC X(2).

      * What the file says: the number of records, the last one, and
      * the opening totals of that day
       01  WS-HISTORY.
           05  WS-DAY-COUNT            PIC 9(7)      COMP-3.
           05  WS-LAST-DATE            PIC 9(8).
           05  WS-LAST-STATUS          PIC X(1).
               88  LAST-OPENED                   VALUE "O".
               88  LAST-CLOSED                   VALUE "C".
           05  WS-LAST-COUNT           PIC 9(9)      COMP-3.
           05  WS-LAST-BALANCE         PIC S9(15)V99 COMP-3.
           05  WS-OPENING-COUNT        PIC 9(9)      COMP-3.
           05  WS-OPENING-BALANCE      PIC S9(15)V99 COMP-3.

       01  WS-MASTER-TOTALS.
           05  WS-MASTER-COUNT         PIC 9(9)      COMP-3 VALUE 0.
           05  WS-MASTER-BALANCE       PIC S9(15)V99 COMP-3 VALUE 0.

       01  WS-NEXT-DATE                PIC 9(8).

      * Prepared here, because on z/OS the record area of a file only
      * exists while the file is open
       01  WS-NEW-RECORD.
           05  WS-NEW-STATUS           PIC X(1).
           05  WS-NEW-COUNT            PIC 9(9)      COMP-3.
           05  WS-NEW-BALANCE          PIC S9(15)V99 COMP-3.
       01  WS-EXPECTED-DAY-COUNT       PIC 9(7)      COMP-3.

       01  WS-EDIT-FIELDS.
           05  WS-EDIT-COUNT           PIC ZZZ,ZZZ,ZZ9.
           05  WS-EDIT-AMOUNT          PIC ZZZ,ZZZ,ZZZ,ZZZ,ZZ9.99-.

       PROCEDURE DIVISION.
       0000-MAIN.
           PERFORM 1000-INIT
           EVALUATE TRUE
               WHEN FUNCTION-INIT
                   PERFORM 2100-INIT-HISTORY
               WHEN FUNCTION-OPEN
                   PERFORM 2200-OPEN-DAY
               WHEN FUNCTION-RESTART
                   PERFORM 2300-RESTART-DAY
               WHEN FUNCTION-CLOSE
                   PERFORM 2400-CLOSE-DAY
           END-EVALUATE
           MOVE 0 TO RETURN-CODE
           GOBACK.

       1000-INIT.
           ACCEPT WS-PARM FROM COMMAND-LINE
           DISPLAY "DAYCTL: " WS-FUNCTION " business date "
                   WS-BUSINESS-DATE
           IF WS-BUSINESS-DATE IS NOT NUMERIC OR NOT FUNCTION-VALID
               DISPLAY "DAYCTL: PARM must be YYYYMMDD and INIT, OPEN,"
                       " RESTART or CLOSE"
               MOVE 12 TO RETURN-CODE
               GOBACK
           END-IF
           PERFORM 3000-READ-HISTORY.

       2100-INIT-HISTORY.
           IF WS-DAY-COUNT > 0
               DISPLAY "DAYCTL: already initialized, last day "
                       WS-LAST-DATE
               PERFORM 9800-REFUSE
           END-IF
      *    Only this date has no earlier one to compare it with
           IF FUNCTION TEST-DATE-YYYYMMDD(WS-BUSINESS-DATE-N) NOT = 0
               DISPLAY "DAYCTL: not a calendar date "
                       WS-BUSINESS-DATE
               PERFORM 9800-REFUSE
           END-IF
           PERFORM 4000-TOTAL-MASTER
           PERFORM 2900-CLOSING-RECORD.

       2200-OPEN-DAY.
           IF LAST-OPENED
               DISPLAY "DAYCTL: " WS-LAST-DATE " is still open."
                       " Finish it with --restart first"
               PERFORM 9800-REFUSE
           END-IF
      *    Dates are counted as days since 1601, so month ends and leap
      *    years need no code of our own
           COMPUTE WS-NEXT-DATE = FUNCTION DATE-OF-INTEGER(
               FUNCTION INTEGER-OF-DATE(WS-LAST-DATE) + 1)
           IF WS-BUSINESS-DATE-N NOT = WS-NEXT-DATE
               DISPLAY "DAYCTL: " WS-LAST-DATE " is closed, so the"
                       " next business date is " WS-NEXT-DATE
               PERFORM 9800-REFUSE
           END-IF

           PERFORM 4000-TOTAL-MASTER
           IF WS-MASTER-COUNT NOT = WS-LAST-COUNT
              OR WS-MASTER-BALANCE NOT = WS-LAST-BALANCE
               DISPLAY "DAYCTL: the master changed after "
                       WS-LAST-DATE " was closed"
               MOVE WS-LAST-COUNT TO WS-EDIT-COUNT
               MOVE WS-LAST-BALANCE TO WS-EDIT-AMOUNT
               DISPLAY "DAYCTL:   closed with " WS-EDIT-COUNT
                       " accounts " WS-EDIT-AMOUNT
               MOVE WS-MASTER-COUNT TO WS-EDIT-COUNT
               MOVE WS-MASTER-BALANCE TO WS-EDIT-AMOUNT
               DISPLAY "DAYCTL:   now         " WS-EDIT-COUNT
                       " accounts " WS-EDIT-AMOUNT
               PERFORM 9800-REFUSE
           END-IF
           MOVE WS-MASTER-COUNT   TO WS-OPENING-COUNT
           MOVE WS-MASTER-BALANCE TO WS-OPENING-BALANCE
           PERFORM 2800-OPENING-RECORD.

       2300-RESTART-DAY.
      *    An older day cannot be repeated: later days already build on
      *    its balances, and its backups are gone
           IF WS-BUSINESS-DATE-N NOT = WS-LAST-DATE
               DISPLAY "DAYCTL: only the last day can be restarted: "
                       WS-LAST-DATE
               PERFORM 9800-REFUSE
           END-IF
           IF LAST-CLOSED
               IF WS-OPENING-COUNT = 0
                   DISPLAY "DAYCTL: " WS-LAST-DATE " was loaded, not"
                           " processed: nothing to restart"
                   PERFORM 9800-REFUSE
               END-IF
               DISPLAY "DAYCTL: " WS-LAST-DATE " is opened again"
               PERFORM 2800-OPENING-RECORD
           END-IF.

       2400-CLOSE-DAY.
           IF NOT LAST-OPENED OR WS-BUSINESS-DATE-N NOT = WS-LAST-DATE
               DISPLAY "DAYCTL: " WS-BUSINESS-DATE " is not open"
               PERFORM 9800-REFUSE
           END-IF
           PERFORM 4000-TOTAL-MASTER
           PERFORM 2900-CLOSING-RECORD.

       2800-OPENING-RECORD.
           MOVE "O"                TO WS-NEW-STATUS
           MOVE WS-OPENING-COUNT   TO WS-NEW-COUNT
           MOVE WS-OPENING-BALANCE TO WS-NEW-BALANCE
           PERFORM 5000-ADD-RECORD.

       2900-CLOSING-RECORD.
           MOVE "C"                TO WS-NEW-STATUS
           MOVE WS-MASTER-COUNT    TO WS-NEW-COUNT
           MOVE WS-MASTER-BALANCE  TO WS-NEW-BALANCE
           PERFORM 5000-ADD-RECORD.

       3000-READ-HISTORY.
           INITIALIZE WS-HISTORY
           MOVE "OPEN DAYCTL" TO WS-ABORT-ACTION
           OPEN INPUT DAYCTL-FILE
           IF FUNCTION-INIT AND DAYCTL-MISSING
               CONTINUE
           ELSE
               PERFORM 8100-CHECK-DAYCTL
               PERFORM 3100-READ-DAYCTL
               PERFORM UNTIL DAYCTL-EOF
                   PERFORM 3200-STORE-DAY
                   PERFORM 3100-READ-DAYCTL
               END-PERFORM
               MOVE "CLOSE DAYCTL" TO WS-ABORT-ACTION
               CLOSE DAYCTL-FILE
               PERFORM 8100-CHECK-DAYCTL
           END-IF
      *    An empty file is not a fresh start: something destroyed it
           IF WS-DAY-COUNT = 0 AND NOT FUNCTION-INIT
               DISPLAY "DAYCTL: the history is empty"
               PERFORM 9700-DAMAGED
           END-IF.

       3100-READ-DAYCTL.
           READ DAYCTL-FILE
           IF NOT DAYCTL-EOF
               MOVE "READ DAYCTL" TO WS-ABORT-ACTION
               PERFORM 8100-CHECK-DAYCTL
           END-IF.

       3200-STORE-DAY.
           ADD 1 TO WS-DAY-COUNT
           IF DAY-DATE IS NOT NUMERIC OR NOT DAY-STATUS-VALID
              OR DAY-ACCT-COUNT IS NOT NUMERIC
              OR DAY-BALANCE IS NOT NUMERIC
               DISPLAY "DAYCTL: invalid record " DAY-REC
               PERFORM 9700-DAMAGED
           END-IF
           MOVE DAY-DATE       TO WS-LAST-DATE
           MOVE DAY-STATUS     TO WS-LAST-STATUS
           MOVE DAY-ACCT-COUNT TO WS-LAST-COUNT
           MOVE DAY-BALANCE    TO WS-LAST-BALANCE
           IF DAY-OPENED
               MOVE DAY-ACCT-COUNT TO WS-OPENING-COUNT
               MOVE DAY-BALANCE    TO WS-OPENING-BALANCE
           END-IF.

       4000-TOTAL-MASTER.
           MOVE "OPEN ACCTMAST" TO WS-ABORT-ACTION
           OPEN INPUT ACCTMAST-FILE
           PERFORM 8200-CHECK-ACCTMAST
           PERFORM 4100-READ-ACCTMAST
           PERFORM UNTIL ACCTMAST-EOF
               ADD 1 TO WS-MASTER-COUNT
               ADD ACCT-BALANCE TO WS-MASTER-BALANCE
               PERFORM 4100-READ-ACCTMAST
           END-PERFORM
           CLOSE ACCTMAST-FILE.

       4100-READ-ACCTMAST.
           READ ACCTMAST-FILE NEXT RECORD
           IF NOT ACCTMAST-EOF
               MOVE "READ ACCTMAST" TO WS-ABORT-ACTION
               PERFORM 8200-CHECK-ACCTMAST
           END-IF.

       5000-ADD-RECORD.
           ADD 1 TO WS-DAY-COUNT GIVING WS-EXPECTED-DAY-COUNT
           MOVE "OPEN DAYCTL" TO WS-ABORT-ACTION
      *    OUTPUT creates the file, EXTEND adds to it. An interrupted
      *    EXTEND leaves the history before it intact.
           IF FUNCTION-INIT
               OPEN OUTPUT DAYCTL-FILE
           ELSE
               OPEN EXTEND DAYCTL-FILE
           END-IF
           PERFORM 8100-CHECK-DAYCTL
           MOVE WS-BUSINESS-DATE-N TO DAY-DATE
           MOVE WS-NEW-STATUS      TO DAY-STATUS
           MOVE WS-NEW-COUNT       TO DAY-ACCT-COUNT
           MOVE WS-NEW-BALANCE     TO DAY-BALANCE
           MOVE "WRITE DAYCTL" TO WS-ABORT-ACTION
           WRITE DAY-REC
           PERFORM 8100-CHECK-DAYCTL
           MOVE "CLOSE DAYCTL" TO WS-ABORT-ACTION
           CLOSE DAYCTL-FILE
           PERFORM 8100-CHECK-DAYCTL

      *    GnuCOBOL does not report data that is lost by CLOSE, so read
      *    the record back
           PERFORM 3000-READ-HISTORY
           IF WS-DAY-COUNT NOT = WS-EXPECTED-DAY-COUNT
              OR WS-LAST-DATE NOT = WS-BUSINESS-DATE-N
              OR WS-LAST-STATUS NOT = WS-NEW-STATUS
               DISPLAY "DAYCTL: the new record was not stored"
               PERFORM 9700-DAMAGED
           END-IF
           MOVE WS-LAST-COUNT   TO WS-EDIT-COUNT
           MOVE WS-LAST-BALANCE TO WS-EDIT-AMOUNT
           IF LAST-OPENED
               DISPLAY "DAYCTL: opening balance " WS-EDIT-COUNT
                       " accounts " WS-EDIT-AMOUNT
           ELSE
               DISPLAY "DAYCTL: closing balance " WS-EDIT-COUNT
                       " accounts " WS-EDIT-AMOUNT
           END-IF.

       8100-CHECK-DAYCTL.
           IF NOT DAYCTL-OK
               MOVE WS-DAYCTL-STATUS TO WS-ABORT-STATUS
               PERFORM 9900-ABORT
           END-IF.

       8200-CHECK-ACCTMAST.
           IF NOT ACCTMAST-OK
               MOVE WS-ACCTMAST-STATUS TO WS-ABORT-STATUS
               PERFORM 9900-ABORT
           END-IF.

       9700-DAMAGED.
           MOVE 12 TO RETURN-CODE
           GOBACK.

       9800-REFUSE.
           MOVE 8 TO RETURN-CODE
           GOBACK.

       9900-ABORT.
           DISPLAY "DAYCTL: " WS-ABORT-ACTION
                   " failed, FILE STATUS " WS-ABORT-STATUS
           MOVE 12 TO RETURN-CODE
           GOBACK.
