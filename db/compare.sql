-- db/compare.sql BUSINESS_DATE: compare the postings of SQLPOST (PAR_ tables) with those of ACCTUPDT. The staging
-- tables hold the files as they were right after STEP30. Every row is compared in both directions, and the control
-- totals of ACCTUPDT are calculated again from the rows. A difference ends SQL*Plus with RC 8. Changes no data.
WHENEVER SQLERROR EXIT 8 ROLLBACK
WHENEVER OSERROR EXIT 12 ROLLBACK
SET SERVEROUTPUT ON FEEDBACK OFF VERIFY OFF TAB OFF LINESIZE 200

DECLARE
  d CONSTANT DATE := TO_DATE('&1', 'FXYYYYMMDD');
  failed PLS_INTEGER := 0;
  cp par_checkpoint%ROWTYPE;
  a NUMBER;
  b NUMBER;

  -- check: the two values must be equal; a missing value (NULL) is a mismatch too
  PROCEDURE check_eq(name VARCHAR2, actual NUMBER, wanted NUMBER) IS
  BEGIN
    IF actual = wanted THEN
      dbms_output.put_line('COMPARE: OK       ' || name);
    ELSE
      dbms_output.put_line('COMPARE: MISMATCH ' || name || ': ' || NVL(TO_CHAR(actual), 'none') || ' <> '
                           || NVL(TO_CHAR(wanted), 'none'));
      failed := failed + 1;
    END IF;
  END;

  -- the count and the amount of a control total of ACCTUPDT
  PROCEDURE check_total(total VARCHAR2, cnt NUMBER, amt NUMBER) IS
    c NUMBER;
    m NUMBER;
  BEGIN
    SELECT MAX(txn_count), MAX(amount) INTO c, m FROM stg_control_total
    WHERE program = 'ACCTUPDT' AND total_name = total;
    check_eq(total || ' COUNT', cnt, c);
    check_eq(total || ' AMOUNT', amt, m);
  END;
BEGIN
  SELECT MAX(day_status) INTO cp.day_status FROM par_checkpoint WHERE post_date = d;
  IF cp.day_status IS NULL OR cp.day_status <> 'D' THEN
    raise_application_error(-20001, 'SQLPOST has not finished &1');
  END IF;
  SELECT * INTO cp FROM par_checkpoint WHERE post_date = d;

  -- 1. The rows, both ways: a row that is missing, extra or different shows up in at least one of them
  SELECT COUNT(*) INTO a FROM (
    SELECT acct_id, branch, acct_name, acct_type, acct_status, balance, int_rate, open_date FROM par_account
    MINUS
    SELECT acct_id, branch, acct_name, acct_type, acct_status, balance, int_rate, open_date FROM stg_account);
  check_eq('ACCOUNTS ONLY IN SQLPOST', a, 0);
  SELECT COUNT(*) INTO a FROM (
    SELECT acct_id, branch, acct_name, acct_type, acct_status, balance, int_rate, open_date FROM stg_account
    MINUS
    SELECT acct_id, branch, acct_name, acct_type, acct_status, balance, int_rate, open_date FROM par_account);
  check_eq('ACCOUNTS ONLY IN ACCTUPDT', a, 0);

  SELECT COUNT(*) INTO a FROM (
    SELECT post_date, line_no, txn_id, acct_id, branch, txn_type, amount, balance_before, balance_after, txn_time
    FROM par_journal WHERE post_date = d
    MINUS
    SELECT jrn_date, line_no, txn_id, acct_id, branch, txn_type, amount, balance_before, balance_after, txn_time
    FROM stg_journal);
  check_eq('JOURNAL ROWS ONLY IN SQLPOST', a, 0);
  SELECT COUNT(*) INTO a FROM (
    SELECT jrn_date, line_no, txn_id, acct_id, branch, txn_type, amount, balance_before, balance_after, txn_time
    FROM stg_journal
    MINUS
    SELECT post_date, line_no, txn_id, acct_id, branch, txn_type, amount, balance_before, balance_after, txn_time
    FROM par_journal WHERE post_date = d);
  check_eq('JOURNAL ROWS ONLY IN ACCTUPDT', a, 0);

  -- TXNREJ starts with the rejects of TXNVALID: number those of ACCTUPDT from 1
  SELECT COUNT(*) INTO a FROM (
    SELECT line_no, raw_txn, amount, reason_code, reason_text FROM par_reject WHERE post_date = d
    MINUS
    SELECT ROW_NUMBER() OVER (ORDER BY line_no), raw_txn, amount, reason_code, reason_text
    FROM stg_txn_reject WHERE reason_code IN ('R006', 'R007'));
  check_eq('REJECTS ONLY IN SQLPOST', a, 0);
  SELECT COUNT(*) INTO a FROM (
    SELECT ROW_NUMBER() OVER (ORDER BY line_no) line_no, raw_txn, amount, reason_code, reason_text
    FROM stg_txn_reject WHERE reason_code IN ('R006', 'R007')
    MINUS
    SELECT line_no, raw_txn, amount, reason_code, reason_text FROM par_reject WHERE post_date = d);
  check_eq('REJECTS ONLY IN ACCTUPDT', a, 0);

  -- 2. The control totals of ACCTUPDT
  check_total('OPENING-BALANCE', cp.opening_count, cp.opening_balance);
  check_total('READ', cp.records_done, cp.records_amount);
  SELECT COUNT(*), NVL(SUM(amount), 0) INTO a, b FROM par_journal WHERE post_date = d AND txn_type = 'D';
  check_total('DEPOSITS', a, b);
  SELECT COUNT(*), NVL(SUM(amount), 0) INTO a, b FROM par_journal WHERE post_date = d AND txn_type = 'W';
  check_total('WITHDRAWALS', a, b);
  SELECT COUNT(*), NVL(SUM(amount), 0) INTO a, b FROM par_journal WHERE post_date = d AND txn_type = 'F';
  check_total('FEES', a, b);
  SELECT COUNT(*), NVL(SUM(amount), 0) INTO a, b FROM par_reject WHERE post_date = d;
  check_total('REJECTED', a, b);

  IF failed > 0 THEN
    raise_application_error(-20002, failed || ' checks failed: SQLPOST and ACCTUPDT differ on &1');
  END IF;
  dbms_output.put_line('COMPARE: SQLPOST and ACCTUPDT agree on &1');
END;
/
