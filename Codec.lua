-- Codec.lua — Shared FC1 config import/export string & TSM shopping formatter
-- Base format: FC1:<profession>:<from>:<to>:<overtime>:<vendorDiscount>:<trainerOnly 0|1>:<green none|light|full>:<risk expected|safe|worst>:<ahResale 0|1>
-- Extended (when Phase 2/3 opts active): ...:<timeVal 0|30|60|120>:<de 0|1>:<deRisk expected|safe>
local _, ns = ...

local Codec = {}
ns.Codec = Codec

local VALID_GREEN = { none = true, light = true, full = true }
local VALID_RISK = { expected = true, safe = true, worst = true }
local VALID_TIME = { [0] = true, [30] = true, [60] = true, [120] = true }
local VALID_DE_RISK = { expected = true, safe = true, unlucky = true }
local MAX_PINNED_SEGMENTS = 50
local huge = math.huge

local function isFinite(n)
  return type(n) == "number" and n == n and n ~= huge and n ~= -huge
end

local function normalizeTimeValue(raw)
  local n = tonumber(raw)
  if isFinite(n) and VALID_TIME[n] then
    return n
  end
  return 0
end

local function clampInt(raw, lo, hi)
  if not isFinite(raw) then
    return lo
  end
  return math.max(lo, math.min(hi, math.floor(raw)))
end

