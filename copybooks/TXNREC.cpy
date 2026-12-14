      *================================================================*
      * TXNREC   - Daily transaction record (LINE SEQUENTIAL, display)
      *            Source: data/transactions.txt     Length: 53 bytes
      *================================================================*
       01  TXN-REC.
           05  TXN-ID                  PIC X(12).
           05  TXN-ACCT-ID             PIC X(10).
           05  TXN-TYPE                PIC X(1).
               88  TXN-DEPOSIT                   VALUE "D".
               88  TXN-WITHDRAWAL                VALUE "W".
               88  TXN-FEE                       VALUE "F".
               88  TXN-TYPE-VALID                VALUE "D" "W" "F".
           05  TXN-AMOUNT              PIC 9(11)V99.
           05  TXN-AMOUNT-X REDEFINES TXN-AMOUNT
                                       PIC X(13).
           05  TXN-DATE                PIC 9(8).
           05  TXN-TIME                PIC 9(6).
           05  TXN-CHANNEL             PIC X(3).
