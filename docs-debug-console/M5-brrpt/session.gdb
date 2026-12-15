note A control break is a change of branch between two sorted records.
cob-break src/brrpt.cbl PERFORM 4000-BRANCH-BREAK
run 20261214
note First record: no branch to finish yet. DN01 comes first because of the sort, not the account id.
cob-show WS-CURRENT-BRANCH SORT-BRANCH SORT-ACCT-ID
continue
note DN01 is finished: its totals are printed before HN01 starts
cob-show WS-CURRENT-BRANCH SORT-BRANCH SORT-ACCT-ID
note Who ends the last branch? No record follows it, so it is done after the loop.
cob-break src/brrpt.cbl IF WS-CURRENT-BRANCH NOT = SPACES
cob-break src/brrpt.cbl PERFORM 4200-PRINT-BANK-TOTALS
continue
cob-show WS-CURRENT-BRANCH WS-SORT-SWITCH
continue
note One page per branch so far. The bank totals get a page of their own.
cob-show WS-PAGE-COUNT
continue
print $_exitcode
