-- Pricing.lua — Order-book marginal cost curves and WoW currency formatting (Lua 5.1)
local _, ns = ...

local Pricing = {}
ns.Pricing = Pricing

local math_floor = math.floor
local math_ceil = math.ceil
local math_abs = math.abs
local math_min = math.min
local math_max = math.max
local table_sort = table.sort
local string_format = string.format

local function round(x)
  if x >= 0 then
    return math_floor(x + 0.5)
  end
  return math_ceil(x - 0.5)
end
Pricing.Round = round

--- Build a compact 7-tuple marginal cost curve from raw buyout listings.
--- rawListings: array of { unitPrice = number, quantity = number }
--- returns: { c10, c50, c200, c500, c1000, med, vol } or nil
function Pricing.BuildCurveFromListings(rawListings)
  if not rawListings or #rawListings == 0 then
    return nil
  end

  local listings = {}
  local n = 0
  for i = 1, #rawListings do
    local l = rawListings[i]
    if l and l.unitPrice and l.unitPrice > 0 and l.quantity and l.quantity > 0 then
      n = n + 1
      listings[n] = l
    end
  end

  if n == 0 then
    return nil
  end

  table_sort(listings, function(a, b)
    return a.unitPrice < b.unitPrice
  end)

  local totalVol = 0
  for i = 1, n do
    totalVol = totalVol + listings[i].quantity
  end

  local halfVol = totalVol / 2
  local running = 0
  local median = listings[1].unitPrice
  for i = 1, n do
    running = running + listings[i].quantity
    if running >= halfVol then
      median = listings[i].unitPrice
      break
    end
  end

  local maxUnit = listings[n].unitPrice
  local tailUnit = round(math_min(maxUnit * 1.15, math_max(median * 3, maxUnit)))

  local function avgCostToClear(targetQty)
    local remaining = targetQty
    local totalCost = 0
    for i = 1, n do
      local l = listings[i]
      local take = math_min(remaining, l.quantity)
      totalCost = totalCost + take * l.unitPrice
      remaining = remaining - take
      if remaining <= 0 then
        break
      end
    end
    if remaining > 0 then
      totalCost = totalCost + remaining * tailUnit
    end
    return round(totalCost / targetQty)
  end

  return {
    avgCostToClear(10),
    avgCostToClear(50),
    avgCostToClear(200),
    avgCostToClear(500),
    avgCostToClear(1000),
    round(median),
    totalVol,
  }
end

--- Build a synthetic curve from a single scalar AH price (used by Auctionator / TSM / aux bridges).
function Pricing.CurveFromScalar(unitPrice, vol)
  if not unitPrice or unitPrice <= 0 then
    return nil
  end
  local p = round(unitPrice)
  return { p, p, p, p, p, p, vol or 50 }
end

--- Query marginal unit cost for an arbitrary quantity from a curve tuple {c10,c50,c200,c500,c1000,med,vol}.
function Pricing.UnitCostForQuantity(curve, quantity)
  if not curve then
    return nil
  end
  if type(curve) == "number" then
    return round(curve)
  end
  local c10, c50, c200, c500, c1000 = curve[1], curve[2], curve[3], curve[4], curve[5]
  local q = math_max(1, quantity or 1)
  if q <= 10 then
    return c10
  elseif q <= 50 then
    local t = (q - 10) / 40
    return round(c10 + t * (c50 - c10))
  elseif q <= 200 then
    local t = (q - 50) / 150
    return round(c50 + t * (c200 - c50))
  elseif q <= 500 then
    local t = (q - 200) / 300
    return round(c200 + t * (c500 - c200))
  elseif q <= 1000 then
    local t = (q - 500) / 500
    return round(c500 + t * (c1000 - c500))
  end
  return c1000
end

local function formatThousands(n)
  local s = tostring(math_floor(n))
  local out = s:reverse():gsub("(%d%d%d)", "%1,"):reverse()
  if out:sub(1, 1) == "," then
    out = out:sub(2)
  end
  return out
end

--- Plain-text copper formatting (matching apps/forever-craft/src/lib/format.ts).
function Pricing.FormatCopperPlain(copper)
  if not copper or copper ~= copper then
    return "--"
  end
  local neg = copper < 0
  local rounded = round(math_abs(copper))
  local g = math_floor(rounded / 10000)
  local s = math_floor((rounded % 10000) / 100)
  local c = rounded % 100
  local sign = neg and "-" or ""
  if g > 0 then
    return string_format("%s%sg %02ds", sign, formatThousands(g), s)
  elseif s > 0 then
    if c > 0 then
      return string_format("%s%ds %02dc", sign, s, c)
    end
    return string_format("%s%ds", sign, s)
  end
  return string_format("%s%dc", sign, c)
end

--- Duration formatting matching src/lib/format.ts formatDuration(ms).
function Pricing.FormatDuration(ms)
  if not ms or ms ~= ms or ms <= 0 then
    return "0s"
  end
  local totalSec = math_max(1, round(ms / 1000))
  if totalSec < 60 then
    return string_format("%ds", totalSec)
  end
  local totalMin = math_floor(totalSec / 60)
  local remSec = totalSec % 60
  if totalMin < 60 then
    if totalMin < 10 and remSec >= 10 then
      return string_format("%dm %ds", totalMin, remSec)
    end
    return string_format("%dm", totalMin)
  end
  local hours = math_floor(totalMin / 60)
  local remMin = totalMin % 60
  if remMin > 0 then
    return string_format("%dh %dm", hours, remMin)
  end
  return string_format("%dh", hours)
end

--- WoW color-coded currency string matching Currency.tsx tokens (#f2c95c, #cfd5e2, #d68c5e, #34d399).
function Pricing.FormatCopper(copper, opts)
  if not copper or copper ~= copper then
    return "|cff7c8496--|r"
  end
  opts = opts or {}
  local neg = copper < 0
  local rounded = round(math_abs(copper))
  local g = math_floor(rounded / 10000)
  local s = math_floor((rounded % 10000) / 100)
  local c = rounded % 100

  if g == 0 and s == 0 and c == 0 then
    return "|cff7c84960c|r"
  end

  local creditTone = opts.creditTone
  local muted = opts.muted
  local showMinus = opts.forceMinus or neg

  local gCol = creditTone and "34d399" or (muted and "c9b374" or "f2c95c")
  local sCol = creditTone and "6ee7b7" or (muted and "9ca3b2" or "cfd5e2")
  local cCol = creditTone and "6ee7b7" or (muted and "9c7961" or "d68c5e")
  local mCol = creditTone and "34d399" or "9ca3b2"

  local parts = {}
  if showMinus then
    parts[#parts + 1] = "|cff" .. mCol .. "-|r"
  end
  if g > 0 then
    parts[#parts + 1] = string_format("|cff%s%sg|r", gCol, formatThousands(g))
  end
  if g > 0 or s > 0 then
    local sText = g > 0 and string_format("%02d", s) or tostring(s)
    parts[#parts + 1] = string_format("|cff%s%ss|r", sCol, sText)
  end
  if g == 0 and (c > 0 or s == 0) then
    local cText = s > 0 and string_format("%02d", c) or tostring(c)
    parts[#parts + 1] = string_format("|cff%s%sc|r", cCol, cText)
  end

  return table.concat(parts, " ")
end
