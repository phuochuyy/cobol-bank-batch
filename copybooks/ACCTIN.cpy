      *================================================================*
      * ACCTIN   - Account load record (LINE SEQUENTIAL, display only)
      *            Source: data/accounts.txt         Length: 77 bytes
      *================================================================*
       01  ACCTIN-REC.
           05  ACCTIN-ID               PIC X(10).
           05  ACCTIN-BRANCH           PIC X(4).
           05  ACCTIN-NAME             PIC X(30).
           05  ACCTIN-TYPE             PIC X(1).
           05  ACCTIN-STATUS           PIC X(1).
           05  ACCTIN-BALANCE          PIC S9(13)V99
                                       SIGN IS LEADING SEPARATE.
           05  ACCTIN-INT-RATE         PIC 9(3)V9(4).
           05  ACCTIN-OPEN-DATE        PIC 9(8).
