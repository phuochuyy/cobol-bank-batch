note Symptom: 20261231 was closed normally, but the job for 20270101 is refused with RC 8. Is the date wrong?
cob-break src/dayctl.cbl IF WS-BUSINESS-DATE-N NOT = WS-NEXT-DATE
run 20270101 OPEN
note The last record of the history is the closed day 20261231. The day after it is in the next month and year.
cob-show WS-DAY-COUNT WS-LAST-DATE WS-LAST-STATUS WS-NEXT-DATE WS-BUSINESS-DATE
note The dates agree, so that is not the reason. The next check compares the master with the last close.
cob-break src/dayctl.cbl IF WS-MASTER-COUNT NOT = WS-LAST-COUNT
continue
cob-show WS-LAST-COUNT WS-MASTER-COUNT
cob-show WS-LAST-BALANCE WS-MASTER-BALANCE
note No account is missing, but there is 0.50 more than at the close. Which account? Look at each one while it is added up.
delete
cob-break src/dayctl.cbl ADD ACCT-BALANCE TO WS-MASTER-BALANCE
run 20270101 OPEN
cob-show ACCT-ID ACCT-BALANCE
continue
cob-show ACCT-ID ACCT-BALANCE
continue
cob-show ACCT-ID ACCT-BALANCE
note Account 1000000001 has the odd 0.50. The journal of 20261231 in the archive shows what its balance should be.
delete
note The day is not opened: the history must still have 3 records.
cob-break src/dayctl.cbl MOVE 8 TO RETURN-CODE
continue
cob-show WS-DAY-COUNT WS-LAST-DATE WS-LAST-STATUS
continue
print $_exitcode
