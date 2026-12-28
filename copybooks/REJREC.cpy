      *================================================================*
      * REJREC   - Rejected transaction (LINE SEQUENTIAL)
      *            File: TXNREJ                      Length: 97 bytes
      *            Reason codes: see docs/business-rules.md
      *================================================================*
       01  REJ-REC.
           05  REJ-TXN                 PIC X(53).
           05  REJ-REASON-CODE         PIC X(4).
           05  REJ-REASON-TEXT         PIC X(40).
