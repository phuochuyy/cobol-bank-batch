-- db/recon.sql BUSINESS_DATE ACCOUNTS DAYS JOURNAL REJECTS TOTALS: reconcile one business day in the database.
-- The last five arguments are the record counts of the feed files. The checks are those of RECON, done again in
-- SQL on the loaded rows, plus the ones that need more than one file or more than one day. Every check prints a
-- line; when one fails the block raises an error and WHENEVER SQLERROR ends SQL*Plus with RC 8 and rolls back
-- the load of db/load.sql that ran before it in the same session. It changes no data, so it can also run alone.
WHENEVER SQLERROR EXIT 8 ROLLBACK
WHENEVER OSERROR EXIT 12 ROLLBACK
SET SERVEROUTPUT ON FEEDBACK OFF VERIFY OFF TAB OFF LINESIZE 200

DECLARE
  d CONSTANT DATE := TO_DATE('&1', 'FXYYYYMMDD');
  failed PLS_INTEGER := 0;
  a NUMBER;
  b NUMBER;
  c NUMBER;
  previous_day DATE;

  -- check: the two values must be equal; a missing value (NULL) is a mismatch too
  PROCEDURE check_eq(name VARCHAR2, actual NUMBER, wanted NUMBER) IS
  BEGIN
    IF actual = wanted THEN
      dbms_output.put_line('DBRECON: OK       ' || name);
    ELSE
      dbms_output.put_line('DBRECON: MISMATCH ' || name || ': ' || NVL(TO_CHAR(actual), 'none') || ' <> '
                           || NVL(TO_CHAR(wanted), 'none'));
      failed := failed + 1;
    END IF;
  END;

  -- the count or the amount of one control total of the day
  FUNCTION ctl_count(prog VARCHAR2, total VARCHAR2) RETURN NUMBER IS
    v NUMBER;
  BEGIN
    SELECT MAX(txn_count) INTO v FROM control_total WHERE ctl_date = d AND program = prog AND total_name = total;
    RETURN v;
  END;
  FUNCTION ctl_amount(prog VARCHAR2, total VARCHAR2) RETURN NUMBER IS
    v NUMBER;
  BEGIN
    SELECT MAX(amount) INTO v FROM control_total WHERE ctl_date = d AND program = prog AND total_name = total;
    RETURN v;
  END;

  -- the balance or the account count of the business day history
  FUNCTION day_balance(dd DATE, status CHAR) RETURN NUMBER IS
    v NUMBER;
  BEGIN
    SELECT MAX(total_balance) INTO v FROM business_day WHERE day_date = dd AND day_status = status;
    RETURN v;
  END;

  -- the journal of the day, by type
  FUNCTION jrn_count(t CHAR) RETURN NUMBER IS
    v NUMBER;
  BEGIN
    SELECT COUNT(*) INTO v FROM journal WHERE jrn_date = d AND txn_type = t;
    RETURN v;
  END;
  FUNCTION jrn_amount(t CHAR) RETURN NUMBER IS
    v NUMBER;
  BEGIN
    SELECT NVL(SUM(amount), 0) INTO v FROM journal WHERE jrn_date = d AND txn_type = t;
    RETURN v;
  END;
