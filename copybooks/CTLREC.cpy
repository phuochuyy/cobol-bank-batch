      *================================================================*
      * CTLREC   - Control total record (LINE SEQUENTIAL, display)
      *            File: CTLTOT                      Length: 51 bytes
      *            One record per total; names: see docs/PLAN.md 3.5
      *================================================================*
       01  CTL-REC.
           05  CTL-PROGRAM             PIC X(8).
           05  CTL-TOTAL-NAME          PIC X(16).
           05  CTL-COUNT               PIC 9(9).
           05  CTL-AMOUNT              PIC S9(15)V99
                                       SIGN IS LEADING SEPARATE.
