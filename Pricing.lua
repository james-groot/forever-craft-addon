-- Pricing.lua — Order-book marginal cost curves and WoW currency formatting (Lua 5.1)
local _, ns = ...

local Pricing = {}
ns.Pricing = Pricing

local math_floor = math.floor
local math_ceil = math.ceil
local math_abs = math.abs
local math_min = math.min
local math_max = math.max
local huge = math.huge
local table_sort = table.sort
local string_format = string.format

local EMPTY_OPTS = {}
local CURVE_TARGETS = { 10, 50, 200, 500, 1000 }

local function isFinite(x)
  return type(x) == "number" and x == x and x ~= huge and x ~= -huge
end

local function round(x)
  if x >= 0 then
    return math_floor(x + 0.5)
  end
  return math_ceil(x - 0.5)
end
Pricing.Round = round

local function cmpListingPrice(a, b)
  return a.unitPrice < b.unitPrice
end

--- Build a compact 7-tuple marginal cost curve from raw buyout listings.
--- rawListings: array of { unitPrice = number, quantity = number }
--- returns: { c10, c50, c200, c500, c1000, med, vol } or nil
function Pricing.BuildCurveFromListings(rawListings)
  if type(rawListings) ~= "table" or #rawListings == 0 then
    return nil
  end

  local listings = {}
  local n = 0
  local totalVol = 0
  for i = 1, #rawListings do
    local l = rawListings[i]
    if l then
      local up = l.unitPrice
      local qty = l.quantity
      if up and up > 0 and up < huge and qty and qty > 0 and qty < huge then
        n = n + 1
        listings[n] = l
        totalVol = totalVol + qty
      end
    end
  end

  if n == 0 or totalVol <= 0 then
    return nil
  end

  table_sort(listings, cmpListingPrice)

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
  local outlierCap = median * 10
  local cappedMax = math_min(maxUnit, outlierCap)
  local tailUnit = round(math_max(median, math_min(cappedMax * 1.15, median * 3)))

  -- Single forward sweep over sorted listings for targets 10, 50, 200, 500, 1000
  local out = { 0, 0, 0, 0, 0, round(median), totalVol }
  local cumQty = 0
  local cumCost = 0
  local li = 1
  local lRem = listings[1].quantity
  local lPrice = listings[1].unitPrice
  if lPrice > outlierCap then lPrice = outlierCap end

  for ti = 1, 5 do
    local targetQty = CURVE_TARGETS[ti]
    while cumQty < targetQty and li <= n do
      local need = targetQty - cumQty
      local take = (need < lRem) and need or lRem
      cumCost = cumCost + take * lPrice
      cumQty = cumQty + take
      lRem = lRem - take
      if lRem <= 0 then
        li = li + 1
        if li <= n then
          local nl = listings[li]
          lRem = nl.quantity
          lPrice = nl.unitPrice
          if lPrice > outlierCap then lPrice = outlierCap end
        end
      end
    end
    local totalCost = cumCost
    if cumQty < targetQty then
      totalCost = totalCost + (targetQty - cumQty) * tailUnit
    end
    out[ti] = round(totalCost / targetQty)
  end

  return out
end

--- Build a synthetic curve from a single scalar AH price (used by Auctionator / TSM / aux bridges).
function Pricing.CurveFromScalar(unitPrice, vol)
  if not isFinite(unitPrice) or unitPrice <= 0 then
    return nil
  end
  local p = round(unitPrice)
  return { p, p, p, p, p, p, (isFinite(vol) and vol > 0) and vol or 50 }
end

--- Query marginal unit cost for an arbitrary quantity from a curve tuple {c10,c50,c200,c500,c1000,med,vol}.
function Pricing.UnitCostForQuantity(curve, quantity)
  if not curve then
    return nil
  end
  local tCurve = type(curve)
  if tCurve == "number" then
    return isFinite(curve) and round(curve) or nil
  end
  if tCurve ~= "table" then
    return nil
  end
  local c10 = curve[1]
  if not isFinite(c10) then
    return nil
  end
  local q = (type(quantity) == "number" and quantity == quantity and quantity > 1) and quantity or 1
  if q <= 10 then
    return c10
  elseif q <= 50 then
    local c50 = isFinite(curve[2]) and curve[2] or c10
    local t = (q - 10) / 40
    return round(c10 + t * (c50 - c10))
  elseif q <= 200 then
    local c50 = isFinite(curve[2]) and curve[2] or c10
    local c200 = isFinite(curve[3]) and curve[3] or c50
    local t = (q - 50) / 150
    return round(c50 + t * (c200 - c50))
  elseif q <= 500 then
    local c200 = isFinite(curve[3]) and curve[3] or (isFinite(curve[2]) and curve[2] or c10)
    local c500 = isFinite(curve[4]) and curve[4] or c200
    local t = (q - 200) / 300
    return round(c200 + t * (c500 - c200))
  elseif q <= 1000 then
    local c500 = isFinite(curve[4]) and curve[4] or (isFinite(curve[3]) and curve[3] or (isFinite(curve[2]) and curve[2] or c10))
    local c1000 = isFinite(curve[5]) and curve[5] or c500
    local t = (q - 500) / 500
    return round(c500 + t * (c1000 - c500))
  end
  return isFinite(curve[5]) and curve[5]
    or (isFinite(curve[4]) and curve[4]
      or (isFinite(curve[3]) and curve[3]
        or (isFinite(curve[2]) and curve[2] or c10)))
end

local function formatThousands(n)
  local fl = math_floor(n)
  if fl < 1000 then
    return tostring(fl)
  end
  local s = tostring(fl)
  local out = s:reverse():gsub("(%d%d%d)", "%1,"):reverse()
  if out:sub(1, 1) == "," then
    out = out:sub(2)
  end
  return out
end

--- Plain-text copper formatting (matching apps/forever-craft/src/lib/format.ts).
function Pricing.FormatCopperPlain(copper)
  if not isFinite(copper) then
    return "--"
  end
  local rounded = round(math_abs(copper))
  if rounded == 0 then
    return "0c"
  end
  local neg = copper < 0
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
  if not isFinite(ms) or ms <= 0 then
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
  if not isFinite(copper) then
    return "|cff7c8496--|r"
  end
  local rounded = round(math_abs(copper))
  if rounded == 0 then
    return "|cff7c84960c|r"
  end

  opts = opts or EMPTY_OPTS
  local g = math_floor(rounded / 10000)
  local s = math_floor((rounded % 10000) / 100)
  local c = rounded % 100

  local creditTone = opts.creditTone
  local muted = opts.muted
  local showMinus = opts.forceMinus or (copper < 0)

  local gCol = creditTone and "34d399" or (muted and "c9b374" or "f2c95c")
  local sCol = creditTone and "6ee7b7" or (muted and "9ca3b2" or "cfd5e2")
  local cCol = creditTone and "6ee7b7" or (muted and "9c7961" or "d68c5e")

  local prefix = ""
  if showMinus then
    local mCol = creditTone and "34d399" or "9ca3b2"
    prefix = "|cff" .. mCol .. "-|r "
  end

  if g > 0 then
    return string_format("%s|cff%s%sg|r |cff%s%02ds|r", prefix, gCol, formatThousands(g), sCol, s)
  elseif s > 0 then
    if c > 0 then
      return string_format("%s|cff%s%ds|r |cff%s%02dc|r", prefix, sCol, s, cCol, c)
    end
    return string_format("%s|cff%s%ds|r", prefix, sCol, s)
  end
  return string_format("%s|cff%s%dc|r", prefix, cCol, c)
end
