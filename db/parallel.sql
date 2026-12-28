-- db/parallel.sql: tables of the parallel run (docs/embedded-sql.md). SQLPOST posts the business day into them, then
-- db/compare.sql compares them with what ACCTUPDT wrote to the files. Drops and recreates them. They are apart from
-- the tables of db/schema.sql, which hold what the batch delivered.
WHENEVER SQLERROR EXIT 12
SET FEEDBACK OFF

BEGIN
  FOR t IN (SELECT table_name FROM user_tables
            WHERE table_name IN ('PAR_ACCOUNT', 'PAR_JOURNAL', 'PAR_REJECT', 'PAR_TXNID', 'PAR_CHECKPOINT')) LOOP
    EXECUTE IMMEDIATE 'DROP TABLE ' || t.table_name || ' CASCADE CONSTRAINTS PURGE';
  END LOOP;
END;
/

-- The accounts of the day that is being posted. db/seed.sql fills it with the balances before the posting.
CREATE TABLE par_account (
  acct_id      VARCHAR2(10) NOT NULL,
  branch       VARCHAR2(4)  NOT NULL,
  acct_name    VARCHAR2(30) NOT NULL,
  acct_type    CHAR(1)      NOT NULL,
  acct_status  CHAR(1)      NOT NULL,
  balance      NUMBER(15,2) NOT NULL,
  int_rate     NUMBER(7,4)  NOT NULL,
  open_date    DATE         NOT NULL,
  CONSTRAINT par_account_pk PRIMARY KEY (acct_id)
);

-- One row per day. SQLPOST updates it in the same transaction as the postings that it counts.
CREATE TABLE par_checkpoint (
  post_date        DATE         NOT NULL,
  day_status       CHAR(1)      NOT NULL,  -- R running (or interrupted), D done
  records_done     NUMBER(9)    NOT NULL,  -- records of TXNSRT that are committed
  records_amount   NUMBER(17,2) NOT NULL,  -- and their amount: with the last id, it recognizes the file
  last_txn_id      VARCHAR2(12),
  journal_rows     NUMBER(9)    NOT NULL,
  reject_rows      NUMBER(9)    NOT NULL,
  opening_count    NUMBER(9)    NOT NULL,
  opening_balance  NUMBER(17,2) NOT NULL,
  CONSTRAINT par_checkpoint_pk PRIMARY KEY (post_date),
  CONSTRAINT par_checkpoint_status_ck CHECK (day_status IN ('R', 'D'))
);

-- The ids used on a day. The primary key finds the duplicates (R007).
CREATE TABLE par_txnid (
  post_date  DATE         NOT NULL,
  txn_id     VARCHAR2(12) NOT NULL,
  CONSTRAINT par_txnid_pk PRIMARY KEY (post_date, txn_id)
);

CREATE TABLE par_journal (
  post_date       DATE         NOT NULL,
  line_no         NUMBER(9)    NOT NULL,
  txn_id          VARCHAR2(12) NOT NULL,
  acct_id         VARCHAR2(10) NOT NULL,
  branch          VARCHAR2(4)  NOT NULL,
  txn_type        CHAR(1)      NOT NULL,
  amount          NUMBER(13,2) NOT NULL,
  balance_before  NUMBER(15,2) NOT NULL,
  balance_after   NUMBER(15,2) NOT NULL,
  txn_time        CHAR(6)      NOT NULL,
  CONSTRAINT par_journal_pk PRIMARY KEY (post_date, line_no),
  CONSTRAINT par_journal_type_ck CHECK (txn_type IN ('D', 'W', 'F'))
);

CREATE TABLE par_reject (
  post_date    DATE         NOT NULL,
  line_no      NUMBER(9)    NOT NULL,
  raw_txn      CHAR(53)     NOT NULL,
  amount       NUMBER(13,2) NOT NULL,
  reason_code  CHAR(4)      NOT NULL,
  reason_text  VARCHAR2(40) NOT NULL,
  CONSTRAINT par_reject_pk PRIMARY KEY (post_date, line_no),
  CONSTRAINT par_reject_reason_ck CHECK (reason_code IN ('R006', 'R007'))
);
