      *================================================================*
      * DAYREC   - Business day control record (LINE SEQUENTIAL)
      *            File: DAYCTL                      Length: 36 bytes
      *            Records are only ever added. The last one is the
      *            current state, the others are the history.
      *================================================================*
       01  DAY-REC.
           05  DAY-DATE                PIC 9(8).
           05  DAY-STATUS              PIC X(1).
               88  DAY-OPENED                    VALUE "O".
               88  DAY-CLOSED                    VALUE "C".
               88  DAY-STATUS-VALID              VALUE "O" "C".
      *    The whole master at that moment: opening balance for O,
      *    closing balance for C
           05  DAY-ACCT-COUNT          PIC 9(9).
           05  DAY-BALANCE             PIC S9(15)V99
                                       SIGN IS LEADING SEPARATE.
