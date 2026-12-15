note Where is VALIDTXN called from?
cob-break src/sub/validtxn.cbl MOVE SPACES TO VALID-REASON-CODE
run 20261214
backtrace 4
delete
note Stop after each CALL, when VALIDTXN has returned its answer.
cob-break src/txnvalid.cbl IF VALID-TXN-ACCEPTED
continue
note Transaction 1: valid, the reason code stays blank
cob-show TXN-REC WS-ACCTMAST-STATUS VALID-ACCT-STATUS VALID-REASON-CODE
continue
note Transaction 2: amount is not numeric
cob-show TXN-REC WS-TXN-AMOUNT VALID-REASON-CODE VALID-REASON-TEXT
continue
note Transaction 3: status 23, the account is not in the master
cob-show TXN-REC WS-ACCTMAST-STATUS VALID-ACCT-STATUS VALID-REASON-CODE
continue
note Transaction 4: the account exists but is frozen
cob-show TXN-REC WS-ACCTMAST-STATUS VALID-ACCT-STATUS VALID-REASON-CODE
continue
note Transaction 5: wrong type, unknown account and old date. Only R001 is reported.
cob-show TXN-REC WS-ACCTMAST-STATUS VALID-REASON-CODE VALID-REASON-TEXT
note Why does the program end with RC 8 and not 4?
cob-break src/txnvalid.cbl WHEN WS-READ-COUNT = 0
continue
cob-show WS-READ-COUNT WS-REJECT-COUNT WS-REJECT-LIMIT-PCT
continue
print $_exitcode
