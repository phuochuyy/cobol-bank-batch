      *================================================================*
      * ACCTDUMP - utility, not a job step
      * Unload the account master to text in the ACCTIN layout, in key
      * order (like IDCAMS REPRO to a flat file). Dumping a freshly
      * loaded master must reproduce the sorted ACCTLOAD input.
      *
      * Input : ACCTMAST (INDEXED, key ACCT-ID, copybook ACCTREC)
      * Output: ACCTOUT  (LINE SEQUENTIAL, copybook ACCTIN)
      * RC    : 0 ok, 12 unexpected FILE STATUS
      *================================================================*
       IDENTIFICATION DIVISION.
       PROGRAM-ID. ACCTDUMP.

       ENVIRONMENT DIVISION.
       INPUT-OUTPUT SECTION.
       FILE-CONTROL.
           SELECT ACCTMAST-FILE ASSIGN TO "ACCTMAST"
               ORGANIZATION IS INDEXED
               ACCESS MODE IS SEQUENTIAL
               RECORD KEY IS ACCT-ID
               FILE STATUS IS WS-ACCTMAST-STATUS.
           SELECT ACCTOUT-FILE ASSIGN TO "ACCTOUT"
               ORGANIZATION IS LINE SEQUENTIAL
               FILE STATUS IS WS-ACCTOUT-STATUS.

       DATA DIVISION.
       FILE SECTION.
       FD  ACCTMAST-FILE.
           COPY ACCTREC.
       FD  ACCTOUT-FILE.
           COPY ACCTIN.

       WORKING-STORAGE SECTION.
       01  WS-FILE-STATUSES.
           05  WS-ACCTMAST-STATUS      PIC X(2).
               88  ACCTMAST-OK                   VALUE "00".
               88  ACCTMAST-EOF                  VALUE "10".
           05  WS-ACCTOUT-STATUS       PIC X(2).
               88  ACCTOUT-OK                    VALUE "00".

       01  WS-ABORT-INFO.
           05  WS-ABORT-ACTION         PIC X(16).
           05  WS-ABORT-STATUS         PIC X(2).

       01  WS-DUMPED-COUNT             PIC 9(7)      COMP-3 VALUE 0.
       01  WS-EDIT-COUNT               PIC Z,ZZZ,ZZ9.

       PROCEDURE DIVISION.
       0000-MAIN.
           PERFORM 1000-INIT
           PERFORM 2000-PROCESS UNTIL ACCTMAST-EOF
           PERFORM 9000-TERM
           GOBACK.

       1000-INIT.
           OPEN INPUT ACCTMAST-FILE
           IF NOT ACCTMAST-OK
               MOVE "OPEN ACCTMAST" TO WS-ABORT-ACTION
               MOVE WS-ACCTMAST-STATUS TO WS-ABORT-STATUS
               PERFORM 9900-ABORT
           END-IF
           MOVE "OPEN ACCTOUT" TO WS-ABORT-ACTION
           OPEN OUTPUT ACCTOUT-FILE
           PERFORM 8100-CHECK-ACCTOUT
           PERFORM 8000-READ-ACCTMAST.

       2000-PROCESS.
           MOVE ACCT-ID          TO ACCTIN-ID
           MOVE ACCT-BRANCH      TO ACCTIN-BRANCH
           MOVE ACCT-NAME        TO ACCTIN-NAME
           MOVE ACCT-TYPE        TO ACCTIN-TYPE
           MOVE ACCT-STATUS      TO ACCTIN-STATUS
           MOVE ACCT-BALANCE     TO ACCTIN-BALANCE
           MOVE ACCT-INT-RATE    TO ACCTIN-INT-RATE
           MOVE ACCT-OPEN-DATE   TO ACCTIN-OPEN-DATE
           MOVE "WRITE ACCTOUT" TO WS-ABORT-ACTION
           WRITE ACCTIN-REC
           PERFORM 8100-CHECK-ACCTOUT
           ADD 1 TO WS-DUMPED-COUNT
           PERFORM 8000-READ-ACCTMAST.

       8000-READ-ACCTMAST.
           READ ACCTMAST-FILE NEXT RECORD
           IF NOT ACCTMAST-OK AND NOT ACCTMAST-EOF
               MOVE "READ ACCTMAST" TO WS-ABORT-ACTION
               MOVE WS-ACCTMAST-STATUS TO WS-ABORT-STATUS
               PERFORM 9900-ABORT
           END-IF.

       8100-CHECK-ACCTOUT.
           IF NOT ACCTOUT-OK
               MOVE WS-ACCTOUT-STATUS TO WS-ABORT-STATUS
               PERFORM 9900-ABORT
           END-IF.

       9000-TERM.
           CLOSE ACCTMAST-FILE
           MOVE "CLOSE ACCTOUT" TO WS-ABORT-ACTION
           CLOSE ACCTOUT-FILE
           PERFORM 8100-CHECK-ACCTOUT
           MOVE WS-DUMPED-COUNT TO WS-EDIT-COUNT
           DISPLAY "ACCTDUMP: accounts dumped " WS-EDIT-COUNT
           MOVE 0 TO RETURN-CODE.

       9900-ABORT.
           DISPLAY "ACCTDUMP: " WS-ABORT-ACTION
                   " failed, FILE STATUS " WS-ABORT-STATUS
           MOVE 12 TO RETURN-CODE
           GOBACK.
