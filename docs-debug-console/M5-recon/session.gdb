note Symptom: RECON ends with RC 8. Which step lost or added money?
cob-break src/recon.cbl IF WS-LEFT-COUNT = WS-RIGHT-COUNT
run 20261214
note Checks 1 to 3: no transaction was lost between reading and posting
cob-show WS-CHECK-NAME WS-LEFT-AMOUNT WS-RIGHT-AMOUNT
continue
cob-show WS-CHECK-NAME WS-LEFT-AMOUNT WS-RIGHT-AMOUNT
continue
cob-show WS-CHECK-NAME WS-LEFT-AMOUNT WS-RIGHT-AMOUNT
continue
note Check 4: the master was still right when INTCALC read it
cob-show WS-CHECK-NAME WS-LEFT-AMOUNT WS-RIGHT-AMOUNT
continue
note Check 5 fails by 0.10. Check 4 passed, so the master changed after INTCALC read it, and not by recorded interest.
cob-show WS-CHECK-NAME WS-LEFT-AMOUNT WS-RIGHT-AMOUNT AU-OPENING-AMOUNT IC-INTEREST-AMOUNT
note Checks 6 and 7 compare the journal with the totals. They pass: no journal record explains the 0.10 either.
delete
continue
print $_exitcode
