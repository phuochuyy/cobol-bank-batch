-- Control totals: copybooks/CTLREC.cpy, 51 bytes
LOAD DATA
TRUNCATE
INTO TABLE stg_control_total
(
  program     POSITION(1:8)   CHAR,
  total_name  POSITION(9:24)  CHAR,
  txn_count   POSITION(25:33) CHAR "TO_NUMBER(:txn_count, '000000000')",
  amount      POSITION(34:51) CHAR "TO_NUMBER(:amount, 'S00000000000000000') / 100"
)
