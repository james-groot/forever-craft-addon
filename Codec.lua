-- Codec.lua — Shared FC1 config import/export string & TSM shopping formatter
-- Format: FC1:<profession>:<from>:<to>:<overtime>:<vendorDiscount>:<trainerOnly 0|1>:<green none|light|full>:<risk expected|safe|worst>:<ahResale 0|1>
local _, ns = ...

local Codec = {}
ns.Codec = Codec

local VALID_GREEN = { none = true, light = true, full = true }
local VALID_RISK = { expected = true, safe = true, worst = true }

function Codec.EncodeConfig(opts)
  return string.format(
    "FC1:%s:%d:%d:%d:%d:%d:%s:%s:%d",
    opts.profession or "tailoring",
    math.max(1, math.min(299, math.floor(opts.fromSkill or 1))),
    math.max(2, math.min(300, math.floor(opts.toSkill or 300))),
    math.max(0, math.min(5, math.floor(opts.workingOvertimeRank or 5))),
    opts.vendorDiscountPct == 20 and 20 or (opts.vendorDiscountPct == 10 and 10 or 0),
    opts.trainerOnly ~= false and 1 or 0,
    VALID_GREEN[opts.greenTolerance] and opts.greenTolerance or "full",
    VALID_RISK[opts.rngRisk] and opts.rngRisk or "expected",
    opts.includeAhResale and 1 or 0
  )
end

function Codec.DecodeConfig(str)
  if type(str) ~= "string" then
    return nil, "Empty string"
  end
  local trimmed = str:match("^%s*(.-)%s*$")
  local parts = {}
  for token in trimmed:gmatch("[^:]+") do
    parts[#parts + 1] = token
  end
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

  if not fromSkill or not toSkill or not overtime or not vendorDisc then
    return nil, "Invalid numeric fields in FC1 string"
  end

  fromSkill = math.max(1, math.min(299, math.floor(fromSkill)))
  toSkill = math.max(fromSkill + 1, math.min(300, math.floor(toSkill)))

  return {
    profession = prof,
    fromSkill = fromSkill,
    toSkill = toSkill,
    workingOvertimeRank = math.max(0, math.min(5, math.floor(overtime))),
    vendorDiscountPct = vendorDisc >= 20 and 20 or (vendorDisc >= 10 and 10 or 0),
    trainerOnly = trainerFlag ~= 0,
    greenTolerance = VALID_GREEN[green] and green or "full",
    rngRisk = VALID_RISK[risk] and risk or "expected",
    includeAhResale = resaleFlag == 1,
  }, nil
end

function Codec.FormatTsmString(ahShoppingList)
  local parts = {}
  for i = 1, #ahShoppingList do
    local item = ahShoppingList[i]
    if (item.toBuy or item.quantity or 0) > 0 then
      parts[#parts + 1] = item.name .. "/exact"
    end
  end
  return table.concat(parts, ";")
end
