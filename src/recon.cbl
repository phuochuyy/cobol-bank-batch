      *================================================================*
      * RECON - STEP60
      * Reconcile control totals across all steps.
      *
      * Every step wrote what it read and what it did to CTLTOT. RECON
      * checks that the numbers agree from step to step, and that they
      * explain the balances that are on the master now and the records
      * that are in the journal. The files themselves are read again:
      * GnuCOBOL does not report data that is lost while a file is being
      * closed, for example on a full disk, so FILE STATUS 00 in the
      * step that wrote a file does not prove that it is complete.
      *
      * Input : CTLTOT   (LINE SEQUENTIAL, copybook CTLREC)
      *         ACCTMAST (INDEXED, key ACCT-ID, copybook ACCTREC)
      *         JOURNAL  (LINE SEQUENTIAL, copybook JRNREC)
      *         TXNREJ   (LINE SEQUENTIAL, copybook REJREC)
      *         EODRPT   (print file written by BRRPT)
      * RC    : 0  everything agrees
      *         8  a check failed, a total is missing, unknown, invalid
      *            or present twice, a journal or reject record is
      *            invalid, or the report does not end with its trailer
      *         12 unexpected FILE STATUS
      *================================================================*
       IDENTIFICATION DIVISION.
       PROGRAM-ID. RECON.

       ENVIRONMENT DIVISION.
       INPUT-OUTPUT SECTION.
       FILE-CONTROL.
           SELECT CTLTOT-FILE ASSIGN TO "CTLTOT"
               ORGANIZATION IS LINE SEQUENTIAL
               FILE STATUS IS WS-CTLTOT-STATUS.
           SELECT ACCTMAST-FILE ASSIGN TO "ACCTMAST"
               ORGANIZATION IS INDEXED
               ACCESS MODE IS SEQUENTIAL
               RECORD KEY IS ACCT-ID
               FILE STATUS IS WS-ACCTMAST-STATUS.
           SELECT JOURNAL-FILE ASSIGN TO "JOURNAL"
               ORGANIZATION IS LINE SEQUENTIAL
               FILE STATUS IS WS-JOURNAL-STATUS.
           SELECT TXNREJ-FILE ASSIGN TO "TXNREJ"
               ORGANIZATION IS LINE SEQUENTIAL
               FILE STATUS IS WS-TXNREJ-STATUS.
           SELECT EODRPT-FILE ASSIGN TO "EODRPT"
               ORGANIZATION IS LINE SEQUENTIAL
               FILE STATUS IS WS-EODRPT-STATUS.

       DATA DIVISION.
       FILE SECTION.
       FD  CTLTOT-FILE.
           COPY CTLREC.
       FD  ACCTMAST-FILE.
           COPY ACCTREC.
       FD  JOURNAL-FILE.
           COPY JRNREC.
       FD  TXNREJ-FILE.
           COPY REJREC.
      * 121 bytes: on z/OS the print data set (RECFM=FBA) has the ASA
      * control byte in front of the 120 columns that BRRPT writes
       FD  EODRPT-FILE.
       01  EODRPT-REC                  PIC X(121).

       WORKING-STORAGE SECTION.
       01  WS-BUSINESS-DATE            PIC X(8).

       01  WS-FILE-STATUSES.
           05  WS-CTLTOT-STATUS        PIC X(2).
               88  CTLTOT-OK                     VALUE "00".
               88  CTLTOT-EOF                    VALUE "10".
           05  WS-ACCTMAST-STATUS      PIC X(2).
               88  ACCTMAST-OK                   VALUE "00".
               88  ACCTMAST-EOF                  VALUE "10".
           05  WS-JOURNAL-STATUS       PIC X(2).
               88  JOURNAL-OK                    VALUE "00".
               88  JOURNAL-EOF                   VALUE "10".
           05  WS-TXNREJ-STATUS        PIC X(2).
               88  TXNREJ-OK                     VALUE "00".
               88  TXNREJ-EOF                    VALUE "10".
           05  WS-EODRPT-STATUS        PIC X(2).
               88  EODRPT-OK                     VALUE "00".
               88  EODRPT-EOF                    VALUE "10".

       01  WS-ABORT-INFO.
           05  WS-ABORT-ACTION         PIC X(16).
           05  WS-ABORT-STATUS         PIC X(2).

       01  WS-ERROR-COUNT              PIC 9(5)      COMP-3 VALUE 0.

      * The totals that must be in CTLTOT: program (8), name (16)
       01  WS-TOTAL-KEYS.
           05  FILLER         PIC X(24) VALUE "TXNVALIDREAD".
           05  FILLER         PIC X(24) VALUE "TXNVALIDVALID".
           05  FILLER         PIC X(24) VALUE "TXNVALIDREJECTED".
           05  FILLER         PIC X(24) VALUE "ACCTUPDTOPENING-BALANCE".
           05  FILLER         PIC X(24) VALUE "ACCTUPDTREAD".
           05  FILLER         PIC X(24) VALUE "ACCTUPDTDEPOSITS".
           05  FILLER         PIC X(24) VALUE "ACCTUPDTWITHDRAWALS".
           05  FILLER         PIC X(24) VALUE "ACCTUPDTFEES".
           05  FILLER         PIC X(24) VALUE "ACCTUPDTREJECTED".
           05  FILLER         PIC X(24) VALUE "INTCALC READ".
           05  FILLER         PIC X(24) VALUE "INTCALC INTEREST".
       01  WS-KEY-TABLE REDEFINES WS-TOTAL-KEYS.
           05  WS-KEY-ENTRY            OCCURS 11 TIMES
                                       INDEXED BY KEY-IX.
               10  WS-KEY              PIC X(24).

      * Their values, in the same order. The names are for the checks,
      * the table below is the same storage for loading by number.
       01  WS-TOTAL-VALUES.
           05  TV-READ-COUNT           PIC 9(9)      COMP-3.
           05  TV-READ-AMOUNT          PIC S9(15)V99 COMP-3.
           05  TV-VALID-COUNT          PIC 9(9)      COMP-3.
           05  TV-VALID-AMOUNT         PIC S9(15)V99 COMP-3.
           05  TV-REJECT-COUNT         PIC 9(9)      COMP-3.
           05  TV-REJECT-AMOUNT        PIC S9(15)V99 COMP-3.
           05  AU-OPENING-COUNT        PIC 9(9)      COMP-3.
           05  AU-OPENING-AMOUNT       PIC S9(15)V99 COMP-3.
           05  AU-READ-COUNT           PIC 9(9)      COMP-3.
           05  AU-READ-AMOUNT          PIC S9(15)V99 COMP-3.
           05  AU-DEPOSIT-COUNT        PIC 9(9)      COMP-3.
           05  AU-DEPOSIT-AMOUNT       PIC S9(15)V99 COMP-3.
           05  AU-WITHDRAW-COUNT       PIC 9(9)      COMP-3.
           05  AU-WITHDRAW-AMOUNT      PIC S9(15)V99 COMP-3.
           05  AU-FEE-COUNT            PIC 9(9)      COMP-3.
           05  AU-FEE-AMOUNT           PIC S9(15)V99 COMP-3.
           05  AU-REJECT-COUNT         PIC 9(9)      COMP-3.
           05  AU-REJECT-AMOUNT        PIC S9(15)V99 COMP-3.
           05  IC-READ-COUNT           PIC 9(9)      COMP-3.
           05  IC-READ-AMOUNT          PIC S9(15)V99 COMP-3.
           05  IC-INTEREST-COUNT       PIC 9(9)      COMP-3.
           05  IC-INTEREST-AMOUNT      PIC S9(15)V99 COMP-3.
       01  WS-VALUE-TABLE REDEFINES WS-TOTAL-VALUES.
           05  WS-VALUE-ENTRY          OCCURS 11 TIMES.
               10  WS-VALUE-COUNT      PIC 9(9)      COMP-3.
               10  WS-VALUE-AMOUNT     PIC S9(15)V99 COMP-3.

       01  WS-FOUND-TABLE.
           05  WS-FOUND                PIC 9(3)      COMP-3
                                       OCCURS 11 TIMES.
       01  WS-SUB                      PIC 9(2).

       01  WS-MASTER-TOTALS.
           05  WS-CLOSING-COUNT        PIC 9(9)      COMP-3 VALUE 0.
           05  WS-CLOSING-AMOUNT       PIC S9(15)V99 COMP-3 VALUE 0.

       01  WS-JOURNAL-TOTALS.
           05  JT-POSTED-COUNT         PIC 9(9)      COMP-3 VALUE 0.
           05  JT-POSTED-AMOUNT        PIC S9(15)V99 COMP-3 VALUE 0.
           05  JT-INTEREST-COUNT       PIC 9(9)      COMP-3 VALUE 0.
           05  JT-INTEREST-AMOUNT      PIC S9(15)V99 COMP-3 VALUE 0.

      * The rejects by the step that rejected them: R001 to R005 come
      * from TXNVALID, R006 and R007 from ACCTUPDT
       01  WS-REJECT-TOTALS.
           05  RJ-VALID-COUNT          PIC 9(9)      COMP-3 VALUE 0.
           05  RJ-VALID-AMOUNT         PIC S9(15)V99 COMP-3 VALUE 0.
           05  RJ-POST-COUNT           PIC 9(9)      COMP-3 VALUE 0.
           05  RJ-POST-AMOUNT          PIC S9(15)V99 COMP-3 VALUE 0.
       01  WS-REJECT-AMOUNT            PIC S9(11)V99 COMP-3.
      * The rejected transaction, to read its id and amount
           COPY TXNREC.

      * The report: pages counted, and the trailer of its last line
       01  WS-REPORT-TOTALS.
           05  RT-PAGE-COUNT           PIC 9(9)      COMP-3 VALUE 0.
           05  RT-TRAILER-PAGES        PIC 9(9)      COMP-3 VALUE 0.
           05  RT-TRAILER-SWITCH       PIC X(1)      VALUE "N".
               88  RT-TRAILER-LAST               VALUE "Y".
               88  RT-TRAILER-NOT-LAST           VALUE "N".
       01  WS-HITS                     PIC 9(4)      COMP.
       01  WS-POS                      PIC 9(4)      COMP.

      * One check: both sides as count and amount. The counts are
      * unsigned like their sources: a MOVE between packed fields of
      * the same size may copy the sign nibble F (unsigned) as it is,
      * which is not valid in a signed field (C or D).
       01  WS-CHECK.
           05  WS-CHECK-NAME           PIC X(50).
           05  WS-LEFT-COUNT           PIC 9(9)      COMP-3.
           05  WS-LEFT-AMOUNT          PIC S9(15)V99 COMP-3.
           05  WS-RIGHT-COUNT          PIC 9(9)      COMP-3.
           05  WS-RIGHT-AMOUNT         PIC S9(15)V99 COMP-3.
           05  WS-DIFF-AMOUNT          PIC S9(15)V99 COMP-3.

       01  WS-EDIT-FIELDS.
           05  WS-EDIT-COUNT           PIC ZZZ,ZZZ,ZZ9.
           05  WS-EDIT-AMOUNT          PIC ZZZ,ZZZ,ZZZ,ZZZ,ZZ9.99-.

       PROCEDURE DIVISION.
       0000-MAIN.
           PERFORM 1000-INIT
           PERFORM 2000-LOAD-TOTALS
           PERFORM 2300-CHECK-COMPLETE
           PERFORM 3000-TOTAL-MASTER
           PERFORM 3500-TOTAL-JOURNAL
           PERFORM 3800-TOTAL-REJECTS
           PERFORM 3900-READ-REPORT
      *    With an incomplete set every check would fail: the messages
      *    about the missing totals are more useful on their own
           IF WS-ERROR-COUNT = 0
               PERFORM 4000-RUN-CHECKS
           END-IF
           PERFORM 9000-TERM
           GOBACK.

       1000-INIT.
           ACCEPT WS-BUSINESS-DATE FROM COMMAND-LINE
           DISPLAY "RECON: business date " WS-BUSINESS-DATE
           INITIALIZE WS-TOTAL-VALUES WS-FOUND-TABLE
           MOVE "OPEN CTLTOT" TO WS-ABORT-ACTION
           OPEN INPUT CTLTOT-FILE
           PERFORM 8100-CHECK-CTLTOT
           MOVE "OPEN ACCTMAST" TO WS-ABORT-ACTION
           OPEN INPUT ACCTMAST-FILE
           PERFORM 8200-CHECK-ACCTMAST
           MOVE "OPEN JOURNAL" TO WS-ABORT-ACTION
           OPEN INPUT JOURNAL-FILE
           PERFORM 8300-CHECK-JOURNAL
           MOVE "OPEN TXNREJ" TO WS-ABORT-ACTION
           OPEN INPUT TXNREJ-FILE
           PERFORM 8400-CHECK-TXNREJ
           MOVE "OPEN EODRPT" TO WS-ABORT-ACTION
           OPEN INPUT EODRPT-FILE
           PERFORM 8500-CHECK-EODRPT.

       2000-LOAD-TOTALS.
           PERFORM 2100-READ-CTLTOT
           PERFORM UNTIL CTLTOT-EOF
               PERFORM 2200-STORE-TOTAL
               PERFORM 2100-READ-CTLTOT
           END-PERFORM.

       2100-READ-CTLTOT.
           READ CTLTOT-FILE
           IF NOT CTLTOT-EOF
               MOVE "READ CTLTOT" TO WS-ABORT-ACTION
               PERFORM 8100-CHECK-CTLTOT
           END-IF.

       2200-STORE-TOTAL.
      *    SEARCH walks the table from the current index, so the index
      *    has to be set first. The first 24 bytes of a record are its
      *    key: program and total name.
           SET KEY-IX TO 1
           SEARCH WS-KEY-ENTRY
               AT END
                   DISPLAY "RECON: unknown total " CTL-REC(1:24)
                   ADD 1 TO WS-ERROR-COUNT
               WHEN WS-KEY(KEY-IX) = CTL-REC(1:24)
                   SET WS-SUB TO KEY-IX
                   ADD 1 TO WS-FOUND(WS-SUB)
                   IF CTL-COUNT IS NUMERIC AND CTL-AMOUNT IS NUMERIC
                       MOVE CTL-COUNT  TO WS-VALUE-COUNT(WS-SUB)
                       MOVE CTL-AMOUNT TO WS-VALUE-AMOUNT(WS-SUB)
                   ELSE
                       DISPLAY "RECON: invalid total " CTL-REC(1:24)
                       ADD 1 TO WS-ERROR-COUNT
                   END-IF
           END-SEARCH.

       2300-CHECK-COMPLETE.
      *    Present twice = a step ran twice on the same files
           PERFORM VARYING WS-SUB FROM 1 BY 1 UNTIL WS-SUB > 11
               EVALUATE WS-FOUND(WS-SUB)
                   WHEN 1
                       CONTINUE
                   WHEN 0
                       DISPLAY "RECON: missing total " WS-KEY(WS-SUB)
                       ADD 1 TO WS-ERROR-COUNT
                   WHEN OTHER
                       DISPLAY "RECON: repeated total " WS-KEY(WS-SUB)
                       ADD 1 TO WS-ERROR-COUNT
               END-EVALUATE
           END-PERFORM.

       3000-TOTAL-MASTER.
           PERFORM 3100-READ-ACCTMAST
           PERFORM UNTIL ACCTMAST-EOF
               ADD 1 TO WS-CLOSING-COUNT
               ADD ACCT-BALANCE TO WS-CLOSING-AMOUNT
               PERFORM 3100-READ-ACCTMAST
           END-PERFORM.

       3100-READ-ACCTMAST.
           READ ACCTMAST-FILE NEXT RECORD
           IF NOT ACCTMAST-EOF
               MOVE "READ ACCTMAST" TO WS-ABORT-ACTION
               PERFORM 8200-CHECK-ACCTMAST
           END-IF.

       3500-TOTAL-JOURNAL.
           PERFORM 3600-READ-JOURNAL
           PERFORM UNTIL JOURNAL-EOF
               EVALUATE TRUE
                   WHEN JRN-AMOUNT IS NOT NUMERIC
                       PERFORM 3700-INVALID-JOURNAL
                   WHEN JRN-INTEREST
                       ADD 1 TO JT-INTEREST-COUNT
                       ADD JRN-AMOUNT TO JT-INTEREST-AMOUNT
                   WHEN JRN-DEPOSIT OR JRN-WITHDRAWAL OR JRN-FEE
                       ADD 1 TO JT-POSTED-COUNT
                       ADD JRN-AMOUNT TO JT-POSTED-AMOUNT
                   WHEN OTHER
                       PERFORM 3700-INVALID-JOURNAL
               END-EVALUATE
               PERFORM 3600-READ-JOURNAL
           END-PERFORM.

       3600-READ-JOURNAL.
           READ JOURNAL-FILE
           IF NOT JOURNAL-EOF
               MOVE "READ JOURNAL" TO WS-ABORT-ACTION
               PERFORM 8300-CHECK-JOURNAL
           END-IF.

       3700-INVALID-JOURNAL.
           DISPLAY "RECON: invalid journal record " JRN-TXN-ID
           ADD 1 TO WS-ERROR-COUNT.

      *    The reject file is checked like the journal: TXNVALID and
      *    ACCTUPDT may have lost records on CLOSE without an error
       3800-TOTAL-REJECTS.
           PERFORM 3810-READ-TXNREJ
           PERFORM UNTIL TXNREJ-EOF
               MOVE REJ-TXN TO TXN-REC
      *        A non-numeric amount counts as 0, as in TXNVALID
               IF TXN-AMOUNT IS NUMERIC
                   MOVE TXN-AMOUNT TO WS-REJECT-AMOUNT
               ELSE
                   MOVE 0 TO WS-REJECT-AMOUNT
               END-IF
               EVALUATE REJ-REASON-CODE
                   WHEN "R001" WHEN "R002" WHEN "R003" WHEN "R004"
                   WHEN "R005"
                       ADD 1 TO RJ-VALID-COUNT
                       ADD WS-REJECT-AMOUNT TO RJ-VALID-AMOUNT
                   WHEN "R006" WHEN "R007"
                       ADD 1 TO RJ-POST-COUNT
                       ADD WS-REJECT-AMOUNT TO RJ-POST-AMOUNT
                   WHEN OTHER
                       DISPLAY "RECON: invalid reject record " TXN-ID
                       ADD 1 TO WS-ERROR-COUNT
               END-EVALUATE
               PERFORM 3810-READ-TXNREJ
           END-PERFORM.

       3810-READ-TXNREJ.
           READ TXNREJ-FILE
           IF NOT TXNREJ-EOF
               MOVE "READ TXNREJ" TO WS-ABORT-ACTION
               PERFORM 8400-CHECK-TXNREJ
           END-IF.

      *    The report has no control totals. Records lost on CLOSE are
      *    always its end, so its last line must be the trailer, and the
      *    pages counted here must be the pages that the trailer names.
      *    The text is searched for, not read at a fixed column: on
      *    z/OS a record starts with the ASA byte, and with GnuCOBOL the
      *    first line of a page starts with a form feed.
       3900-READ-REPORT.
           PERFORM 3910-READ-EODRPT
           PERFORM UNTIL EODRPT-EOF
               MOVE 0 TO WS-HITS
               INSPECT EODRPT-REC TALLYING WS-HITS
                   FOR ALL "BANK END-OF-DAY REPORT"
               ADD WS-HITS TO RT-PAGE-COUNT
               IF EODRPT-REC NOT = SPACES
                   PERFORM 3920-CHECK-TRAILER
               END-IF
               PERFORM 3910-READ-EODRPT
           END-PERFORM
           IF RT-TRAILER-NOT-LAST
               DISPLAY "RECON: invalid report, it does not end with "
                       "the END OF REPORT trailer"
               ADD 1 TO WS-ERROR-COUNT
           END-IF.

       3910-READ-EODRPT.
           READ EODRPT-FILE
           IF NOT EODRPT-EOF
               MOVE "READ EODRPT" TO WS-ABORT-ACTION
               PERFORM 8500-CHECK-EODRPT
           END-IF.

      *    Called for every line that is not blank: only the last one
      *    decides
       3920-CHECK-TRAILER.
           MOVE 0 TO WS-POS
           INSPECT EODRPT-REC TALLYING WS-POS
               FOR CHARACTERS BEFORE INITIAL "*** END OF REPORT *** "
           IF WS-POS < LENGTH OF EODRPT-REC
               SET RT-TRAILER-LAST TO TRUE
      *        The page count follows the 22 bytes of the text
               COMPUTE RT-TRAILER-PAGES =
                   FUNCTION NUMVAL(EODRPT-REC(WS-POS + 23:5))
           ELSE
               SET RT-TRAILER-NOT-LAST TO TRUE
           END-IF.

       4000-RUN-CHECKS.
           MOVE "TXNVALID: READ = VALID + REJECTED" TO WS-CHECK-NAME
           MOVE TV-READ-COUNT  TO WS-LEFT-COUNT
           MOVE TV-READ-AMOUNT TO WS-LEFT-AMOUNT
           ADD TV-VALID-COUNT TV-REJECT-COUNT GIVING WS-RIGHT-COUNT
           ADD TV-VALID-AMOUNT TV-REJECT-AMOUNT GIVING WS-RIGHT-AMOUNT
           PERFORM 4900-COMPARE

           MOVE "TXNVALID VALID = ACCTUPDT READ" TO WS-CHECK-NAME
           MOVE TV-VALID-COUNT  TO WS-LEFT-COUNT
           MOVE TV-VALID-AMOUNT TO WS-LEFT-AMOUNT
           MOVE AU-READ-COUNT   TO WS-RIGHT-COUNT
           MOVE AU-READ-AMOUNT  TO WS-RIGHT-AMOUNT
           PERFORM 4900-COMPARE

           MOVE "ACCTUPDT: READ = POSTED + REJECTED" TO WS-CHECK-NAME
           MOVE AU-READ-COUNT  TO WS-LEFT-COUNT
           MOVE AU-READ-AMOUNT TO WS-LEFT-AMOUNT
           ADD AU-DEPOSIT-COUNT AU-WITHDRAW-COUNT AU-FEE-COUNT
               AU-REJECT-COUNT GIVING WS-RIGHT-COUNT
           ADD AU-DEPOSIT-AMOUNT AU-WITHDRAW-AMOUNT AU-FEE-AMOUNT
               AU-REJECT-AMOUNT GIVING WS-RIGHT-AMOUNT
           PERFORM 4900-COMPARE

           MOVE "INTCALC READ = OPENING + DEPOSITS - WITHDR - FEES"
             TO WS-CHECK-NAME
           MOVE IC-READ-COUNT    TO WS-LEFT-COUNT
           MOVE IC-READ-AMOUNT   TO WS-LEFT-AMOUNT
           MOVE AU-OPENING-COUNT TO WS-RIGHT-COUNT
           COMPUTE WS-RIGHT-AMOUNT = AU-OPENING-AMOUNT
               + AU-DEPOSIT-AMOUNT - AU-WITHDRAW-AMOUNT
               - AU-FEE-AMOUNT
           PERFORM 4900-COMPARE

      *    The bank-wide proof, against the master itself. The right
      *    side is the one of the previous check plus the interest.
           MOVE "MASTER = OPENING + ALL MOVEMENTS + INTEREST"
             TO WS-CHECK-NAME
           MOVE WS-CLOSING-COUNT  TO WS-LEFT-COUNT
           MOVE WS-CLOSING-AMOUNT TO WS-LEFT-AMOUNT
           ADD IC-INTEREST-AMOUNT TO WS-RIGHT-AMOUNT
           PERFORM 4900-COMPARE

      *    The journal is the only record of each single movement. One
      *    check per step that writes to it shows which step lost some.
           MOVE "JOURNAL POSTED = DEPOSITS + WITHDR + FEES"
             TO WS-CHECK-NAME
           MOVE JT-POSTED-COUNT  TO WS-LEFT-COUNT
           MOVE JT-POSTED-AMOUNT TO WS-LEFT-AMOUNT
           ADD AU-DEPOSIT-COUNT AU-WITHDRAW-COUNT AU-FEE-COUNT
               GIVING WS-RIGHT-COUNT
           ADD AU-DEPOSIT-AMOUNT AU-WITHDRAW-AMOUNT AU-FEE-AMOUNT
               GIVING WS-RIGHT-AMOUNT
           PERFORM 4900-COMPARE

           MOVE "JOURNAL INTEREST = INTCALC INTEREST" TO WS-CHECK-NAME
           MOVE JT-INTEREST-COUNT  TO WS-LEFT-COUNT
           MOVE JT-INTEREST-AMOUNT TO WS-LEFT-AMOUNT
           MOVE IC-INTEREST-COUNT  TO WS-RIGHT-COUNT
           MOVE IC-INTEREST-AMOUNT TO WS-RIGHT-AMOUNT
           PERFORM 4900-COMPARE

           MOVE "TXNREJ R001-R005 = TXNVALID REJECTED" TO WS-CHECK-NAME
           MOVE RJ-VALID-COUNT  TO WS-LEFT-COUNT
           MOVE RJ-VALID-AMOUNT TO WS-LEFT-AMOUNT
           MOVE TV-REJECT-COUNT  TO WS-RIGHT-COUNT
           MOVE TV-REJECT-AMOUNT TO WS-RIGHT-AMOUNT
           PERFORM 4900-COMPARE

           MOVE "TXNREJ R006-R007 = ACCTUPDT REJECTED" TO WS-CHECK-NAME
           MOVE RJ-POST-COUNT  TO WS-LEFT-COUNT
           MOVE RJ-POST-AMOUNT TO WS-LEFT-AMOUNT
           MOVE AU-REJECT-COUNT  TO WS-RIGHT-COUNT
           MOVE AU-REJECT-AMOUNT TO WS-RIGHT-AMOUNT
           PERFORM 4900-COMPARE

      *    Pages only: the amounts are 0 on both sides
           MOVE "EODRPT PAGES = PAGES IN THE TRAILER" TO WS-CHECK-NAME
           MOVE RT-PAGE-COUNT    TO WS-LEFT-COUNT
           MOVE RT-TRAILER-PAGES TO WS-RIGHT-COUNT
           MOVE 0 TO WS-LEFT-AMOUNT WS-RIGHT-AMOUNT
           PERFORM 4900-COMPARE.

       4900-COMPARE.
           IF WS-LEFT-COUNT = WS-RIGHT-COUNT
              AND WS-LEFT-AMOUNT = WS-RIGHT-AMOUNT
               DISPLAY "RECON: OK       " WS-CHECK-NAME
           ELSE
               ADD 1 TO WS-ERROR-COUNT
               DISPLAY "RECON: MISMATCH " WS-CHECK-NAME
               MOVE WS-LEFT-COUNT   TO WS-EDIT-COUNT
               MOVE WS-LEFT-AMOUNT  TO WS-EDIT-AMOUNT
               DISPLAY "RECON:   left  " WS-EDIT-COUNT
                       " " WS-EDIT-AMOUNT
               MOVE WS-RIGHT-COUNT  TO WS-EDIT-COUNT
               MOVE WS-RIGHT-AMOUNT TO WS-EDIT-AMOUNT
               DISPLAY "RECON:   right " WS-EDIT-COUNT
                       " " WS-EDIT-AMOUNT
               SUBTRACT WS-RIGHT-AMOUNT FROM WS-LEFT-AMOUNT
                   GIVING WS-DIFF-AMOUNT
               MOVE WS-DIFF-AMOUNT  TO WS-EDIT-AMOUNT
               DISPLAY "RECON:   difference         " WS-EDIT-AMOUNT
           END-IF.

       8100-CHECK-CTLTOT.
           IF NOT CTLTOT-OK
               MOVE WS-CTLTOT-STATUS TO WS-ABORT-STATUS
               PERFORM 9900-ABORT
           END-IF.

       8200-CHECK-ACCTMAST.
           IF NOT ACCTMAST-OK
               MOVE WS-ACCTMAST-STATUS TO WS-ABORT-STATUS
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

       8500-CHECK-EODRPT.
           IF NOT EODRPT-OK
               MOVE WS-EODRPT-STATUS TO WS-ABORT-STATUS
               PERFORM 9900-ABORT
           END-IF.

       9000-TERM.
           CLOSE CTLTOT-FILE
           CLOSE ACCTMAST-FILE
           CLOSE JOURNAL-FILE
           CLOSE TXNREJ-FILE
           CLOSE EODRPT-FILE
           MOVE WS-CLOSING-COUNT  TO WS-EDIT-COUNT
           MOVE WS-CLOSING-AMOUNT TO WS-EDIT-AMOUNT
           DISPLAY "RECON: closing balance " WS-EDIT-COUNT
                   " accounts " WS-EDIT-AMOUNT
           IF WS-ERROR-COUNT = 0
               DISPLAY "RECON: all control totals agree"
               MOVE 0 TO RETURN-CODE
           ELSE
               DISPLAY "RECON: OUT OF BALANCE, errors " WS-ERROR-COUNT
               MOVE 8 TO RETURN-CODE
           END-IF.

       9900-ABORT.
           DISPLAY "RECON: " WS-ABORT-ACTION
                   " failed, FILE STATUS " WS-ABORT-STATUS
           MOVE 12 TO RETURN-CODE
           GOBACK.