BEGIN
  -- 1. Every record of the feed is in the database
  SELECT COUNT(*) INTO a FROM account;
  check_eq('ACCOUNT ROWS = RECORDS IN THE UNLOAD', a, &2);
  SELECT COUNT(*) INTO a FROM business_day;
  check_eq('BUSINESS_DAY ROWS = RECORDS IN DAYCTL', a, &3);
  SELECT COUNT(*) INTO a FROM journal WHERE jrn_date = d;
  check_eq('JOURNAL ROWS OF THE DAY = RECORDS IN JOURNAL', a, &4);
  SELECT COUNT(*) INTO a FROM txn_reject WHERE rej_date = d;
  check_eq('TXN_REJECT ROWS OF THE DAY = RECORDS IN TXNREJ', a, &5);
  SELECT COUNT(*) INTO a FROM control_total WHERE ctl_date = d;
  check_eq('CONTROL_TOTAL ROWS OF THE DAY = RECORDS IN CTLTOT', a, &6);

  -- 2. The accounts are the state at the close of the day
  SELECT COUNT(*), SUM(balance) INTO a, b FROM account WHERE as_of_date = d;
  SELECT MAX(acct_count) INTO c FROM business_day WHERE day_date = d AND day_status = 'C';
  check_eq('ACCOUNTS AS OF THE DAY = ACCOUNTS AT THE CLOSE', a, c);
  check_eq('SUM OF BALANCES = BALANCE AT THE CLOSE', b, day_balance(d, 'C'));

  -- 3. The day closes with its opening balance plus its movements
  check_eq('OPENING + D - W - F + I = BALANCE AT THE CLOSE',
           day_balance(d, 'O') + jrn_amount('D') - jrn_amount('W') - jrn_amount('F') + jrn_amount('I'),
           day_balance(d, 'C'));

  -- 4. The journal agrees with the control totals of the steps that wrote it
  check_eq('JOURNAL D COUNT = ACCTUPDT DEPOSITS', jrn_count('D'), ctl_count('ACCTUPDT', 'DEPOSITS'));
  check_eq('JOURNAL D AMOUNT = ACCTUPDT DEPOSITS', jrn_amount('D'), ctl_amount('ACCTUPDT', 'DEPOSITS'));
  check_eq('JOURNAL W COUNT = ACCTUPDT WITHDRAWALS', jrn_count('W'), ctl_count('ACCTUPDT', 'WITHDRAWALS'));
  check_eq('JOURNAL W AMOUNT = ACCTUPDT WITHDRAWALS', jrn_amount('W'), ctl_amount('ACCTUPDT', 'WITHDRAWALS'));
  check_eq('JOURNAL F COUNT = ACCTUPDT FEES', jrn_count('F'), ctl_count('ACCTUPDT', 'FEES'));
  check_eq('JOURNAL F AMOUNT = ACCTUPDT FEES', jrn_amount('F'), ctl_amount('ACCTUPDT', 'FEES'));
  check_eq('JOURNAL I COUNT = INTCALC INTEREST', jrn_count('I'), ctl_count('INTCALC', 'INTEREST'));
  check_eq('JOURNAL I AMOUNT = INTCALC INTEREST', jrn_amount('I'), ctl_amount('INTCALC', 'INTEREST'));
  check_eq('JOURNAL D+W+F = ACCTUPDT READ - REJECTED', jrn_count('D') + jrn_count('W') + jrn_count('F'),
           ctl_count('ACCTUPDT', 'READ') - ctl_count('ACCTUPDT', 'REJECTED'));

  -- 5. The rejects agree with the control totals: TXNVALID rejects with R001-R005, ACCTUPDT with R006-R007.
  --    TXNVALID adds 0 for an amount that is not numeric, the column is NULL then.
  SELECT COUNT(*), NVL(SUM(amount), 0) INTO a, b FROM txn_reject
  WHERE rej_date = d AND reason_code BETWEEN 'R001' AND 'R005';
  check_eq('TXN_REJECT R001-R005 COUNT = TXNVALID REJECTED', a, ctl_count('TXNVALID', 'REJECTED'));
  check_eq('TXN_REJECT R001-R005 AMOUNT = TXNVALID REJECTED', b, ctl_amount('TXNVALID', 'REJECTED'));
  SELECT COUNT(*), NVL(SUM(amount), 0) INTO a, b FROM txn_reject
  WHERE rej_date = d AND reason_code IN ('R006', 'R007');
  check_eq('TXN_REJECT R006-R007 COUNT = ACCTUPDT REJECTED', a, ctl_count('ACCTUPDT', 'REJECTED'));
  check_eq('TXN_REJECT R006-R007 AMOUNT = ACCTUPDT REJECTED', b, ctl_amount('ACCTUPDT', 'REJECTED'));

  -- 6. Every movement changes the balance by its amount: up for D and I, down for W and F
  SELECT COUNT(*) INTO a FROM journal
  WHERE jrn_date = d
    AND balance_after - balance_before <> CASE WHEN txn_type IN ('D', 'I') THEN amount ELSE -amount END;
  check_eq('JOURNAL ROWS WHERE AFTER - BEFORE <> AMOUNT', a, 0);

  -- 7. The day opens with the balance at the close of the business day before it
  SELECT MAX(day_date) INTO previous_day FROM business_day WHERE day_date < d AND day_status = 'C';
  check_eq('OPENING BALANCE = CLOSE OF THE DAY BEFORE', day_balance(d, 'O'), day_balance(previous_day, 'C'));

  -- 8. The balance chain: every movement of an account starts with the balance that the movement before it left
  --    behind, in the order of the journal, also across the loaded days
  SELECT COUNT(*) INTO a FROM (
    SELECT jrn_date, balance_before,
           LAG(balance_after) OVER (PARTITION BY acct_id ORDER BY jrn_date, line_no) AS previous_after
    FROM journal)
  WHERE jrn_date = d AND previous_after IS NOT NULL AND balance_before <> previous_after;
  check_eq('JOURNAL ROWS THAT BREAK THE BALANCE CHAIN', a, 0);

  -- 9. The last movement of each account leaves the balance that the account has at the close
  SELECT COUNT(*) INTO a FROM (
    SELECT acct_id, balance_after,
           ROW_NUMBER() OVER (PARTITION BY acct_id ORDER BY line_no DESC) AS from_end
    FROM journal WHERE jrn_date = d) j
  JOIN account c ON c.acct_id = j.acct_id
  WHERE j.from_end = 1 AND j.balance_after <> c.balance;
  check_eq('ACCOUNTS WHOSE LAST MOVEMENT <> THEIR BALANCE', a, 0);

  IF failed > 0 THEN
    raise_application_error(-20008, failed || ' reconciliation checks failed for &1');
  END IF;
  dbms_output.put_line('DBRECON: all checks OK for &1');
END;
/
