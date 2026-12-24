note Stop where the interest is known, before the account is changed.
cob-break src/intcalc.cbl IF WS-INTEREST > 0
run 20261214
note 1,000,000.00 at 3.5%: exact interest 95.8904..., an ordinary rounding
note DIVIDE cut the quotient at 95.89. The rest of the product, 15 of 365 (one cent), is less than half: no round up.
cob-show ACCT-ID ACCT-BALANCE ACCT-INT-RATE WS-PRODUCT WS-REMAINDER WS-INTEREST WS-NEW-BALANCE
continue
note 150.00 at 3.65%: exactly 0.015, a tie. The even neighbour is 0.02.
note The quotient was 0.01 with a rest of exactly 182.5, half a cent. 1 cent is odd, so it was rounded up.
cob-show ACCT-ID ACCT-BALANCE ACCT-INT-RATE WS-REMAINDER WS-ODD-CENT WS-INTEREST
continue
note 250.00 at 3.65%: exactly 0.025, a tie again. Now the even neighbour is also 0.02, not 0.03.
note The quotient 0.02 is already even (ODD-CENT 0), so the half is dropped.
cob-show ACCT-ID ACCT-BALANCE ACCT-INT-RATE WS-REMAINDER WS-ODD-CENT WS-INTEREST
note Why do accounts 4 and 5 never reach that line? Stop at the start of 2000-PROCESS too.
cob-break src/intcalc.cbl ADD ACCT-BALANCE TO WS-READ-AMOUNT
continue
note Account 4 is frozen (F)
cob-show ACCT-ID ACCT-TYPE ACCT-STATUS WS-INTEREST-COUNT
continue
note Account 5 is a checking account (C). The count is still 3: account 4 was skipped.
cob-show ACCT-ID ACCT-TYPE ACCT-STATUS WS-INTEREST-COUNT
note 95.89 + 0.02 + 0.02 = 95.93 paid to 3 of 5 accounts
cob-break src/intcalc.cbl CLOSE ACCTMAST-FILE
continue
cob-show WS-READ-COUNT WS-INTEREST-COUNT WS-INTEREST-AMOUNT
continue
print $_exitcode
