      *================================================================*
      * TXNSORT - STEP20
      * Sort valid transactions by account, date, time.
      *
      * Input : TXNVAL (LINE SEQUENTIAL, copybook TXNREC)
      * Output: TXNSRT (LINE SEQUENTIAL, copybook TXNREC)
      * Work  : SORTWK
      * RC    : 0  ok
      *         12 unexpected FILE STATUS, or the SORT failed
      *
      * SORT can open, read and write the files by itself:
      *     SORT SORT-FILE ... USING TXNVAL-FILE GIVING TXNSRT-FILE
      * The INPUT/OUTPUT PROCEDURE form is used here because it lets the
      * program check every FILE STATUS and count the records.
      *================================================================*
       IDENTIFICATION DIVISION.
       PROGRAM-ID. TXNSORT.

       ENVIRONMENT DIVISION.
       INPUT-OUTPUT SECTION.
       FILE-CONTROL.
           SELECT TXNVAL-FILE ASSIGN TO "TXNVAL"
               ORGANIZATION IS LINE SEQUENTIAL
               FILE STATUS IS WS-TXNVAL-STATUS.
           SELECT TXNSRT-FILE ASSIGN TO "TXNSRT"
               ORGANIZATION IS LINE SEQUENTIAL
               FILE STATUS IS WS-TXNSRT-STATUS.
           SELECT SORT-FILE ASSIGN TO "SORTWK".

       DATA DIVISION.
       FILE SECTION.
       FD  TXNVAL-FILE.
       01  TXNVAL-REC                  PIC X(53).
       FD  TXNSRT-FILE.
       01  TXNSRT-REC                  PIC X(53).
      * SD = sort description: the SORT statement owns this file, so the
      * program never opens or closes it
       SD  SORT-FILE.
           COPY TXNREC.

       WORKING-STORAGE SECTION.
       01  WS-BUSINESS-DATE            PIC X(8).

       01  WS-FILE-STATUSES.
           05  WS-TXNVAL-STATUS        PIC X(2).
               88  TXNVAL-OK                     VALUE "00".
               88  TXNVAL-EOF                    VALUE "10".
           05  WS-TXNSRT-STATUS        PIC X(2).
               88  TXNSRT-OK                     VALUE "00".

       01  WS-SORT-SWITCH              PIC X(1)      VALUE "N".
           88  SORT-EOF                          VALUE "Y".

       01  WS-ABORT-INFO.
           05  WS-ABORT-ACTION         PIC X(16).
           05  WS-ABORT-STATUS         PIC X(2).

       01  WS-COUNTERS.
           05  WS-IN-COUNT             PIC 9(9)      COMP-3 VALUE 0.
           05  WS-OUT-COUNT            PIC 9(9)      COMP-3 VALUE 0.

       01  WS-EDIT-COUNT               PIC ZZZ,ZZZ,ZZ9.

       PROCEDURE DIVISION.
       0000-MAIN.
           PERFORM 1000-INIT
      *    DUPLICATES IN ORDER keeps the input order for equal keys, so
      *    the same input always gives the same output
           SORT SORT-FILE
               ON ASCENDING KEY TXN-ACCT-ID TXN-DATE TXN-TIME
               WITH DUPLICATES IN ORDER
               INPUT PROCEDURE IS 2000-LOAD-SORT
               OUTPUT PROCEDURE IS 3000-UNLOAD-SORT
      *    SORT-RETURN is a special register: 0 = ok, 16 = failed
           IF SORT-RETURN NOT = 0
               DISPLAY "TXNSORT: SORT failed, SORT-RETURN " SORT-RETURN
               MOVE 12 TO RETURN-CODE
               GOBACK
           END-IF
           PERFORM 9000-TERM
           GOBACK.

       1000-INIT.
           ACCEPT WS-BUSINESS-DATE FROM COMMAND-LINE
           DISPLAY "TXNSORT: business date " WS-BUSINESS-DATE
           OPEN INPUT TXNVAL-FILE
           PERFORM 8100-CHECK-TXNVAL-OPEN
           OPEN OUTPUT TXNSRT-FILE
           MOVE "OPEN TXNSRT" TO WS-ABORT-ACTION
           PERFORM 8200-CHECK-TXNSRT.

       2000-LOAD-SORT.
           PERFORM 8000-READ-TXNVAL
           PERFORM UNTIL TXNVAL-EOF
      *        RELEASE is the WRITE of a sort file
               RELEASE TXN-REC FROM TXNVAL-REC
               PERFORM 8000-READ-TXNVAL
           END-PERFORM.

       3000-UNLOAD-SORT.
           PERFORM 3100-RETURN-SORT
           PERFORM UNTIL SORT-EOF
               MOVE "WRITE TXNSRT" TO WS-ABORT-ACTION
               WRITE TXNSRT-REC FROM TXN-REC
               PERFORM 8200-CHECK-TXNSRT
               ADD 1 TO WS-OUT-COUNT
               PERFORM 3100-RETURN-SORT
           END-PERFORM.

       3100-RETURN-SORT.
      *    RETURN is the READ of a sort file
           RETURN SORT-FILE
               AT END SET SORT-EOF TO TRUE
           END-RETURN.

       8000-READ-TXNVAL.
           READ TXNVAL-FILE
           EVALUATE TRUE
               WHEN TXNVAL-OK
                   ADD 1 TO WS-IN-COUNT
               WHEN TXNVAL-EOF
                   CONTINUE
               WHEN OTHER
                   MOVE "READ TXNVAL" TO WS-ABORT-ACTION
                   MOVE WS-TXNVAL-STATUS TO WS-ABORT-STATUS
                   PERFORM 9900-ABORT
           END-EVALUATE.

       8100-CHECK-TXNVAL-OPEN.
           IF NOT TXNVAL-OK
               MOVE "OPEN TXNVAL" TO WS-ABORT-ACTION
               MOVE WS-TXNVAL-STATUS TO WS-ABORT-STATUS
               PERFORM 9900-ABORT
           END-IF.

       8200-CHECK-TXNSRT.
           IF NOT TXNSRT-OK
               MOVE WS-TXNSRT-STATUS TO WS-ABORT-STATUS
               PERFORM 9900-ABORT
           END-IF.

       9000-TERM.
           CLOSE TXNVAL-FILE
           MOVE "CLOSE TXNSRT" TO WS-ABORT-ACTION
           CLOSE TXNSRT-FILE
           PERFORM 8200-CHECK-TXNSRT
           MOVE WS-IN-COUNT TO WS-EDIT-COUNT
           DISPLAY "TXNSORT: records in  " WS-EDIT-COUNT
           MOVE WS-OUT-COUNT TO WS-EDIT-COUNT
           DISPLAY "TXNSORT: records out " WS-EDIT-COUNT
           IF WS-IN-COUNT = WS-OUT-COUNT
               MOVE 0 TO RETURN-CODE
           ELSE
               DISPLAY "TXNSORT: the sort lost or added records"
               MOVE 12 TO RETURN-CODE
           END-IF.

       9900-ABORT.
           DISPLAY "TXNSORT: " WS-ABORT-ACTION
                   " failed, FILE STATUS " WS-ABORT-STATUS
           MOVE 12 TO RETURN-CODE
           GOBACK.
