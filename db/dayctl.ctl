-- Business day history: copybooks/DAYREC.cpy, 36 bytes
LOAD DATA
TRUNCATE
INTO TABLE stg_business_day
(
  day_date       POSITION(1:8)   CHAR "TO_DATE(:day_date, 'FXYYYYMMDD')",
  day_status     POSITION(9:9)   CHAR,
  acct_count     POSITION(10:18) CHAR "TO_NUMBER(:acct_count, '000000000')",
  total_balance  POSITION(19:36) CHAR "TO_NUMBER(:total_balance, 'S00000000000000000') / 100"
)
