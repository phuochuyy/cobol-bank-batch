      *================================================================*
      * RECON - STEP60
      * Reconcile control totals across all steps.
      * STATUS: skeleton - not implemented yet (see docs/PLAN.md).
      *================================================================*
       IDENTIFICATION DIVISION.
       PROGRAM-ID. RECON.

       DATA DIVISION.
       WORKING-STORAGE SECTION.
       01  WS-BUSINESS-DATE            PIC X(8).

       PROCEDURE DIVISION.
       0000-MAIN.
           ACCEPT WS-BUSINESS-DATE FROM COMMAND-LINE
           DISPLAY "RECON: not implemented yet (business date "
                   WS-BUSINESS-DATE ")"
           MOVE 0 TO RETURN-CODE
           GOBACK.
