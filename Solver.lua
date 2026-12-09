-- Solver.lua — Exact Lua 5.1 port of apps/forever-craft/src/lib/optimizer.ts
-- 3-pass fixed-point DP with intermediate reuse coupling, order-book curves,
-- closed-loop geometric RNG risk margins, Working Overtime, pattern amortization,
-- Enchanting rod milestones, and optional live bag subtraction.
local _, ns = ...

local Solver = {}
ns.Solver = Solver

local math_floor = math.floor
local math_ceil = math.ceil
local math_max = math.max
local math_min = math.min
local math_sqrt = math.sqrt
local table_sort = table.sort
local table_concat = table.concat
local huge = math.huge

local SWITCH_PENALTY_COPPER = 8
local AH_CUT_MULTIPLIER = 0.95
local LIQUID_RESALE_MIN_SOLD_PER_DAY = 15
local LIQUID_RESALE_MIN_VOL = 10

local GREEN_MIN_PROB = {
  none = 0.65,
  light = 0.25,
  full = 0.01,
}
Solver.GREEN_MIN_PROB = GREEN_MIN_PROB

local RNG_RISK_Z = {
  expected = 0,
  safe = 1,
  worst = 2,
}
Solver.RNG_RISK_Z = RNG_RISK_Z

-- Recipe tuple indices (must match scripts/build-addon.ts)
local R_ID = 1
local R_NAME = 2
local R_MIN = 3
local R_YELLOW = 4
local R_GREY = 5
local R_MATS = 6
local R_OUTQTY = 7
local R_RESULT = 8
local R_SOURCE = 9
local R_PATID = 10
local R_PATNAME = 11
local R_PATVPRICE = 12
local R_PATLIM = 13
local R_FACTION = 14
local R_COOLDOWN = 15
local R_STATIONS = 16
local R_NOTE = 17
local R_CASTMS = 18

-- Item tuple indices: { name, sellPrice, vendorPrice, limitedVendor, isBop, isBag }
local I_NAME = 1
local I_SELL = 2
local I_VENDOR = 3
local I_BOP = 5
local I_ISBAG = 6

-- Result tuple indices: { itemId, name, sellPrice, quality, isLiquidCandidate, itemLevel, deClass, nonStackable }
local RES_ID = 1
local RES_NAME = 2
local RES_SELL = 3
local RES_QUAL = 4
local RES_LIQUID = 5
local RES_ILVL = 6
local RES_DECLASS = 7
local RES_NONSTACK = 8

local DISENCHANT_MAT_NAMES = {
  [10940] = "Strange Dust",
  [11083] = "Soul Dust",
  [11137] = "Vision Dust",
  [11176] = "Dream Dust",
  [16204] = "Illusion Dust",
  [10938] = "Lesser Magic Essence",
  [10939] = "Greater Magic Essence",
  [10998] = "Lesser Astral Essence",
  [11082] = "Greater Astral Essence",
  [11134] = "Lesser Mystic Essence",
  [11135] = "Greater Mystic Essence",
  [11174] = "Lesser Nether Essence",
  [11175] = "Greater Nether Essence",
  [16202] = "Lesser Eternal Essence",
  [16203] = "Greater Eternal Essence",
  [10978] = "Small Glimmering Shard",
  [11084] = "Large Glimmering Shard",
  [11138] = "Small Glowing Shard",
  [11139] = "Large Glowing Shard",
  [11177] = "Small Radiant Shard",
  [11178] = "Large Radiant Shard",
  [14343] = "Small Brilliant Shard",
  [14344] = "Large Brilliant Shard",
  [20725] = "Nexus Crystal",
}

local UNCOMMON_BRACKETS = {
  { maxIlvl = 15, dustId = 10940, dustMin = 1, dustMax = 2, essenceId = 10938, essenceMin = 1, essenceMax = 2, shardId = nil, armorP = { 0.8, 0.2, 0 }, weaponP = { 0.2, 0.8, 0 } },
  { maxIlvl = 20, dustId = 10940, dustMin = 2, dustMax = 3, essenceId = 10939, essenceMin = 1, essenceMax = 2, shardId = 10978, armorP = { 0.75, 0.2, 0.05 }, weaponP = { 0.2, 0.75, 0.05 } },
  { maxIlvl = 25, dustId = 10940, dustMin = 4, dustMax = 6, essenceId = 10998, essenceMin = 1, essenceMax = 2, shardId = 10978, armorP = { 0.75, 0.15, 0.1 }, weaponP = { 0.15, 0.75, 0.1 } },
  { maxIlvl = 30, dustId = 11083, dustMin = 1, dustMax = 2, essenceId = 11082, essenceMin = 1, essenceMax = 2, shardId = 11084, armorP = { 0.75, 0.2, 0.05 }, weaponP = { 0.2, 0.75, 0.05 } },
  { maxIlvl = 35, dustId = 11083, dustMin = 2, dustMax = 5, essenceId = 11134, essenceMin = 1, essenceMax = 2, shardId = 11138, armorP = { 0.75, 0.2, 0.05 }, weaponP = { 0.2, 0.75, 0.05 } },
  { maxIlvl = 40, dustId = 11137, dustMin = 1, dustMax = 2, essenceId = 11135, essenceMin = 1, essenceMax = 2, shardId = 11139, armorP = { 0.75, 0.2, 0.05 }, weaponP = { 0.2, 0.75, 0.05 } },
  { maxIlvl = 45, dustId = 11137, dustMin = 2, dustMax = 5, essenceId = 11174, essenceMin = 1, essenceMax = 2, shardId = 11177, armorP = { 0.75, 0.2, 0.05 }, weaponP = { 0.2, 0.75, 0.05 } },
  { maxIlvl = 50, dustId = 11176, dustMin = 1, dustMax = 2, essenceId = 11175, essenceMin = 1, essenceMax = 2, shardId = 11178, armorP = { 0.75, 0.2, 0.05 }, weaponP = { 0.2, 0.75, 0.05 } },
  { maxIlvl = 55, dustId = 11176, dustMin = 2, dustMax = 5, essenceId = 16202, essenceMin = 1, essenceMax = 2, shardId = 14343, armorP = { 0.75, 0.2, 0.05 }, weaponP = { 0.2, 0.75, 0.05 } },
  { maxIlvl = 60, dustId = 16204, dustMin = 1, dustMax = 2, essenceId = 16203, essenceMin = 1, essenceMax = 2, shardId = 14344, armorP = { 0.75, 0.2, 0.05 }, weaponP = { 0.2, 0.75, 0.05 } },
  { maxIlvl = 999, dustId = 16204, dustMin = 2, dustMax = 5, essenceId = 16203, essenceMin = 2, essenceMax = 3, shardId = 14344, armorP = { 0.75, 0.2, 0.05 }, weaponP = { 0.2, 0.75, 0.05 } },
}

local RARE_SHARDS = {
  { maxIlvl = 25, shardId = 10978, nexusP = 0 },
  { maxIlvl = 30, shardId = 11084, nexusP = 0 },
  { maxIlvl = 35, shardId = 11138, nexusP = 0 },
  { maxIlvl = 40, shardId = 11139, nexusP = 0 },
  { maxIlvl = 45, shardId = 11177, nexusP = 0 },
  { maxIlvl = 50, shardId = 11178, nexusP = 0 },
  { maxIlvl = 55, shardId = 14343, nexusP = 0 },
  { maxIlvl = 999, shardId = 14344, nexusP = 0.005 },
}

local function round(x)
  if x >= 0 then
    return math_floor(x + 0.5)
  end
  return math_ceil(x - 0.5)
end

local function round1(x)
  return math_floor(x * 10 + 0.5) / 10
end

function Solver.SkillUpProbability(recipe, skill, workingOvertimeRank)
  local minS = recipe[R_MIN]
  local greyS = recipe[R_GREY]
  if skill < minS or skill >= greyS then
    return 0
  end
  local yellowS = recipe[R_YELLOW]
  if skill < yellowS then
    return 1.0
  end
  local denom = greyS - yellowS
  if denom <= 0 then
    return 0
  end
  local base = (greyS - skill) / denom
  if base <= 0 then
    return 0
  end
  local clampedRank = math_max(0, math_min(5, round(workingOvertimeRank or 0)))
  local mult = 1 + clampedRank * 0.04
  return math_min(1.0, base * mult)
end

function Solver.SkillUpStatsAtSkill(recipe, skill, workingOvertimeRank)
  local p = Solver.SkillUpProbability(recipe, skill, workingOvertimeRank)
  if p <= 0 then
    return 0, huge, huge
  end
  local mean = 1 / p
  local variance = (p >= 1.0) and 0 or ((1 - p) / (p * p))
  return p, mean, variance
end

function Solver.RiskAdjustedCraftsAtSkill(recipe, skill, workingOvertimeRank, rngRisk)
  local p, mean, variance = Solver.SkillUpStatsAtSkill(recipe, skill, workingOvertimeRank)
  if p <= 0 then
    return huge
  end
  local z = RNG_RISK_Z[rngRisk] or 0
  if z <= 0 or variance <= 0 then
    return mean
  end
  return mean + z * 0.28 * math_sqrt(variance)
end

local function getVendorPrice(item, vendorDiscountPct)
  if not item then
    return nil
  end
  local vp = item[I_VENDOR]
  if not vp or vp <= 0 then
    return nil
  end
  local mult = math_max(0.7, 1 - math_max(0, vendorDiscountPct or 0) / 100)
  return math_max(1, round(vp * mult))
end

local function copySetWith(set, key)
  local nextSet = {}
  if set then
    for k, v in pairs(set) do
      nextSet[k] = v
    end
  end
  nextSet[key] = true
  return nextSet
end

