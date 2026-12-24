      *================================================================*
      * ZOSPARM - test driver for the z/OS version of a program
      * z/OS passes the PARM of the EXEC statement to the main program:
      * a halfword length, then the text. This driver does the same
      * with the command line, so that the programs in zos/cobol/ can
      * run under GnuCOBOL. tests/zos/test-zos.sh puts the program name in
      * place of PROGRAM-NAME.
      *================================================================*
       IDENTIFICATION DIVISION.
       PROGRAM-ID. ZOSPARM.

       DATA DIVISION.
       WORKING-STORAGE SECTION.
       01  PARM-AREA.
           05  PARM-LENGTH             PIC S9(4) COMP.
           05  PARM-TEXT               PIC X(100).

       PROCEDURE DIVISION.
       0000-MAIN.
           ACCEPT PARM-TEXT FROM COMMAND-LINE
           IF PARM-TEXT = SPACES
               MOVE 0 TO PARM-LENGTH
           ELSE
               COMPUTE PARM-LENGTH = FUNCTION LENGTH(
                   FUNCTION TRIM(PARM-TEXT TRAILING))
           END-IF
      *    The RETURN-CODE of the program becomes that of the driver
           CALL "PROGRAM-NAME" USING PARM-AREA
           GOBACK.
