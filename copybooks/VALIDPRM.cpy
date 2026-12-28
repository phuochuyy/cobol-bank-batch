      *================================================================*
      * VALIDPRM - Parameters of the VALIDTXN subprogram
      *                                              Length: 54 bytes
      *            Shared contract with cobol-bank-modernization:
      *            change it only together with docs/business-rules.md.
      *================================================================*
       01  VALID-PARMS.
      *    Input, set by the caller
           05  VALID-BUSINESS-DATE     PIC X(8).
           05  VALID-ACCT-FOUND        PIC X(1).
               88  VALID-ACCT-EXISTS             VALUE "Y".
               88  VALID-ACCT-MISSING            VALUE "N".
      *    Same values as ACCT-STATUS; ignored for a missing account
           05  VALID-ACCT-STATUS       PIC X(1).
               88  VALID-ACCT-ACTIVE             VALUE "A".
      *    Output: spaces = valid, otherwise the first rule that failed
           05  VALID-REASON-CODE       PIC X(4).
               88  VALID-TXN-ACCEPTED            VALUE SPACES.
           05  VALID-REASON-TEXT       PIC X(40).
