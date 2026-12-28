      *================================================================*
      * BRRPT - STEP50
      * Print end-of-day report with branch control breaks.
      *
      * Every branch starts on a new page and lists its accounts with
      * the closing balance, each followed by the day's movements. It
      * ends with the branch totals; the last page has the bank totals
      * and a trailer line with the number of pages.
      *
      * Input : ACCTMAST (INDEXED, key ACCT-ID, copybook ACCTREC)
      *         JOURNAL  (LINE SEQUENTIAL, copybook JRNREC)
      * Output: EODRPT   (print file, 55 lines per page)
      * Work  : SORTWK
      * RC    : 0  ok
      *         12 unexpected FILE STATUS, the SORT failed, or the
      *            journal has an account that is not on the master
      *================================================================*
       IDENTIFICATION DIVISION.
       PROGRAM-ID. BRRPT.

       ENVIRONMENT DIVISION.
       INPUT-OUTPUT SECTION.
       FILE-CONTROL.
           SELECT ACCTMAST-FILE ASSIGN TO "ACCTMAST"
               ORGANIZATION IS INDEXED
               ACCESS MODE IS SEQUENTIAL
               RECORD KEY IS ACCTMAST-KEY
               FILE STATUS IS WS-ACCTMAST-STATUS.
           SELECT JOURNAL-FILE ASSIGN TO "JOURNAL"
               ORGANIZATION IS LINE SEQUENTIAL
               FILE STATUS IS WS-JOURNAL-STATUS.
           SELECT EODRPT-FILE ASSIGN TO "EODRPT"
               ORGANIZATION IS LINE SEQUENTIAL
               FILE STATUS IS WS-EODRPT-STATUS.
           SELECT SORT-FILE ASSIGN TO "SORTWK".

       DATA DIVISION.
       FILE SECTION.
      * The layouts are in WORKING-STORAGE (READ ... INTO): the records
      * are used again after the sort, when these files are at their end
       FD  ACCTMAST-FILE.
       01  ACCTMAST-REC.
           05  ACCTMAST-KEY            PIC X(10).
           05  FILLER                  PIC X(65).
       FD  JOURNAL-FILE.
       01  JOURNAL-REC                 PIC X(86).
       FD  EODRPT-FILE.
       01  EODRPT-REC                  PIC X(120).
      * Accounts and movements are sorted together. SORT-KIND puts each
      * account in front of its own movements.
       SD  SORT-FILE.
       01  SORT-REC.
           05  SORT-BRANCH             PIC X(4).
           05  SORT-ACCT-ID            PIC X(10).
           05  SORT-KIND               PIC X(1).
               88  SORT-IS-ACCOUNT               VALUE "1".
               88  SORT-IS-MOVEMENT              VALUE "2".
           05  SORT-DATA               PIC X(86).

       WORKING-STORAGE SECTION.
           COPY ACCTREC.
           COPY JRNREC.

       01  WS-BUSINESS-DATE            PIC X(8).

       01  WS-FILE-STATUSES.
           05  WS-ACCTMAST-STATUS      PIC X(2).
               88  ACCTMAST-OK                   VALUE "00".
               88  ACCTMAST-EOF                  VALUE "10".
           05  WS-JOURNAL-STATUS       PIC X(2).
               88  JOURNAL-OK                    VALUE "00".
               88  JOURNAL-EOF                   VALUE "10".
           05  WS-EODRPT-STATUS        PIC X(2).
               88  EODRPT-OK                     VALUE "00".

       01  WS-SORT-SWITCH              PIC X(1)      VALUE "N".
           88  SORT-EOF                          VALUE "Y".

       01  WS-ABORT-INFO.
           05  WS-ABORT-ACTION         PIC X(16).
           05  WS-ABORT-STATUS         PIC X(2).

      * Control fields: a change in one of them is a control break
       01  WS-CURRENT-BRANCH           PIC X(4)      VALUE SPACES.
       01  WS-CURRENT-ACCT-ID          PIC X(10)     VALUE SPACES.

       01  WS-PAGE-CONTROL.
           05  WS-PAGE-SIZE            PIC 9(3)      COMP-3 VALUE 55.
           05  WS-PAGE-COUNT           PIC 9(5)      COMP-3 VALUE 0.
           05  WS-LINE-COUNT           PIC 9(3)      COMP-3 VALUE 0.
      *        Lines that must fit on the page together
           05  WS-LINES-NEEDED         PIC 9(3)      COMP-3 VALUE 0.
      *        Lines to move down before printing: 2 = one blank line
           05  WS-ADVANCE              PIC 9(1)      VALUE 1.

      * The same 7 totals for the branch and for the bank:
      *   1 deposits  2 withdrawals  3 fees  4 interest
      *   5 net change  6 closing balance  7 overdrawn accounts
       01  WS-BRANCH-TOTALS.
           05  BRANCH-TOTAL            OCCURS 7 TIMES.
               10  BRANCH-COUNT        PIC 9(9)      COMP-3.
               10  BRANCH-AMOUNT       PIC S9(15)V99 COMP-3.
       01  WS-BANK-TOTALS.
           05  BANK-TOTAL              OCCURS 7 TIMES.
               10  BANK-COUNT          PIC 9(9)      COMP-3.
               10  BANK-AMOUNT         PIC S9(15)V99 COMP-3.
       01  WS-PRINT-TOTALS.
           05  PRINT-TOTAL             OCCURS 7 TIMES.
               10  PRINT-COUNT         PIC 9(9)      COMP-3.
               10  PRINT-AMOUNT        PIC S9(15)V99 COMP-3.
       01  WS-SUB                      PIC 9(1).

      * A table with constant values: FILLERs redefined with OCCURS
       01  WS-LABEL-VALUES.
           05  FILLER                  PIC X(20) VALUE "DEPOSITS".
           05  FILLER                  PIC X(20) VALUE "WITHDRAWALS".
           05  FILLER                  PIC X(20) VALUE "FEES".
           05  FILLER                  PIC X(20) VALUE "INTEREST".
           05  FILLER                  PIC X(20) VALUE "NET CHANGE".
           05  FILLER                  PIC X(20)
                                       VALUE "CLOSING BALANCE".
           05  FILLER                  PIC X(20)
                                       VALUE "OVERDRAWN ACCOUNTS".
       01  WS-LABELS REDEFINES WS-LABEL-VALUES.
           05  WS-LABEL                PIC X(20) OCCURS 7 TIMES.

       01  WS-TYPE-NAME                PIC X(12).
       01  WS-SIGNED-AMOUNT            PIC S9(13)V99 COMP-3.

      *---------------- Print lines (120 columns) ---------------------*
       01  WS-PRINT-LINE               PIC X(120).

       01  HEADING-1.
           05  FILLER                  PIC X(48) VALUE "BRRPT".
           05  FILLER                  PIC X(62)
                                       VALUE "BANK END-OF-DAY REPORT".
           05  FILLER                  PIC X(5)  VALUE "PAGE ".
           05  H1-PAGE                 PIC ZZZZ9.
       01  HEADING-2.
           05  H2-TITLE                PIC X(48).
           05  FILLER                  PIC X(14)
                                       VALUE "BUSINESS DATE ".
           05  H2-DATE                 PIC XXXX/XX/XX.
       01  HEADING-3.
           05  FILLER                  PIC X(12) VALUE "ACCOUNT".
           05  FILLER                  PIC X(32)
                                       VALUE "NAME / TRANSACTION".
           05  FILLER                  PIC X(16) VALUE "TYPE".
           05  FILLER                  PIC X(28)
                                       VALUE "STATUS/AMOUNT".
           05  FILLER                  PIC X(11) VALUE "BALANCE".
           05  FILLER                  PIC X(21) VALUE "NOTE".
       01  HEADING-4                   PIC X(120) VALUE ALL "-".

       01  ACCOUNT-LINE.
           05  AL-ACCT-ID              PIC X(12).
           05  AL-NAME                 PIC X(32).
           05  AL-TYPE                 PIC X(20).
           05  AL-STATUS               PIC X(11).
           05  AL-BALANCE              PIC Z,ZZZ,ZZZ,ZZZ,ZZ9.99-.
           05  FILLER                  PIC X(3).
           05  AL-NOTE                 PIC X(21).

       01  MOVEMENT-LINE.
           05  FILLER                  PIC X(14).
           05  ML-TXN-ID               PIC X(14).
           05  ML-TIME                 PIC X(16).
           05  ML-TYPE                 PIC X(12).
           05  ML-AMOUNT               PIC ZZ,ZZZ,ZZZ,ZZ9.99-.
           05  FILLER                  PIC X(1).
           05  ML-BALANCE              PIC Z,ZZZ,ZZZ,ZZZ,ZZ9.99-.
           05  FILLER                  PIC X(3).
           05  ML-NOTE                 PIC X(21).

       01  TOTAL-TITLE-LINE.
           05  TT-TITLE                PIC X(44).
           05  FILLER                  PIC X(6)  VALUE SPACES.
           05  FILLER                  PIC X(39) VALUE "COUNT".
           05  FILLER                  PIC X(6)  VALUE "AMOUNT".
       01  TOTAL-LINE.
           05  FILLER                  PIC X(14).
           05  TL-LABEL                PIC X(30).
           05  TL-COUNT                PIC ZZZ,ZZZ,ZZ9.
           05  FILLER                  PIC X(18).
           05  TL-AMOUNT               PIC ZZZ,ZZZ,ZZZ,ZZZ,ZZ9.99-.
      * The trailer: the last line of the report. RECON reads the
      * report again and wants this line at its end, with the number of
      * pages that it counts.
       01  END-LINE.
           05  FILLER                  PIC X(22)
                                       VALUE "*** END OF REPORT *** ".
           05  EL-PAGES                PIC ZZZZ9.
           05  FILLER                  PIC X(6)  VALUE " PAGES".

       01  WS-TIME-PARTS.
           05  WS-TIME-HH              PIC X(2).
           05  WS-TIME-MM              PIC X(2).
           05  WS-TIME-SS              PIC X(2).

       PROCEDURE DIVISION.
       0000-MAIN.
           PERFORM 1000-INIT
           SORT SORT-FILE
               ON ASCENDING KEY SORT-BRANCH SORT-ACCT-ID SORT-KIND
      *        Keeps the movements of an account in journal order
               WITH DUPLICATES IN ORDER
               INPUT PROCEDURE IS 2000-LOAD-SORT
               OUTPUT PROCEDURE IS 3000-PRINT-REPORT
           IF SORT-RETURN NOT = 0
               DISPLAY "BRRPT: SORT failed, SORT-RETURN " SORT-RETURN
               MOVE 12 TO RETURN-CODE
               GOBACK
           END-IF
           PERFORM 9000-TERM
           GOBACK.

       1000-INIT.
           ACCEPT WS-BUSINESS-DATE FROM COMMAND-LINE
           DISPLAY "BRRPT: business date " WS-BUSINESS-DATE
           IF WS-BUSINESS-DATE IS NOT NUMERIC
               DISPLAY "BRRPT: business date must be YYYYMMDD"
               MOVE 12 TO RETURN-CODE
               GOBACK
           END-IF
      *    INITIALIZE sets numeric items to zero, also inside a table
           INITIALIZE WS-BRANCH-TOTALS WS-BANK-TOTALS
           MOVE WS-BUSINESS-DATE TO H2-DATE
           INSPECT H2-DATE REPLACING ALL "/" BY "-"

           MOVE "OPEN ACCTMAST" TO WS-ABORT-ACTION
           OPEN INPUT ACCTMAST-FILE
           PERFORM 8100-CHECK-ACCTMAST
           MOVE "OPEN JOURNAL" TO WS-ABORT-ACTION
           OPEN INPUT JOURNAL-FILE
           PERFORM 8200-CHECK-JOURNAL
           MOVE "OPEN EODRPT" TO WS-ABORT-ACTION
           OPEN OUTPUT EODRPT-FILE
           PERFORM 8300-CHECK-EODRPT.

      *---------------- SORT input ------------------------------------*
       2000-LOAD-SORT.
           PERFORM 2100-READ-ACCTMAST
           PERFORM UNTIL ACCTMAST-EOF
               MOVE ACCT-BRANCH TO SORT-BRANCH
               MOVE ACCT-ID     TO SORT-ACCT-ID
               SET SORT-IS-ACCOUNT TO TRUE
               MOVE ACCT-REC    TO SORT-DATA
               RELEASE SORT-REC
               PERFORM 2100-READ-ACCTMAST
           END-PERFORM
           PERFORM 2200-READ-JOURNAL
           PERFORM UNTIL JOURNAL-EOF
               MOVE JRN-BRANCH  TO SORT-BRANCH
               MOVE JRN-ACCT-ID TO SORT-ACCT-ID
               SET SORT-IS-MOVEMENT TO TRUE
               MOVE JRN-REC     TO SORT-DATA
               RELEASE SORT-REC
               PERFORM 2200-READ-JOURNAL
           END-PERFORM.

       2100-READ-ACCTMAST.
           READ ACCTMAST-FILE NEXT RECORD INTO ACCT-REC
           IF NOT ACCTMAST-EOF
               MOVE "READ ACCTMAST" TO WS-ABORT-ACTION
               PERFORM 8100-CHECK-ACCTMAST
           END-IF.

       2200-READ-JOURNAL.
           READ JOURNAL-FILE INTO JRN-REC
           IF NOT JOURNAL-EOF
               MOVE "READ JOURNAL" TO WS-ABORT-ACTION
               PERFORM 8200-CHECK-JOURNAL
           END-IF.

      *---------------- SORT output: the report -----------------------*
       3000-PRINT-REPORT.
           PERFORM 3100-RETURN-SORT
           PERFORM UNTIL SORT-EOF
               IF SORT-BRANCH NOT = WS-CURRENT-BRANCH
                   PERFORM 4000-BRANCH-BREAK
               END-IF
               IF SORT-IS-ACCOUNT
                   PERFORM 5000-PRINT-ACCOUNT
               ELSE
                   PERFORM 6000-PRINT-MOVEMENT
               END-IF
               PERFORM 3100-RETURN-SORT
           END-PERFORM
      *    The last branch has no next record to trigger its break
           IF WS-CURRENT-BRANCH NOT = SPACES
               PERFORM 4100-END-BRANCH
           END-IF
           PERFORM 4200-PRINT-BANK-TOTALS.

       3100-RETURN-SORT.
           RETURN SORT-FILE
               AT END SET SORT-EOF TO TRUE
           END-RETURN.

       4000-BRANCH-BREAK.
           IF WS-CURRENT-BRANCH NOT = SPACES
               PERFORM 4100-END-BRANCH
           END-IF
           MOVE SORT-BRANCH TO WS-CURRENT-BRANCH
           MOVE SPACES TO WS-CURRENT-ACCT-ID H2-TITLE
           STRING "BRANCH " WS-CURRENT-BRANCH DELIMITED BY SIZE
               INTO H2-TITLE
           END-STRING
           PERFORM 7100-NEW-PAGE.

       4100-END-BRANCH.
           PERFORM VARYING WS-SUB FROM 1 BY 1 UNTIL WS-SUB > 7
               ADD BRANCH-COUNT(WS-SUB)  TO BANK-COUNT(WS-SUB)
               ADD BRANCH-AMOUNT(WS-SUB) TO BANK-AMOUNT(WS-SUB)
           END-PERFORM
           MOVE SPACES TO TT-TITLE
           STRING "TOTAL BRANCH " WS-CURRENT-BRANCH DELIMITED BY SIZE
               INTO TT-TITLE
           END-STRING
           MOVE WS-BRANCH-TOTALS TO WS-PRINT-TOTALS
           PERFORM 4300-PRINT-TOTALS
           INITIALIZE WS-BRANCH-TOTALS.

       4200-PRINT-BANK-TOTALS.
           MOVE "ALL BRANCHES" TO H2-TITLE
           MOVE SPACES TO WS-CURRENT-ACCT-ID
           PERFORM 7100-NEW-PAGE
           MOVE "TOTAL BANK" TO TT-TITLE
           MOVE WS-BANK-TOTALS TO WS-PRINT-TOTALS
           PERFORM 4300-PRINT-TOTALS
           PERFORM 4400-PRINT-END.

       4300-PRINT-TOTALS.
      *    1 blank line, the title and 7 totals stay on one page. No
      *    account to continue: the page heading must not repeat one.
           MOVE SPACES TO WS-CURRENT-ACCT-ID
           MOVE 9 TO WS-LINES-NEEDED
           MOVE 2 TO WS-ADVANCE
           MOVE TOTAL-TITLE-LINE TO WS-PRINT-LINE
           PERFORM 7000-PRINT-LINE
           PERFORM VARYING WS-SUB FROM 1 BY 1 UNTIL WS-SUB > 7
               MOVE SPACES TO TOTAL-LINE
               MOVE WS-LABEL(WS-SUB)     TO TL-LABEL
               MOVE PRINT-COUNT(WS-SUB)  TO TL-COUNT
               MOVE PRINT-AMOUNT(WS-SUB) TO TL-AMOUNT
               MOVE TOTAL-LINE TO WS-PRINT-LINE
               PERFORM 7000-PRINT-LINE
           END-PERFORM.

       4400-PRINT-END.
      *    A page break comes first, so that the count includes the page
      *    that the trailer is printed on
           IF WS-LINE-COUNT + 2 > WS-PAGE-SIZE
               PERFORM 7100-NEW-PAGE
           END-IF
           MOVE WS-PAGE-COUNT TO EL-PAGES
           MOVE 2 TO WS-LINES-NEEDED WS-ADVANCE
           MOVE END-LINE TO WS-PRINT-LINE
           PERFORM 7000-PRINT-LINE.

       5000-PRINT-ACCOUNT.
           MOVE SORT-DATA TO ACCT-REC
      *    Set again after the account line is printed: a page break
      *    in front of it must not print it as "CONTINUED"
           MOVE SPACES TO WS-CURRENT-ACCT-ID
           ADD 1 TO BRANCH-COUNT(6)
           ADD ACCT-BALANCE TO BRANCH-AMOUNT(6)

           PERFORM 5100-BUILD-ACCOUNT-LINE
           IF ACCT-BALANCE < 0
               ADD 1 TO BRANCH-COUNT(7)
               ADD ACCT-BALANCE TO BRANCH-AMOUNT(7)
               MOVE "OVERDRAWN" TO AL-NOTE
           END-IF
      *    A blank line, the account, and room for one movement: an
      *    account line is never the last line of a page
           MOVE 3 TO WS-LINES-NEEDED
           MOVE 2 TO WS-ADVANCE
           MOVE ACCOUNT-LINE TO WS-PRINT-LINE
           PERFORM 7000-PRINT-LINE
           MOVE ACCT-ID TO WS-CURRENT-ACCT-ID.

       5100-BUILD-ACCOUNT-LINE.
           MOVE SPACES TO ACCOUNT-LINE
           MOVE ACCT-ID   TO AL-ACCT-ID
           MOVE ACCT-NAME TO AL-NAME
           IF ACCT-SAVINGS
               MOVE "SAVINGS" TO AL-TYPE
           ELSE
               MOVE "CHECKING" TO AL-TYPE
           END-IF
           EVALUATE TRUE
               WHEN ACCT-ACTIVE
                   MOVE "ACTIVE" TO AL-STATUS
               WHEN ACCT-FROZEN
                   MOVE "FROZEN" TO AL-STATUS
               WHEN ACCT-CLOSED
                   MOVE "CLOSED" TO AL-STATUS
           END-EVALUATE
           MOVE ACCT-BALANCE TO AL-BALANCE.

       6000-PRINT-MOVEMENT.
           MOVE SORT-DATA TO JRN-REC
           IF JRN-ACCT-ID NOT = WS-CURRENT-ACCT-ID
               DISPLAY "BRRPT: journal account " JRN-ACCT-ID
                       " is not on the master in branch " JRN-BRANCH
               MOVE 12 TO RETURN-CODE
               GOBACK
           END-IF
           MOVE SPACES TO MOVEMENT-LINE
           IF NOT JRN-INTEREST
               MOVE JRN-TXN-ID TO ML-TXN-ID
               MOVE JRN-TIME TO WS-TIME-PARTS
               STRING WS-TIME-HH ":" WS-TIME-MM ":" WS-TIME-SS
                   DELIMITED BY SIZE INTO ML-TIME
               END-STRING
           END-IF

      *    Money that leaves the account is printed as negative
           EVALUATE TRUE
               WHEN JRN-DEPOSIT
                   MOVE 1 TO WS-SUB
                   MOVE "DEPOSIT" TO WS-TYPE-NAME
                   MOVE JRN-AMOUNT TO WS-SIGNED-AMOUNT
               WHEN JRN-WITHDRAWAL
                   MOVE 2 TO WS-SUB
                   MOVE "WITHDRAWAL" TO WS-TYPE-NAME
                   COMPUTE WS-SIGNED-AMOUNT = 0 - JRN-AMOUNT
               WHEN JRN-FEE
                   MOVE 3 TO WS-SUB
                   MOVE "FEE" TO WS-TYPE-NAME
                   COMPUTE WS-SIGNED-AMOUNT = 0 - JRN-AMOUNT
      *            Only a fee may do this, see business-rules.md
                   IF JRN-BALANCE-AFTER < 0
                       MOVE "OVERDRAWN BY FEE" TO ML-NOTE
                   END-IF
               WHEN JRN-INTEREST
                   MOVE 4 TO WS-SUB
                   MOVE "INTEREST" TO WS-TYPE-NAME
                   MOVE JRN-AMOUNT TO WS-SIGNED-AMOUNT
               WHEN OTHER
                   DISPLAY "BRRPT: unexpected type in " JRN-REC
                   MOVE 12 TO RETURN-CODE
                   GOBACK
           END-EVALUATE
           ADD 1 TO BRANCH-COUNT(WS-SUB) BRANCH-COUNT(5)
           ADD WS-SIGNED-AMOUNT TO BRANCH-AMOUNT(WS-SUB)
                                   BRANCH-AMOUNT(5)

           MOVE WS-TYPE-NAME      TO ML-TYPE
           MOVE WS-SIGNED-AMOUNT  TO ML-AMOUNT
           MOVE JRN-BALANCE-AFTER TO ML-BALANCE
           MOVE 1 TO WS-LINES-NEEDED WS-ADVANCE
           MOVE MOVEMENT-LINE TO WS-PRINT-LINE
           PERFORM 7000-PRINT-LINE.

      *---------------- Printing and page control ---------------------*
       7000-PRINT-LINE.
           IF WS-LINE-COUNT + WS-LINES-NEEDED > WS-PAGE-SIZE
               PERFORM 7100-NEW-PAGE
           END-IF
           MOVE WS-PRINT-LINE TO EODRPT-REC
           PERFORM 7200-WRITE-LINE
           MOVE 1 TO WS-LINES-NEEDED WS-ADVANCE.

       7100-NEW-PAGE.
           MOVE "WRITE EODRPT" TO WS-ABORT-ACTION
           IF WS-PAGE-COUNT > 0
      *        Ends the last line, so that the form feed is on a line
      *        of its own in an editor
               MOVE SPACES TO EODRPT-REC
               WRITE EODRPT-REC AFTER ADVANCING 1 LINE
               PERFORM 8300-CHECK-EODRPT
           END-IF
           ADD 1 TO WS-PAGE-COUNT
           MOVE WS-PAGE-COUNT TO H1-PAGE
      *    ADVANCING PAGE = form feed, channel 1 on a mainframe printer
           WRITE EODRPT-REC FROM HEADING-1 AFTER ADVANCING PAGE
           PERFORM 8300-CHECK-EODRPT
           WRITE EODRPT-REC FROM HEADING-2 AFTER ADVANCING 1 LINE
           PERFORM 8300-CHECK-EODRPT
           WRITE EODRPT-REC FROM HEADING-3 AFTER ADVANCING 2 LINES
           PERFORM 8300-CHECK-EODRPT
           WRITE EODRPT-REC FROM HEADING-4 AFTER ADVANCING 1 LINE
           PERFORM 8300-CHECK-EODRPT
           MOVE 5 TO WS-LINE-COUNT
      *    Page break between the movements of one account
           IF WS-CURRENT-ACCT-ID NOT = SPACES
               PERFORM 5100-BUILD-ACCOUNT-LINE
               MOVE "CONTINUED" TO AL-NOTE
               WRITE EODRPT-REC FROM ACCOUNT-LINE
                   AFTER ADVANCING 1 LINE
               PERFORM 8300-CHECK-EODRPT
               ADD 1 TO WS-LINE-COUNT
           END-IF.

       7200-WRITE-LINE.
           MOVE "WRITE EODRPT" TO WS-ABORT-ACTION
           WRITE EODRPT-REC AFTER ADVANCING WS-ADVANCE LINES
           PERFORM 8300-CHECK-EODRPT
           ADD WS-ADVANCE TO WS-LINE-COUNT.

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

       8300-CHECK-EODRPT.
           IF NOT EODRPT-OK
               MOVE WS-EODRPT-STATUS TO WS-ABORT-STATUS
               PERFORM 9900-ABORT
           END-IF.

       9000-TERM.
           CLOSE ACCTMAST-FILE
           CLOSE JOURNAL-FILE
           MOVE "CLOSE EODRPT" TO WS-ABORT-ACTION
           CLOSE EODRPT-FILE
           PERFORM 8300-CHECK-EODRPT
           DISPLAY "BRRPT: pages printed " H1-PAGE
           MOVE 0 TO RETURN-CODE.

       9900-ABORT.
           DISPLAY "BRRPT: " WS-ABORT-ACTION
                   " failed, FILE STATUS " WS-ABORT-STATUS
           MOVE 12 TO RETURN-CODE
           GOBACK.
