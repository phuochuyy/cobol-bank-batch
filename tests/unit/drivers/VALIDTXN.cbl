      *================================================================*
      * UTDRIVER - runs the unit tests of VALIDTXN
      * VALIDTXN only describes its parameters (LINKAGE SECTION). This
      * program owns the storage, which the test cases then fill in.
      *================================================================*
       IDENTIFICATION DIVISION.
       PROGRAM-ID. UTDRIVER.

       DATA DIVISION.
       WORKING-STORAGE SECTION.
           COPY TXNREC.
           COPY VALIDPRM.

       PROCEDURE DIVISION.
       0000-MAIN.
           CALL "VALIDTXN" USING TXN-REC VALID-PARMS
           GOBACK.
