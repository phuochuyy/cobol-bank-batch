note Stop after the new balance is calculated and the rules are applied.
cob-break src/acctupdt.cbl PERFORM 2400-WRITE-JOURNAL
cob-break src/acctupdt.cbl PERFORM 2700-WRITE-REJECT
run 20261214
note Record 2 of the input comes first: TXNSORT put 09:00 before 10:00
cob-show TXN-REC ACCT-BALANCE WS-NEW-BALANCE
continue
note Withdraw 1,200.00 from an account that opened with 1,000.00. The deposit covers it.
cob-show TXN-REC ACCT-BALANCE WS-NEW-BALANCE
continue
note Withdraw 1,000.00 with 300.00 left: R006, and the master keeps 300.00
cob-show TXN-REC ACCT-BALANCE WS-NEW-BALANCE WS-REASON-CODE WS-REASON-TEXT
continue
note A fee is taken even when the balance goes below zero
cob-show TXN-REC ACCT-BALANCE WS-NEW-BALANCE WS-REASON-CODE
continue
note Id ...002 again, on another account: the WRITE to the id file returns status 22
cob-show TXN-REC WS-TXNID-STATUS WS-REASON-CODE WS-REASON-TEXT
note Do the totals agree? 1500.00 opening + 500.00 - 1200.00 - 600.00 = 200.00 closing
cob-break src/acctupdt.cbl CLOSE TXNSRT-FILE
continue
cob-show WS-OPENING-AMOUNT WS-DEPOSIT-AMOUNT WS-WITHDRAW-AMOUNT WS-FEE-AMOUNT WS-REJECT-COUNT
continue
print $_exitcode
