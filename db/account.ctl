-- ACCTDUMP unload of the master: copybooks/ACCTIN.cpy, 77 bytes. The data file comes from db/load-feed.sh (DATA=).
-- Amounts are display numbers with a leading separate sign and an implied decimal point (V99): the format mask
-- reads the digits, the division places the point. A field that does not fit its mask rejects the record.
LOAD DATA
TRUNCATE
INTO TABLE stg_account
(
  acct_id      POSITION(1:10)  CHAR,
  branch       POSITION(11:14) CHAR,
  acct_name    POSITION(15:44) CHAR,
  acct_type    POSITION(45:45) CHAR,
  acct_status  POSITION(46:46) CHAR,
  balance      POSITION(47:62) CHAR "TO_NUMBER(:balance, 'S000000000000000') / 100",
  int_rate     POSITION(63:69) CHAR "TO_NUMBER(:int_rate, '0000000') / 10000",
  open_date    POSITION(70:77) CHAR "TO_DATE(:open_date, 'FXYYYYMMDD')"
)
