package.path = "./?.lua;./?/init.lua;" .. package.path
local M = require("signal_to_touch_lag")
local lua = arg and arg[-1] or "lua"
local fails = 0
local function check(name, ok) print((ok and "ok   " or "FAIL ") .. name); if not ok then fails = fails + 1 end end

local H = "account,signal_on,first_touch_on\n"

-- day arithmetic: whole calendar days, month ends and leap years
check("same day is 0", M.parse_date("2026-01-02") - M.parse_date("2026-01-02") == 0)
check("across a month end", M.parse_date("2026-02-02") - M.parse_date("2026-01-30") == 3)
check("across a leap day", M.parse_date("2024-03-01") - M.parse_date("2024-02-28") == 2 and M.parse_date("2025-03-01") - M.parse_date("2025-02-28") == 1)
check("impossible dates are rejected", M.parse_date("2025-02-29") == nil and M.parse_date("2026-00-10") == nil and M.parse_date("") == nil)

-- median (even = mean of the two middle) and p90 (nearest rank, ceil(0.9 n)-th smallest)
check("median odd", M.median({ 1, 5, 9 }) == 5)
check("median even", M.median({ 1, 5, 9, 11 }) == 7)
check("p90 of 6 values is the 6th", M.percentile({ 0, 1, 2, 4, 8, 10 }, 90) == 10)
local ten = {}
for i = 1, 10 do ten[i] = i end
check("p90 of 10 values is the 9th", M.percentile(ten, 90) == 9)
ten[11] = 11
check("p90 of 11 values is the 10th", M.percentile(ten, 90) == 10)
check("p90 of 1 value is that value", M.percentile({ 4 }, 90) == 4)
check("p90 of nothing", M.percentile({}, 90) == nil)

-- bands: 0 | 1-3 | 4-7 | 8+
local b = M.analyze(H .. "a,2026-01-01,2026-01-01\nb,2026-01-01,2026-01-02\nc,2026-01-01,2026-01-04\nd,2026-01-01,2026-01-05\ne,2026-01-01,2026-01-08\nf,2026-01-01,2026-01-09\n", {})
check("band edges: 0, 1, 3 | 4, 7 | 8", b.bandcount[1] == 1 and b.bandcount[2] == 2 and b.bandcount[3] == 2 and b.bandcount[4] == 1)
check("within 7 includes a lag of exactly 7", b.within_count == 5)
check("within 0 counts same-day touches only", M.analyze(H .. "a,2026-01-01,2026-01-01\nb,2026-01-01,2026-01-02\n", { within = 0 }).within_count == 1)

-- nothing touched yet: lag stats are n/a, not zero
local nt = M.analyze(H .. "a,2026-01-01,\nb,2026-01-02,\n", {})
local rt = M.render(nt)
check("nothing touched gives n/a", nt.touched == 0 and nt.median == nil and rt:match("median: n/a days") ~= nil and rt:match("same day: 0 %(n/a%)") ~= nil)

