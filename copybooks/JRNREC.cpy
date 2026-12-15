      *================================================================*
      * JRNREC   - Journal record (LINE SEQUENTIAL, display)
      *            File: JOURNAL                     Length: 86 bytes
      *            One record per change to an account balance
      *================================================================*
       01  JRN-REC.
           05  JRN-TXN-ID              PIC X(12).
           05  JRN-ACCT-ID             PIC X(10).
           05  JRN-BRANCH              PIC X(4).
      *    Same values as TXN-TYPE, plus I for interest (INTCALC)
           05  JRN-TYPE                PIC X(1).
               88  JRN-DEPOSIT                   VALUE "D".
               88  JRN-WITHDRAWAL                VALUE "W".
               88  JRN-FEE                       VALUE "F".
               88  JRN-INTEREST                  VALUE "I".
      *    Always positive: the type says which way the money moved
           05  JRN-AMOUNT              PIC 9(11)V99.
           05  JRN-BALANCE-BEFORE      PIC S9(13)V99
                                       SIGN IS LEADING SEPARATE.
           05  JRN-BALANCE-AFTER       PIC S9(13)V99
                                       SIGN IS LEADING SEPARATE.
           05  JRN-DATE                PIC 9(8).
           05  JRN-TIME                PIC 9(6).
