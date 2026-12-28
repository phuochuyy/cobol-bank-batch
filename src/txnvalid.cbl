      *================================================================*
      * TXNVALID - STEP10
      * Validate daily transactions, write valid and reject files.
      * The rules themselves (R001-R005) are in subprogram VALIDTXN.
      *
      * Input : TXNIN    (LINE SEQUENTIAL, copybook TXNREC)
      *         TXNCTL   (LINE SEQUENTIAL, copybook TXNCTL)
      *         ACCTMAST (INDEXED, key ACCT-ID, copybook ACCTREC)
      * Output: TXNVAL   (LINE SEQUENTIAL, copybook TXNREC)
      *         TXNREJ   (LINE SEQUENTIAL, copybook REJREC)
      *         CTLTOT   (LINE SEQUENTIAL, copybook CTLREC)
      * RC    : 0  all transactions are valid
      *         4  some were rejected, or the input is empty
      *         8  reject rate is above the limit, or the input is not
      *            the file that the control record describes
      *         12 bad business date, damaged control record or
      *            unexpected FILE STATUS
      *================================================================*
       IDENTIFICATION DIVISION.
       PROGRAM-ID. TXNVALID.

       ENVIRONMENT DIVISION.
       INPUT-OUTPUT SECTION.
       FILE-CONTROL.
           SELECT TXNIN-FILE ASSIGN TO "TXNIN"
               ORGANIZATION IS LINE SEQUENTIAL
               FILE STATUS IS WS-TXNIN-STATUS.
           SELECT TXNCTL-FILE ASSIGN TO "TXNCTL"
               ORGANIZATION IS LINE SEQUENTIAL
               FILE STATUS IS WS-TXNCTL-STATUS.
           SELECT ACCTMAST-FILE ASSIGN TO "ACCTMAST"
               ORGANIZATION IS INDEXED
               ACCESS MODE IS RANDOM
               RECORD KEY IS ACCT-ID
               FILE STATUS IS WS-ACCTMAST-STATUS.
           SELECT TXNVAL-FILE ASSIGN TO "TXNVAL"
               ORGANIZATION IS LINE SEQUENTIAL
               FILE STATUS IS WS-TXNVAL-STATUS.
           SELECT TXNREJ-FILE ASSIGN TO "TXNREJ"
               ORGANIZATION IS LINE SEQUENTIAL
               FILE STATUS IS WS-TXNREJ-STATUS.
           SELECT CTLTOT-FILE ASSIGN TO "CTLTOT"
               ORGANIZATION IS LINE SEQUENTIAL
               FILE STATUS IS WS-CTLTOT-STATUS.

       DATA DIVISION.
       FILE SECTION.
       FD  TXNIN-FILE.
           COPY TXNREC.
       FD  TXNCTL-FILE.
           COPY TXNCTL.
       FD  ACCTMAST-FILE.
           COPY ACCTREC.
       FD  TXNVAL-FILE.
       01  TXNVAL-REC                  PIC X(53).
       FD  TXNREJ-FILE.
           COPY REJREC.
       FD  CTLTOT-FILE.
           COPY CTLREC.

       WORKING-STORAGE SECTION.
       01  WS-BUSINESS-DATE            PIC X(8).

       01  WS-FILE-STATUSES.
           05  WS-TXNIN-STATUS         PIC X(2).
               88  TXNIN-OK                      VALUE "00".
               88  TXNIN-EOF                     VALUE "10".
           05  WS-TXNCTL-STATUS        PIC X(2).
               88  TXNCTL-OK                     VALUE "00".
           05  WS-ACCTMAST-STATUS      PIC X(2).
               88  ACCTMAST-OK                   VALUE "00".
               88  ACCTMAST-NOT-FOUND            VALUE "23".
           05  WS-TXNVAL-STATUS        PIC X(2).
               88  TXNVAL-OK                     VALUE "00".
           05  WS-TXNREJ-STATUS        PIC X(2).
               88  TXNREJ-OK                     VALUE "00".
           05  WS-CTLTOT-STATUS        PIC X(2).
               88  CTLTOT-OK                     VALUE "00".

       01  WS-ABORT-INFO.
           05  WS-ABORT-ACTION         PIC X(16).
           05  WS-ABORT-STATUS         PIC X(2).

      * RC 8 when more than this percentage of the input is rejected
       01  WS-REJECT-LIMIT-PCT         PIC 9(3)      COMP-3 VALUE 10.

       01  WS-TOTALS.
           05  WS-READ-COUNT           PIC 9(9)      COMP-3 VALUE 0.
           05  WS-READ-AMOUNT          PIC S9(15)V99 COMP-3 VALUE 0.
           05  WS-VALID-COUNT          PIC 9(9)      COMP-3 VALUE 0.
           05  WS-VALID-AMOUNT         PIC S9(15)V99 COMP-3 VALUE 0.
           05  WS-REJECT-COUNT         PIC 9(9)      COMP-3 VALUE 0.
           05  WS-REJECT-AMOUNT        PIC S9(15)V99 COMP-3 VALUE 0.

      * What the sender says the input holds, saved from TXNCTL
       01  WS-CONTROL.
           05  WS-CONTROL-DATE         PIC X(8).
           05  WS-CONTROL-COUNT        PIC 9(9)      COMP-3.
           05  WS-CONTROL-AMOUNT       PIC S9(15)V99 COMP-3.
           05  WS-CONTROL-HASH         PIC 9(18)     COMP-3.
       01  WS-READ-HASH                PIC 9(18)     COMP-3 VALUE 0.
       01  WS-ACCT-NUMBER              PIC 9(10).
       01  WS-CONTROL-RESULT           PIC X(1)      VALUE "Y".
           88  CONTROL-AGREES                        VALUE "Y".
           88  CONTROL-DIFFERS                       VALUE "N".

      * Amount of the current record, 0 when it is not numeric
       01  WS-TXN-AMOUNT               PIC S9(15)V99 COMP-3 VALUE 0.

       01  WS-EDIT-COUNT               PIC ZZZ,ZZZ,ZZ9.

           COPY VALIDPRM.

       PROCEDURE DIVISION.
       0000-MAIN.
           PERFORM 1000-INIT
           PERFORM 2000-PROCESS UNTIL TXNIN-EOF
           PERFORM 2900-CHECK-CONTROL
           PERFORM 3000-WRITE-TOTALS
           PERFORM 9000-TERM
           GOBACK.

       1000-INIT.
           ACCEPT WS-BUSINESS-DATE FROM COMMAND-LINE
           DISPLAY "TXNVALID: business date " WS-BUSINESS-DATE
           IF WS-BUSINESS-DATE IS NOT NUMERIC
               DISPLAY "TXNVALID: business date must be YYYYMMDD"
               MOVE 12 TO RETURN-CODE
               GOBACK
           END-IF
           MOVE WS-BUSINESS-DATE TO VALID-BUSINESS-DATE

           OPEN INPUT TXNIN-FILE
           IF NOT TXNIN-OK
               MOVE "OPEN TXNIN" TO WS-ABORT-ACTION
               MOVE WS-TXNIN-STATUS TO WS-ABORT-STATUS
               PERFORM 9900-ABORT
           END-IF
           PERFORM 1100-READ-CONTROL
           OPEN INPUT ACCTMAST-FILE
           IF NOT ACCTMAST-OK
               MOVE "OPEN ACCTMAST" TO WS-ABORT-ACTION
               MOVE WS-ACCTMAST-STATUS TO WS-ABORT-STATUS
               PERFORM 9900-ABORT
           END-IF
           MOVE "OPEN TXNVAL" TO WS-ABORT-ACTION
           OPEN OUTPUT TXNVAL-FILE
           PERFORM 8100-CHECK-TXNVAL
      *    This is the first step that writes TXNREJ and CTLTOT, so it
      *    creates them. Later steps add to them with OPEN EXTEND.
           MOVE "OPEN TXNREJ" TO WS-ABORT-ACTION
           OPEN OUTPUT TXNREJ-FILE
           PERFORM 8200-CHECK-TXNREJ
           MOVE "OPEN CTLTOT" TO WS-ABORT-ACTION
           OPEN OUTPUT CTLTOT-FILE
           PERFORM 8300-CHECK-CTLTOT

           PERFORM 8000-READ-TXNIN.

       1100-READ-CONTROL.
      *    Required: a missing file must not switch the check off
           MOVE "OPEN TXNCTL" TO WS-ABORT-ACTION
           OPEN INPUT TXNCTL-FILE
           PERFORM 8400-CHECK-TXNCTL
           MOVE "READ TXNCTL" TO WS-ABORT-ACTION
           READ TXNCTL-FILE
           PERFORM 8400-CHECK-TXNCTL
           IF TCT-REC IS NOT NUMERIC
               DISPLAY "TXNVALID: the control record is damaged"
               MOVE 12 TO RETURN-CODE
               GOBACK
           END-IF
           MOVE TCT-DATE   TO WS-CONTROL-DATE
           MOVE TCT-COUNT  TO WS-CONTROL-COUNT
           MOVE TCT-AMOUNT TO WS-CONTROL-AMOUNT
           MOVE TCT-HASH   TO WS-CONTROL-HASH
           CLOSE TXNCTL-FILE.

       2000-PROCESS.
           IF TXN-AMOUNT IS NUMERIC
               MOVE TXN-AMOUNT TO WS-TXN-AMOUNT
           ELSE
               MOVE 0 TO WS-TXN-AMOUNT
           END-IF
           ADD WS-TXN-AMOUNT TO WS-READ-AMOUNT
           IF TXN-ACCT-ID IS NUMERIC
               MOVE TXN-ACCT-ID TO WS-ACCT-NUMBER
               ADD WS-ACCT-NUMBER TO WS-READ-HASH
           END-IF

           PERFORM 2100-LOOKUP-ACCOUNT
           CALL "VALIDTXN" USING TXN-REC VALID-PARMS
           IF VALID-TXN-ACCEPTED
               PERFORM 2200-WRITE-VALID
           ELSE
               PERFORM 2300-WRITE-REJECT
           END-IF
           PERFORM 8000-READ-TXNIN.

       2100-LOOKUP-ACCOUNT.
      *    Random READ: the key goes into the RECORD KEY field first
           MOVE TXN-ACCT-ID TO ACCT-ID
           READ ACCTMAST-FILE
           EVALUATE TRUE
               WHEN ACCTMAST-OK
                   SET VALID-ACCT-EXISTS TO TRUE
                   MOVE ACCT-STATUS TO VALID-ACCT-STATUS
               WHEN ACCTMAST-NOT-FOUND
                   SET VALID-ACCT-MISSING TO TRUE
                   MOVE SPACE TO VALID-ACCT-STATUS
               WHEN OTHER
                   MOVE "READ ACCTMAST" TO WS-ABORT-ACTION
                   MOVE WS-ACCTMAST-STATUS TO WS-ABORT-STATUS
                   PERFORM 9900-ABORT
           END-EVALUATE.

       2200-WRITE-VALID.
           MOVE "WRITE TXNVAL" TO WS-ABORT-ACTION
           WRITE TXNVAL-REC FROM TXN-REC
           PERFORM 8100-CHECK-TXNVAL
           ADD 1 TO WS-VALID-COUNT
           ADD WS-TXN-AMOUNT TO WS-VALID-AMOUNT.

       2300-WRITE-REJECT.
           MOVE TXN-REC           TO REJ-TXN
           MOVE VALID-REASON-CODE TO REJ-REASON-CODE
           MOVE VALID-REASON-TEXT TO REJ-REASON-TEXT
           MOVE "WRITE TXNREJ" TO WS-ABORT-ACTION
           WRITE REJ-REC
           PERFORM 8200-CHECK-TXNREJ
           ADD 1 TO WS-REJECT-COUNT
           ADD WS-TXN-AMOUNT TO WS-REJECT-AMOUNT.

       2900-CHECK-CONTROL.
           IF WS-CONTROL-DATE NOT = WS-BUSINESS-DATE
               DISPLAY "TXNVALID: CONTROL DATE differs"
               SET CONTROL-DIFFERS TO TRUE
           END-IF
           IF WS-CONTROL-COUNT NOT = WS-READ-COUNT
               DISPLAY "TXNVALID: CONTROL COUNT differs"
               SET CONTROL-DIFFERS TO TRUE
           END-IF
           IF WS-CONTROL-AMOUNT NOT = WS-READ-AMOUNT
               DISPLAY "TXNVALID: CONTROL AMOUNT differs"
               SET CONTROL-DIFFERS TO TRUE
           END-IF
           IF WS-CONTROL-HASH NOT = WS-READ-HASH
               DISPLAY "TXNVALID: CONTROL HASH differs"
               SET CONTROL-DIFFERS TO TRUE
           END-IF.

       3000-WRITE-TOTALS.
           MOVE "READ" TO CTL-TOTAL-NAME
           MOVE WS-READ-COUNT TO CTL-COUNT
           MOVE WS-READ-AMOUNT TO CTL-AMOUNT
           PERFORM 3100-WRITE-CTLTOT
           MOVE "VALID" TO CTL-TOTAL-NAME
           MOVE WS-VALID-COUNT TO CTL-COUNT
           MOVE WS-VALID-AMOUNT TO CTL-AMOUNT
           PERFORM 3100-WRITE-CTLTOT
           MOVE "REJECTED" TO CTL-TOTAL-NAME
           MOVE WS-REJECT-COUNT TO CTL-COUNT
           MOVE WS-REJECT-AMOUNT TO CTL-AMOUNT
           PERFORM 3100-WRITE-CTLTOT.

       3100-WRITE-CTLTOT.
      *    After a WRITE the record area no longer holds the record (on
      *    z/OS it points to the next one in the buffer): fill every
      *    field and display the total before each WRITE
           MOVE "TXNVALID" TO CTL-PROGRAM
           MOVE CTL-COUNT TO WS-EDIT-COUNT
           DISPLAY "TXNVALID: " CTL-TOTAL-NAME WS-EDIT-COUNT
           MOVE "WRITE CTLTOT" TO WS-ABORT-ACTION
           WRITE CTL-REC
           PERFORM 8300-CHECK-CTLTOT.

       8000-READ-TXNIN.
           READ TXNIN-FILE
           EVALUATE TRUE
               WHEN TXNIN-OK
                   ADD 1 TO WS-READ-COUNT
               WHEN TXNIN-EOF
                   CONTINUE
      *        Includes 06 (line too long) and 09 (invalid character):
      *        the file is damaged, so no record in it can be trusted
               WHEN OTHER
                   MOVE WS-READ-COUNT TO WS-EDIT-COUNT
                   DISPLAY "TXNVALID: last good record " WS-EDIT-COUNT
                   MOVE "READ TXNIN" TO WS-ABORT-ACTION
                   MOVE WS-TXNIN-STATUS TO WS-ABORT-STATUS
                   PERFORM 9900-ABORT
           END-EVALUATE.

       8100-CHECK-TXNVAL.
           IF NOT TXNVAL-OK
               MOVE WS-TXNVAL-STATUS TO WS-ABORT-STATUS
               PERFORM 9900-ABORT
           END-IF.

       8200-CHECK-TXNREJ.
           IF NOT TXNREJ-OK
               MOVE WS-TXNREJ-STATUS TO WS-ABORT-STATUS
               PERFORM 9900-ABORT
           END-IF.

       8300-CHECK-CTLTOT.
           IF NOT CTLTOT-OK
               MOVE WS-CTLTOT-STATUS TO WS-ABORT-STATUS
               PERFORM 9900-ABORT
           END-IF.

       8400-CHECK-TXNCTL.
           IF NOT TXNCTL-OK
               MOVE WS-TXNCTL-STATUS TO WS-ABORT-STATUS
               PERFORM 9900-ABORT
           END-IF.

       9000-TERM.
           CLOSE TXNIN-FILE
           CLOSE ACCTMAST-FILE
           MOVE "CLOSE TXNVAL" TO WS-ABORT-ACTION
           CLOSE TXNVAL-FILE
           PERFORM 8100-CHECK-TXNVAL
           MOVE "CLOSE TXNREJ" TO WS-ABORT-ACTION
           CLOSE TXNREJ-FILE
           PERFORM 8200-CHECK-TXNREJ
           MOVE "CLOSE CTLTOT" TO WS-ABORT-ACTION
           CLOSE CTLTOT-FILE
           PERFORM 8300-CHECK-CTLTOT

      *    Cross-multiplied to avoid rounding: rejected / read > limit%
           EVALUATE TRUE
               WHEN CONTROL-DIFFERS
                   DISPLAY "TXNVALID: this is not the file sent"
                   MOVE 8 TO RETURN-CODE
               WHEN WS-READ-COUNT = 0
                   DISPLAY "TXNVALID: no transactions in the input"
                   MOVE 4 TO RETURN-CODE
               WHEN WS-REJECT-COUNT * 100
                    > WS-READ-COUNT * WS-REJECT-LIMIT-PCT
                   DISPLAY "TXNVALID: reject rate is above the limit"
                   MOVE 8 TO RETURN-CODE
               WHEN WS-REJECT-COUNT > 0
                   MOVE 4 TO RETURN-CODE
               WHEN OTHER
                   MOVE 0 TO RETURN-CODE
           END-EVALUATE.

       9900-ABORT.
           DISPLAY "TXNVALID: " WS-ABORT-ACTION
                   " failed, FILE STATUS " WS-ABORT-STATUS
           MOVE 12 TO RETURN-CODE
           GOBACK.
