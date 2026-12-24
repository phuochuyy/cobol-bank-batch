-- db/schema.sql: tables of the bank batch, built from the copybooks (docs/db-mapping.md)
-- Drops and recreates every table, so it resets the schema. Runs on Oracle 19c and later: no BOOLEAN columns and
-- no DROP TABLE IF EXISTS (23ai only), the tables to drop are looked up in USER_TABLES instead.
WHENEVER SQLERROR EXIT 12
SET FEEDBACK OFF

BEGIN
  FOR t IN (SELECT table_name FROM user_tables
            WHERE table_name IN ('JOURNAL', 'TXN_REJECT', 'CONTROL_TOTAL', 'BUSINESS_DAY', 'ACCOUNT',
                                 'STG_JOURNAL', 'STG_TXN_REJECT', 'STG_CONTROL_TOTAL', 'STG_BUSINESS_DAY',
                                 'STG_ACCOUNT')) LOOP
    EXECUTE IMMEDIATE 'DROP TABLE ' || t.table_name || ' CASCADE CONSTRAINTS PURGE';
  END LOOP;
END;
/

-- ACCTREC through the ACCTDUMP unload (ACCTIN). The state after the last loaded business day.
-- ACCT-LAST-TXN-DATE is not in the unload, so it is not here either: the journal has the dates.
CREATE TABLE account (
  acct_id      VARCHAR2(10) NOT NULL,
  branch       VARCHAR2(4)  NOT NULL,
  acct_name    VARCHAR2(30) NOT NULL,
  acct_type    CHAR(1)      NOT NULL,
  acct_status  CHAR(1)      NOT NULL,
  balance      NUMBER(15,2) NOT NULL,
  int_rate     NUMBER(7,4)  NOT NULL,
  open_date    DATE         NOT NULL,
  as_of_date   DATE         NOT NULL,
  CONSTRAINT account_pk PRIMARY KEY (acct_id),
  CONSTRAINT account_type_ck CHECK (acct_type IN ('S', 'C')),
  CONSTRAINT account_status_ck CHECK (acct_status IN ('A', 'F', 'C')),
  CONSTRAINT account_rate_ck CHECK (int_rate >= 0)
);

-- DAYREC: the business day history, one row when a day opens (O) and one when it closes (C)
CREATE TABLE business_day (
  day_date       DATE         NOT NULL,
  day_status     CHAR(1)      NOT NULL,
  acct_count     NUMBER(9)    NOT NULL,
  total_balance  NUMBER(17,2) NOT NULL,
  CONSTRAINT business_day_pk PRIMARY KEY (day_date, day_status),
  CONSTRAINT business_day_status_ck CHECK (day_status IN ('O', 'C'))
);

-- JRNREC: every posted movement. The id INTEREST repeats for every account and every day, so the key needs all
-- three columns. LINE_NO keeps the order of the file: the balance chain of an account follows it.
CREATE TABLE journal (
  jrn_date        DATE         NOT NULL,
  txn_id          VARCHAR2(12) NOT NULL,
  acct_id         VARCHAR2(10) NOT NULL,
  line_no         NUMBER(9)    NOT NULL,
  branch          VARCHAR2(4)  NOT NULL,
  txn_type        CHAR(1)      NOT NULL,
  amount          NUMBER(13,2) NOT NULL,
  balance_before  NUMBER(15,2) NOT NULL,
  balance_after   NUMBER(15,2) NOT NULL,
  txn_time        CHAR(6)      NOT NULL,
  CONSTRAINT journal_pk PRIMARY KEY (jrn_date, txn_id, acct_id),
  CONSTRAINT journal_line_uk UNIQUE (jrn_date, line_no),
  CONSTRAINT journal_account_fk FOREIGN KEY (acct_id) REFERENCES account (acct_id),
  CONSTRAINT journal_type_ck CHECK (txn_type IN ('D', 'W', 'F', 'I')),
  CONSTRAINT journal_amount_ck CHECK (amount >= 0)
);
CREATE INDEX journal_account_ix ON journal (acct_id, jrn_date, line_no);

-- REJREC: a rejected transaction exactly as it was received (RAW_TXN) and the fields that could be read from it.
-- The amount, the date or the account may be the reason for the reject, so they may be NULL and have no checks.
CREATE TABLE txn_reject (
  rej_date     DATE         NOT NULL,
  line_no      NUMBER(9)    NOT NULL,
  raw_txn      CHAR(53)     NOT NULL,
  txn_id       VARCHAR2(12),
  acct_id      VARCHAR2(10),
  txn_type     CHAR(1),
  amount       NUMBER(13,2),
  txn_date     DATE,
  txn_time     CHAR(6),
  channel      VARCHAR2(3),
  reason_code  CHAR(4)      NOT NULL,
  reason_text  VARCHAR2(40) NOT NULL,
  CONSTRAINT txn_reject_pk PRIMARY KEY (rej_date, line_no),
  CONSTRAINT txn_reject_reason_ck CHECK (reason_code IN ('R001', 'R002', 'R003', 'R004', 'R005', 'R006', 'R007'))
);

-- CTLREC: the control totals that the steps write for RECON
CREATE TABLE control_total (
  ctl_date    DATE         NOT NULL,
  program     VARCHAR2(8)  NOT NULL,
  total_name  VARCHAR2(16) NOT NULL,
  txn_count   NUMBER(9)    NOT NULL,
  amount      NUMBER(17,2) NOT NULL,
  CONSTRAINT control_total_pk PRIMARY KEY (ctl_date, program, total_name)
);

-- Staging tables: SQL*Loader fills them (TRUNCATE), db/load.sql moves their rows into the tables above in one
-- transaction. No keys and no checks here: the real tables check the rows when they arrive.
CREATE TABLE stg_account (
  acct_id VARCHAR2(10), branch VARCHAR2(4), acct_name VARCHAR2(30), acct_type CHAR(1), acct_status CHAR(1),
  balance NUMBER(15,2), int_rate NUMBER(7,4), open_date DATE
);
CREATE TABLE stg_business_day (
  day_date DATE, day_status CHAR(1), acct_count NUMBER(9), total_balance NUMBER(17,2)
);
CREATE TABLE stg_journal (
  line_no NUMBER(9), txn_id VARCHAR2(12), acct_id VARCHAR2(10), branch VARCHAR2(4), txn_type CHAR(1),
  amount NUMBER(13,2), balance_before NUMBER(15,2), balance_after NUMBER(15,2), jrn_date DATE, txn_time CHAR(6)
);
CREATE TABLE stg_txn_reject (
  line_no NUMBER(9), raw_txn CHAR(53), txn_id VARCHAR2(12), acct_id VARCHAR2(10), txn_type CHAR(1),
  amount NUMBER(13,2), txn_date DATE, txn_time CHAR(6), channel VARCHAR2(3), reason_code CHAR(4),
  reason_text VARCHAR2(40)
);
CREATE TABLE stg_control_total (
  program VARCHAR2(8), total_name VARCHAR2(16), txn_count NUMBER(9), amount NUMBER(17,2)
);
