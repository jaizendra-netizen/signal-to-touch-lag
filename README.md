# signal-to-touch-lag

Lua command line tool and library. You give it a CSV with one row per account: the date a buying signal was seen and the date of your first touch (empty when you have not touched the account yet). It reports how many days passed between the two: the median, the p90 and the longest lag, the share of touched accounts reached within a window of days that you choose, fixed lag bands, and the accounts not yet touched. It reads no clock and sends nothing: it only subtracts the dates in your file. Lag is first_touch_on minus signal_on in whole calendar days. The within window is set by you: the default of 7 days is only a starting value and the tool knows no rule about how fast a touch should be.

Part of the [OneGTMLab](https://www.onegtmlab.dev) free GTM tools. Background on the idea: [intent-based LinkedIn outreach](https://www.onegtmlab.dev/blog/intent-based-linkedin-outreach-the-workflow-for-2026).

## Install

```
luarocks install signal-to-touch-lag
```

## Use

CSV columns: account (unique in the file, trimmed and case-insensitive), signal_on (yyyy-mm-dd), first_touch_on (yyyy-mm-dd, empty = not touched yet). Option: --within DAYS (whole number, 0 or more, default 7, set by you). An account is within the window when its lag is at most DAYS. The median of an even count is the mean of the two middle lags; the p90 is the nearest rank value, the ceil(0.9 x n)-th smallest lag. The bands are fixed: same day (0 days), 1 to 3 days, 4 to 7 days, 8 or more days, each with its count and its share of the touched accounts. Untouched accounts are listed in account order, the first 10, then "and N more". Percentages have one decimal. A date that is not a real yyyy-mm-dd date (a signal_on may not be empty), a touch before its signal, an empty or duplicate account, a missing column, a bad --within, a missing file or a file with no rows stops the tool with an error that names the row, and exit code 1.

```
$ lua bin/signal-to-touch-lag sample.csv --within 7
accounts: 8
touched: 6
not yet touched: 2
  Eta
  Theta

lag from signal to first touch, touched accounts only:
  median: 3.0 days
  p90: 10 days
  longest: 10 days
touched within 7 days: 4 (66.7% of touched, 50.0% of all accounts)

bands (share of touched):
  same day: 1 (16.7%)
  1 to 3 days: 2 (33.3%)
  4 to 7 days: 1 (16.7%)
  8 or more days: 2 (33.3%)
```

## Test

```
lua tests/run.lua
```

Offline, no network calls, no dependencies beyond the language runtime. MIT licensed.
