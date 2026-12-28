//ALLOC    JOB (ACCT),'BANK ALLOC',CLASS=A,MSGCLASS=X,
//             MSGLEVEL=(1,1),NOTIFY=&SYSUID
//*--------------------------------------------------------------------
//* ALLOC - create the data sets of the bank batch. Run it once.
//* All names begin with &HLQ, set below.
//*
//* STEP01: libraries (PDSE) for the source, the copybooks, the JCL,
//*         the load modules and the compiler listings; the two input
//*         files; the backups that EODBATCH takes before STEP30 and
//*         STEP40.
//* STEP02: generation data groups (GDG) that keep the files of each
//*         business date. They replace the archive of run-eod.sh.
//* The VSAM files are made by INITMAST, the files of the day by
//* EODBATCH.
//*--------------------------------------------------------------------
//* EXPORT lets the IDCAMS statements in SYSIN use &HLQ too
// EXPORT SYMLIST=*
// SET HLQ=&SYSUID..BANK
//*
//STEP01   EXEC PGM=IEFBR14
//COBOL    DD DSN=&HLQ..COBOL,DISP=(NEW,CATLG,DELETE),
//             DSNTYPE=LIBRARY,DSORG=PO,SPACE=(TRK,(15,15)),
//             RECFM=FB,LRECL=80
//COPYLIB  DD DSN=&HLQ..COPYLIB,DISP=(NEW,CATLG,DELETE),
//             DSNTYPE=LIBRARY,DSORG=PO,SPACE=(TRK,(5,5)),
//             RECFM=FB,LRECL=80
//JCL      DD DSN=&HLQ..JCL,DISP=(NEW,CATLG,DELETE),
//             DSNTYPE=LIBRARY,DSORG=PO,SPACE=(TRK,(5,5)),
//             RECFM=FB,LRECL=80
//LOAD     DD DSN=&HLQ..LOAD,DISP=(NEW,CATLG,DELETE),
//             DSNTYPE=LIBRARY,DSORG=PO,SPACE=(TRK,(30,30)),
//             RECFM=U,BLKSIZE=32760
//LISTING  DD DSN=&HLQ..LISTING,DISP=(NEW,CATLG,DELETE),
//             DSNTYPE=LIBRARY,DSORG=PO,SPACE=(TRK,(30,30)),
//             RECFM=FBA,LRECL=133
//ACCTIN   DD DSN=&HLQ..ACCTIN,DISP=(NEW,CATLG,DELETE),
//             SPACE=(TRK,(1,1)),RECFM=FB,LRECL=77
//TXNIN    DD DSN=&HLQ..TXNIN,DISP=(NEW,CATLG,DELETE),
//             SPACE=(TRK,(5,5)),RECFM=FB,LRECL=53
//TXNCTL   DD DSN=&HLQ..TXNCTL,DISP=(NEW,CATLG,DELETE),
//             SPACE=(TRK,(1,1)),RECFM=FB,LRECL=52
//B25MAST  DD DSN=&HLQ..BKP25.ACCTMAST,
//             DISP=(NEW,CATLG,DELETE),
//             SPACE=(TRK,(5,5)),RECFM=FB,LRECL=75
//B25REJ   DD DSN=&HLQ..BKP25.TXNREJ,
//             DISP=(NEW,CATLG,DELETE),
//             SPACE=(TRK,(5,5)),RECFM=FB,LRECL=97
//B25CTL   DD DSN=&HLQ..BKP25.CTLTOT,
//             DISP=(NEW,CATLG,DELETE),
//             SPACE=(TRK,(1,1)),RECFM=FB,LRECL=51
//B25JRN   DD DSN=&HLQ..BKP25.JOURNAL,
//             DISP=(NEW,CATLG,DELETE),
//             SPACE=(TRK,(5,5)),RECFM=FB,LRECL=86
//B35MAST  DD DSN=&HLQ..BKP35.ACCTMAST,
//             DISP=(NEW,CATLG,DELETE),
//             SPACE=(TRK,(5,5)),RECFM=FB,LRECL=75
//B35REJ   DD DSN=&HLQ..BKP35.TXNREJ,
//             DISP=(NEW,CATLG,DELETE),
//             SPACE=(TRK,(5,5)),RECFM=FB,LRECL=97
//B35CTL   DD DSN=&HLQ..BKP35.CTLTOT,
//             DISP=(NEW,CATLG,DELETE),
//             SPACE=(TRK,(1,1)),RECFM=FB,LRECL=51
//B35JRN   DD DSN=&HLQ..BKP35.JOURNAL,
//             DISP=(NEW,CATLG,DELETE),
//             SPACE=(TRK,(5,5)),RECFM=FB,LRECL=86
//*
//* A GDG keeps the last 30 generations; SCRATCH deletes the oldest
//STEP02   EXEC PGM=IDCAMS
//SYSPRINT DD SYSOUT=*
//SYSIN    DD *,SYMBOLS=JCLONLY
  DEFINE GDG (NAME(&HLQ..HIST.JOURNAL) LIMIT(30) SCRATCH)
  DEFINE GDG (NAME(&HLQ..HIST.TXNREJ)  LIMIT(30) SCRATCH)
  DEFINE GDG (NAME(&HLQ..HIST.CTLTOT)  LIMIT(30) SCRATCH)
  DEFINE GDG (NAME(&HLQ..HIST.EODRPT)  LIMIT(30) SCRATCH)
/*