local function getDisenchantBranches(itemLevel, quality, category)
  if quality == 2 then
    local b = UNCOMMON_BRACKETS[#UNCOMMON_BRACKETS]
    for i = 1, #UNCOMMON_BRACKETS do
      if itemLevel <= UNCOMMON_BRACKETS[i].maxIlvl then
        b = UNCOMMON_BRACKETS[i]
        break
      end
    end
    local probs = (category == "weapon") and b.weaponP or b.armorP
    local out = {
      { itemId = b.dustId, probability = probs[1], minQty = b.dustMin, maxQty = b.dustMax },
      { itemId = b.essenceId, probability = probs[2], minQty = b.essenceMin, maxQty = b.essenceMax },
    }
    if b.shardId and probs[3] > 0 then
      out[#out + 1] = { itemId = b.shardId, probability = probs[3], minQty = 1, maxQty = 1 }
    end
    return out
  elseif quality == 3 then
    local r = RARE_SHARDS[#RARE_SHARDS]
    for i = 1, #RARE_SHARDS do
      if itemLevel <= RARE_SHARDS[i].maxIlvl then
        r = RARE_SHARDS[i]
        break
      end
    end
    local out = {
      { itemId = r.shardId, probability = 1 - r.nexusP, minQty = 1, maxQty = 1 },
    }
    if r.nexusP > 0 then
      out[#out + 1] = { itemId = 20725, probability = r.nexusP, minQty = 1, maxQty = 1 }
    end
    return out
  end

  if itemLevel <= 55 then
    return { { itemId = 14344, probability = 1, minQty = 2, maxQty = 4 } }
  end
  return { { itemId = 20725, probability = 1, minQty = 1, maxQty = 1 } }
end

local function evaluateDisenchantResult(res, priceLookup, isBop)
  if not res or isBop then
    return nil
  end
  local category = res[RES_DECLASS]
  local ilvl = res[RES_ILVL]
  local qual = res[RES_QUAL] or 1
  if not category or not ilvl or ilvl <= 0 or qual < 2 then
    return nil
  end

  local branches = getDisenchantBranches(ilvl, qual, category)
  local evPerItem = 0
  local secondMoment = 0
  local yields = {}

  for i = 1, #branches do
    local b = branches[i]
    local curve = priceLookup(b.itemId)
    local unitAhNet = curve and math_floor(math_min(curve[1], curve[6]) * AH_CUT_MULTIPLIER) or 0
    local meanQ = (b.minQty + b.maxQty) / 2
    local span = b.maxQty - b.minQty + 1
    local varQ = (span * span - 1) / 12
    local eq2 = meanQ * meanQ + varQ

    evPerItem = evPerItem + b.probability * meanQ * unitAhNet
    secondMoment = secondMoment + b.probability * eq2 * unitAhNet * unitAhNet

    yields[#yields + 1] = {
      itemId = b.itemId,
      name = DISENCHANT_MAT_NAMES[b.itemId] or ("Item " .. tostring(b.itemId)),
      probability = b.probability,
      minQty = b.minQty,
      maxQty = b.maxQty,
      unitAhNet = unitAhNet,
    }
  end

  local varPerItem = math_max(0, secondMoment - evPerItem * evPerItem)
  return {
    category = category,
    itemLevel = ilvl,
    evPerItem = evPerItem,
    varPerItem = varPerItem,
    sigmaPerItem = math_sqrt(varPerItem),
    yields = yields,
  }
end

local function resolveStepDisenchantInfo(evalResult, vendorPerItem, count, deRisk)
  if not evalResult then
    return nil
  end
  local z = (deRisk == "safe") and 1 or 0
  local n = math_max(0, count)
  local expectedTotal = round(n * evalResult.evPerItem)
  local riskAdjustedTotal = math_max(0, round(n * evalResult.evPerItem - z * math_sqrt(n * evalResult.varPerItem)))
  local vendorTotal = n * vendorPerItem
  local usedDe = (n > 0) and (riskAdjustedTotal > vendorTotal)
  local skipReason = nil
  if not usedDe and n > 0 then
    skipReason = (expectedTotal <= vendorTotal) and "vendor_higher" or "small_batch_risk"
  end

  return {
    eligible = true,
    itemLevel = evalResult.itemLevel,
    category = evalResult.category,
    vendorPerItem = vendorPerItem,
    evPerItem = round(evalResult.evPerItem),
    sigmaPerItem = round(evalResult.sigmaPerItem),
    expectedTotal = expectedTotal,
    riskAdjustedTotal = riskAdjustedTotal,
    vendorTotal = vendorTotal,
    usedDe = usedDe,
    skipReason = skipReason,
    yields = evalResult.yields,
  }
end

--- Main optimizer entrypoint.
--- priceLookup: function(itemId) -> curve tuple {c10,c50,c200,c500,c1000,med,vol,soldPerDay?} or nil
--- priceSourceKind: "blizzard" | "scan" | "aux" | "auctionator" | "tsm" | "forever-ah"
--- options: {
---   profession, fromSkill, toSkill, faction,
---   workingOvertimeRank, vendorDiscountPct,
---   trainerOnly, greenTolerance, rngRisk, includeAhResale, useBags
--- }
--- ownedCounts: optional table { [itemId] = count } from bags/bank
function Solver.OptimizeRoute(priceLookup, priceSourceKind, options, ownedCounts)
  local UnitCostForQuantity = ns.Pricing.UnitCostForQuantity
  local Items = ns.Items or {}

  local profession = options.profession or "tailoring"
  local fromSkill = math_max(1, math_min(299, math_floor(options.fromSkill or 1)))
  local toSkill = math_max(fromSkill + 1, math_min(300, math_floor(options.toSkill or 300)))
  local faction = options.faction or "alliance"
  local workingOvertimeRank = options.workingOvertimeRank or 5
  local vendorDiscountPct = options.vendorDiscountPct or 0
  local trainerOnly = options.trainerOnly ~= false
  local greenTolerance = options.greenTolerance or "full"
  local rngRisk = options.rngRisk or "expected"
  local includeAhResale = options.includeAhResale == true
  local tvRaw = options.timeValueGoldPerHour or 0
  local timeValueGoldPerHour = (tvRaw == 30 or tvRaw == 60 or tvRaw == 120) and tvRaw or 0
  local includeDisenchant = options.includeDisenchant == true
  local deRisk = (options.deRisk == "safe") and "safe" or "expected"
  local deZ = (deRisk == "safe") and 1 or 0
  local useBags = options.useBags == true
  local bagAware = options.bagAware == true and useBags
  local itemDispositions = type(options.itemDispositions) == "table" and options.itemDispositions or {}
  local excludedItems = type(options.excludedItems) == "table" and options.excludedItems or {}
  ownedCounts = ownedCounts or {}

  local rawRecipes = (ns.RecipesByProfession and ns.RecipesByProfession[profession]) or {}

  -- Filter recipes by faction & exclude long cooldowns (>= 1h)
  local profRecipes = {}
  for i = 1, #rawRecipes do
    local r = rawRecipes[i]
    local rf = r[R_FACTION]
    local cd = r[R_COOLDOWN]
    if (not rf or faction == "neutral" or rf == faction) and (not cd or cd < 3600000) then
      profRecipes[#profRecipes + 1] = r
    end
  end

  -- Identify intermediate items (outputs consumed by another recipe in this profession)
  local usedAsMaterial = {}
  for i = 1, #profRecipes do
    local mats = profRecipes[i][R_MATS]
    for j = 1, #mats do
      usedAsMaterial[mats[j][1]] = true
    end
  end

  -- Map itemId -> best trainer/accessible producer recipe (lowest minSkill)
  local producerByItem = {}
  for i = 1, #profRecipes do
    local r = profRecipes[i]
    local res = r[R_RESULT]
    if res and usedAsMaterial[res[RES_ID]] and r[R_SOURCE] ~= "bop_or_rep" then
      local outId = res[RES_ID]
      local existing = producerByItem[outId]
      if
        not existing
        or (r[R_SOURCE] == "trainer" and existing[R_SOURCE] ~= "trainer")
        or (r[R_SOURCE] == existing[R_SOURCE] and r[R_MIN] < existing[R_MIN])
      then
        producerByItem[outId] = r
      end
    end
  end

  -- Mandatory Enchanting rod milestones inside [fromSkill, toSkill)
  local mandatoryBySkill = {}
  if profession == "enchanting" and ns.ENCHANTING_ROD_MILESTONES then
    for i = 1, #ns.ENCHANTING_ROD_MILESTONES do
      local m = ns.ENCHANTING_ROD_MILESTONES[i]
      if m.minSkill >= fromSkill and m.minSkill < toSkill then
        for j = 1, #profRecipes do
          if profRecipes[j][R_ID] == m.recipeId then
            mandatoryBySkill[m.minSkill] = profRecipes[j]
            break
          end
        end
      end
    end
  end

  local warnings = {}

  local deEvalMemo = {}
  local DE_NIL = false
  local function getDeEval(recipe, forceEval)
    if (not includeDisenchant and not forceEval) or not recipe[R_RESULT] then
      return nil
    end
    local rid = recipe[R_ID]
    local hit = deEvalMemo[rid]
    if hit ~= nil then
      return hit == DE_NIL and nil or hit
    end
    local res = recipe[R_RESULT]
    local it = Items[res[RES_ID]]
    local isBop = it and it[I_BOP] == true or false
    local ev = evaluateDisenchantResult(res, priceLookup, isBop)
    deEvalMemo[rid] = ev or DE_NIL
    return ev
  end

  local function getDirectQuote(itemId, estQty)
    if excludedItems[itemId] then
      return nil, nil
    end
    local item = Items[itemId]
    local vendorPrice = getVendorPrice(item, vendorDiscountPct)
    local curve = priceLookup(itemId)
    local ahPrice = curve and UnitCostForQuantity(curve, estQty) or nil

    local baseCost, baseSource = nil, nil
    if vendorPrice and ahPrice then
      if vendorPrice <= ahPrice * 1.2 then
        baseCost, baseSource = vendorPrice, "vendor"
      else
        baseCost, baseSource = ahPrice, "ah"
      end
    elseif vendorPrice then
      baseCost, baseSource = vendorPrice, "vendor"
    elseif ahPrice then
      baseCost, baseSource = ahPrice, "ah"
    end

    if not baseCost then
      return nil, nil
    end

    -- Sunk-cost bag awareness: when re-planning with owned mats in bags/bank,
    -- price owned units at vendor salvage value (never above market) so the DP
    -- naturally consumes mats you already bought instead of stranding them.
    if bagAware then
      local owned = ownedCounts[itemId] or 0
      if owned > 0 then
        local qty = math_max(1, estQty or 1)
        local salvage = math_min(baseCost, math_max(0, item and item[I_SELL] or 0))
        if owned >= qty then
          return salvage, baseSource
        end
        local blended = round((owned * salvage + (qty - owned) * baseCost) / qty)
        return blended, baseSource
      end
    end

    return baseCost, baseSource
  end

  local function getPatternAcquisitionCost(recipe)
    local src = recipe[R_SOURCE]
    if src == "trainer" then
      return 0, "vendor"
    end
    if src == "bop_or_rep" then
      return nil, nil
    end
    local patId = recipe[R_PATID]
    local ahCurve = patId and priceLookup(patId) or nil
    local ahPrice = ahCurve and ahCurve[1] or nil

    if src == "vendor_pattern" then
      local patVP = recipe[R_PATVPRICE]
      if not recipe[R_PATLIM] and patVP and patVP > 0 then
        local mult = math_max(0.7, 1 - math_max(0, vendorDiscountPct) / 100)
        local vPrice = math_max(1, round(patVP * mult))
        if ahPrice and ahPrice < vPrice then
          return ahPrice, "ah"
        end
        return vPrice, "vendor"
      end
      if ahPrice then
        return ahPrice, "ah"
      end
      if patVP and patVP > 0 then
        return patVP * 3, "vendor"
      end
      return nil, nil
    end

    if ahPrice then
      return ahPrice, "ah"
    end
    return nil, nil
  end

  local function getResaleUnitValue(recipe)
    local res = recipe[R_RESULT]
    if not res then
      return 0, "none"
    end
    local resId = res[RES_ID]
    local disp = itemDispositions[resId]
    if disp == "keep" then
      return 0, "keep"
    end
    local vendorSell = math_max(0, res[RES_SELL] or 0)
    if disp == "vendor" then
      return vendorSell, (vendorSell > 0 and "vendor" or "none")
    end
    if disp == "ah" then
      local curve = priceLookup(resId)
      if curve then
        local conservativeSale = math_min(curve[1], curve[6])
        local netAh = math_floor(conservativeSale * AH_CUT_MULTIPLIER)
        if netAh > 0 then
          return netAh, "ah"
        end
      end
      return vendorSell, (vendorSell > 0 and "vendor" or "none")
    end
    if disp == "de" then
      -- Handled in getDpResalePerUnit / final accounting
      return vendorSell, (vendorSell > 0 and "vendor" or "none")
    end
    if includeAhResale and res[RES_LIQUID] then
      local curve = priceLookup(resId)
      if curve then
        local liqCurve = curve
        if (curve[7] or 0) <= 0 and ns.DefaultPrices and ns.DefaultPrices.prices then
          liqCurve = ns.DefaultPrices.prices[resId]
        end
        if liqCurve and (liqCurve[7] or 0) >= LIQUID_RESALE_MIN_VOL then
          local spd = liqCurve[8]
          local isLiquid = (spd == nil) and ((liqCurve[7] or 0) >= 50) or (spd >= LIQUID_RESALE_MIN_SOLD_PER_DAY)
          if isLiquid then
            local conservativeSale = math_min(curve[1], curve[6])
            local netAh = math_floor(conservativeSale * AH_CUT_MULTIPLIER)
            if netAh > vendorSell then
              return netAh, "ah"
            end
          end
        end
      end
    end
    if vendorSell > 0 then
      return vendorSell, "vendor"
    end
    return 0, "none"
  end

  local function getDpResalePerUnit(recipe, estBatchUnits)
    local res = recipe[R_RESULT]
    local disp = res and itemDispositions[res[RES_ID]] or nil
    if disp == "keep" then
      return 0
    end
    local baseVal = getResaleUnitValue(recipe)
    if disp == "vendor" or disp == "ah" then
      return baseVal
    end
    local forceDe = (disp == "de")
    if not includeDisenchant and not forceDe then
      return baseVal
    end
    local deEval = getDeEval(recipe, forceDe)
    if not deEval then
      return baseVal
    end
    local floorPerUnit = math_max(0, deEval.evPerItem - deZ * math_sqrt(deEval.varPerItem / math_max(1, estBatchUnits)))
    if forceDe then
      return floorPerUnit
    end
    return math_max(baseVal, floorPerUnit)
  end

  local function getTimePenaltyPerCraft(recipe)
    if timeValueGoldPerHour <= 0 then
      return 0
    end
    local castMs = (recipe[R_CASTMS] and recipe[R_CASTMS] > 0) and recipe[R_CASTMS] or 3000
    return (castMs * timeValueGoldPerHour) / 360
  end

  local function quoteMaterial(itemId, atSkill, estQtyMap, allowedPatterns, visited)
    local estQty = estQtyMap[itemId] or 50
    local directCost, directSource = getDirectQuote(itemId, estQty)

    local producer = producerByItem[itemId]
    if
      producer
      and producer[R_MIN] <= atSkill
      and (not visited or not visited[itemId])
      and (producer[R_SOURCE] == "trainer" or allowedPatterns[producer[R_ID]])
    then
      local mats = producer[R_MATS]
      local allowConversion = true
      -- Guard high-ratio raw salvage conversions (e.g. 3x Scraps -> Light Leather, 6x Heavy -> Thick)
      -- when direct premade stock exists and raw AH supply depth is thinner than needed (or scalar vol=0).
      if directCost and #mats == 1 and mats[1][2] >= 3 then
        local rawCurve = priceLookup(mats[1][1])
        local rawVol = rawCurve and rawCurve[7] or 0
        local neededRaw = (estQty * mats[1][2]) / math_max(1, producer[R_OUTQTY])
        if rawVol < neededRaw then
          allowConversion = false
        end
      end

      if allowConversion then
        local nextVisited = copySetWith(visited, itemId)
        local craftTotal = 0
        local valid = true
        for i = 1, #mats do
          local subCost = quoteMaterial(mats[i][1], atSkill, estQtyMap, allowedPatterns, nextVisited)
          if not subCost then
            valid = false
            break
          end
          craftTotal = craftTotal + subCost * mats[i][2]
        end
        if valid then
          local craftUnit = round((craftTotal + getTimePenaltyPerCraft(producer)) / producer[R_OUTQTY])
          if not directCost or craftUnit <= directCost then
            return craftUnit, "crafted", producer
          end
        end
      end
    end

    return directCost, directSource, nil
  end

  local function craftGrossCost(recipe, atSkill, estQtyMap, allowedPatterns)
    local total = 0
    local mats = recipe[R_MATS]
    for i = 1, #mats do
      local qCost = quoteMaterial(mats[i][1], atSkill, estQtyMap, allowedPatterns, nil)
      if not qCost then
        return nil
      end
      total = total + qCost * mats[i][2]
    end
    return total
  end

  local function runPass(eligibleRecipes, allowedPatterns, downstreamDemand, estQtyMap, prevRecipeCrafts, fallbackRecipes)
    local chosenBySkill = {}
    local skillCost = {}
    local gaps = {}
    local creditedSoFar = {}
    local prevRecipeId = nil
    local totalEstimatedCost = 0

    local grossMemo = {}
    local NIL_SENTINEL = false
    local function cachedGrossCost(r, skill)
      local bucket = (skill >= 250 and 5)
        or (skill >= 200 and 4)
        or (skill >= 140 and 3)
        or (skill >= 100 and 2)
        or (skill >= 50 and 1)
        or 0
      local key = r[R_ID] * 8 + bucket
      local cached = grossMemo[key]
      if cached ~= nil then
        return cached == NIL_SENTINEL and nil or cached
      end
      local val = craftGrossCost(r, skill, estQtyMap, allowedPatterns)
      grossMemo[key] = (val == nil) and NIL_SENTINEL or val
      return val
    end

    local minAllowedProb = GREEN_MIN_PROB[greenTolerance] or 0.01

    local function evaluateRecipeAtSkill(r, skill, enforceGreenFloor)
      local p = Solver.SkillUpProbability(r, skill, workingOvertimeRank)
      if p <= 0 then
        return nil
      end
      local res = r[R_RESULT]
      local isNeededIntermediate = false
      if res and usedAsMaterial[res[RES_ID]] then
        local outId = res[RES_ID]
        if (downstreamDemand[outId] or 0) > (creditedSoFar[outId] or 0) then
          isNeededIntermediate = true
        end
      end
      if enforceGreenFloor and p < minAllowedProb and not isNeededIntermediate then
        return nil
      end

      local expCrafts = Solver.RiskAdjustedCraftsAtSkill(r, skill, workingOvertimeRank, rngRisk)
      if expCrafts == huge then
        return nil
      end

      local grossPerCraft = cachedGrossCost(r, skill)
      if not grossPerCraft then
        return nil
      end

      local prevCrafts = prevRecipeCrafts[r[R_ID]]
      local spanLo = math_max(fromSkill, r[R_MIN])
      local spanHi = math_min(toSkill, r[R_GREY])
      local estBatchCrafts = (prevCrafts ~= nil) and math_max(expCrafts, prevCrafts)
        or math_max(expCrafts, math_min(20, math_max(1, spanHi - spanLo)))

      local resaleVal = getDpResalePerUnit(r, estBatchCrafts * r[R_OUTQTY])
      local resalePerCraft = resaleVal * r[R_OUTQTY]

      local creditedUnits = 0
      local effectiveCreditTotal = resalePerCraft * expCrafts

      if res and usedAsMaterial[res[RES_ID]] then
        local outId = res[RES_ID]
        local budget = downstreamDemand[outId] or 0
        local already = creditedSoFar[outId] or 0
        local remainingDemand = math_max(0, budget - already)
        if remainingDemand > 0 then
          local producedUnits = expCrafts * r[R_OUTQTY]
          creditedUnits = math_min(producedUnits, remainingDemand)
          local surplusUnits = math_max(0, producedUnits - creditedUnits)

          local replCost = quoteMaterial(outId, math_max(skill, r[R_MIN]), estQtyMap, allowedPatterns, nil)
          local unitCredit = math_max(resaleVal, replCost or round(grossPerCraft / r[R_OUTQTY]))
          effectiveCreditTotal = creditedUnits * unitCredit + surplusUnits * resaleVal
        end
      end

      local grossTotal = grossPerCraft * expCrafts
      local timeCost = expCrafts * getTimePenaltyPerCraft(r)
      local patternAmortizedCost = 0
      if r[R_SOURCE] ~= "trainer" and not allowedPatterns[r[R_ID]] then
        local pCost = getPatternAcquisitionCost(r)
        if not pCost then
          return nil
        end
        patternAmortizedCost = pCost / math_min(20, math_max(1, spanHi - spanLo))
      end
      local objectiveCost = grossTotal - effectiveCreditTotal + timeCost + patternAmortizedCost
      return objectiveCost, expCrafts, creditedUnits
    end

    local function pickBest(pool, skill, enforceGreenFloor)
      local bestRecipe, bestScore, bestCost, bestCredited
      for i = 1, #pool do
        local r = pool[i]
        if r[R_MIN] <= skill and skill < r[R_GREY] then
          local costForPoint, _, creditedUnits = evaluateRecipeAtSkill(r, skill, enforceGreenFloor)
          if costForPoint then
            local penalty = (prevRecipeId ~= nil and r[R_ID] ~= prevRecipeId) and SWITCH_PENALTY_COPPER or 0
            local score = costForPoint + penalty
            if not bestScore or score < bestScore then
              bestRecipe = r
              bestScore = score
              bestCost = costForPoint
              bestCredited = creditedUnits
            end
          end
        end
      end
      return bestRecipe, bestCost, bestCredited
    end

    local gapStart = nil

    for s = fromSkill, toSkill - 1 do
      local mandatory = mandatoryBySkill[s]
      if mandatory then
        if gapStart then
          gaps[#gaps + 1] = { fromSkill = gapStart, toSkill = s }
          gapStart = nil
        end
        local gross = craftGrossCost(mandatory, s, estQtyMap, allowedPatterns) or 0
        chosenBySkill[s] = mandatory
        skillCost[s] = gross
        totalEstimatedCost = totalEstimatedCost + gross
        prevRecipeId = mandatory[R_ID]
      else
        local bestRecipe, bestCost, bestCredited = pickBest(eligibleRecipes, s, true)
        if not bestRecipe then
          bestRecipe, bestCost, bestCredited = pickBest(eligibleRecipes, s, false)
        end
        if not bestRecipe and fallbackRecipes and #fallbackRecipes > 0 then
          bestRecipe, bestCost, bestCredited = pickBest(fallbackRecipes, s, true)
          if not bestRecipe then
            bestRecipe, bestCost, bestCredited = pickBest(fallbackRecipes, s, false)
          end
        end

        if not bestRecipe then
          if not gapStart then
            gapStart = s
          end
          prevRecipeId = nil
        else
          if gapStart then
            gaps[#gaps + 1] = { fromSkill = gapStart, toSkill = s }
            gapStart = nil
          end
          chosenBySkill[s] = bestRecipe
          skillCost[s] = bestCost
          totalEstimatedCost = totalEstimatedCost + bestCost
          if bestCredited and bestCredited > 0 and bestRecipe[R_RESULT] then
            local outId = bestRecipe[R_RESULT][RES_ID]
            creditedSoFar[outId] = (creditedSoFar[outId] or 0) + bestCredited
          end
          prevRecipeId = bestRecipe[R_ID]
        end
      end
    end

    if gapStart then
      gaps[#gaps + 1] = { fromSkill = gapStart, toSkill = toSkill }
    end

    -- Downstream intermediate demand, per-recipe crafts & estimated raw purchase quantities
    local nextDemand = {}
    local nextQty = {}
    local nextRecipeCrafts = {}

    local function addRawDemand(itemId, qty, atSkill, visited)
      local _, qSource, craftRec = quoteMaterial(itemId, atSkill, estQtyMap, allowedPatterns, visited)
      if qSource == "crafted" and craftRec and (not visited or not visited[itemId]) then
        nextDemand[itemId] = (nextDemand[itemId] or 0) + qty
        local subCrafts = qty / craftRec[R_OUTQTY]
        local nextVisited = copySetWith(visited, itemId)
        local mats = craftRec[R_MATS]
        for i = 1, #mats do
          addRawDemand(mats[i][1], subCrafts * mats[i][2], atSkill, nextVisited)
        end
      else
        nextQty[itemId] = (nextQty[itemId] or 0) + qty
      end
    end

    for s = fromSkill, toSkill - 1 do
      local r = chosenBySkill[s]
      if r then
        local exp = mandatoryBySkill[s] and 1 or Solver.RiskAdjustedCraftsAtSkill(r, s, workingOvertimeRank, rngRisk)
        nextRecipeCrafts[r[R_ID]] = (nextRecipeCrafts[r[R_ID]] or 0) + exp
        local mats = r[R_MATS]
        for i = 1, #mats do
          local matId = mats[i][1]
          local matQty = exp * mats[i][2]
          if usedAsMaterial[matId] then
            local producer = producerByItem[matId]
            if producer and producer[R_MIN] <= s then
              nextDemand[matId] = (nextDemand[matId] or 0) + matQty
            end
          end
          addRawDemand(matId, matQty, s, nil)
        end
      end
    end

    return {
      chosenBySkill = chosenBySkill,
      gaps = gaps,
      downstreamDemand = nextDemand,
      estPurchaseQty = nextQty,
      skillCost = skillCost,
      recipeCrafts = nextRecipeCrafts,
      totalEstimatedCost = totalEstimatedCost,
    }
  end

  local function solveConverged(eligibleRecipes, allowedPatterns, fallbackRecipes)
    local demand = {}
    local estQty = {}
    local prevCrafts = {}
    local result
    for _ = 1, 3 do
      result = runPass(eligibleRecipes, allowedPatterns, demand, estQty, prevCrafts, fallbackRecipes)
      demand = result.downstreamDemand
      estQty = result.estPurchaseQty
      prevCrafts = result.recipeCrafts
    end
    return result
  end

  -- Partition trainer recipes & pattern recipes
  local trainerRecipes = {}
  local patternRecipes = {}
  local unlimitedVendorPatterns = {}
  for i = 1, #profRecipes do
    local r = profRecipes[i]
    local src = r[R_SOURCE]
    if src == "trainer" then
      trainerRecipes[#trainerRecipes + 1] = r
    elseif src == "vendor_pattern" or src == "drop_pattern" then
      local pCost = getPatternAcquisitionCost(r)
      if pCost then
        patternRecipes[#patternRecipes + 1] = r
        if src == "vendor_pattern" and not r[R_PATLIM] then
          unlimitedVendorPatterns[#unlimitedVendorPatterns + 1] = r
        end
      end
    end
  end

  local fallbackPool = {}
  for i = 1, #unlimitedVendorPatterns do
    fallbackPool[#fallbackPool + 1] = unlimitedVendorPatterns[i]
  end
  for i = 1, #patternRecipes do
    fallbackPool[#fallbackPool + 1] = patternRecipes[i]
  end

  local admittedPatterns = {}
  local finalPass

  if trainerOnly then
    finalPass = solveConverged(trainerRecipes, admittedPatterns, fallbackPool)
    local usedGapPattern = false
    for s = fromSkill, toSkill - 1 do
      local r = finalPass.chosenBySkill[s]
      if r and r[R_SOURCE] ~= "trainer" then
        admittedPatterns[r[R_ID]] = true
        usedGapPattern = true
      end
    end
    if usedGapPattern then
      warnings[#warnings + 1] =
        "No trainer recipe exists for part of this range — cheapest vendor/AH pattern added automatically."
    end
  else
    local baseline = solveConverged(trainerRecipes, {}, fallbackPool)
    local currentSkillCost = {}
    for s, c in pairs(baseline.skillCost) do
      currentSkillCost[s] = c
    end
    local activePool = {}
    for i = 1, #trainerRecipes do
      activePool[#activePool + 1] = trainerRecipes[i]
    end
    for s = fromSkill, toSkill - 1 do
      local r = baseline.chosenBySkill[s]
      if r and r[R_SOURCE] ~= "trainer" and not admittedPatterns[r[R_ID]] then
        admittedPatterns[r[R_ID]] = true
        activePool[#activePool + 1] = r
      end
    end

    local minAllowedProb = GREEN_MIN_PROB[greenTolerance] or 0.01

    local function evaluatePatternSavings(p, recordUpdates)
      local totalSavings = 0
      local updates = {}
      local lo = math_max(fromSkill, p[R_MIN])
      local hi = math_min(toSkill, p[R_GREY])
      local estBatchUnits = math_max(1, math_min(20, hi - lo)) * p[R_OUTQTY]
      local resaleVal = getDpResalePerUnit(p, estBatchUnits)
      local timePenalty = getTimePenaltyPerCraft(p)

      for s = lo, hi - 1 do
        if not mandatoryBySkill[s] then
          if Solver.SkillUpProbability(p, s, workingOvertimeRank) >= minAllowedProb then
            local baseCost = currentSkillCost[s]
            if baseCost ~= nil then
              local exp = Solver.RiskAdjustedCraftsAtSkill(p, s, workingOvertimeRank, rngRisk)
              local gross = craftGrossCost(p, s, baseline.estPurchaseQty, admittedPatterns)
              if gross then
                local pSkillCost = (gross - resaleVal * p[R_OUTQTY] + timePenalty) * exp
                if pSkillCost < baseCost then
                  totalSavings = totalSavings + (baseCost - pSkillCost)
                  if recordUpdates then
                    updates[#updates + 1] = { s, pSkillCost }
                  end
                end
              end
            end
          end
        end
      end
      return totalSavings, updates
    end

    local candidates = {}
    for i = 1, #patternRecipes do
      local p = patternRecipes[i]
      if not admittedPatterns[p[R_ID]] and p[R_GREY] > fromSkill and p[R_MIN] < toSkill then
        local pCost = getPatternAcquisitionCost(p)
        if pCost then
          local grossSavings = evaluatePatternSavings(p, false)
          if grossSavings > pCost then
            candidates[#candidates + 1] = { recipe = p, netSavings = grossSavings - pCost }
          end
        end
      end
    end

    table_sort(candidates, function(a, b)
      return a.netSavings > b.netSavings
    end)

    local maxChecks = math_min(12, #candidates)
    for idx = 1, maxChecks do
      local p = candidates[idx].recipe
      local pCost = getPatternAcquisitionCost(p)
      if pCost then
        local marginalSavings, updates = evaluatePatternSavings(p, true)
        if marginalSavings > pCost then
          admittedPatterns[p[R_ID]] = true
          activePool[#activePool + 1] = p
          for u = 1, #updates do
            currentSkillCost[updates[u][1]] = updates[u][2]
          end
        end
      end
    end

    finalPass = solveConverged(activePool, admittedPatterns, fallbackPool)
  end

  -- Merge consecutive skills with same recipe & accumulate exact geometric variance
  local merged = {}
  local rngSkillPoints = 0
  for s = fromSkill, toSkill - 1 do
    local r = finalPass.chosenBySkill[s]
    if r then
      local isMilestone = mandatoryBySkill[s] ~= nil
      local p, mean, variance
      if isMilestone then
        p, mean, variance = 1, 1, 0
      else
        p, mean, variance = Solver.SkillUpStatsAtSkill(r, s, workingOvertimeRank)
      end
      if not isMilestone and p < 1.0 then
        rngSkillPoints = rngSkillPoints + 1
      end

      local last = merged[#merged]
      if
        last
        and last.recipe[R_ID] == r[R_ID]
        and last.toSkill == s
        and not last.isMilestone
        and not isMilestone
      then
        last.toSkill = s + 1
        last.expectedCrafts = last.expectedCrafts + mean
        last.varianceSum = last.varianceSum + variance
      else
        merged[#merged + 1] = {
          fromSkill = s,
          toSkill = s + 1,
          recipe = r,
          expectedCrafts = mean,
          varianceSum = variance,
          craftSigma = 0,
          crafts = 0,
          isMilestone = isMilestone,
        }
      end
    end
  end

  local riskZ = RNG_RISK_Z[rngRisk] or 0
  local totalVarianceSum = 0
  for i = 1, #merged do
    local st = merged[i]
    st.craftSigma = math_sqrt(st.varianceSum)
    totalVarianceSum = totalVarianceSum + st.varianceSum
    if st.isMilestone then
      st.crafts = 1
    else
      st.crafts = math_max(1, math_ceil(st.expectedCrafts + riskZ * st.craftSigma))
    end
  end

  -- Final exact accounting & shopping list reconciliation
  local producedByStepIdx = {}
  local availableIntermediates = {}
  local ahTotals = {}
  local vendorTotals = {}

  local function recordPurchase(itemId, name, qty, source, isPattern, note)
    if qty <= 0 then
      return
    end
    local target = (source == "vendor") and vendorTotals or ahTotals
    local prev = target[itemId]
    if prev then
      prev.qty = prev.qty + qty
    else
      target[itemId] = { qty = qty, name = name, isPattern = isPattern, note = note }
    end
  end

  local estQtyFinal = finalPass.estPurchaseQty

  local function resolveRawPurchase(itemId, name, qty, atSkill, visited)
    local qCost, qSource, craftRec = quoteMaterial(itemId, atSkill, estQtyFinal, admittedPatterns, visited)
    if not qCost then
      return 0, "ah", 0
    end
    if qSource == "crafted" and craftRec and (not visited or not visited[itemId]) then
      local subCrafts = math_ceil(qty / craftRec[R_OUTQTY])
      local nextVisited = copySetWith(visited, itemId)
      local subCost = 0
      local mats = craftRec[R_MATS]
      for i = 1, #mats do
        local sc = resolveRawPurchase(mats[i][1], mats[i][3], subCrafts * mats[i][2], atSkill, nextVisited)
        subCost = subCost + sc
      end
      return subCost, "crafted", (qty > 0 and round(subCost / qty) or qCost)
    end

    local buySource = (qSource == "vendor") and "vendor" or "ah"
    recordPurchase(itemId, name, qty, buySource, false, nil)
    return qCost * qty, buySource, qCost
  end

  local stepMaterials = {}
  local stepDirectGross = {}
  local stepPatternCost = {}
  local stepTransferredOut = {}
  local stepTransferredIn = {}
  for i = 1, #merged do
    stepTransferredOut[i] = 0
    stepTransferredIn[i] = 0
  end
  local purchasedPatterns = {}

  for i = 1, #merged do
    local st = merged[i]
    local r = st.recipe

    local patCost = 0
    local patId = r[R_PATID]
    if r[R_SOURCE] ~= "trainer" and patId and not purchasedPatterns[patId] then
      local pCost, pSource = getPatternAcquisitionCost(r)
      if pCost then
        patCost = pCost
        purchasedPatterns[patId] = true
        recordPurchase(patId, r[R_PATNAME] or ("Pattern: " .. r[R_NAME]), 1, pSource, true, r[R_NOTE])
      end
    end
    stepPatternCost[i] = patCost

    local matsBreakdown = {}
    local directCost = 0
    local mats = r[R_MATS]

    for mIdx = 1, #mats do
      local m = mats[mIdx]
      local matId, matCount, matName = m[1], m[2], m[3]
      local totalNeeded = st.crafts * matCount
      local remainingNeed = totalNeeded
      local consumedFromEarlier = 0
      local consumedCost = 0

      local pool = availableIntermediates[matId]
      if pool and #pool > 0 then
        for lIdx = 1, #pool do
          local lot = pool[lIdx]
          if remainingNeed <= 0 then
            break
          end
          if lot.remaining > 0 then
            local take = math_min(lot.remaining, remainingNeed)
            local transfer = (take == lot.remaining) and lot.remainingCost
              or round((lot.remainingCost * take) / lot.remaining)
            lot.remaining = lot.remaining - take
            lot.remainingCost = lot.remainingCost - transfer
            remainingNeed = remainingNeed - take
            consumedFromEarlier = consumedFromEarlier + take
            consumedCost = consumedCost + transfer
            stepTransferredOut[lot.stepIdx] = stepTransferredOut[lot.stepIdx] + transfer
            stepTransferredIn[i] = stepTransferredIn[i] + transfer
            local prodRec = producedByStepIdx[lot.stepIdx]
            if prodRec then
              prodRec.consumed = prodRec.consumed + take
            end
          end
        end
      end

      local matSource = "crafted"
      local unitCost = 0
      if remainingNeed > 0 then
        local resTotal, resSource = resolveRawPurchase(matId, matName, remainingNeed, st.fromSkill, nil)
        directCost = directCost + resTotal
        if resSource == "crafted" and pool and #pool > 0 then
          local lastProd = producedByStepIdx[pool[#pool].stepIdx]
          if lastProd then
            lastProd.extraCraftedDownstream = lastProd.extraCraftedDownstream + remainingNeed
          end
        end
        matSource = (consumedFromEarlier > 0 and consumedFromEarlier >= remainingNeed and resSource ~= "vendor") and "crafted" or resSource
        unitCost = round((consumedCost + resTotal) / totalNeeded)
      else
        unitCost = totalNeeded > 0 and round(consumedCost / totalNeeded) or 0
        matSource = "crafted"
      end

      matsBreakdown[#matsBreakdown + 1] = {
        itemId = matId,
        name = matName,
        countPerCraft = matCount,
        totalCount = totalNeeded,
        source = matSource,
        unitCost = unitCost,
      }
    end

    stepMaterials[i] = matsBreakdown
    stepDirectGross[i] = directCost

    local res = r[R_RESULT]
    if res and usedAsMaterial[res[RES_ID]] then
      local outId = res[RES_ID]
      local produced = st.crafts * r[R_OUTQTY]
      producedByStepIdx[i] = {
        itemId = outId,
        produced = produced,
        consumed = 0,
        extraCraftedDownstream = 0,
      }
      local list = availableIntermediates[outId]
      if not list then
        list = {}
        availableIntermediates[outId] = list
      end
      list[#list + 1] = { stepIdx = i, remaining = produced, remainingCost = directCost }
    end
  end

  -- Build final shopping lists using exact final quantities on marginal curves
  local ahShoppingList = {}
  local vendorShoppingList = {}
  local grossAhCost = 0
  local vendorSuppliesCost = 0
  local totalPatternCost = 0
  local bagSavings = 0

  for itemId, entry in pairs(ahTotals) do
    local curve = priceLookup(itemId)
    local unitPrice = curve and UnitCostForQuantity(curve, entry.qty) or 0
    local owned = ownedCounts[itemId] or 0
    local buyQty = useBags and math_max(0, entry.qty - owned) or entry.qty
    local fullCost = unitPrice * entry.qty
    local adjCost = unitPrice * buyQty
    bagSavings = bagSavings + (fullCost - adjCost)
    if entry.isPattern then
      totalPatternCost = totalPatternCost + fullCost
    else
      grossAhCost = grossAhCost + fullCost
    end
    ahShoppingList[#ahShoppingList + 1] = {
      itemId = itemId,
      name = entry.name,
      quantity = entry.qty,
      owned = owned,
      toBuy = buyQty,
      unitPrice = unitPrice,
      totalCost = fullCost,
      remainingCost = adjCost,
      source = "ah",
      ahVolume = curve and curve[7] or nil,
      isPattern = entry.isPattern,
      note = entry.note,
    }
  end

  for itemId, entry in pairs(vendorTotals) do
    local item = Items[itemId]
    local unitPrice = getVendorPrice(item, vendorDiscountPct) or 0
    if entry.isPattern and unitPrice == 0 then
      for idx = 1, #profRecipes do
        local rec = profRecipes[idx]
        if rec[R_PATID] == itemId then
          local baseP = rec[R_PATVPRICE] or 0
          local mult = math_max(0.7, 1 - math_max(0, vendorDiscountPct) / 100)
          unitPrice = math_max(1, round(baseP * mult))
          break
        end
      end
    end
    local owned = ownedCounts[itemId] or 0
    local buyQty = useBags and math_max(0, entry.qty - owned) or entry.qty
    local fullCost = unitPrice * entry.qty
    local adjCost = unitPrice * buyQty
    bagSavings = bagSavings + (fullCost - adjCost)
    if entry.isPattern then
      totalPatternCost = totalPatternCost + fullCost
    else
      vendorSuppliesCost = vendorSuppliesCost + fullCost
    end
    vendorShoppingList[#vendorShoppingList + 1] = {
      itemId = itemId,
      name = entry.name,
      quantity = entry.qty,
      owned = owned,
      toBuy = buyQty,
      unitPrice = unitPrice,
      totalCost = fullCost,
      remainingCost = adjCost,
      source = "vendor",
      isPattern = entry.isPattern,
      note = entry.note,
    }
  end

  table_sort(ahShoppingList, function(a, b)
    if a.totalCost ~= b.totalCost then
      return a.totalCost > b.totalCost
    end
    return a.itemId < b.itemId
  end)
  table_sort(vendorShoppingList, function(a, b)
    if a.totalCost ~= b.totalCost then
      return a.totalCost > b.totalCost
    end
    return a.itemId < b.itemId
  end)

  -- Build final RouteSteps with trainer milestones, notes & reconciled net costs
  local profMeta = ns.PROFESSION_MAP and ns.PROFESSION_MAP[profession]
  local trainerFaction = (faction == "horde") and "horde" or "alliance"
  local trainers = profMeta and profMeta.trainers and profMeta.trainers[trainerFaction]

  local maxStepMinSkill = 0
  for i = 1, #merged do
    if merged[i].recipe[R_MIN] > maxStepMinSkill then
      maxStepMinSkill = merged[i].recipe[R_MIN]
    end
  end
  local isQuestArtisan = (profession == "cooking" or profession == "first-aid")
  local artisanTriggerSkill = isQuestArtisan and 225 or 200
  local needsJourneyman = (toSkill > 75) or (maxStepMinSkill >= 50)
  local needsExpert = (toSkill > 150) or (maxStepMinSkill >= 125)
  local needsArtisan
  if isQuestArtisan then
    needsArtisan = (toSkill > 225)
  else
    needsArtisan = (toSkill > 225) or (maxStepMinSkill >= 200)
  end

  local steps = {}
  local totalVendorSellBack = 0
  local totalAhResale = 0
  local totalDeRecovery = 0
  local totalCrafts = 0
  local totalCraftTimeMs = 0

  -- Trigger trainer milestones at unlock/recipe-gate skills (1, 50, 125, 200; 225 for Cooking/First Aid quests)
  local annotatedApprentice = fromSkill > 1
  local annotatedJourneyman = fromSkill > 75
  local annotatedExpert = fromSkill > 150
  local annotatedArtisan = fromSkill > 225

  for i = 1, #merged do
    local st = merged[i]
    local r = st.recipe
    totalCrafts = totalCrafts + st.crafts
    local castMs = (r[R_CASTMS] and r[R_CASTMS] > 0) and r[R_CASTMS] or 3000
    local stepCastMs = round(st.crafts * castMs)
    totalCraftTimeMs = totalCraftTimeMs + stepCastMs

    local prodInfo = producedByStepIdx[i]
    local totalProduced = st.crafts * r[R_OUTQTY]
    local consumedUnits = prodInfo and prodInfo.consumed or 0
    local surplusUnits = math_max(0, totalProduced - consumedUnits)

    local resTuple = r[R_RESULT]
    local resId = resTuple and resTuple[RES_ID] or nil
    local resItemRec = resId and Items[resId] or nil
    local resIsBag = resItemRec and resItemRec[I_ISBAG] == true or false
    local resNonStack = (resTuple and resTuple[RES_NONSTACK] == true) or resIsBag
    local dispOverride = resId and itemDispositions[resId] or nil
    local forceDe = (dispOverride == "de")

    local resaleVal, resaleSrc = getResaleUnitValue(r)
    local deEval = ((includeDisenchant or forceDe) and not st.isMilestone and dispOverride ~= "keep" and dispOverride ~= "vendor" and dispOverride ~= "ah")
      and getDeEval(r, forceDe)
      or nil
    local vendorPerItem = (resTuple and resTuple[RES_SELL]) and math_max(0, resTuple[RES_SELL]) or 0
    local deInfo = ((includeDisenchant or forceDe) and not st.isMilestone and deEval)
      and resolveStepDisenchantInfo(deEval, vendorPerItem, surplusUnits, deRisk)
      or nil

    local resaleCredit = (st.isMilestone or dispOverride == "keep") and 0 or (surplusUnits * resaleVal)
    local activeResaleKind = (dispOverride == "keep") and "keep" or ((resaleCredit > 0) and resaleSrc or "none")

    if deInfo and (forceDe or (deInfo.usedDe and deInfo.riskAdjustedTotal > resaleCredit)) then
      resaleCredit = deInfo.riskAdjustedTotal
      activeResaleKind = "de"
      deInfo.usedDe = true
    end

    if activeResaleKind == "ah" then
      totalAhResale = totalAhResale + resaleCredit
    elseif activeResaleKind == "de" then
      totalDeRecovery = totalDeRecovery + resaleCredit
    elseif activeResaleKind == "vendor" then
      totalVendorSellBack = totalVendorSellBack + resaleCredit
    end

    local stepGross = stepDirectGross[i] + stepTransferredIn[i]
    local stepPat = stepPatternCost[i]
    local stepInterCredit = stepTransferredOut[i]
    local stepNet = stepGross + stepPat - stepInterCredit - resaleCredit

    local notes = {}
    local stepTrainer = nil
    if st.isMilestone then
      notes[#notes + 1] = "Mandatory Enchanting Rod milestone"
    end
    if not annotatedApprentice and st.fromSkill == 1 and trainers and trainers.apprentice then
      notes[#notes + 1] = trainers.apprentice.note
      stepTrainer = stepTrainer or trainers.apprentice
      annotatedApprentice = true
    end
    if not annotatedJourneyman and needsJourneyman and st.toSkill > 50 and trainers and trainers.journeyman then
      notes[#notes + 1] = trainers.journeyman.note
      stepTrainer = trainers.journeyman
      annotatedJourneyman = true
    end
    if not annotatedExpert and needsExpert and st.toSkill > 125 and trainers and trainers.expert then
      notes[#notes + 1] = trainers.expert.note
      stepTrainer = trainers.expert
      annotatedExpert = true
    end
    if not annotatedArtisan and needsArtisan and st.toSkill > artisanTriggerSkill and trainers and trainers.artisan then
      notes[#notes + 1] = trainers.artisan.note
      stepTrainer = trainers.artisan
      if trainers.artisan.travelTip then
        notes[#notes + 1] = trainers.artisan.travelTip
      end
      annotatedArtisan = true
    end
    if consumedUnits > 0 then
      local extra = prodInfo and prodInfo.extraCraftedDownstream or 0
      local totalToCraft = totalProduced + extra
      if consumedUnits >= totalProduced then
        if extra > 0 then
          notes[#notes + 1] = string.format(
            "Craft all %dx up front (%dx for skill + %dx for later steps - 0g waste)",
            totalToCraft,
            totalProduced,
            extra
          )
        else
          notes[#notes + 1] = string.format("All %dx reused in later steps (0g waste)", totalProduced)
        end
      else
        notes[#notes + 1] = string.format("%dx reused downstream, %dx vendored", consumedUnits, surplusUnits)
      end
    end
    if deInfo and surplusUnits > 0 then
      if activeResaleKind == "de" then
        if deRisk == "safe" then
          notes[#notes + 1] = string.format(
            "Disenchant (%s iLvl %d): %s -1s floor (EV %s) vs %s vend",
            deInfo.category,
            deInfo.itemLevel,
            ns.Pricing.FormatCopperPlain(deInfo.riskAdjustedTotal),
            ns.Pricing.FormatCopperPlain(deInfo.expectedTotal),
            ns.Pricing.FormatCopperPlain(deInfo.vendorTotal)
          )
        else
          notes[#notes + 1] = string.format(
            "Disenchant (%s iLvl %d): ~%s/ea (%s) vs %s vend",
            deInfo.category,
            deInfo.itemLevel,
            ns.Pricing.FormatCopperPlain(deInfo.evPerItem),
            ns.Pricing.FormatCopperPlain(deInfo.expectedTotal),
            ns.Pricing.FormatCopperPlain(deInfo.vendorTotal)
          )
        end
      elseif deInfo.skipReason == "small_batch_risk" then
        notes[#notes + 1] = string.format(
          "Keep vendor (%s): -1s DE floor %s < vendor on %dx",
          ns.Pricing.FormatCopperPlain(deInfo.vendorTotal),
          ns.Pricing.FormatCopperPlain(deInfo.riskAdjustedTotal),
          surplusUnits
        )
      end
    end
    if profession == "enchanting" and not r[R_RESULT] then
      notes[#notes + 1] = "Overwrite on own bracer/boots/cloak (0g sell-back)"
    end
    if r[R_SOURCE] ~= "trainer" then
      notes[#notes + 1] = r[R_NOTE]
        or (r[R_SOURCE] == "vendor_pattern"
          and ("Vendor pattern: " .. (r[R_PATNAME] or r[R_NAME]))
          or ("AH pattern: " .. (r[R_PATNAME] or r[R_NAME])))
    end
    if r[R_STATIONS] and #r[R_STATIONS] > 0 then
      notes[#notes + 1] = "Requires " .. table_concat(r[R_STATIONS], ", ")
    end

    local resaleSource = "none"
    if consumedUnits > 0 and surplusUnits == 0 then
      resaleSource = "intermediate"
    elseif dispOverride == "keep" then
      resaleSource = "keep"
    elseif resaleCredit > 0 then
      resaleSource = activeResaleKind
    end

    -- Safe Merchant auto-sell eligibility: never auto-sell milestones, intermediates, kept/DE/AH items,
    -- or crafted Bags unless explicitly overridden to "vendor".
    local canAutoVendor = (not st.isMilestone)
      and (resId ~= nil)
      and (surplusUnits > 0)
      and (vendorPerItem > 0)
      and (resaleSource == "vendor")
      and (not resIsBag or dispOverride == "vendor")

    steps[#steps + 1] = {
      fromSkill = st.fromSkill,
      toSkill = st.toSkill,
      recipeId = r[R_ID],
      recipeName = r[R_NAME],
      recipeMinSkill = r[R_MIN],
      yellowSkill = r[R_YELLOW],
      greySkill = r[R_GREY],
      outputQuantity = r[R_OUTQTY],
      extraCrafted = prodInfo and prodInfo.extraCraftedDownstream or 0,
      castTimeMs = castMs,
      craftTimeMs = stepCastMs,
      resultItemId = resId,
      resultName = resTuple and resTuple[RES_NAME] or nil,
      resultSellPrice = vendorPerItem,
      resultNonStackable = resNonStack,
      resultIsBag = resIsBag,
      surplusUnits = surplusUnits,
      consumedUnits = consumedUnits,
      dispositionOverride = dispOverride,
      canAutoVendor = canAutoVendor,
      sourceType = r[R_SOURCE],
      crafts = st.crafts,
      expectedCrafts = round1(st.expectedCrafts),
      craftSigma = round1(st.craftSigma),
      grossCost = stepGross,
      resaleCredit = resaleCredit,
      intermediateCredit = stepInterCredit,
      patternCost = stepPat,
      netCost = stepNet,
      resaleSource = resaleSource,
      disenchant = (deInfo and surplusUnits > 0) and deInfo or nil,
      materials = stepMaterials[i],
      notes = notes,
      trainer = stepTrainer,
      isMilestone = st.isMilestone,
    }
  end

  local netCost = grossAhCost + vendorSuppliesCost + totalPatternCost - totalVendorSellBack - totalAhResale - totalDeRecovery
  local outOfPocketNet = netCost - (useBags and bagSavings or 0)

  if priceSourceKind == "blizzard" or priceSourceKind == "scan" then
    local thinParts = {}
    for i = 1, #ahShoppingList do
      local x = ahShoppingList[i]
      if x.ahVolume and x.ahVolume > 0 and x.toBuy > x.ahVolume and #thinParts < 3 then
        thinParts[#thinParts + 1] = string.format("%s (need %d, %d listed)", x.name, x.toBuy, x.ahVolume)
      end
    end
    if #thinParts > 0 then
      warnings[#warnings + 1] = "Thin AH supply for " .. table_concat(thinParts, ", ") .. " — slippage priced in."
    end
  end

  return {
    options = {
      profession = profession,
      fromSkill = fromSkill,
      toSkill = toSkill,
      faction = faction,
      workingOvertimeRank = workingOvertimeRank,
      vendorDiscountPct = vendorDiscountPct,
      trainerOnly = trainerOnly,
      greenTolerance = greenTolerance,
      rngRisk = rngRisk,
      includeAhResale = includeAhResale,
      timeValueGoldPerHour = timeValueGoldPerHour,
      includeDisenchant = includeDisenchant,
      deRisk = deRisk,
      useBags = useBags,
    },
    steps = steps,
    ahShoppingList = ahShoppingList,
    vendorShoppingList = vendorShoppingList,
    totals = {
      netCost = netCost,
      outOfPocketNet = outOfPocketNet,
      bagSavings = bagSavings,
      grossAhCost = grossAhCost,
      vendorSuppliesCost = vendorSuppliesCost,
      patternCost = totalPatternCost,
      vendorSellBack = totalVendorSellBack,
      ahResaleValue = totalAhResale,
      deRecoveryValue = totalDeRecovery,
      totalCrafts = totalCrafts,
      estimatedCraftTimeMs = totalCraftTimeMs,
      routeSigmaCrafts = round1(math_sqrt(totalVarianceSum)),
      rngSkillPoints = rngSkillPoints,
    },
    gaps = finalPass.gaps,
    warnings = warnings,
  }
end


----------------------------------------------------------------------
-- CASHFLOW PHASING & BAG-SAFE BATCH PARTITIONER (v1.4.0)
----------------------------------------------------------------------
local function copyMaterialsScaled(mats, crafts)
  local out = {}
  if not mats then
    return out
  end
  for i = 1, #mats do
    local m = mats[i]
    out[i] = {
      itemId = m.itemId,
      name = m.name,
      countPerCraft = m.countPerCraft,
      totalCount = crafts * (m.countPerCraft or 1),
      source = m.source,
      unitCost = m.unitCost,
    }
  end
  return out
end

local function cloneStepSlice(st, fromS, toS, crafts, batchIdx, batchTotal)
  local totalCrafts = math_max(1, st.crafts or 1)
  local ratio = crafts / totalCrafts
  local isFirst = (batchIdx == nil or batchIdx == 1)
  local surp = st.surplusUnits and math_max(0, round(st.surplusUnits * ratio)) or (crafts * (st.outputQuantity or 1))
  return {
    fromSkill = fromS,
    toSkill = toS,
    recipeId = st.recipeId,
    recipeName = st.recipeName,
    recipeMinSkill = st.recipeMinSkill,
    yellowSkill = st.yellowSkill,
    greySkill = st.greySkill,
    outputQuantity = st.outputQuantity,
    extraCrafted = isFirst and (st.extraCrafted or 0) or 0,
    castTimeMs = st.castTimeMs,
    craftTimeMs = round((st.craftTimeMs or 0) * ratio),
    resultItemId = st.resultItemId,
    resultName = st.resultName,
    resultSellPrice = st.resultSellPrice,
    resultNonStackable = st.resultNonStackable,
    resultIsBag = st.resultIsBag,
    surplusUnits = surp,
    consumedUnits = st.consumedUnits and round(st.consumedUnits * ratio) or 0,
    dispositionOverride = st.dispositionOverride,
    canAutoVendor = st.canAutoVendor,
    sourceType = st.sourceType,
    crafts = crafts,
    expectedCrafts = round1((st.expectedCrafts or crafts) * ratio),
    craftSigma = round1((st.craftSigma or 0) * math_sqrt(ratio)),
    grossCost = round((st.grossCost or 0) * ratio),
    resaleCredit = round((st.resaleCredit or 0) * ratio),
    intermediateCredit = round((st.intermediateCredit or 0) * ratio),
    patternCost = isFirst and (st.patternCost or 0) or 0,
    netCost = round((st.netCost or 0) * ratio),
    resaleSource = st.resaleSource,
    disenchant = isFirst and st.disenchant or nil,
    materials = copyMaterialsScaled(st.materials, crafts),
    notes = isFirst and st.notes or {},
    trainer = isFirst and st.trainer or nil,
    isMilestone = st.isMilestone,
    batchIdx = batchIdx,
    batchTotal = batchTotal,
  }
end

--- Partition a solved (or locked) route into cashflow & bag-safe phases.
--- budgetCopper: 0 = All-at-once, -1 = Auto Bag-Safe, >0 = target wallet cap in copper.
--- freeBagSlots: live empty bag slots (defaults to 24).
function Solver.PartitionPhases(result, budgetCopper, freeBagSlots, ownedCounts)
  if not result or not result.steps or #result.steps == 0 then
    return {
      phases = {},
      peakWalletCopper = 0,
      allAtOnceCopper = 0,
      reachableSkill = result and result.options and result.options.toSkill or 300,
    }
  end

  ownedCounts = ownedCounts or {}
  local useBags = result.options and result.options.useBags == true
  local budget = tonumber(budgetCopper) or 0
  local safeBagCap = math_max(6, math_min(28, (tonumber(freeBagSlots) or 24) - 4))
  local Items = ns.Items or {}

  -- Build lookup tables from full shopping lists for exact unit prices & source mapping
  local shopUnitPrice = {}
  local shopSource = {}
  local shopName = {}
  local shopIsPattern = {}
  local function indexShop(list, src)
    if not list then return end
    for i = 1, #list do
      local it = list[i]
      shopUnitPrice[it.itemId] = it.unitPrice or 0
      shopSource[it.itemId] = src
      shopName[it.itemId] = it.name
      if it.isPattern then
        shopIsPattern[it.itemId] = true
      end
    end
  end
  indexShop(result.ahShoppingList, "ah")
  indexShop(result.vendorShoppingList, "vendor")

  -- Collect all items consumed by any step so we never mark intermediates as sellable
  local allConsumedIds = {}
  for i = 1, #result.steps do
    local mats = result.steps[i].materials or {}
    for j = 1, #mats do
      allConsumedIds[mats[j].itemId] = true
    end
  end

  -- Fast All-at-Once mode (budget == 0): 1 single phase matching the full route verbatim
  if budget == 0 then
    local sellable = {}
    local sellBackTotal = 0
    for i = 1, #result.steps do
      local st = result.steps[i]
      if st.canAutoVendor and st.resultItemId and not allConsumedIds[st.resultItemId] then
        local q = st.surplusUnits or 0
        if q > 0 then
          local rec = sellable[st.resultItemId]
          if rec then
            rec.maxQty = rec.maxQty + q
          else
            sellable[st.resultItemId] = {
              itemId = st.resultItemId,
              name = st.resultName or st.recipeName,
              maxQty = q,
              sellPrice = st.resultSellPrice or 0,
            }
          end
          sellBackTotal = sellBackTotal + q * (st.resultSellPrice or 0)
        end
      end
    end
    local spend = (result.totals.grossAhCost or 0) + (result.totals.vendorSuppliesCost or 0) + (result.totals.patternCost or 0)
    return {
      phases = {
        {
          index = 1,
          label = string.format("All (%d->%d)", result.options.fromSkill, result.options.toSkill),
          fromSkill = result.options.fromSkill,
          toSkill = result.options.toSkill,
          steps = result.steps,
          ahShoppingList = result.ahShoppingList,
          vendorShoppingList = result.vendorShoppingList,
          spendCopper = spend,
          sellBackCopper = sellBackTotal,
          netCopper = spend - sellBackTotal,
          peakBagSlots = 0,
          sellableOutputs = sellable,
          fitsBudget = true,
          cumulativeMinWallet = spend,
        },
      },
      peakWalletCopper = spend,
      allAtOnceCopper = spend,
      reachableSkill = result.options.toSkill,
    }
  end

  -- Helper to expand crafted intermediate materials for a step into raw buyable mats
  local prof = result.options and result.options.profession or "tailoring"
  local profRecipes = ns.RecipesByProfession and ns.RecipesByProfession[prof] or {}
  local producerByItem = {}
  local recipeById = {}
  for i = 1, #profRecipes do
    local r = profRecipes[i]
    recipeById[r[R_ID]] = r
    local res = r[R_RESULT]
    if res and r[R_SOURCE] ~= "bop_or_rep" then
      local outId = res[RES_ID]
      local ex = producerByItem[outId]
      if not ex or (r[R_SOURCE] == "trainer" and ex[R_SOURCE] ~= "trainer") or (r[R_SOURCE] == ex[R_SOURCE] and r[R_MIN] < ex[R_MIN]) then
        producerByItem[outId] = r
      end
    end
  end

  local function rawMatsForStep(st, availableInter)
    local rawAh = {}
    local rawVendor = {}
    local function addRaw(itemId, name, qty, visited)
      if qty <= 0 then return end
      local haveInter = availableInter[itemId] or 0
      if haveInter > 0 then
        local take = math_min(haveInter, qty)
        availableInter[itemId] = haveInter - take
        qty = qty - take
        if qty <= 0 then return end
      end
      if not shopSource[itemId] and not (visited and visited[itemId]) then
        local prod = producerByItem[itemId]
        if prod and prod[R_MATS] and #prod[R_MATS] > 0 then
          local nextV = copySetWith(visited, itemId)
          local subCrafts = math_ceil(qty / math_max(1, prod[R_OUTQTY] or 1))
          for j = 1, #prod[R_MATS] do
            local sm = prod[R_MATS][j]
            addRaw(sm[1], sm[3], subCrafts * sm[2], nextV)
          end
          return
        end
      end
      local src = shopSource[itemId]
      if not src then
        local it = Items[itemId]
        src = (it and it[I_VENDOR] and it[I_VENDOR] > 0) and "vendor" or "ah"
      end
      local bucket = (src == "vendor") and rawVendor or rawAh
      local prev = bucket[itemId]
      if prev then
        prev.qty = prev.qty + qty
      else
        bucket[itemId] = { qty = qty, name = shopName[itemId] or name }
      end
    end

    local mats = st.materials or {}
    for mIdx = 1, #mats do
      local m = mats[mIdx]
      addRaw(m.itemId, m.name, m.totalCount or (st.crafts * (m.countPerCraft or 1)), nil)
    end
    -- Include pattern on first batch if non-trainer
    local r = recipeById[st.recipeId]
    if r and r[R_SOURCE] ~= "trainer" and r[R_PATID] and (st.patternCost or 0) > 0 then
      local patId = r[R_PATID]
      local pSrc = shopSource[patId] or "ah"
      local bucket = (pSrc == "vendor") and rawVendor or rawAh
      if not bucket[patId] then
        bucket[patId] = { qty = 1, name = shopName[patId] or r[R_PATNAME] or ("Pattern: " .. st.recipeName), isPattern = true }
      end
    end
    return rawAh, rawVendor
  end

  local function estimateStepSpend(st)
    local out = (st.grossCost or 0) + (st.patternCost or 0)
    return math_max(0, out)
  end

  -- Step 1: Split steps at trainer caps (75, 150, 225) and split oversized vendor-loop batches
  local pieces = {}
  local caps = { 75, 150, 225 }
  for i = 1, #result.steps do
    local queue = { result.steps[i] }
    for cIdx = 1, #caps do
      local cap = caps[cIdx]
      local nextQ = {}
      for q = 1, #queue do
        local s = queue[q]
        if s.fromSkill < cap and s.toSkill > cap and (s.crafts or 1) > 1 then
          local frac = (cap - s.fromSkill) / math_max(1, s.toSkill - s.fromSkill)
          local c1 = math_max(1, math_min(s.crafts - 1, round(s.crafts * frac)))
          local c2 = math_max(1, s.crafts - c1)
          nextQ[#nextQ + 1] = cloneStepSlice(s, s.fromSkill, cap, c1, 1, 2)
          nextQ[#nextQ + 1] = cloneStepSlice(s, cap, s.toSkill, c2, 2, 2)
        else
          nextQ[#nextQ + 1] = s
        end
      end
      queue = nextQ
    end

    -- Sub-batch heavy non-stackable or high-spend vendorable steps so they fit in bags & budget
    for q = 1, #queue do
      local s = queue[q]
      local stepSpend = estimateStepSpend(s)
      local canSplit = (s.crafts or 1) >= 6 and s.canAutoVendor and not allConsumedIds[s.resultItemId]
      local needBagSplit = s.resultNonStackable and (s.crafts or 1) > safeBagCap
      local needBudgetSplit = (budget > 0) and (stepSpend > budget)
      if canSplit and (needBagSplit or needBudgetSplit) then
        local perCraft = stepSpend / math_max(1, s.crafts)
        local maxByBag = s.resultNonStackable and safeBagCap or s.crafts
        local maxByBudget = (budget > 0 and perCraft > 0) and math_max(2, math_floor((budget * 0.9) / perCraft)) or s.crafts
        local batchSize = math_max(2, math_min(maxByBag, maxByBudget))
        if batchSize < s.crafts then
          local nBatches = math_ceil(s.crafts / batchSize)
          local remCrafts = s.crafts
          local curSkill = s.fromSkill
          local span = s.toSkill - s.fromSkill
          for b = 1, nBatches do
            local take = (b == nBatches) and remCrafts or math_min(remCrafts, batchSize)
            local nextSkill = (b == nBatches) and s.toSkill or math_min(s.toSkill, curSkill + math_max(1, round(span * (take / s.crafts))))
            pieces[#pieces + 1] = cloneStepSlice(s, curSkill, math_max(curSkill + 1, nextSkill), take, b, nBatches)
            remCrafts = remCrafts - take
            curSkill = nextSkill
          end
        else
          pieces[#pieces + 1] = s
        end
      else
        pieces[#pieces + 1] = s
      end
    end
  end

  -- Step 2: Group pieces into cashflow phases respecting trainer caps, bag cap, and budget cap
  local phaseGroups = {}
  local curGroup = nil
  local function tierOf(skill)
    if skill < 75 then return 1 end
    if skill < 150 then return 2 end
    if skill < 225 then return 3 end
    return 4
  end

  for i = 1, #pieces do
    local s = pieces[i]
    local sSpend = estimateStepSpend(s)
    local sBagSlots = (s.resultNonStackable and s.canAutoVendor) and (s.crafts or 1) or 0
    local sTier = tierOf(s.fromSkill)

    local mustStartNew = (curGroup == nil)
      or (curGroup.tier ~= sTier)
      or (s.batchIdx ~= nil and s.batchIdx > 1)
      or (curGroup.bagSlots > 0 and (curGroup.bagSlots + sBagSlots) > safeBagCap)
      or (budget > 0 and curGroup.spend > 0 and (curGroup.spend + sSpend) > budget)

    if mustStartNew then
      curGroup = {
        tier = sTier,
        steps = {},
        spend = 0,
        bagSlots = 0,
      }
      phaseGroups[#phaseGroups + 1] = curGroup
    end
    curGroup.steps[#curGroup.steps + 1] = s
    curGroup.spend = curGroup.spend + sSpend
    curGroup.bagSlots = curGroup.bagSlots + sBagSlots
  end

  -- Step 3: Materialize exact per-phase shopping lists, sellable outputs, and rolling wallet peak
  local phases = {}
  local interStock = {}
  local remainingOwned = {}
  for id, cnt in pairs(ownedCounts) do
    remainingOwned[id] = cnt
  end
  local purchasedPatterns = {}

  local wallet = 0
  local minWallet = 0
  local reachableSkill = result.options.fromSkill
  local budgetExceeded = false

  for pIdx = 1, #phaseGroups do
    local g = phaseGroups[pIdx]
    local pAh = {}
    local pVend = {}
    local sellable = {}
    local sellBackCopper = 0

    for sIdx = 1, #g.steps do
      local st = g.steps[sIdx]
      local rawAh, rawVend = rawMatsForStep(st, interStock)
      for itemId, rec in pairs(rawAh) do
        if not (rec.isPattern and purchasedPatterns[itemId]) then
          if rec.isPattern then purchasedPatterns[itemId] = true end
          local prev = pAh[itemId]
          if prev then prev.qty = prev.qty + rec.qty else pAh[itemId] = { qty = rec.qty, name = rec.name, isPattern = rec.isPattern } end
        end
      end
      for itemId, rec in pairs(rawVend) do
        if not (rec.isPattern and purchasedPatterns[itemId]) then
          if rec.isPattern then purchasedPatterns[itemId] = true end
          local prev = pVend[itemId]
          if prev then prev.qty = prev.qty + rec.qty else pVend[itemId] = { qty = rec.qty, name = rec.name, isPattern = rec.isPattern } end
        end
      end

      -- Record intermediate production available for later steps/phases
      if st.resultItemId and allConsumedIds[st.resultItemId] then
        local produced = (st.crafts or 0) * (st.outputQuantity or 1) + (st.extraCrafted or 0)
        interStock[st.resultItemId] = (interStock[st.resultItemId] or 0) + produced
      elseif st.canAutoVendor and st.resultItemId then
        local q = st.surplusUnits or 0
        if q > 0 then
          local rec = sellable[st.resultItemId]
          if rec then
            rec.maxQty = rec.maxQty + q
          else
            sellable[st.resultItemId] = {
              itemId = st.resultItemId,
              name = st.resultName or st.recipeName,
              maxQty = q,
              sellPrice = st.resultSellPrice or 0,
            }
          end
          sellBackCopper = sellBackCopper + q * (st.resultSellPrice or 0)
        end
      end
    end

    local function finalizeList(map, src)
      local out = {}
      local totalSpend = 0
      for itemId, rec in pairs(map) do
        local uPrice = shopUnitPrice[itemId] or 0
        local ownedHere = useBags and math_min(rec.qty, remainingOwned[itemId] or 0) or 0
        if ownedHere > 0 then
          remainingOwned[itemId] = (remainingOwned[itemId] or 0) - ownedHere
        end
        local toBuy = math_max(0, rec.qty - ownedHere)
        local fullCost = uPrice * rec.qty
        local remCost = uPrice * toBuy
        totalSpend = totalSpend + remCost
        out[#out + 1] = {
          itemId = itemId,
          name = rec.name,
          quantity = rec.qty,
          owned = ownedHere,
          toBuy = toBuy,
          unitPrice = uPrice,
          totalCost = fullCost,
          remainingCost = remCost,
          source = src,
          isPattern = rec.isPattern,
        }
      end
      table_sort(out, function(a, b)
        if a.totalCost ~= b.totalCost then return a.totalCost > b.totalCost end
        return a.itemId < b.itemId
      end)
      return out, totalSpend
    end

    local ahList, ahSpend = finalizeList(pAh, "ah")
    local vendList, vendSpend = finalizeList(pVend, "vendor")
    local spendCopper = ahSpend + vendSpend

    wallet = wallet - spendCopper
    if wallet < minWallet then
      minWallet = wallet
    end
    local cumPeak = -minWallet
    wallet = wallet + sellBackCopper

    local fits = (budget <= 0) or (cumPeak <= budget)
    if fits and not budgetExceeded then
      reachableSkill = g.steps[#g.steps].toSkill
    else
      budgetExceeded = true
    end

    local pFrom = g.steps[1].fromSkill
    local pTo = g.steps[#g.steps].toSkill
    local batchTag = ""
    if #g.steps == 1 and g.steps[1].batchTotal and g.steps[1].batchTotal > 1 then
      batchTag = string.format(" #%d", g.steps[1].batchIdx)
    end

    phases[#phases + 1] = {
      index = pIdx,
      label = string.format("P%d: %d-%d%s", pIdx, pFrom, pTo, batchTag),
      fromSkill = pFrom,
      toSkill = pTo,
      steps = g.steps,
      ahShoppingList = ahList,
      vendorShoppingList = vendList,
      spendCopper = spendCopper,
      sellBackCopper = sellBackCopper,
      netCopper = spendCopper - sellBackCopper,
      peakBagSlots = g.bagSlots,
      sellableOutputs = sellable,
      fitsBudget = fits,
      cumulativeMinWallet = cumPeak,
    }
  end

  local allAtOnce = (result.totals.grossAhCost or 0) + (result.totals.vendorSuppliesCost or 0) + (result.totals.patternCost or 0)
  return {
    phases = phases,
    peakWalletCopper = -minWallet,
    allAtOnceCopper = allAtOnce,
    reachableSkill = reachableSkill,
  }
end

--- Pre-flight readiness check: level-35 Artisan lock, missing tools, and Artisan quest mats.
function Solver.GetPreFlightChecks(result, ownedCounts, playerLevel)
  local alerts = {}
  if not result or not result.options then
    return alerts
  end
  ownedCounts = ownedCounts or {}
  local opts = result.options
  local prof = opts.profession
  local toSkill = opts.toSkill or 300
  local fromSkill = opts.fromSkill or 1

  -- 1. Level 35 Artisan cap guard (saves low-level bank alts from buying 225->300 mats)
  if toSkill > 225 and playerLevel and playerLevel > 0 and playerLevel < 35 then
    alerts[#alerts + 1] = string.format(
      "Level %d alt: Artisan (225-300) requires level 35! Lower target to 225 or level up first.",
      playerLevel
    )
  end

  -- 2. Required profession tools (Blacksmith Hammer, Arclight Spanner, Gyromatic Micro-Adjustor, Philosopher's Stone)
  local tools = ns.PROFESSION_TOOLS and ns.PROFESSION_TOOLS[prof]
  if tools then
    local missing = {}
    for i = 1, #tools do
      local t = tools[i]
      if toSkill >= (t.minSkill or 1) and (ownedCounts[t.itemId] or 0) <= 0 then
        missing[#missing + 1] = t.name
      end
    end
    if #missing > 0 then
      alerts[#alerts + 1] = "Missing tool(s): " .. table_concat(missing, ", ")
    end
  end

  -- 3. Artisan quest / Expert book checks (Cooking Clamlette Surprise, First Aid Triage)
  local qInfo = ns.ARTISAN_QUESTS and ns.ARTISAN_QUESTS[prof]
  if qInfo then
    if qInfo.expertBook and fromSkill <= 150 and toSkill > 150 and (ownedCounts[qInfo.expertBook.itemId] or 0) <= 0 then
      alerts[#alerts + 1] = "Pack 1g for " .. qInfo.expertBook.name
    end
    if qInfo.artisanQuest and fromSkill <= 225 and toSkill > 225 and qInfo.artisanQuest.items and #qInfo.artisanQuest.items > 0 then
      local qMissing = {}
      for i = 1, #qInfo.artisanQuest.items do
        local qi = qInfo.artisanQuest.items[i]
        local have = ownedCounts[qi.itemId] or 0
        if have < qi.count then
          qMissing[#qMissing + 1] = string.format("%dx %s", qi.count - have, qi.name)
        end
      end
      if #qMissing > 0 then
        alerts[#alerts + 1] = "Artisan quest mats: " .. table_concat(qMissing, ", ")
      end
    end
  end

  return alerts
end
