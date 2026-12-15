# Interest check by hand

Three accounts from the sample run of 2026-12-14, one for each savings rate, calculated by hand and compared with
INTCALC. `tests/test-interest.sh` checks that the program still gives the results in these tables.

Rule (PLAN.md 3.3): interest = balance × annual rate (%) / 100 / 365 = balance × rate / 36500, rounded once, at the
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

| Balance | Exact interest | Banker's rounding (INTCALC) | Round half up (plain `ROUNDED`) |
|--------:|---------------:|----------------------------:|--------------------------------:|
| 50.00  | 0.0050 | 0.00 | 0.01 |
| 150.00 | 0.0150 | 0.02 | 0.02 |
| 250.00 | 0.0250 | 0.02 | 0.03 |
| 250.01 | 0.025001 | 0.03 | 0.03 |

Half up always pushes a half away from zero, so the bank would pay slightly too much over many accounts. Banker's
rounding goes to the even neighbour, up as often as down.
