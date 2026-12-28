      *================================================================*
      * TXNCTL   - Control record of the transaction file
      *            (LINE SEQUENTIAL, display)        Length: 52 bytes
      *            One record, written by the sender of TXNIN
      *================================================================*
       01  TCT-REC.
           05  TCT-DATE                PIC 9(8).
           05  TCT-COUNT               PIC 9(9).
           05  TCT-AMOUNT              PIC 9(15)V99.
      *    Hash total: the sum of the account numbers. It means nothing,
      *    but it changes when an account number changes
           05  TCT-HASH                PIC 9(18).
