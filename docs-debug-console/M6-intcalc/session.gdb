note Symptom: INTCALC ended with RC 0, but its interest records are not in the journal. Who lost them?
note To reproduce it, the journal is /dev/full: a Linux device on which every write fails with "no space left".
note First suspect: a WRITE that failed without being noticed. Stop right after the check of each WRITE.
cob-break src/intcalc.cbl PERFORM 2300-UPDATE-ACCOUNT
run 20261214
cob-show ACCT-ID WS-INTEREST WS-JOURNAL-STATUS
continue
cob-show ACCT-ID WS-INTEREST WS-JOURNAL-STATUS
continue
cob-show ACCT-ID WS-INTEREST WS-JOURNAL-STATUS
note Three times FILE STATUS 00, although nothing can be stored there. So WRITE only filled a buffer in memory.
note Then the data must go out when the file is closed. Stop there, and at the next write() to the operating system.
cob-break src/intcalc.cbl CLOSE JOURNAL-FILE
continue
catch syscall write
continue
note 3 records of 86 bytes and a line feed = 261 bytes are on their way. Next stop: the return from write().
print $rdx
continue
note The operating system reports error 28, ENOSPC: no space left on device.
print $rax
delete
note Does COBOL hear about it? Stop after the status of the CLOSE has been checked.
cob-break src/intcalc.cbl MOVE "CLOSE CTLTOT" TO
continue
cob-show WS-JOURNAL-STATUS WS-INTEREST-COUNT
note No: 00 again. GnuCOBOL ignores the error, so INTCALC cannot detect it, and RC 0 is all it can report.
note Fix: RECON reads the journal again and compares it with the control totals (checks 6 and 7).
continue
print $_exitcode
