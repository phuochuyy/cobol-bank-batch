      *================================================================*
      * ACCTUPDT - STEP30
      * Post sorted transactions to the account master.
      *
      * Input : TXNSRT   (LINE SEQUENTIAL, copybook TXNREC)
      * Update: ACCTMAST (INDEXED, key ACCT-ID, copybook ACCTREC)
      * Output: JOURNAL  (LINE SEQUENTIAL, copybook JRNREC), new file
      *         TXNREJ   (LINE SEQUENTIAL, copybook REJREC), appended
      *         CTLTOT   (LINE SEQUENTIAL, copybook CTLREC), appended
      * Work  : TXNIDWK  (INDEXED, the transaction ids seen so far)
      * RC    : 0  all transactions posted
      *         4  some were rejected (R006, R007)
      *         12 unexpected FILE STATUS, or a balance overflow
      *
      * The master is updated in place: after a failure, rerun from the
      * backup (run-eod.sh --restart STEP30), never on the same master.
      *================================================================*
       IDENTIFICATION DIVISION.
       PROGRAM-ID. ACCTUPDT.

       ENVIRONMENT DIVISION.
       INPUT-OUTPUT SECTION.
       FILE-CONTROL.
           SELECT TXNSRT-FILE ASSIGN TO "TXNSRT"
               ORGANIZATION IS LINE SEQUENTIAL
               FILE STATUS IS WS-TXNSRT-STATUS.
      *    DYNAMIC allows both READ NEXT (to total the balances) and
      *    READ by key (to post)
           SELECT ACCTMAST-FILE ASSIGN TO "ACCTMAST"
               ORGANIZATION IS INDEXED
               ACCESS MODE IS DYNAMIC
               RECORD KEY IS ACCT-ID
               FILE STATUS IS WS-ACCTMAST-STATUS.
           SELECT TXNID-FILE ASSIGN TO "TXNIDWK"
               ORGANIZATION IS INDEXED
               ACCESS MODE IS RANDOM
               RECORD KEY IS TXNID-KEY
               FILE STATUS IS WS-TXNID-STATUS.
           SELECT JOURNAL-FILE ASSIGN TO "JOURNAL"
               ORGANIZATION IS LINE SEQUENTIAL
               FILE STATUS IS WS-JOURNAL-STATUS.
           SELECT TXNREJ-FILE ASSIGN TO "TXNREJ"
               ORGANIZATION IS LINE SEQUENTIAL
               FILE STATUS IS WS-TXNREJ-STATUS.
           SELECT CTLTOT-FILE ASSIGN TO "CTLTOT"
               ORGANIZATION IS LINE SEQUENTIAL
               FILE STATUS IS WS-CTLTOT-STATUS.

       DATA DIVISION.
       FILE SECTION.
       FD  TXNSRT-FILE.
           COPY TXNREC.
       FD  ACCTMAST-FILE.
           COPY ACCTREC.
       FD  TXNID-FILE.
       01  TXNID-REC.
           05  TXNID-KEY               PIC X(12).
       FD  JOURNAL-FILE.
           COPY JRNREC.
       FD  TXNREJ-FILE.
           COPY REJREC.
       FD  CTLTOT-FILE.
           COPY CTLREC.

       WORKING-STORAGE SECTION.
       01  WS-BUSINESS-DATE            PIC X(8).

       01  WS-FILE-STATUSES.
           05  WS-TXNSRT-STATUS        PIC X(2).
               88  TXNSRT-OK                     VALUE "00".
               88  TXNSRT-EOF                    VALUE "10".
           05  WS-ACCTMAST-STATUS      PIC X(2).
               88  ACCTMAST-OK                   VALUE "00".
               88  ACCTMAST-EOF                  VALUE "10".
           05  WS-TXNID-STATUS         PIC X(2).
               88  TXNID-OK                      VALUE "00".
               88  TXNID-DUPLICATE               VALUE "22".
           05  WS-JOURNAL-STATUS       PIC X(2).
               88  JOURNAL-OK                    VALUE "00".
           05  WS-TXNREJ-STATUS        PIC X(2).
               88  TXNREJ-OK                     VALUE "00".
           05  WS-CTLTOT-STATUS        PIC X(2).
               88  CTLTOT-OK                     VALUE "00".

       01  WS-ABORT-INFO.
           05  WS-ABORT-ACTION         PIC X(16).
           05  WS-ABORT-STATUS         PIC X(2).

       01  WS-REJECT-REASON.
           05  WS-REASON-CODE          PIC X(4).
               88  TXN-ACCEPTED                  VALUE SPACES.
           05  WS-REASON-TEXT          PIC X(40).

       01  WS-NEW-BALANCE              PIC S9(13)V99 COMP-3.

       01  WS-TOTALS.
           05  WS-READ-COUNT           PIC 9(9)      COMP-3 VALUE 0.
           05  WS-READ-AMOUNT          PIC S9(15)V99 COMP-3 VALUE 0.
           05  WS-DEPOSIT-COUNT        PIC 9(9)      COMP-3 VALUE 0.
           05  WS-DEPOSIT-AMOUNT       PIC S9(15)V99 COMP-3 VALUE 0.
           05  WS-WITHDRAW-COUNT       PIC 9(9)      COMP-3 VALUE 0.
           05  WS-WITHDRAW-AMOUNT      PIC S9(15)V99 COMP-3 VALUE 0.
           05  WS-FEE-COUNT            PIC 9(9)      COMP-3 VALUE 0.
           05  WS-FEE-AMOUNT           PIC S9(15)V99 COMP-3 VALUE 0.
           05  WS-REJECT-COUNT         PIC 9(9)      COMP-3 VALUE 0.
           05  WS-REJECT-AMOUNT        PIC S9(15)V99 COMP-3 VALUE 0.
           05  WS-OPENING-COUNT        PIC 9(9)      COMP-3 VALUE 0.
           05  WS-OPENING-AMOUNT       PIC S9(15)V99 COMP-3 VALUE 0.

       01  WS-EDIT-COUNT               PIC ZZZ,ZZZ,ZZ9.

       PROCEDURE DIVISION.
       0000-MAIN.
           PERFORM 1000-INIT
           PERFORM 2000-PROCESS UNTIL TXNSRT-EOF
           PERFORM 3000-WRITE-TOTALS
           PERFORM 9000-TERM
           GOBACK.

       1000-INIT.
           ACCEPT WS-BUSINESS-DATE FROM COMMAND-LINE
           DISPLAY "ACCTUPDT: business date " WS-BUSINESS-DATE
           IF WS-BUSINESS-DATE IS NOT NUMERIC
               DISPLAY "ACCTUPDT: business date must be YYYYMMDD"
               MOVE 12 TO RETURN-CODE
               GOBACK
           END-IF

           OPEN INPUT TXNSRT-FILE
           IF NOT TXNSRT-OK
               MOVE "OPEN TXNSRT" TO WS-ABORT-ACTION
               MOVE WS-TXNSRT-STATUS TO WS-ABORT-STATUS
               PERFORM 9900-ABORT
           END-IF
      *    I-O = read and rewrite existing records
           MOVE "OPEN ACCTMAST" TO WS-ABORT-ACTION
           OPEN I-O ACCTMAST-FILE
           PERFORM 8100-CHECK-ACCTMAST
           MOVE "OPEN TXNIDWK" TO WS-ABORT-ACTION
           OPEN OUTPUT TXNID-FILE
           PERFORM 8200-CHECK-TXNID
           MOVE "OPEN JOURNAL" TO WS-ABORT-ACTION
           OPEN OUTPUT JOURNAL-FILE
           PERFORM 8300-CHECK-JOURNAL
      *    EXTEND = append, like DISP=MOD in JCL. TXNVALID created both.
           MOVE "OPEN TXNREJ" TO WS-ABORT-ACTION
           OPEN EXTEND TXNREJ-FILE
           PERFORM 8400-CHECK-TXNREJ
           MOVE "OPEN CTLTOT" TO WS-ABORT-ACTION
           OPEN EXTEND CTLTOT-FILE
           PERFORM 8500-CHECK-CTLTOT

           PERFORM 1100-TOTAL-OPENING-BALANCE
           PERFORM 8000-READ-TXNSRT.

       1100-TOTAL-OPENING-BALANCE.
      *    Must run before the first REWRITE. RECON needs this total to
      *    prove that opening balance + movements = closing balance.
           PERFORM 1110-READ-NEXT-ACCOUNT
           PERFORM UNTIL ACCTMAST-EOF
               ADD 1 TO WS-OPENING-COUNT
               ADD ACCT-BALANCE TO WS-OPENING-AMOUNT
               PERFORM 1110-READ-NEXT-ACCOUNT
           END-PERFORM.

       1110-READ-NEXT-ACCOUNT.
           READ ACCTMAST-FILE NEXT RECORD
           IF NOT ACCTMAST-EOF
               MOVE "READ ACCTMAST" TO WS-ABORT-ACTION
               PERFORM 8100-CHECK-ACCTMAST
           END-IF.

       2000-PROCESS.
           ADD TXN-AMOUNT TO WS-READ-AMOUNT
           MOVE SPACES TO WS-REJECT-REASON
           PERFORM 2100-CHECK-DUPLICATE
           IF TXN-ACCEPTED
               PERFORM 2200-READ-ACCOUNT
               PERFORM 2300-CALCULATE-BALANCE
           END-IF
           IF TXN-ACCEPTED
               PERFORM 2400-WRITE-JOURNAL
               PERFORM 2500-UPDATE-ACCOUNT
               PERFORM 2600-ADD-TO-TOTALS
           ELSE
               PERFORM 2700-WRITE-REJECT
           END-IF
           PERFORM 8000-READ-TXNSRT.

       2100-CHECK-DUPLICATE.
      *    The file is sorted by account, so two records with the same
      *    id can be far apart. Every id goes into an indexed work file;
      *    status 22 means that it is already there.
           MOVE TXN-ID TO TXNID-KEY
           WRITE TXNID-REC
           IF TXNID-DUPLICATE
               MOVE "R007" TO WS-REASON-CODE
               MOVE "DUPLICATE TRANSACTION ID" TO WS-REASON-TEXT
           ELSE
               MOVE "WRITE TXNIDWK" TO WS-ABORT-ACTION
               PERFORM 8200-CHECK-TXNID
           END-IF.

       2200-READ-ACCOUNT.
      *    TXNVALID has checked that the account exists, so "not found"
      *    (23) is a severe error here and not a reject
           MOVE TXN-ACCT-ID TO ACCT-ID
           READ ACCTMAST-FILE
           MOVE "READ ACCTMAST" TO WS-ABORT-ACTION
           PERFORM 8100-CHECK-ACCTMAST.

       2300-CALCULATE-BALANCE.
           EVALUATE TRUE
               WHEN TXN-DEPOSIT
                   ADD TXN-AMOUNT ACCT-BALANCE GIVING WS-NEW-BALANCE
                       ON SIZE ERROR PERFORM 9800-ABORT-OVERFLOW
                   END-ADD
               WHEN TXN-WITHDRAWAL
                   SUBTRACT TXN-AMOUNT FROM ACCT-BALANCE
                       GIVING WS-NEW-BALANCE
                       ON SIZE ERROR PERFORM 9800-ABORT-OVERFLOW
                   END-SUBTRACT
                   IF WS-NEW-BALANCE < 0
                       MOVE "R006" TO WS-REASON-CODE
                       MOVE "INSUFFICIENT FUNDS" TO WS-REASON-TEXT
                   END-IF
      *        A fee is always taken, even below zero (PLAN.md 3.2)
               WHEN TXN-FEE
                   SUBTRACT TXN-AMOUNT FROM ACCT-BALANCE
                       GIVING WS-NEW-BALANCE
                       ON SIZE ERROR PERFORM 9800-ABORT-OVERFLOW
                   END-SUBTRACT
               WHEN OTHER
                   DISPLAY "ACCTUPDT: unexpected type in " TXN-REC
                   MOVE 12 TO RETURN-CODE
                   GOBACK
           END-EVALUATE.

       2400-WRITE-JOURNAL.
           MOVE TXN-ID           TO JRN-TXN-ID
           MOVE ACCT-ID          TO JRN-ACCT-ID
           MOVE ACCT-BRANCH      TO JRN-BRANCH
           MOVE TXN-TYPE         TO JRN-TYPE
           MOVE TXN-AMOUNT       TO JRN-AMOUNT
           MOVE ACCT-BALANCE     TO JRN-BALANCE-BEFORE
           MOVE WS-NEW-BALANCE   TO JRN-BALANCE-AFTER
           MOVE TXN-DATE         TO JRN-DATE
           MOVE TXN-TIME         TO JRN-TIME
           MOVE "WRITE JOURNAL" TO WS-ABORT-ACTION
           WRITE JRN-REC
           PERFORM 8300-CHECK-JOURNAL.

       2500-UPDATE-ACCOUNT.
           MOVE WS-NEW-BALANCE   TO ACCT-BALANCE
           MOVE WS-BUSINESS-DATE TO ACCT-LAST-TXN-DATE
      *    REWRITE replaces the record with the same key
           REWRITE ACCT-REC
           MOVE "REWRITE ACCTMAST" TO WS-ABORT-ACTION
           PERFORM 8100-CHECK-ACCTMAST.

       2600-ADD-TO-TOTALS.
           EVALUATE TRUE
               WHEN TXN-DEPOSIT
                   ADD 1 TO WS-DEPOSIT-COUNT
                   ADD TXN-AMOUNT TO WS-DEPOSIT-AMOUNT
               WHEN TXN-WITHDRAWAL
                   ADD 1 TO WS-WITHDRAW-COUNT
                   ADD TXN-AMOUNT TO WS-WITHDRAW-AMOUNT
               WHEN TXN-FEE
                   ADD 1 TO WS-FEE-COUNT
                   ADD TXN-AMOUNT TO WS-FEE-AMOUNT
           END-EVALUATE.

       2700-WRITE-REJECT.
           MOVE TXN-REC          TO REJ-TXN
           MOVE WS-REASON-CODE   TO REJ-REASON-CODE
           MOVE WS-REASON-TEXT   TO REJ-REASON-TEXT
           MOVE "WRITE TXNREJ" TO WS-ABORT-ACTION
           WRITE REJ-REC
           PERFORM 8400-CHECK-TXNREJ
           ADD 1 TO WS-REJECT-COUNT
           ADD TXN-AMOUNT TO WS-REJECT-AMOUNT.

       3000-WRITE-TOTALS.
           MOVE "OPENING-BALANCE" TO CTL-TOTAL-NAME
           MOVE WS-OPENING-COUNT TO CTL-COUNT
           MOVE WS-OPENING-AMOUNT TO CTL-AMOUNT
           PERFORM 3100-WRITE-CTLTOT
           MOVE "READ" TO CTL-TOTAL-NAME
           MOVE WS-READ-COUNT TO CTL-COUNT
           MOVE WS-READ-AMOUNT TO CTL-AMOUNT
           PERFORM 3100-WRITE-CTLTOT
           MOVE "DEPOSITS" TO CTL-TOTAL-NAME
           MOVE WS-DEPOSIT-COUNT TO CTL-COUNT
           MOVE WS-DEPOSIT-AMOUNT TO CTL-AMOUNT
           PERFORM 3100-WRITE-CTLTOT
           MOVE "WITHDRAWALS" TO CTL-TOTAL-NAME
           MOVE WS-WITHDRAW-COUNT TO CTL-COUNT
           MOVE WS-WITHDRAW-AMOUNT TO CTL-AMOUNT
           PERFORM 3100-WRITE-CTLTOT
           MOVE "FEES" TO CTL-TOTAL-NAME
           MOVE WS-FEE-COUNT TO CTL-COUNT
           MOVE WS-FEE-AMOUNT TO CTL-AMOUNT
           PERFORM 3100-WRITE-CTLTOT
           MOVE "REJECTED" TO CTL-TOTAL-NAME
           MOVE WS-REJECT-COUNT TO CTL-COUNT
           MOVE WS-REJECT-AMOUNT TO CTL-AMOUNT
           PERFORM 3100-WRITE-CTLTOT.

       3100-WRITE-CTLTOT.
      *    After a WRITE the record area no longer holds the record (on
      *    z/OS it points to the next one in the buffer): fill every
      *    field and display the total before each WRITE
           MOVE "ACCTUPDT" TO CTL-PROGRAM
           MOVE CTL-COUNT TO WS-EDIT-COUNT
           DISPLAY "ACCTUPDT: " CTL-TOTAL-NAME WS-EDIT-COUNT
           MOVE "WRITE CTLTOT" TO WS-ABORT-ACTION
           WRITE CTL-REC
           PERFORM 8500-CHECK-CTLTOT.

       8000-READ-TXNSRT.
           READ TXNSRT-FILE
           EVALUATE TRUE
               WHEN TXNSRT-OK
                   ADD 1 TO WS-READ-COUNT
               WHEN TXNSRT-EOF
                   CONTINUE
               WHEN OTHER
                   MOVE "READ TXNSRT" TO WS-ABORT-ACTION
                   MOVE WS-TXNSRT-STATUS TO WS-ABORT-STATUS
                   PERFORM 9900-ABORT
           END-EVALUATE.

       8100-CHECK-ACCTMAST.
           IF NOT ACCTMAST-OK
               MOVE WS-ACCTMAST-STATUS TO WS-ABORT-STATUS
               PERFORM 9900-ABORT
           END-IF.

       8200-CHECK-TXNID.
           IF NOT TXNID-OK
               MOVE WS-TXNID-STATUS TO WS-ABORT-STATUS
               PERFORM 9900-ABORT
           END-IF.

       8300-CHECK-JOURNAL.
           IF NOT JOURNAL-OK
               MOVE WS-JOURNAL-STATUS TO WS-ABORT-STATUS
               PERFORM 9900-ABORT
           END-IF.

       8400-CHECK-TXNREJ.
           IF NOT TXNREJ-OK
               MOVE WS-TXNREJ-STATUS TO WS-ABORT-STATUS
               PERFORM 9900-ABORT
           END-IF.

       8500-CHECK-CTLTOT.
           IF NOT CTLTOT-OK
               MOVE WS-CTLTOT-STATUS TO WS-ABORT-STATUS
               PERFORM 9900-ABORT
           END-IF.

       9000-TERM.
           CLOSE TXNSRT-FILE
           CLOSE TXNID-FILE
           MOVE "CLOSE ACCTMAST" TO WS-ABORT-ACTION
           CLOSE ACCTMAST-FILE
           PERFORM 8100-CHECK-ACCTMAST
           MOVE "CLOSE JOURNAL" TO WS-ABORT-ACTION
           CLOSE JOURNAL-FILE
           PERFORM 8300-CHECK-JOURNAL
           MOVE "CLOSE TXNREJ" TO WS-ABORT-ACTION
           CLOSE TXNREJ-FILE
           PERFORM 8400-CHECK-TXNREJ
           MOVE "CLOSE CTLTOT" TO WS-ABORT-ACTION
           CLOSE CTLTOT-FILE
           PERFORM 8500-CHECK-CTLTOT
           IF WS-REJECT-COUNT > 0
               MOVE 4 TO RETURN-CODE
           ELSE
               MOVE 0 TO RETURN-CODE
           END-IF.

       9800-ABORT-OVERFLOW.
      *    Without ON SIZE ERROR the high-order digits would be lost
           DISPLAY "ACCTUPDT: balance overflow, account " ACCT-ID
                   " transaction " TXN-ID
           MOVE 12 TO RETURN-CODE
           GOBACK.

       9900-ABORT.
           DISPLAY "ACCTUPDT: " WS-ABORT-ACTION
                   " failed, FILE STATUS " WS-ABORT-STATUS
           MOVE 12 TO RETURN-CODE
           GOBACK.
