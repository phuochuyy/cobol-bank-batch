-- db/load.sql BUSINESS_DATE: move one business day from the staging tables into the tables.
-- The rows of that day are replaced, so a reload gives the same tables. The accounts and the day history are merged:
-- they are a state and a history, not a day. There is no COMMIT here: db/load-feed.sh runs db/recon.sql in the same
-- session and commits only when every check is OK, so a failed load or a day out of balance changes nothing.
WHENEVER SQLERROR EXIT 8 ROLLBACK
WHENEVER OSERROR EXIT 12 ROLLBACK
SET SERVEROUTPUT ON FEEDBACK OFF VERIFY OFF TAB OFF LINESIZE 200

DECLARE
  d CONSTANT DATE := TO_DATE('&1', 'FXYYYYMMDD');
  n PLS_INTEGER;

  PROCEDURE show(what VARCHAR2, rows_done PLS_INTEGER) IS
  BEGIN
    dbms_output.put_line('DBLOAD: ' || RPAD(what, 32) || TO_CHAR(rows_done, '999999999'));
  END;
BEGIN
  SELECT COUNT(*) INTO n FROM stg_journal WHERE jrn_date <> d;
  IF n > 0 THEN
    raise_application_error(-20001, n || ' journal rows are not dated &1');
  END IF;

  MERGE INTO account a
  USING stg_account s ON (a.acct_id = s.acct_id)
  WHEN MATCHED THEN UPDATE SET
    a.branch = s.branch, a.acct_name = s.acct_name, a.acct_type = s.acct_type, a.acct_status = s.acct_status,
    a.balance = s.balance, a.int_rate = s.int_rate, a.open_date = s.open_date, a.as_of_date = d
  WHEN NOT MATCHED THEN INSERT
    (acct_id, branch, acct_name, acct_type, acct_status, balance, int_rate, open_date, as_of_date)
    VALUES (s.acct_id, s.branch, s.acct_name, s.acct_type, s.acct_status, s.balance, s.int_rate, s.open_date, d);
  show('ACCOUNT merged', SQL%ROWCOUNT);
  -- An account is never deleted from the master (it is closed), so one missing from the unload is an error.
  -- The foreign key of JOURNAL refuses the delete when the account has movements (ORA-02292).
  DELETE FROM account a WHERE NOT EXISTS (SELECT 1 FROM stg_account s WHERE s.acct_id = a.acct_id);
  IF SQL%ROWCOUNT > 0 THEN
    raise_application_error(-20002, SQL%ROWCOUNT || ' accounts of the database are missing from the unload');
  END IF;

  MERGE INTO business_day b
  USING stg_business_day s ON (b.day_date = s.day_date AND b.day_status = s.day_status)
  WHEN MATCHED THEN UPDATE SET b.acct_count = s.acct_count, b.total_balance = s.total_balance
  WHEN NOT MATCHED THEN INSERT (day_date, day_status, acct_count, total_balance)
    VALUES (s.day_date, s.day_status, s.acct_count, s.total_balance);
  show('BUSINESS_DAY merged', SQL%ROWCOUNT);

  DELETE FROM journal WHERE jrn_date = d;
  INSERT INTO journal (jrn_date, txn_id, acct_id, line_no, branch, txn_type, amount, balance_before,
                       balance_after, txn_time)
  SELECT jrn_date, txn_id, acct_id, line_no, branch, txn_type, amount, balance_before, balance_after, txn_time
  FROM stg_journal;
  show('JOURNAL inserted', SQL%ROWCOUNT);

  DELETE FROM txn_reject WHERE rej_date = d;
  INSERT INTO txn_reject (rej_date, line_no, raw_txn, txn_id, acct_id, txn_type, amount, txn_date, txn_time,
                          channel, reason_code, reason_text)
  SELECT d, line_no, raw_txn, txn_id, acct_id, txn_type, amount, txn_date, txn_time, channel, reason_code,
         reason_text
  FROM stg_txn_reject;
  show('TXN_REJECT inserted', SQL%ROWCOUNT);

  DELETE FROM control_total WHERE ctl_date = d;
  INSERT INTO control_total (ctl_date, program, total_name, txn_count, amount)
  SELECT d, program, total_name, txn_count, amount FROM stg_control_total;
  show('CONTROL_TOTAL inserted', SQL%ROWCOUNT);
END;
/
