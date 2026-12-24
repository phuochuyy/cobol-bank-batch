-- db/seed.sql BUSINESS_DATE RESET: prepare the parallel run of a day. STG_ACCOUNT holds the master as it was right
-- before STEP30. A day that has a checkpoint is left as it is, so that SQLPOST goes on after its last commit;
-- RESET = 1 throws its postings away and starts the day again.
WHENEVER SQLERROR EXIT 12 ROLLBACK
WHENEVER OSERROR EXIT 12 ROLLBACK
SET SERVEROUTPUT ON FEEDBACK OFF VERIFY OFF TAB OFF LINESIZE 200

DECLARE
  d CONSTANT DATE := TO_DATE('&1', 'FXYYYYMMDD');
  n PLS_INTEGER;

  PROCEDURE discard(dd DATE) IS
  BEGIN
    DELETE FROM par_journal WHERE post_date = dd;
    DELETE FROM par_reject WHERE post_date = dd;
    DELETE FROM par_txnid WHERE post_date = dd;
    DELETE FROM par_checkpoint WHERE post_date = dd;
  END;
BEGIN
  SELECT COUNT(*) INTO n FROM par_checkpoint WHERE post_date = d;
  IF n > 0 AND &2 = 0 THEN
    dbms_output.put_line('PARALLEL: &1 has a checkpoint, the balances are kept');
    RETURN;
  END IF;
  discard(d);
  -- PAR_ACCOUNT holds one day, so a day that was not finished cannot be finished any more
  FOR c IN (SELECT post_date FROM par_checkpoint WHERE day_status = 'R') LOOP
    dbms_output.put_line('PARALLEL: ' || TO_CHAR(c.post_date, 'YYYYMMDD') || ' was not finished, discarded');
    discard(c.post_date);
  END LOOP;

  DELETE FROM par_account;
  INSERT INTO par_account (acct_id, branch, acct_name, acct_type, acct_status, balance, int_rate, open_date)
  SELECT acct_id, branch, acct_name, acct_type, acct_status, balance, int_rate, open_date FROM stg_account;
  INSERT INTO par_checkpoint (post_date, day_status, records_done, records_amount, journal_rows, reject_rows,
                              opening_count, opening_balance)
  SELECT d, 'R', 0, 0, 0, 0, COUNT(*), NVL(SUM(balance), 0) FROM par_account;
  COMMIT;
  dbms_output.put_line('PARALLEL: opening balances of &1 loaded');
END;
/
