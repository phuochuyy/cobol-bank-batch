//UNLOAD   JOB (ACCT),'BANK UNLOAD',CLASS=A,MSGCLASS=X,
//             MSGLEVEL=(1,1),NOTIFY=&SYSUID
//*--------------------------------------------------------------------
//* UNLOAD - ACCTDUMP writes the account master as text, in the
//* layout of ACCTIN, to &HLQ..ACCTOUT. Download it to compare the
//* balances with a GnuCOBOL run (docs/zos-notes.md).
//*--------------------------------------------------------------------
// EXPORT SYMLIST=*
// SET HLQ=&SYSUID..BANK
//*
//STEP01   EXEC PGM=IDCAMS
//SYSPRINT DD SYSOUT=*
//SYSIN    DD *,SYMBOLS=JCLONLY
  DELETE &HLQ..ACCTOUT NONVSAM
  SET MAXCC = 0
/*
//STEP02   EXEC PGM=ACCTDUMP
//STEPLIB  DD DSN=&HLQ..LOAD,DISP=SHR
//ACCTMAST DD DSN=&HLQ..ACCTMAST,DISP=SHR
//ACCTOUT  DD DSN=&HLQ..ACCTOUT,DISP=(NEW,CATLG,DELETE),
//             SPACE=(TRK,(1,1)),RECFM=FB,LRECL=77
//SYSOUT   DD SYSOUT=*