local function splitByColon(str)
  local out = {}
  local start = 1
  local len = #str
  while true do
    local pos = str:find(":", start, true)
    if not pos then
      out[#out + 1] = str:sub(start)
      break
    end
    out[#out + 1] = str:sub(start, pos - 1)
    start = pos + 1
    if start > len + 1 then
      break
    end
  end
  return out
end

local function encodePinnedSegments(segs)
  if type(segs) ~= "table" or #segs == 0 then
    return "_"
  end
  local parts = {}
  local limit = math.min(#segs, MAX_PINNED_SEGMENTS)
  for i = 1, limit do
    local s = segs[i]
    if
      type(s) == "table"
      and isFinite(s.fromSkill)
      and isFinite(s.toSkill)
      and isFinite(s.recipeId)
    then
      local f = clampInt(s.fromSkill, 1, 299)
      local t = clampInt(s.toSkill, 2, 300)
      local rid = math.floor(s.recipeId)
      if t > f and rid > 0 then
        parts[#parts + 1] = string.format("%d-%d-%d", f, t, rid)
      end
    end
  end
  return #parts > 0 and table.concat(parts, ",") or "_"
end

local function decodePinnedSegments(raw)
  if type(raw) ~= "string" or raw == "" or raw == "_" then
    return nil
  end
  local out = {}
  for entry in raw:gmatch("[^,]+") do
    if #out >= MAX_PINNED_SEGMENTS then
      break
    end
    local f, t, rid = entry:match("^(%d+)%-(%d+)%-(%d+)$")
    if f and t and rid then
      local fNum = tonumber(f)
      local tNum = tonumber(t)
      local ridNum = tonumber(rid)
      if isFinite(fNum) and isFinite(tNum) and isFinite(ridNum) and ridNum > 0 and ridNum <= 100000000 then
        local fromSkill = clampInt(fNum, 1, 299)
        local toSkill = clampInt(tNum, 2, 300)
        if toSkill > fromSkill then
          out[#out + 1] = { fromSkill = fromSkill, toSkill = toSkill, recipeId = math.floor(ridNum) }
        end
      end
    end
  end
  return #out > 0 and out or nil
end

function Codec.EncodeConfig(opts)
  if type(opts) ~= "table" then
    opts = {}
  end
  local timeVal = normalizeTimeValue(opts.timeValueGoldPerHour or 0)
  local deFlag = opts.includeDisenchant == true and 1 or 0
  local deRisk = VALID_DE_RISK[opts.deRisk] and opts.deRisk or "expected"

  local rawFrom = isFinite(opts.fromSkill) and opts.fromSkill or 1
  local rawTo = isFinite(opts.toSkill) and opts.toSkill or 300
  local rawOt = isFinite(opts.workingOvertimeRank) and opts.workingOvertimeRank or 5
  local fromSkill = math.max(1, math.min(299, math.floor(rawFrom)))
  local toSkill = math.max(fromSkill + 1, math.min(300, math.floor(rawTo)))
  local prof = type(opts.profession) == "string" and opts.profession ~= "" and opts.profession or "tailoring"
  local base = string.format(
    "FC1:%s:%d:%d:%d:%d:%d:%s:%s:%d",
    prof,
    fromSkill,
    toSkill,
    math.max(0, math.min(5, math.floor(rawOt))),
    opts.vendorDiscountPct == 20 and 20 or (opts.vendorDiscountPct == 10 and 10 or 0),
    opts.trainerOnly ~= false and 1 or 0,
    VALID_GREEN[opts.greenTolerance] and opts.greenTolerance or "full",
    VALID_RISK[opts.rngRisk] and opts.rngRisk or "safe",
    opts.includeAhResale and 1 or 0
  )

  local hasMaxR = isFinite(opts.maxRecipes) and opts.maxRecipes >= 1
  local hasGS = isFinite(opts.goldSpeed)
  local hasAfk = isFinite(opts.afkWeight) and opts.afkWeight > 0
  local pinsEnc = encodePinnedSegments(opts.pinnedSegments)
  local hasV2 = hasMaxR or hasGS or hasAfk or pinsEnc ~= "_"

  if not hasV2 and timeVal == 0 and deFlag == 0 and deRisk == "expected" then
    return base
  end
  local ext = string.format("%s:%d:%d:%s", base, timeVal, deFlag, deRisk)
  if not hasV2 then
    return ext
  end
  local maxR = hasMaxR and clampInt(opts.maxRecipes, 1, 100) or 0
  local gs = hasGS and clampInt(opts.goldSpeed, 0, 100) or -1
  local afk = hasAfk and clampInt(opts.afkWeight, 0, 100) or 0
  return string.format("%s:%d:%d:%d:%s", ext, maxR, gs, afk, pinsEnc)
end

function Codec.DecodeConfig(str)
  if type(str) ~= "string" then
    return nil, "Empty string"
  end
  local trimmed = str:match("^%s*(.-)%s*$")
  if trimmed == "" then
    return nil, "Empty string"
  end
  local parts = splitByColon(trimmed)
  if parts[1] ~= "FC1" or #parts < 10 then
    return nil, "Expected a Forever Craft config string starting with FC1:"
  end

  local prof = parts[2]
  if not (ns.PROFESSION_MAP and ns.PROFESSION_MAP[prof]) then
    return nil, "Unknown profession: " .. tostring(prof)
  end

  local fromSkill = tonumber(parts[3])
  local toSkill = tonumber(parts[4])
  local overtime = tonumber(parts[5])
  local vendorDisc = tonumber(parts[6])
  local trainerFlag = tonumber(parts[7])
  local green = parts[8]
  local risk = parts[9]
  local resaleFlag = tonumber(parts[10])

  if
    not isFinite(fromSkill)
    or not isFinite(toSkill)
    or not isFinite(overtime)
    or not isFinite(vendorDisc)
    or not isFinite(trainerFlag)
    or not isFinite(resaleFlag)
  then
    return nil, "Invalid numeric fields in FC1 string"
  end

  fromSkill = math.max(1, math.min(299, math.floor(fromSkill)))
  toSkill = math.max(fromSkill + 1, math.min(300, math.floor(toSkill)))

  local timeVal = parts[11] ~= nil and normalizeTimeValue(parts[11]) or 0
  local includeDe = tonumber(parts[12]) == 1
  local deRisk = VALID_DE_RISK[parts[13]] and parts[13] or "expected"

  local cfg = {
    profession = prof,
    fromSkill = fromSkill,
    toSkill = toSkill,
    workingOvertimeRank = math.max(0, math.min(5, math.floor(overtime))),
    vendorDiscountPct = vendorDisc >= 20 and 20 or (vendorDisc >= 10 and 10 or 0),
    trainerOnly = trainerFlag ~= 0,
    greenTolerance = VALID_GREEN[green] and green or "full",
    rngRisk = VALID_RISK[risk] and risk or "safe",
    includeAhResale = resaleFlag == 1,
    timeValueGoldPerHour = timeVal,
    includeDisenchant = includeDe,
    deRisk = deRisk,
  }

  if #parts >= 14 then
    local maxRRaw = tonumber(parts[14])
    if isFinite(maxRRaw) and maxRRaw >= 1 then
      cfg.maxRecipes = clampInt(maxRRaw, 1, 100)
    else
      cfg.maxRecipes = nil
    end
    if parts[15] ~= nil and parts[15] ~= "" then
      local gsRaw = tonumber(parts[15])
      if isFinite(gsRaw) and gsRaw >= 0 then
        cfg.goldSpeed = clampInt(gsRaw, 0, 100)
      end
    end
    if parts[16] ~= nil and parts[16] ~= "" then
      local afkRaw = tonumber(parts[16])
      if isFinite(afkRaw) and afkRaw >= 0 then
        cfg.afkWeight = clampInt(afkRaw, 0, 100)
      end
    end
    local pins = decodePinnedSegments(parts[17])
    if pins then
      cfg.pinnedSegments = pins
    end
  end

  return cfg, nil
end

function Codec.FormatTsmString(ahShoppingList)
  if type(ahShoppingList) ~= "table" then
    return ""
  end
  local parts = {}
  for i = 1, #ahShoppingList do
    local item = ahShoppingList[i]
    if type(item) == "table" and type(item.name) == "string" and item.name ~= "" then
      local eff = ns.GetEffectiveShoppingItem and ns.GetEffectiveShoppingItem(item) or nil
      local rem = eff and eff.remaining or (item.toBuy or item.quantity or 0)
      if rem > 0 then
        parts[#parts + 1] = item.name .. "/exact"
      end
    end
  end
  return table.concat(parts, ";")
end