-- not yet touched: first 10 by account, then "and N more"
local rows = {}
for i = 1, 13 do rows[#rows + 1] = string.format("acct%02d,2026-01-01,", i) end
local many = M.analyze(H .. table.concat(rows, "\n") .. "\n", {})
local mt = M.render(many)
check("lists 10 untouched then and 3 more", mt:match("  acct10\n") ~= nil and mt:match("  acct11") == nil and mt:match("  and 3 more") ~= nil)
local ex = M.analyze(H .. "a,2026-01-01,\nb,2026-01-01,\n", {})
check("two untouched, no 'and more' line", M.render(ex):match("and %d+ more") == nil)

-- quoted cells, header in any case and any order
local q = M.analyze(H .. '"Acme, Alpha",2026-01-01,2026-01-03\n', {})
check("quoted account with a comma", q.touched == 1 and q.median == 2)
local hc = M.analyze("First_Touch_On,ACCOUNT,Signal_On\n2026-01-03,a,2026-01-01\n", {})
check("any header case and column order", hc.median == 2)

-- the README sample, worked by hand: lags 0, 2, 4, 8, 1, 10 -> sorted 0 1 2 4 8 10
local fh = assert(io.open("sample.csv")); local sm = M.analyze(fh:read("a"), { within = 7 }); fh:close()
check("sample counts 8 accounts, 6 touched, 2 not yet", sm.accounts == 8 and sm.touched == 6 and #sm.untouched == 2)
check("sample median 3.0 (mean of 2 and 4), p90 10, longest 10", sm.median == 3 and sm.p90 == 10 and sm.longest == 10)
check("sample within 7: 4 of 6 touched, 4 of 8 accounts", sm.within_count == 4)
check("sample bands 1, 2, 1, 2", sm.bandcount[1] == 1 and sm.bandcount[2] == 2 and sm.bandcount[3] == 1 and sm.bandcount[4] == 2)
local st = M.render(sm)
check("render shares with one decimal", st:match("%(66%.7%% of touched, 50%.0%% of all accounts%)") and st:match("1 to 3 days: 2 %(33%.3%%%)"))

-- errors name the row
local ok, err = pcall(M.analyze, H .. "a,2026-01-01,2026-01-02\nb,2026-02-30,\n", {})
check("bad signal date names the row", not ok and err:match("row 2 %(b%): bad date '2026%-02%-30' in signal_on"))
ok, err = pcall(M.analyze, H .. "a,,\n", {})
check("empty signal date is bad", not ok and err:match("row 1 %(a%): bad date '' in signal_on"))
ok, err = pcall(M.analyze, H .. "a,2026-01-01,tomorrow\n", {})
check("bad touch date names the row", not ok and err:match("row 1 %(a%): bad date 'tomorrow' in first_touch_on"))
ok, err = pcall(M.analyze, H .. "a,2026-01-01,2026-01-02\nb,2026-01-05,2026-01-04\n", {})
check("touch before signal names the row", not ok and err:match("row 2 %(b%): first_touch_on 2026%-01%-04 is before signal_on 2026%-01%-05"))
ok, err = pcall(M.analyze, H .. "Alpha,2026-01-01,\n alpha ,2026-01-01,\n", {})
check("duplicate account (case-insensitive)", not ok and err:match("duplicate account 'alpha'") and err:match("row 2") and err:match("row 1"))
ok, err = pcall(M.analyze, "account,signal_on\na,2026-01-01\n", {})
check("missing column", not ok and err:match("missing column: first_touch_on"))
ok, err = pcall(M.analyze, H, {})
check("header only", not ok and err:match("no rows"))
ok, err = pcall(M.analyze, "", {})
check("empty input", not ok and err:match("empty input"))
ok, err = pcall(M.analyze, H .. ",2026-01-01,\n", {})
check("empty account names the row", not ok and err:match("row 1: empty account"))
ok, err = pcall(M.analyze, H .. "a,2026-01-01,\n", { within = -1 })
check("negative within", not ok and err:match("bad %-%-within"))
ok, err = pcall(M.analyze, H .. "a,2026-01-01,\n", { within = 1.5 })
check("fractional within", not ok and err:match("bad %-%-within"))

-- command line: exit codes and messages
local function run(args)
  local p = io.popen(lua .. " bin/signal-to-touch-lag " .. args .. " 2>&1")
  local out = p:read("a")
  local _, _, code = p:close()
  return code, out
end
local c0, o0 = run("sample.csv --within 7")
check("cli exits 0 on the sample", c0 == 0 and o0:match("median: 3%.0 days") ~= nil)
local c0b, o0b = run("sample.csv")
check("cli default within is 7", c0b == 0 and o0b:match("touched within 7 days: 4") ~= nil)
local c1, o1 = run("no-such-file.csv")
check("cli exits 1 on a missing file", c1 == 1 and o1:match("^error: ") ~= nil)
local c2, o2 = run("sample.csv --within abc")
check("cli exits 1 on a bad --within", c2 == 1 and o2:match("bad %-%-within") ~= nil)
local c3, o3 = run("sample.csv --bogus")
check("cli exits 1 on an unknown option", c3 == 1 and o3:match("unknown option %-%-bogus") ~= nil)
local c4, o4 = run("sample.csv --within")
check("cli exits 1 when --within has no value", c4 == 1 and o4:match("needs a value") ~= nil)

os.exit(fails == 0 and 0 or 1)
