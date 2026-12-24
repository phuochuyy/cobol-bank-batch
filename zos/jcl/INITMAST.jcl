//INITMAST JOB (ACCT),'BANK INITMAST',CLASS=A,MSGCLASS=X,
//             MSGLEVEL=(1,1),NOTIFY=&SYSUID
//*--------------------------------------------------------------------
//* INITMAST - load the account master once, before the first
//* EODBATCH: the z/OS form of scripts/init-master.sh ODATE --force.
//* ODATE is the day the balances in &HLQ..ACCTIN belong to; the first
//* business date of EODBATCH is the day after.
//*
//* WARNING: STEP01 deletes the master and the day history. Run this
//* job again only to start over from &HLQ..ACCTIN.
//*
//* STEP01: define the VSAM KSDS (key-sequenced data sets), the z/OS
//*         form of the indexed files. REUSE lets OPEN OUTPUT and
//*         REPRO ... REUSE empty them again.
//* STEP02: ACCTLOAD fills the master.
//* STEP03: DAYCTL INIT writes the first line of the day history.
//*--------------------------------------------------------------------
// EXPORT SYMLIST=*
// SET HLQ=&SYSUID..BANK
// SET ODATE=20261213
//*
//* SET MAXCC=0: a data set that does not exist yet is not an error
//STEP01   EXEC PGM=IDCAMS
//SYSPRINT DD SYSOUT=*
//SYSIN    DD *,SYMBOLS=JCLONLY
  DELETE &HLQ..ACCTMAST CLUSTER PURGE
  DELETE &HLQ..TXNIDWK  CLUSTER PURGE
  DELETE &HLQ..DAYCTL   NONVSAM
  SET MAXCC = 0
  /* Account master: key ACCT-ID, bytes 1-10 (offset 0) */
  DEFINE CLUSTER (NAME(&HLQ..ACCTMAST) INDEXED REUSE -
         KEYS(10 0) RECORDSIZE(75 75) TRACKS(5 5) -
         FREESPACE(10 10) SHAREOPTIONS(2 3))       -
         DATA  (NAME(&HLQ..ACCTMAST.DATA))         -
         INDEX (NAME(&HLQ..ACCTMAST.INDEX))
  /* Transaction ids seen by ACCTUPDT, emptied by every run */
  DEFINE CLUSTER (NAME(&HLQ..TXNIDWK) INDEXED REUSE  -
         KEYS(12 0) RECORDSIZE(12 12) TRACKS(5 5)  -
         SHAREOPTIONS(2 3))                        -
         DATA  (NAME(&HLQ..TXNIDWK.DATA))          -
         INDEX (NAME(&HLQ..TXNIDWK.INDEX))
/*
//*
//STEP02   EXEC PGM=ACCTLOAD,PARM='&ODATE',COND=(4,LT)
//STEPLIB  DD DSN=&HLQ..LOAD,DISP=SHR
//ACCTIN   DD DSN=&HLQ..ACCTIN,DISP=SHR
//ACCTMAST DD DSN=&HLQ..ACCTMAST,DISP=OLD
//SYSOUT   DD SYSOUT=*
//*
//STEP03   EXEC PGM=DAYCTL,PARM='&ODATE INIT',COND=(4,LT)
//STEPLIB  DD DSN=&HLQ..LOAD,DISP=SHR
//ACCTMAST DD DSN=&HLQ..ACCTMAST,DISP=SHR
//DAYCTL   DD DSN=&HLQ..DAYCTL,DISP=(NEW,CATLG,DELETE),
//             SPACE=(TRK,(1,1)),RECFM=FB,LRECL=36
//SYSOUT   DD SYSOUT=*
