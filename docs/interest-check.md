# Interest check by hand

Three accounts from the sample run of 2026-12-14, one for each savings rate, calculated by hand and compared with
INTCALC. `tests/job/test-interest.sh` checks that the program still gives the results in these tables.

Rule ([business-rules.md](business-rules.md), section 3): interest = balance × annual rate (%) / 100 / 365 = balance × rate / 36500, rounded once, at the
end, to 2 decimals with banker's rounding.

| Account | Balance after posting | Rate (%) | Balance × rate | ÷ 36500 | Interest | New balance |
|---------|----------------------:|---------:|---------------:|--------:|---------:|------------:|
| 1000000001 | 3,301,718.45 | 3.5000 | 11,556,014.5750 | 316.6031… | 316.60 | 3,302,035.05 |
| 1000000008 | 1,650,214.87 | 4.2500 | 7,013,413.1975 | 192.1483… | 192.15 | 1,650,407.02 |
| 1000000002 | 3,950,694.40 | 5.1000 | 20,148,541.4400 | 552.0148… | 552.01 | 3,951,246.41 |

The division for account 1000000001, step by step:

```
316 x 36500           = 11,534,000
11,556,014.575 - 11,534,000 = 22,014.575 left
22,014.575 / 36500    = 0.6031...
interest              = 316.6031...  ->  316.60
```

## Why the rounding mode matters

The two modes only differ when the third decimal is an exact half. At 3.65% the daily interest is balance / 10000,
which makes such cases easy to build:

| Balance | Exact interest | Banker's rounding (INTCALC) | Round half up (`ROUNDED`) |
|--------:|---------------:|----------------------------:|--------------------------------:|
| 50.00  | 0.0050 | 0.00 | 0.01 |
| 150.00 | 0.0150 | 0.02 | 0.02 |
| 250.00 | 0.0250 | 0.02 | 0.03 |
| 250.01 | 0.025001 | 0.03 | 0.03 |

Half up always pushes a half away from zero, so the bank would pay slightly too much over many accounts. Banker's
rounding goes to the even neighbour, up as often as down.

GnuCOBOL can do this with `ROUNDED MODE IS NEAREST-EVEN`, but Enterprise COBOL for z/OS cannot: its `ROUNDED` always
rounds a half up. So INTCALC rounds by hand, in the same way on both compilers:

```
DIVIDE balance x rate BY 36500 GIVING interest REMAINDER rest
```

`interest` keeps 2 decimals and drops the rest; `rest` is what is left of the product, from 0 up to 36500 x 0.01 = 365
(one cent). Half a cent is a rest of 182.5:

| Rest | Interest |
|------|----------|
| less than 182.5 | as it is (round down) |
| more than 182.5 | + 0.01 (round up) |
| exactly 182.5 | + 0.01 only if the cent is odd, so that it becomes even |

For the balance of 250.00 at 3.65%: 250.00 x 3.65 = 912.5, the quotient is 0.02 and the rest 912.5 - 0.02 x 36500 =
182.5, exactly half a cent. 2 cents is even, so the interest stays 0.02.
