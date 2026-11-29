-- Measure how many days pass between a buying signal and your first touch of that account.
-- It reads a CSV and never reads the clock; it only subtracts the dates in the file.
local M = {}

local function trim(s) return (s:match("^%s*(.-)%s*$")) end

-- Split one CSV line on commas; a field may be wrapped in double quotes ("" is a quote).
local function split(line)
  local out, i, n = {}, 1, #line
  while true do
    local field
    while line:sub(i, i):match("[ \t]") do i = i + 1 end
    if line:sub(i, i) == '"' then
      local buf = {}
      i = i + 1
      while i <= n do
        local c = line:sub(i, i)
        if c == '"' then
          if line:sub(i + 1, i + 1) == '"' then buf[#buf + 1] = '"'; i = i + 2
          else i = i + 1; break end
        else buf[#buf + 1] = c; i = i + 1 end
      end
      field = table.concat(buf)
      while i <= n and line:sub(i, i) ~= "," do i = i + 1 end
    else
      local j = line:find(",", i, true) or (n + 1)
      field = trim(line:sub(i, j - 1))
      i = j
    end
    out[#out + 1] = field
    if i > n then break end
    i = i + 1
    if i > n then out[#out + 1] = ""; break end
  end
  return out
end

-- yyyy-mm-dd, a real calendar date. Returns a day number (days since 1970-01-01) or nil.
function M.parse_date(s)
  local y, m, d = s:match("^(%d%d%d%d)%-(%d%d)%-(%d%d)$")
  if not y then return nil end
  y, m, d = tonumber(y), tonumber(m), tonumber(d)
  if y < 1 or m < 1 or m > 12 or d < 1 then return nil end
  local dim = { 31, 28, 31, 30, 31, 30, 31, 31, 30, 31, 30, 31 }
  local last = dim[m]
  if m == 2 and ((y % 4 == 0 and y % 100 ~= 0) or y % 400 == 0) then last = 29 end
  if d > last then return nil end
  -- days from civil (proleptic Gregorian)
  local yy = y
  if m <= 2 then yy = yy - 1 end
  local era = yy // 400
  local yoe = yy - era * 400
  local mp = (m + 9) % 12
  local doy = (153 * mp + 2) // 5 + d - 1
  local doe = yoe * 365 + yoe // 4 - yoe // 100 + doy
  return era * 146097 + doe - 719468
end

-- Median; an even count gives the mean of the two middle values.
function M.median(sorted)
  local n = #sorted
  if n == 0 then return nil end
  if n % 2 == 1 then return sorted[(n + 1) // 2] end
  return (sorted[n // 2] + sorted[n // 2 + 1]) / 2
end

local function pct(a, b)
  if b == 0 then return "n/a" end
  return string.format("%.1f%%", a * 100 / b)
end

-- Nearest rank percentile: the ceil(p * n)-th smallest value (p given as a whole percent).
function M.percentile(sorted, p)
  local n = #sorted
  if n == 0 then return nil end
  local k = (p * n + 99) // 100
  if k < 1 then k = 1 end
  return sorted[k]
end

-- Fixed bands, in whole days of lag.
M.bands = {
  { name = "same day", lo = 0, hi = 0 },
  { name = "1 to 3 days", lo = 1, hi = 3 },
  { name = "4 to 7 days", lo = 4, hi = 7 },
  { name = "8 or more days", lo = 8, hi = math.huge },
}

-- text: CSV with columns account, signal_on (yyyy-mm-dd), first_touch_on (yyyy-mm-dd, empty = not touched yet).
-- opts.within (whole days, default 7).
function M.analyze(text, opts)
  opts = opts or {}
  local within = opts.within
  if within == nil then within = 7 end
  if type(within) ~= "number" or within ~= math.floor(within) or within < 0 then
    error("bad --within '" .. tostring(within) .. "' (use a whole number of days, 0 or more)", 0)
  end

  if text:sub(1, 3) == "\239\187\191" then text = text:sub(4) end
  local idx, head = {}, nil
  local n, seen = 0, {}
  local lags, untouched, bandcount = {}, {}, { 0, 0, 0, 0 }
  local within_count = 0
  for raw in text:gmatch("[^\r\n]+") do
    if raw:match("%S") then
      local cells = split(raw)
      if not head then
        head = cells
        for i, h in ipairs(head) do
          local key = h:lower()
          if (key == "account" or key == "signal_on" or key == "first_touch_on") and not idx[key] then idx[key] = i end
        end
        local missing = {}
        for _, need in ipairs({ "account", "signal_on", "first_touch_on" }) do
          if not idx[need] then missing[#missing + 1] = need end
        end
        if #missing > 0 then error("missing column: " .. table.concat(missing, ", "), 0) end
      else
        n = n + 1
        local acct = trim(cells[idx.account] or "")
        local sig = trim(cells[idx.signal_on] or "")
        local tch = trim(cells[idx.first_touch_on] or "")
        if acct == "" then error(string.format("row %d: empty account", n), 0) end
        local key = acct:lower()
        if seen[key] then
          error(string.format("row %d: duplicate account '%s' (first seen in row %d)", n, acct, seen[key]), 0)
        end
        seen[key] = n
        local sday = M.parse_date(sig)
        if not sday then
          error(string.format("row %d (%s): bad date '%s' in signal_on (use yyyy-mm-dd)", n, acct, sig), 0)
        end
        if tch == "" then
          untouched[#untouched + 1] = acct
        else
          local tday = M.parse_date(tch)
          if not tday then
            error(string.format("row %d (%s): bad date '%s' in first_touch_on (use yyyy-mm-dd)", n, acct, tch), 0)
          end
          if tday < sday then
            error(string.format("row %d (%s): first_touch_on %s is before signal_on %s", n, acct, tch, sig), 0)
          end
          local lag = tday - sday
          lags[#lags + 1] = lag
          if lag <= within then within_count = within_count + 1 end
          for b, band in ipairs(M.bands) do
            if lag >= band.lo and lag <= band.hi then bandcount[b] = bandcount[b] + 1; break end
          end
        end
      end
    end
  end
  if not head then error("empty input", 0) end
  if n == 0 then error("no rows found", 0) end

  table.sort(lags)
  table.sort(untouched, function(a, b)
    local la, lb = a:lower(), b:lower()
    if la ~= lb then return la < lb end
    return a < b
  end)
  return {
    accounts = n, touched = #lags, untouched = untouched, within = within, within_count = within_count,
    median = M.median(lags), p90 = M.percentile(lags, 90), longest = lags[#lags], bandcount = bandcount,
  }
end

local function num(v)
  if v == nil then return "n/a" end
  return string.format("%.1f", v)
end

function M.render(r)
  local out = {}
  out[#out + 1] = string.format("accounts: %d", r.accounts)
  out[#out + 1] = string.format("touched: %d", r.touched)
  out[#out + 1] = string.format("not yet touched: %d", #r.untouched)
  for i = 1, math.min(10, #r.untouched) do out[#out + 1] = "  " .. r.untouched[i] end
  if #r.untouched > 10 then out[#out + 1] = string.format("  and %d more", #r.untouched - 10) end
  out[#out + 1] = ""
  out[#out + 1] = "lag from signal to first touch, touched accounts only:"
  out[#out + 1] = string.format("  median: %s days", num(r.median))
  out[#out + 1] = string.format("  p90: %s days", r.p90 and tostring(r.p90) or "n/a")
  out[#out + 1] = string.format("  longest: %s days", r.longest and tostring(r.longest) or "n/a")
  out[#out + 1] = string.format("touched within %d days: %d (%s of touched, %s of all accounts)",
    r.within, r.within_count, pct(r.within_count, r.touched), pct(r.within_count, r.accounts))
  out[#out + 1] = ""
  out[#out + 1] = "bands (share of touched):"
  for b, band in ipairs(M.bands) do
    out[#out + 1] = string.format("  %s: %d (%s)", band.name, r.bandcount[b], pct(r.bandcount[b], r.touched))
  end
  return table.concat(out, "\n") .. "\n"
end

return M
