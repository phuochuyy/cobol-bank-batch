      *================================================================*
      * VALIDTXN - subprogram, CALLed by TXNVALID
      * Apply reject rules R001-R005 to one transaction.
      *
      * It opens no files and keeps no state: the caller looks up the
      * account and passes the result in, so that project 2 can call the
      * same rules from a REST API.
      *
      * Rules are checked in code order and the first failure is
      * returned. VALID-REASON-CODE is spaces for a valid transaction.
      *================================================================*
       IDENTIFICATION DIVISION.
       PROGRAM-ID. VALIDTXN.

       DATA DIVISION.
      * LINKAGE describes the caller's storage; nothing is allocated
      * here. Parameters are passed by reference, like on z/OS.
       LINKAGE SECTION.
           COPY TXNREC.
           COPY VALIDPRM.

       PROCEDURE DIVISION USING TXN-REC VALID-PARMS.
       0000-MAIN.
           PERFORM 2000-CHECK-RULES
           GOBACK.

      * A paragraph of its own, without the GOBACK, so that the unit
      * tests can PERFORM it
       2000-CHECK-RULES.
           MOVE SPACES TO VALID-REASON-CODE VALID-REASON-TEXT
           EVALUATE TRUE
               WHEN NOT TXN-TYPE-VALID
                   MOVE "R001" TO VALID-REASON-CODE
                   MOVE "INVALID TRANSACTION TYPE" TO VALID-REASON-TEXT
      *        The class test comes first: WHEN conditions are evaluated
      *        in order, so the comparison below only sees real numbers
               WHEN TXN-AMOUNT IS NOT NUMERIC
                   MOVE "R002" TO VALID-REASON-CODE
                   MOVE "AMOUNT NOT NUMERIC" TO VALID-REASON-TEXT
               WHEN TXN-AMOUNT = ZERO
                   MOVE "R002" TO VALID-REASON-CODE
                   MOVE "AMOUNT IS ZERO" TO VALID-REASON-TEXT
               WHEN NOT VALID-ACCT-EXISTS
                   MOVE "R003" TO VALID-REASON-CODE
                   MOVE "ACCOUNT NOT FOUND" TO VALID-REASON-TEXT
               WHEN NOT VALID-ACCT-ACTIVE
                   MOVE "R004" TO VALID-REASON-CODE
                   MOVE "ACCOUNT NOT ACTIVE" TO VALID-REASON-TEXT
               WHEN TXN-DATE NOT = VALID-BUSINESS-DATE
                   MOVE "R005" TO VALID-REASON-CODE
                   MOVE "DATE IS NOT THE BUSINESS DATE"
                     TO VALID-REASON-TEXT
           END-EVALUATE.
