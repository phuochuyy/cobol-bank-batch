-- Journal of the day: copybooks/JRNREC.cpy, 86 bytes. RECNUM keeps the line number, the order of the postings.
LOAD DATA
TRUNCATE
INTO TABLE stg_journal
(
  line_no         RECNUM,
  txn_id          POSITION(1:12)  CHAR,
  acct_id         POSITION(13:22) CHAR,
  branch          POSITION(23:26) CHAR,
  txn_type        POSITION(27:27) CHAR,
  amount          POSITION(28:40) CHAR "TO_NUMBER(:amount, '0000000000000') / 100",
  balance_before  POSITION(41:56) CHAR "TO_NUMBER(:balance_before, 'S000000000000000') / 100",
  balance_after   POSITION(57:72) CHAR "TO_NUMBER(:balance_after, 'S000000000000000') / 100",
  jrn_date        POSITION(73:80) CHAR "TO_DATE(:jrn_date, 'FXYYYYMMDD')",
  txn_time        POSITION(81:86) CHAR
)
