//RESTORE  JOB (ACCT),'BANK RESTORE',CLASS=A,MSGCLASS=X,
//             MSGLEVEL=(1,1),NOTIFY=&SYSUID
//*--------------------------------------------------------------------
//* RESTORE - put back the files that STEP30 and STEP40 of EODBATCH
//* change, before a restart at one of these steps:
//*   restart at STEP30: BKP=BKP25 (taken by STEP25)
//*   restart at STEP40: BKP=BKP35 (taken by STEP35)
//* Use only the backup of the business date that failed: the backup
//* of another day would undo that day.
//* REUSE empties the master before the copy (the cluster has REUSE).
//*--------------------------------------------------------------------
// SET HLQ=&SYSUID..BANK
// SET BKP=BKP25
//*
//STEP01   EXEC PGM=IDCAMS
//SYSPRINT DD SYSOUT=*
//BMAST    DD DSN=&HLQ..&BKP..ACCTMAST,DISP=SHR
//BREJ     DD DSN=&HLQ..&BKP..TXNREJ,DISP=SHR
//BCTL     DD DSN=&HLQ..&BKP..CTLTOT,DISP=SHR
//BJRN     DD DSN=&HLQ..&BKP..JOURNAL,DISP=SHR
//MAST     DD DSN=&HLQ..ACCTMAST,DISP=OLD
//REJ      DD DSN=&HLQ..EOD.TXNREJ,DISP=OLD
//CTL      DD DSN=&HLQ..EOD.CTLTOT,DISP=OLD
//JRN      DD DSN=&HLQ..EOD.JOURNAL,DISP=OLD
//SYSIN    DD *
  REPRO INFILE(BMAST) OUTFILE(MAST) REUSE
  REPRO INFILE(BREJ)  OUTFILE(REJ)
  REPRO INFILE(BCTL)  OUTFILE(CTL)
  REPRO INFILE(BJRN)  OUTFILE(JRN)
/*
