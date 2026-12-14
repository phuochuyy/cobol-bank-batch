      *================================================================*
      * ACCTLOAD - STEP00
      * Load data/accounts.txt into the indexed account master.
      * STATUS: skeleton - not implemented yet (see docs/PLAN.md).
      *================================================================*
       IDENTIFICATION DIVISION.
       PROGRAM-ID. ACCTLOAD.

       DATA DIVISION.
       WORKING-STORAGE SECTION.
       01  WS-BUSINESS-DATE            PIC X(8).

       PROCEDURE DIVISION.
       0000-MAIN.
           ACCEPT WS-BUSINESS-DATE FROM COMMAND-LINE
           DISPLAY "ACCTLOAD: not implemented yet (business date "
                   WS-BUSINESS-DATE ")"
           MOVE 0 TO RETURN-CODE
           GOBACK.
