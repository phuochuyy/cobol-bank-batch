note Stop after each record has been validated and written, before it is counted.
cob-break src/acctload.cbl IF NOT RECORD-VALID
run 20261214
note Record 1: valid, written to the master
cob-show ACCTIN-ID ACCTIN-BALANCE ACCT-BALANCE WS-ACCTMAST-STATUS WS-ERROR-TEXT
note Skip record 2 and 3, stop at record 4: the balance contains a letter
continue 3
cob-show ACCTIN-ID ACCTIN-BALANCE WS-ERROR-TEXT WS-LOADED-COUNT
note Record 5: same account as record 1. Valid data, but the WRITE fails.
continue
cob-show ACCTIN-ID WS-ACCTMAST-STATUS WS-ERROR-TEXT WS-LOADED-COUNT
continue
print $_exitcode
