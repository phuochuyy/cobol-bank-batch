-- Rejected transactions: copybooks/REJREC.cpy, 97 bytes, the first 53 are the transaction (TXNREC) as received.
-- RAW_TXN keeps those 53 bytes; the fields cut from them may be the reason for the reject (an amount like
-- 00000ABC00000, an impossible date), so a field that cannot be converted becomes NULL instead of rejecting the
-- record. VALIDATE_CONVERSION exists since 12.2.
LOAD DATA
TRUNCATE
INTO TABLE stg_txn_reject
(
  line_no      RECNUM,
  raw_txn      POSITION(1:53)  CHAR,
  txn_id       POSITION(1:12)  CHAR,
  acct_id      POSITION(13:22) CHAR,
  txn_type     POSITION(23:23) CHAR,
  amount       POSITION(24:36) CHAR
               "CASE WHEN VALIDATE_CONVERSION(:amount AS NUMBER, '0000000000000') = 1
                     THEN TO_NUMBER(:amount, '0000000000000') / 100 END",
  txn_date     POSITION(37:44) CHAR
               "CASE WHEN VALIDATE_CONVERSION(:txn_date AS DATE, 'FXYYYYMMDD') = 1
                     THEN TO_DATE(:txn_date, 'FXYYYYMMDD') END",
  txn_time     POSITION(45:50) CHAR,
  channel      POSITION(51:53) CHAR,
  reason_code  POSITION(54:57) CHAR,
  reason_text  POSITION(58:97) CHAR
)
