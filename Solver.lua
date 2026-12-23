-- Solver.lua — Exact Lua 5.1 mirror of forever-craft-site/src/lib/optimizer.ts (Engine v2)
-- True (skill, recipe) Viterbi DP with O(1) top-2 min-switch trick,
-- deterministic per-skill intermediate creditFrac (Bellman optimal),
-- bounded-layer maxRecipes cap, goldSpeed (0..100), afkWeight (0..100),
-- pinnedSegments, exact Pareto routeBounds, and <1ms 3D Pareto per-step alternatives.
local _, ns = ...

local Solver = {}
ns.Solver = Solver

local math_floor = math.floor
local math_ceil = math.ceil
local math_max = math.max
local math_min = math.min
local math_sqrt = math.sqrt
local math_abs = math.abs
local table_sort = table.sort
local table_concat = table.concat
local huge = math.huge

local SWITCH_PENALTY_COPPER = 8
local AH_CUT_MULTIPLIER = 0.95
local LIQUID_RESALE_MIN_SOLD_PER_DAY = 15
local LIQUID_RESALE_MIN_VOL = 10
local MAX_DP_SEGMENTS = 25
local MAX_ALTERNATIVES_PER_STEP = 5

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

local function clamp(x, lo, hi)
  return math_max(lo, math_min(hi, x))
end

local function switchPenaltyForAfk(afkWeight)
  if afkWeight <= 0 then
    return SWITCH_PENALTY_COPPER
  end
  return SWITCH_PENALTY_COPPER + afkWeight * 200
end

local function frictionPerCraftForAfk(hasResult, isNonStack, afkWeight)
  if afkWeight <= 0 then
    return 0
  end
  if not hasResult then
    return afkWeight * 2
  end
  if isNonStack then
    return afkWeight * 1.5
  end
  return 0
end

local function goldSpeedToGph(goldSpeed)
  return (clamp(goldSpeed, 0, 100) / 100) * 120
end

local function skillBucket(skill)
  if skill >= 250 then return 5 end
  if skill >= 200 then return 4 end
  if skill >= 140 then return 3 end
  if skill >= 100 then return 2 end
  if skill >= 50 then return 1 end
  return 0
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
  local n = math_max(0, count)
  local expectedTotal = round(n * evalResult.evPerItem)
  local riskAdjustedTotal
  if deRisk == "unlucky" then
    riskAdjustedTotal = math_max(0, round(n * evalResult.evPerItem * 0.90))
  else
    local z = (deRisk == "safe") and 1 or 0
    riskAdjustedTotal = math_max(0, round(n * evalResult.evPerItem - z * math_sqrt(n * evalResult.varPerItem)))
  end
  local vendorTotal = n * vendorPerItem
  local usedDe = (n > 0) and (riskAdjustedTotal > vendorTotal)
  local isMarginal = (vendorPerItem > 0) and (n > 0) and (math_abs(riskAdjustedTotal - vendorTotal) <= math_max(300 * n, round(vendorTotal * 0.15)))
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
    isMarginal = isMarginal,
    skipReason = skipReason,
    yields = evalResult.yields,
  }
end

--- Main optimizer entrypoint (Engine v2 Viterbi DP).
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

  local hasGoldSpeed = (type(options.goldSpeed) == "number" and options.goldSpeed == options.goldSpeed)
  local goldSpeed = hasGoldSpeed and clamp(round(options.goldSpeed), 0, 100) or nil
  local effectiveTimeGph = hasGoldSpeed and goldSpeedToGph(options.goldSpeed) or timeValueGoldPerHour
  local afkWeight = (type(options.afkWeight) == "number" and options.afkWeight == options.afkWeight)
    and clamp(round(options.afkWeight), 0, 100) or 0
  local maxRecipesOpt = (type(options.maxRecipes) == "number" and options.maxRecipes >= 1)
    and math_floor(options.maxRecipes) or nil

  local includeVendorSellBack = options.includeVendorSellBack ~= false
  local includeDisenchant = options.includeDisenchant == true
  local deRisk = (options.deRisk == "safe" or options.deRisk == "unlucky") and options.deRisk or "expected"
  local deZ = (deRisk == "safe") and 1 or 0
  local extraMatBufferPct = (type(options.extraMatBufferPct) == "number" and options.extraMatBufferPct == options.extraMatBufferPct and options.extraMatBufferPct > 0)
    and clamp(round(options.extraMatBufferPct), 0, 50) or 0
  local riskZ = RNG_RISK_Z[rngRisk] or 0
  local minAllowedProb = GREEN_MIN_PROB[greenTolerance] or 0.01
  local useBags = options.useBags == true
  local bagAware = options.bagAware == true and useBags
  local itemDispositions = type(options.itemDispositions) == "table" and options.itemDispositions or {}
  local excludedItems = type(options.excludedItems) == "table" and options.excludedItems or {}
  ownedCounts = ownedCounts or {}

  local rawRecipes = (ns.RecipesByProfession and ns.RecipesByProfession[profession]) or {}

  local function isNonStackable(r)
    local res = r[R_RESULT]
    if not res then
      return false
    end
    local resId = res[RES_ID]
    local resIt = resId and Items[resId] or nil
    local resIsBag = resIt and resIt[I_ISBAG] == true or false
    return (res[RES_NONSTACK] == true) or resIsBag
  end

  -- Filter recipes by faction & exclude long cooldowns (>= 1h)
  local profRecipes = {}
  local recipeById = {}
  for i = 1, #rawRecipes do
    local r = rawRecipes[i]
    local rf = r[R_FACTION]
    local cd = r[R_COOLDOWN]
    if (not rf or faction == "neutral" or rf == faction) and (not cd or cd < 3600000) then
      profRecipes[#profRecipes + 1] = r
      recipeById[r[R_ID]] = r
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
  local rodMilestoneIds = {}
  if profession == "enchanting" and ns.ENCHANTING_ROD_MILESTONES then
    for i = 1, #ns.ENCHANTING_ROD_MILESTONES do
      local m = ns.ENCHANTING_ROD_MILESTONES[i]
      rodMilestoneIds[m.recipeId] = true
      if m.minSkill >= fromSkill and m.minSkill < toSkill then
        local rod = recipeById[m.recipeId]
        if rod then
          mandatoryBySkill[m.minSkill] = rod
        end
      end
    end
  end

  -- Normalize user-pinned segments inside [fromSkill, toSkill)
  local pinAtSkill = {}
  local pinnedRecipes = {}
  local normalizedPins = {}
  if type(options.pinnedSegments) == "table" and #options.pinnedSegments > 0 then
    for i = 1, #options.pinnedSegments do
      local seg = options.pinnedSegments[i]
      local r = seg and seg.recipeId and recipeById[seg.recipeId] or nil
      if r and r[R_SOURCE] ~= "bop_or_rep" then
        local lo = math_max(fromSkill, math_floor(seg.fromSkill or fromSkill))
        local hi = math_min(toSkill, math_floor(seg.toSkill or fromSkill))
        if hi > lo then
          normalizedPins[#normalizedPins + 1] = { fromSkill = lo, toSkill = hi, recipeId = r[R_ID] }
          pinnedRecipes[r[R_ID]] = true
          for s = lo, hi - 1 do
            if not mandatoryBySkill[s] and r[R_MIN] <= s and s < r[R_GREY] then
              pinAtSkill[s] = r
            end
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
    local rawVendorSell = math_max(0, res[RES_SELL] or 0)
    if disp == "vendor" then
      return rawVendorSell, (rawVendorSell > 0 and "vendor" or "none")
    end
    local vendorSell = includeVendorSellBack and rawVendorSell or 0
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
    local floorPerUnit
    if deRisk == "unlucky" then
      floorPerUnit = math_max(0, deEval.evPerItem * 0.90)
    else
      floorPerUnit = math_max(0, deEval.evPerItem - deZ * math_sqrt(deEval.varPerItem / math_max(1, estBatchUnits)))
    end
    if forceDe then
      return floorPerUnit
    end
    return math_max(baseVal, floorPerUnit)
  end

  local function getTimePenaltyPerCraft(recipe, gph)
    if gph <= 0 then
      return 0
    end
    local castMs = (recipe[R_CASTMS] and recipe[R_CASTMS] > 0) and recipe[R_CASTMS] or 3000
    return (castMs * gph) / 360
  end

  local function quoteMaterial(itemId, atSkill, estQtyMap, allowedPatterns, timeGphForSub, visited)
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
      if directCost and #mats == 1 and mats[1][2] >= 3 then
        local rawCurve = priceLookup(mats[1][1])
        local rawVol = rawCurve and rawCurve[7] or 0
        local neededRaw = (estQty * mats[1][2]) / math_max(1, producer[R_OUTQTY])
        if rawVol < neededRaw then
          allowConversion = false
        end
      end

      if allowConversion then
        local nextVisited = nil
        local craftTotal = 0
        local valid = true
        for i = 1, #mats do
          local mid = mats[i][1]
          local subCost
          if producerByItem[mid] then
            if not nextVisited then
              nextVisited = copySetWith(visited, itemId)
            end
            subCost = quoteMaterial(mid, atSkill, estQtyMap, allowedPatterns, timeGphForSub, nextVisited)
          else
            subCost = getDirectQuote(mid, estQtyMap[mid] or 50)
          end
          if not subCost then
            valid = false
            break
          end
          craftTotal = craftTotal + subCost * mats[i][2]
        end
        if valid then
          local craftUnit = round((craftTotal + getTimePenaltyPerCraft(producer, timeGphForSub)) / producer[R_OUTQTY])
          if not directCost or craftUnit <= directCost then
            return craftUnit, "crafted", producer
          end
        end
      end
    end

    return directCost, directSource, nil
  end

  local function craftGrossCost(recipe, atSkill, estQtyMap, allowedPatterns, timeGphForSub)
    local total = 0
    local mats = recipe[R_MATS]
    for i = 1, #mats do
      local qCost = quoteMaterial(mats[i][1], atSkill, estQtyMap, allowedPatterns, timeGphForSub, nil)
      if not qCost then
        return nil
      end
      total = total + qCost * mats[i][2]
    end
    return total
  end

  -- Precompute deterministic per-skill creditFrac[itemId][s] in [0, 1] before each DP pass
  local function buildCreditFractions(downstreamDemand)
    local fracs = {}
    for outId, budget in pairs(downstreamDemand) do
      if budget > 0 then
        local producer = producerByItem[outId]
        if producer then
          local remaining = budget
          local lo = math_max(fromSkill, producer[R_MIN])
          local hi = math_min(toSkill, producer[R_GREY])
          local perSkill = {}
          local anySet = false
          for s = lo, hi - 1 do
            if remaining <= 0 then
              break
            end
            local exp = Solver.RiskAdjustedCraftsAtSkill(producer, s, workingOvertimeRank, rngRisk)
            if exp < huge then
              local produced = exp * producer[R_OUTQTY]
              if produced > 0 then
                local take = math_min(produced, remaining)
                perSkill[s] = take / produced
                remaining = remaining - take
                anySet = true
              end
            end
          end
          if anySet then
            fracs[outId] = perSkill
          end
        end
      end
    end
    return fracs
  end

  -- Build cached per-skill matrix M of candidate recipes & pure gold/craft metrics
  local function buildCostMatrix(eligibleRecipes, allowedPatterns, creditFracByItem, estQtyMap, prevRecipeCrafts, fallbackRecipes, timeGphForSub)
    local poolIdxById = {}
    local poolRecipes = {}
    local function registerPool(r)
      local rid = r[R_ID]
      local existing = poolIdxById[rid]
      if existing ~= nil then
        return existing
      end
      local idx = #poolRecipes + 1
      poolRecipes[idx] = r
      poolIdxById[rid] = idx
      return idx
    end

    for i = 1, #eligibleRecipes do registerPool(eligibleRecipes[i]) end
    if fallbackRecipes then
      for i = 1, #fallbackRecipes do registerPool(fallbackRecipes[i]) end
    end
    for _, r in pairs(mandatoryBySkill) do registerPool(r) end
    for _, r in pairs(pinAtSkill) do registerPool(r) end

    local grossMemo = {}
    local replMemo = {}
    local NIL_SENTINEL = false

    local function cachedGrossCost(r, skill)
      local key = r[R_ID] * 8 + skillBucket(skill)
      local cached = grossMemo[key]
      if cached ~= nil then
        return cached == NIL_SENTINEL and nil or cached
      end
      local val = craftGrossCost(r, skill, estQtyMap, allowedPatterns, timeGphForSub)
      grossMemo[key] = (val == nil) and NIL_SENTINEL or val
      return val
    end

    local function cachedReplCost(itemId, skill)
      local key = itemId * 8 + skillBucket(skill)
      local cached = replMemo[key]
      if cached ~= nil then
        return cached == NIL_SENTINEL and nil or cached
      end
      local val = quoteMaterial(itemId, skill, estQtyMap, allowedPatterns, timeGphForSub, nil)
      replMemo[key] = (val == nil) and NIL_SENTINEL or val
      return val
    end

    local function evalCell(r, skill, enforceGreenFloor, bypassGreen)
      local p = Solver.SkillUpProbability(r, skill, workingOvertimeRank)
      if p <= 0 then
        return nil
      end
      local res = r[R_RESULT]
      local outId = res and res[RES_ID] or nil
      local creditFrac = 0
      if outId and usedAsMaterial[outId] then
        local map = creditFracByItem[outId]
        if map and map[skill] then
          creditFrac = map[skill]
        end
      end
      local isNeededIntermediate = (creditFrac > 0) and (not rodMilestoneIds[r[R_ID]])

      if not bypassGreen and enforceGreenFloor and p < minAllowedProb and not isNeededIntermediate then
        return nil
      end

      local meanCrafts = 1 / p
      local variance = (p >= 1.0) and 0 or ((1 - p) / (p * p))
      local expCrafts = (riskZ <= 0 or variance <= 0) and meanCrafts or (meanCrafts + riskZ * 0.28 * math_sqrt(variance))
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

      local effectiveCreditTotal = resalePerCraft * expCrafts
      if isNeededIntermediate and outId then
        local producedUnits = expCrafts * r[R_OUTQTY]
        local creditedUnits = producedUnits * creditFrac
        local surplusUnits = math_max(0, producedUnits - creditedUnits)
        local replCost = cachedReplCost(outId, math_max(skill, r[R_MIN]))
        local unitCredit = math_max(resaleVal, replCost or round(grossPerCraft / r[R_OUTQTY]))
        effectiveCreditTotal = creditedUnits * unitCredit + surplusUnits * resaleVal
      end

      local patCostFull = 0
      local patternAmortizedCost = 0
      if r[R_SOURCE] ~= "trainer" then
        local pCost = getPatternAcquisitionCost(r)
        if not pCost and not allowedPatterns[r[R_ID]] then
          return nil
        end
        if pCost then
          patCostFull = pCost
          if not allowedPatterns[r[R_ID]] then
            patternAmortizedCost = pCost / math_min(20, math_max(1, spanHi - spanLo))
          end
        end
      end

      local grossTotal = grossPerCraft * expCrafts
      local goldObj = grossTotal - effectiveCreditTotal + patternAmortizedCost
      local castMs = (r[R_CASTMS] and r[R_CASTMS] > 0) and r[R_CASTMS] or 3000

      return {
        rIdx = registerPool(r),
        recipe = r,
        recipeId = r[R_ID],
        goldObj = goldObj,
        grossAtExp = grossTotal,
        creditAtExp = effectiveCreditTotal,
        expCrafts = expCrafts,
        meanCrafts = meanCrafts,
        variance = variance,
        castMs = castMs,
        hasResult = (res ~= nil),
        isNonStack = isNonStackable(r),
        isPattern = (r[R_SOURCE] ~= "trainer"),
        patternCost = patCostFull,
        isMandatory = false,
      }
    end

    local cellsBySkill = {}
    local bySkillAndIdx = {}

    for s = fromSkill, toSkill - 1 do
      local mandatory = mandatoryBySkill[s]
      if mandatory then
        local gross = craftGrossCost(mandatory, s, estQtyMap, allowedPatterns, timeGphForSub) or 0
        local rIdx = registerPool(mandatory)
        local cell = {
          rIdx = rIdx,
          recipe = mandatory,
          recipeId = mandatory[R_ID],
          goldObj = gross,
          grossAtExp = gross,
          creditAtExp = 0,
          expCrafts = 1,
          meanCrafts = 1,
          variance = 0,
          castMs = (mandatory[R_CASTMS] and mandatory[R_CASTMS] > 0) and mandatory[R_CASTMS] or 3000,
          hasResult = (mandatory[R_RESULT] ~= nil),
          isNonStack = isNonStackable(mandatory),
          isPattern = (mandatory[R_SOURCE] ~= "trainer"),
          patternCost = 0,
          isMandatory = true,
        }
        cellsBySkill[s] = { cell }
        bySkillAndIdx[s] = { [rIdx] = cell }
      else
        local pinned = pinAtSkill[s]
        local usedPin = false
        if pinned then
          local pinCell = evalCell(pinned, s, false, true)
          if pinCell then
            cellsBySkill[s] = { pinCell }
            bySkillAndIdx[s] = { [pinCell.rIdx] = pinCell }
            usedPin = true
          end
        end

        if not usedPin then
          local function collect(pool, enforceGreen)
            local out = {}
            local seen = {}
            for i = 1, #pool do
              local r = pool[i]
              local rid = r[R_ID]
              if not rodMilestoneIds[rid] and r[R_MIN] <= s and s < r[R_GREY] and not seen[rid] then
                local cell = evalCell(r, s, enforceGreen, false)
                if cell then
                  seen[rid] = true
                  out[#out + 1] = cell
                end
              end
            end
            return out
          end

          local cells = collect(eligibleRecipes, true)
          if #cells == 0 then cells = collect(eligibleRecipes, false) end
          if #cells == 0 and fallbackRecipes and #fallbackRecipes > 0 then
            cells = collect(fallbackRecipes, true)
            if #cells == 0 then cells = collect(fallbackRecipes, false) end
          end

          if #cells > 0 then
            cellsBySkill[s] = cells
            local map = {}
            for i = 1, #cells do
              map[cells[i].rIdx] = cells[i]
            end
            bySkillAndIdx[s] = map
          end
        end
      end
    end

    return {
      poolRecipes = poolRecipes,
      cellsBySkill = cellsBySkill,
      bySkillAndIdx = bySkillAndIdx,
    }
  end

  local function computeMinSegments(matrix)
    local totalSegs = 0
    local s = fromSkill
    while s < toSkill do
      local cells = matrix.cellsBySkill[s]
      if not cells or #cells == 0 then
        s = s + 1
      else
        local farthest = s + 1
        for i = 1, #cells do
          local rIdx = cells[i].rIdx
          local cur = s + 1
          while cur < toSkill do
            local nm = matrix.bySkillAndIdx[cur]
            if not nm or not nm[rIdx] then
              break
            end
            cur = cur + 1
          end
          if cur > farthest then
            farthest = cur
          end
        end
        totalSegs = totalSegs + 1
        s = farthest
      end
    end
    return totalSegs
  end

  local function cellNodeCost(c, timeGph, afk)
    if c.isMandatory then
      return c.goldObj
    end
    local timeCost = c.expCrafts * getTimePenaltyPerCraft(c.recipe, timeGph)
    local friction = c.expCrafts * frictionPerCraftForAfk(c.hasResult, c.isNonStack, afk)
    return c.goldObj + timeCost + friction
  end

  local function solveViterbiOnMatrix(matrix, timeGph, afk, maxRecipesCap, extraCaps)
    local swPen = switchPenaltyForAfk(afk)
    local chosenBySkill = {}
    local skillCost = {}
    local gaps = {}
    local totalEstimatedCost = 0
    local byCap = nil

    local blocks = {}
    local gapStart = nil
    local blkStart = nil
    for s = fromSkill, toSkill - 1 do
      local cells = matrix.cellsBySkill[s]
      if not cells or #cells == 0 then
        if blkStart then
          blocks[#blocks + 1] = { start = blkStart, stop = s }
          blkStart = nil
        end
        if not gapStart then gapStart = s end
      else
        if gapStart then
          gaps[#gaps + 1] = { fromSkill = gapStart, toSkill = s }
          gapStart = nil
        end
        if not blkStart then blkStart = s end
      end
    end
    if blkStart then blocks[#blocks + 1] = { start = blkStart, stop = toSkill } end
    if gapStart then gaps[#gaps + 1] = { fromSkill = gapStart, toSkill = toSkill } end

    local clampedMaxRecipes = nil
    local remainingBudget = maxRecipesCap
    if maxRecipesCap ~= nil then
      local minTotal = computeMinSegments(matrix)
      if maxRecipesCap < minTotal then
        clampedMaxRecipes = minTotal
        remainingBudget = minTotal
      end
    end

    for bIdx = 1, #blocks do
      local blk = blocks[bIdx]
      local len = blk.stop - blk.start
      if remainingBudget == nil then
        -- Unconstrained O(1) top-2 Viterbi DP
        local dpPrev = {}
        local dpPrevRid = {}
        local backIdx = {}

        for off = 1, len do
          local s = blk.start + off - 1
          local cells = matrix.cellsBySkill[s]
          local dpCurr = {}
          local dpCurrRid = {}
          local backRow = {}

          if off == 1 then
            for i = 1, #cells do
              local c = cells[i]
              dpCurr[c.rIdx] = cellNodeCost(c, timeGph, afk)
              dpCurrRid[c.rIdx] = c.recipeId
              backRow[c.rIdx] = -1
            end
          else
            local b1Idx, b1Cost, b1Rid = -1, huge, huge
            local b2Idx, b2Cost, b2Rid = -1, huge, huge
            for rIdx, cost in pairs(dpPrev) do
              local rid = dpPrevRid[rIdx]
              if cost < b1Cost or (cost == b1Cost and rid < b1Rid) then
                b2Idx, b2Cost, b2Rid = b1Idx, b1Cost, b1Rid
                b1Idx, b1Cost, b1Rid = rIdx, cost, rid
              elseif cost < b2Cost or (cost == b2Cost and rid < b2Rid) then
                b2Idx, b2Cost, b2Rid = rIdx, cost, rid
              end
            end

            for i = 1, #cells do
              local c = cells[i]
              local nc = cellNodeCost(c, timeGph, afk)
              local stayCost = dpPrev[c.rIdx]
              if stayCost == nil then stayCost = huge end
              local otherIdx = (c.rIdx ~= b1Idx) and b1Idx or b2Idx
              local otherCost = (c.rIdx ~= b1Idx) and b1Cost or b2Cost
              local swCost = (otherIdx >= 0) and (otherCost + swPen) or huge

              if stayCost <= swCost then
                dpCurr[c.rIdx] = stayCost + nc
                backRow[c.rIdx] = c.rIdx
              else
                dpCurr[c.rIdx] = swCost + nc
                backRow[c.rIdx] = otherIdx
              end
              dpCurrRid[c.rIdx] = c.recipeId
            end
          end

          backIdx[off] = backRow
          dpPrev = dpCurr
          dpPrevRid = dpCurrRid
        end

        local endIdx, endCost, endRid = -1, huge, huge
        for rIdx, cost in pairs(dpPrev) do
          local rid = dpPrevRid[rIdx]
          if cost < endCost or (cost == endCost and rid < endRid) then
            endIdx, endCost, endRid = rIdx, cost, rid
          end
        end

        local cur = endIdx
        for off = len, 1, -1 do
          local s = blk.start + off - 1
          local cell = matrix.bySkillAndIdx[s][cur]
          chosenBySkill[s] = cell.recipe
          local sc = cellNodeCost(cell, timeGph, afk)
          skillCost[s] = sc
          totalEstimatedCost = totalEstimatedCost + sc
          cur = backIdx[off][cur]
        end
      else
        -- Bounded-layer DP: dp[seg][rIdx] with O(1) top-2 switch from seg - 1
        local blkMin = 0
        local bs = blk.start
        while bs < blk.stop do
          local cells = matrix.cellsBySkill[bs]
          local far = bs + 1
          for i = 1, #cells do
            local rIdx = cells[i].rIdx
            local cur = bs + 1
            while cur < blk.stop and matrix.bySkillAndIdx[cur] and matrix.bySkillAndIdx[cur][rIdx] do
              cur = cur + 1
            end
            if cur > far then far = cur end
          end
          blkMin = blkMin + 1
          bs = far
        end
        local K = math_max(blkMin, math_min(MAX_DP_SEGMENTS, remainingBudget))

        local dpPrev = {}
        local dpPrevRid = {}
        for seg = 1, K do
          dpPrev[seg] = {}
          dpPrevRid[seg] = {}
        end
        local backSeg = {}
        local backIdx = {}

        for off = 1, len do
          local s = blk.start + off - 1
          local cells = matrix.cellsBySkill[s]
          local dpCurr = {}
          local dpCurrRid = {}
          local bSegRow = {}
          local bIdxRow = {}
          for seg = 1, K do
            dpCurr[seg] = {}
            dpCurrRid[seg] = {}
            bSegRow[seg] = {}
            bIdxRow[seg] = {}
          end

          if off == 1 then
            for i = 1, #cells do
              local c = cells[i]
              dpCurr[1][c.rIdx] = cellNodeCost(c, timeGph, afk)
              dpCurrRid[1][c.rIdx] = c.recipeId
              bSegRow[1][c.rIdx] = 0
              bIdxRow[1][c.rIdx] = -1
            end
          else
            local top1Idx, top1Cost = {}, {}
            local top2Idx, top2Cost = {}, {}
            for seg = 1, K - 1 do
              local b1I, b1C, b1R = -1, huge, huge
              local b2I, b2C, b2R = -1, huge, huge
              local layer = dpPrev[seg]
              local layerRid = dpPrevRid[seg]
              for rIdx, cost in pairs(layer) do
                local rid = layerRid[rIdx]
                if cost < b1C or (cost == b1C and rid < b1R) then
                  b2I, b2C, b2R = b1I, b1C, b1R
                  b1I, b1C, b1R = rIdx, cost, rid
                elseif cost < b2C or (cost == b2C and rid < b2R) then
                  b2I, b2C, b2R = rIdx, cost, rid
                end
              end
              top1Idx[seg] = b1I
              top1Cost[seg] = b1C
              top2Idx[seg] = b2I
              top2Cost[seg] = b2C
            end

            for seg = 1, K do
              local curLayer = dpCurr[seg]
              local curLayerRid = dpCurrRid[seg]
              local prevLayer = dpPrev[seg]
              local bsLayer = bSegRow[seg]
              local biLayer = bIdxRow[seg]
              local prevSeg = seg - 1
              local t1I = prevSeg >= 1 and top1Idx[prevSeg] or -1
              local t1C = prevSeg >= 1 and top1Cost[prevSeg] or huge
              local t2I = prevSeg >= 1 and top2Idx[prevSeg] or -1
              local t2C = prevSeg >= 1 and top2Cost[prevSeg] or huge

              for i = 1, #cells do
                local c = cells[i]
                local rIdx = c.rIdx
                local nc = cellNodeCost(c, timeGph, afk)
                local stayCost = prevLayer[rIdx]
                if stayCost == nil then stayCost = huge end

                local swCost, swPrevIdx = huge, -1
                if seg >= 2 then
                  local oIdx = (rIdx ~= t1I) and t1I or t2I
                  local oCost = (rIdx ~= t1I) and t1C or t2C
                  if oIdx >= 0 then
                    swCost = oCost + swPen
                    swPrevIdx = oIdx
                  end
                end

                if stayCost ~= huge or swCost ~= huge then
                  if stayCost <= swCost then
                    curLayer[rIdx] = stayCost + nc
                    bsLayer[rIdx] = seg
                    biLayer[rIdx] = rIdx
                  else
                    curLayer[rIdx] = swCost + nc
                    bsLayer[rIdx] = prevSeg
                    biLayer[rIdx] = swPrevIdx
                  end
                  curLayerRid[rIdx] = c.recipeId
                end
              end
            end
          end

          backSeg[off] = bSegRow
          backIdx[off] = bIdxRow
          dpPrev = dpCurr
          dpPrevRid = dpCurrRid
        end

        local endSeg, endIdx, endCost, endRid = 1, -1, huge, huge
        for seg = 1, K do
          local layer = dpPrev[seg]
          local layerRid = dpPrevRid[seg]
          for rIdx, cost in pairs(layer) do
            local rid = layerRid[rIdx]
            if cost < endCost or (cost == endCost and (seg < endSeg or (seg == endSeg and rid < endRid))) then
              endSeg, endIdx, endCost, endRid = seg, rIdx, cost, rid
            end
          end
        end

        local curSeg, curIdx = endSeg, endIdx
        for off = len, 1, -1 do
          local s = blk.start + off - 1
          local cell = matrix.bySkillAndIdx[s][curIdx]
          chosenBySkill[s] = cell.recipe
          local sc = cellNodeCost(cell, timeGph, afk)
          skillCost[s] = sc
          totalEstimatedCost = totalEstimatedCost + sc
          local pSeg = backSeg[off][curSeg][curIdx]
          local pIdx = backIdx[off][curSeg][curIdx]
          curSeg = pSeg
          curIdx = pIdx
        end

        if extraCaps and #extraCaps > 0 and #blocks == 1 then
          byCap = {}
          for ecIdx = 1, #extraCaps do
            local capRaw = extraCaps[ecIdx]
            local capK = math_max(blkMin, math_min(K, capRaw))
            local cEndSeg, cEndIdx, cEndCost, cEndRid = 1, -1, huge, huge
            for seg = 1, capK do
              local layer = dpPrev[seg]
              local layerRid = dpPrevRid[seg]
              for rIdx, cost in pairs(layer) do
                local rid = layerRid[rIdx]
                if cost < cEndCost or (cost == cEndCost and (seg < cEndSeg or (seg == cEndSeg and rid < cEndRid))) then
                  cEndSeg, cEndIdx, cEndCost, cEndRid = seg, rIdx, cost, rid
                end
              end
            end
            local capChosen = {}
            local cs, ci = cEndSeg, cEndIdx
            for off = len, 1, -1 do
              local s = blk.start + off - 1
              local cell = matrix.bySkillAndIdx[s][ci]
              capChosen[s] = cell.recipe
              local pSeg = backSeg[off][cs][ci]
              local pIdx = backIdx[off][cs][ci]
              cs = pSeg
              ci = pIdx
            end
            byCap[capRaw] = capChosen
          end
        end
        remainingBudget = math_max(0, remainingBudget - endSeg)
      end
    end

    return chosenBySkill, gaps, skillCost, totalEstimatedCost, clampedMaxRecipes, byCap
  end

  local function runPass(eligibleRecipes, allowedPatterns, downstreamDemand, estQtyMap, prevRecipeCrafts, fallbackRecipes)
    local creditFracByItem = buildCreditFractions(downstreamDemand)
    local matrix = buildCostMatrix(
      eligibleRecipes,
      allowedPatterns,
      creditFracByItem,
      estQtyMap,
      prevRecipeCrafts,
      fallbackRecipes,
      effectiveTimeGph
    )
    local minPossibleRecipes = computeMinSegments(matrix)
    local chosenBySkill, gaps, skillCost, totalEstimatedCost, clampedMaxRecipes = solveViterbiOnMatrix(
      matrix,
      effectiveTimeGph,
      afkWeight,
      maxRecipesOpt
    )

    local nextDemand = {}
    local nextQty = {}
    local nextRecipeCrafts = {}

    local function addRawDemand(itemId, qty, atSkill, visited)
      local _, qSource, craftRec = quoteMaterial(itemId, atSkill, estQtyMap, allowedPatterns, effectiveTimeGph, visited)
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
      matrix = matrix,
      minPossibleRecipes = minPossibleRecipes,
      clampedMaxRecipes = clampedMaxRecipes,
      creditFracByItem = creditFracByItem,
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
  for i = 1, #unlimitedVendorPatterns do fallbackPool[#fallbackPool + 1] = unlimitedVendorPatterns[i] end
  for i = 1, #patternRecipes do fallbackPool[#fallbackPool + 1] = patternRecipes[i] end

  local admittedPatterns = {}
  for rId in pairs(pinnedRecipes) do
    local r = recipeById[rId]
    if r and r[R_SOURCE] ~= "trainer" then
      admittedPatterns[rId] = true
    end
  end

  local finalPass
  local finalEligiblePool = {}

  if trainerOnly then
    local seenPool = {}
    for i = 1, #trainerRecipes do
      finalEligiblePool[#finalEligiblePool + 1] = trainerRecipes[i]
      seenPool[trainerRecipes[i][R_ID]] = true
    end
    for rId in pairs(admittedPatterns) do
      local r = recipeById[rId]
      if r and not seenPool[rId] then
        finalEligiblePool[#finalEligiblePool + 1] = r
        seenPool[rId] = true
      end
    end
    finalPass = solveConverged(finalEligiblePool, admittedPatterns, fallbackPool)
    local usedGapPattern = false
    for s = fromSkill, toSkill - 1 do
      local r = finalPass.chosenBySkill[s]
      if r and r[R_SOURCE] ~= "trainer" and not pinnedRecipes[r[R_ID]] then
        admittedPatterns[r[R_ID]] = true
        usedGapPattern = true
      end
    end
    if usedGapPattern then
      warnings[#warnings + 1] =
        "No trainer recipe exists for part of this range - cheapest vendor/AH pattern added automatically."
    end
  else
    local baseAdmitted = {}
    for rId in pairs(admittedPatterns) do baseAdmitted[rId] = true end
    local baseline = solveConverged(trainerRecipes, baseAdmitted, fallbackPool)
    local currentSkillCost = {}
    for s, c in pairs(baseline.skillCost) do currentSkillCost[s] = c end
    local activePool = {}
    local seenActive = {}
    for i = 1, #trainerRecipes do
      activePool[#activePool + 1] = trainerRecipes[i]
      seenActive[trainerRecipes[i][R_ID]] = true
    end
    for rId in pairs(admittedPatterns) do
      local r = recipeById[rId]
      if r and not seenActive[rId] then
        activePool[#activePool + 1] = r
        seenActive[rId] = true
      end
    end
    for s = fromSkill, toSkill - 1 do
      local r = baseline.chosenBySkill[s]
      if r and r[R_SOURCE] ~= "trainer" and not admittedPatterns[r[R_ID]] then
        admittedPatterns[r[R_ID]] = true
        if not seenActive[r[R_ID]] then
          activePool[#activePool + 1] = r
          seenActive[r[R_ID]] = true
        end
      end
    end

    local function evaluatePatternSavings(p, recordUpdates)
      local totalSavings = 0
      local updates = {}
      local lo = math_max(fromSkill, p[R_MIN])
      local hi = math_min(toSkill, p[R_GREY])
      local estBatchUnits = math_max(1, math_min(20, hi - lo)) * p[R_OUTQTY]
      local resaleVal = getDpResalePerUnit(p, estBatchUnits)
      local timePenalty = getTimePenaltyPerCraft(p, effectiveTimeGph)

      for s = lo, hi - 1 do
        if not mandatoryBySkill[s] then
          if Solver.SkillUpProbability(p, s, workingOvertimeRank) >= minAllowedProb then
            local baseCost = currentSkillCost[s]
            if baseCost ~= nil then
              local exp = Solver.RiskAdjustedCraftsAtSkill(p, s, workingOvertimeRank, rngRisk)
              local gross = craftGrossCost(p, s, baseline.estPurchaseQty, admittedPatterns, effectiveTimeGph)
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
      if a.netSavings ~= b.netSavings then
        return a.netSavings > b.netSavings
      end
      return a.recipe[R_ID] < b.recipe[R_ID]
    end)

    local maxChecks = math_min(12, #candidates)
    for idx = 1, maxChecks do
      local p = candidates[idx].recipe
      local pCost = getPatternAcquisitionCost(p)
      if pCost then
        local marginalSavings, updates = evaluatePatternSavings(p, true)
        if marginalSavings > pCost then
          admittedPatterns[p[R_ID]] = true
          if not seenActive[p[R_ID]] then
            activePool[#activePool + 1] = p
            seenActive[p[R_ID]] = true
          end
          for u = 1, #updates do
            currentSkillCost[updates[u][1]] = updates[u][2]
          end
        end
      end
    end

    finalEligiblePool = activePool
    finalPass = solveConverged(activePool, admittedPatterns, fallbackPool)
  end

  if finalPass.clampedMaxRecipes ~= nil then
    warnings[#warnings + 1] = string.format(
      "Minimum possible recipes for this skill range is %d - segment cap adjusted automatically.",
      finalPass.clampedMaxRecipes
    )
  end

  -- Helper: merge chosenBySkill into contiguous steps
  local function mergeChosenSteps(chosenBySkill)
    local merged = {}
    local rngSkillPoints = 0
    for s = fromSkill, toSkill - 1 do
      local r = chosenBySkill[s]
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
    local totalVarianceSum = 0
    for i = 1, #merged do
      local st = merged[i]
      st.craftSigma = math_sqrt(st.varianceSum)
      totalVarianceSum = totalVarianceSum + st.varianceSum
      if st.isMilestone then
        st.crafts = 1
      else
        local baseCrafts = math_max(1, math_ceil(st.expectedCrafts + riskZ * st.craftSigma))
        if extraMatBufferPct > 0 then
          st.crafts = math_max(1, math_ceil((baseCrafts * (100 + extraMatBufferPct)) / 100))
        else
          st.crafts = baseCrafts
        end
      end
    end
    return merged, rngSkillPoints, totalVarianceSum
  end

  -- Lightweight exact accounting helper for routeBounds preset summaries
  local function computePresetTotals(chosenBySkill, estQtyRef, timeGphForSub)
    local mSteps = mergeChosenSteps(chosenBySkill)
    local avail = {}
    local ahTot = {}
    local vendTot = {}
    local boughtPats = {}
    local prodConsumed = {}

    local function addBuy(itemId, qty, src, isPat)
      if qty <= 0 then return end
      local target = (src == "vendor") and vendTot or ahTot
      local prev = target[itemId]
      if prev then
        prev.qty = prev.qty + qty
      else
        target[itemId] = { qty = qty, isPattern = isPat }
      end
    end

    local function resolveRaw(itemId, qty, atSkill, visited)
      local qCost, qSource, craftRec = quoteMaterial(itemId, atSkill, estQtyRef, admittedPatterns, timeGphForSub, visited)
      if not qCost then return end
      if qSource == "crafted" and craftRec and (not visited or not visited[itemId]) then
        local subCrafts = math_ceil(qty / craftRec[R_OUTQTY])
        local nv = copySetWith(visited, itemId)
        local mats = craftRec[R_MATS]
        for j = 1, #mats do
          resolveRaw(mats[j][1], subCrafts * mats[j][2], atSkill, nv)
        end
        return
      end
      addBuy(itemId, qty, (qSource == "vendor") and "vendor" or "ah", false)
    end

    for i = 1, #mSteps do
      local st = mSteps[i]
      local r = st.recipe
      local patId = r[R_PATID]
      if r[R_SOURCE] ~= "trainer" and patId and not boughtPats[patId] then
        local pCost, pSrc = getPatternAcquisitionCost(r)
        if pCost then
          boughtPats[patId] = true
          addBuy(patId, 1, pSrc, true)
        end
      end
      local mats = r[R_MATS]
      for mIdx = 1, #mats do
        local matId, matCount = mats[mIdx][1], mats[mIdx][2]
        local rem = st.crafts * matCount
        local pool = avail[matId]
        if pool then
          for lIdx = 1, #pool do
            if rem <= 0 then break end
            local lot = pool[lIdx]
            if lot.remaining > 0 then
              local take = math_min(lot.remaining, rem)
              lot.remaining = lot.remaining - take
              rem = rem - take
              for k = #prodConsumed, 1, -1 do
                local pc = prodConsumed[k]
                local resTuple = pc.r[R_RESULT]
                if resTuple and resTuple[RES_ID] == matId then
                  local cap = pc.produced - pc.consumed
                  if cap > 0 then
                    pc.consumed = pc.consumed + math_min(cap, take)
                    break
                  end
                end
              end
            end
          end
        end
        if rem > 0 then
          resolveRaw(matId, rem, st.fromSkill, nil)
        end
      end
      local produced = st.crafts * r[R_OUTQTY]
      prodConsumed[#prodConsumed + 1] = { r = r, crafts = st.crafts, isMilestone = st.isMilestone, produced = produced, consumed = 0 }
      local resTuple = r[R_RESULT]
      if resTuple and usedAsMaterial[resTuple[RES_ID]] then
        local outId = resTuple[RES_ID]
        local list = avail[outId]
        if not list then list = {}; avail[outId] = list end
        list[#list + 1] = { remaining = produced }
      end
    end

    local grossAh, vendSup, patCost = 0, 0, 0
    for itemId, e in pairs(ahTot) do
      local curve = priceLookup(itemId)
      local up = curve and UnitCostForQuantity(curve, e.qty) or 0
      local tot = up * e.qty
      if e.isPattern then patCost = patCost + tot else grossAh = grossAh + tot end
    end
    for itemId, e in pairs(vendTot) do
      local item = Items[itemId]
      local up = getVendorPrice(item, vendorDiscountPct) or 0
      if e.isPattern and up == 0 then
        for idx = 1, #profRecipes do
          local rec = profRecipes[idx]
          if rec[R_PATID] == itemId then
            local mult = math_max(0.7, 1 - math_max(0, vendorDiscountPct) / 100)
            up = math_max(1, round((rec[R_PATVPRICE] or 0) * mult))
            break
          end
        end
      end
      local tot = up * e.qty
      if e.isPattern then patCost = patCost + tot else vendSup = vendSup + tot end
    end

    local recovery = 0
    local craftTimeMs = 0
    local presetTotalCrafts = 0
    for i = 1, #prodConsumed do
      local pc = prodConsumed[i]
      presetTotalCrafts = presetTotalCrafts + pc.crafts
      local castMs = (pc.r[R_CASTMS] and pc.r[R_CASTMS] > 0) and pc.r[R_CASTMS] or 3000
      craftTimeMs = craftTimeMs + round(pc.crafts * castMs)
      if not pc.isMilestone then
        local surplus = math_max(0, pc.produced - pc.consumed)
        if surplus > 0 then
          local resTuple = pc.r[R_RESULT]
          local resId = resTuple and resTuple[RES_ID] or nil
          local dispOverride = resId and itemDispositions[resId] or nil
          local forceDe = (dispOverride == "de")
          local baseVal = getResaleUnitValue(pc.r)
          local stepRec = (dispOverride == "keep") and 0 or (surplus * baseVal)
          if (includeDisenchant or forceDe) and dispOverride ~= "keep" and dispOverride ~= "vendor" and dispOverride ~= "ah" then
            local deEval = getDeEval(pc.r, forceDe)
            if deEval then
              local rawVendorPerItem = (resTuple and resTuple[RES_SELL]) and math_max(0, resTuple[RES_SELL]) or 0
              local vendorPerItem = includeVendorSellBack and rawVendorPerItem or 0
              local deInfo = resolveStepDisenchantInfo(deEval, vendorPerItem, surplus, deRisk)
              if deInfo and (forceDe or (deInfo.usedDe and deInfo.riskAdjustedTotal > stepRec)) then
                stepRec = deInfo.riskAdjustedTotal
              end
            end
          end
          recovery = recovery + stepRec
        end
      end
    end

    return grossAh + vendSup + patCost - recovery, craftTimeMs, #mSteps, presetTotalCrafts
  end

  local merged, rngSkillPoints, totalVarianceSum = mergeChosenSteps(finalPass.chosenBySkill)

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
    local qCost, qSource, craftRec = quoteMaterial(itemId, atSkill, estQtyFinal, admittedPatterns, effectiveTimeGph, visited)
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
          if remainingNeed <= 0 then break end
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
    if a.totalCost ~= b.totalCost then return a.totalCost > b.totalCost end
    return a.itemId < b.itemId
  end)
  table_sort(vendorShoppingList, function(a, b)
    if a.totalCost ~= b.totalCost then return a.totalCost > b.totalCost end
    return a.itemId < b.itemId
  end)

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
  local needsArtisan = isQuestArtisan and (toSkill > 225) or ((toSkill > 225) or (maxStepMinSkill >= 200))

  local steps = {}
  local totalVendorSellBack = 0
  local totalAhResale = 0
  local totalDeRecovery = 0
  local totalCrafts = 0
  local totalCraftTimeMs = 0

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
    local deEval = ((includeDisenchant or forceDe) and not st.isMilestone and dispOverride ~= "keep" and dispOverride ~= "ah")
      and getDeEval(r, forceDe)
      or nil
    local rawVendorPerItem = (resTuple and resTuple[RES_SELL]) and math_max(0, resTuple[RES_SELL]) or 0
    local vendorPerItem = (includeVendorSellBack or dispOverride == "vendor") and rawVendorPerItem or 0
    local deInfo = ((includeDisenchant or forceDe) and not st.isMilestone and deEval)
      and resolveStepDisenchantInfo(deEval, vendorPerItem, surplusUnits, deRisk)
      or nil

    local resaleCredit = (st.isMilestone or dispOverride == "keep") and 0 or (surplusUnits * resaleVal)
    local activeResaleKind = (dispOverride == "keep") and "keep" or ((resaleCredit > 0) and resaleSrc or "none")

    if deInfo and dispOverride ~= "vendor" and (forceDe or (deInfo.usedDe and deInfo.riskAdjustedTotal > resaleCredit)) then
      resaleCredit = deInfo.riskAdjustedTotal
      activeResaleKind = "de"
      deInfo.usedDe = true
    elseif deInfo and dispOverride == "vendor" then
      deInfo.usedDe = false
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
            totalToCraft, totalProduced, extra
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
            deInfo.category, deInfo.itemLevel,
            ns.Pricing.FormatCopperPlain(deInfo.riskAdjustedTotal),
            ns.Pricing.FormatCopperPlain(deInfo.expectedTotal),
            ns.Pricing.FormatCopperPlain(deInfo.vendorTotal)
          )
        elseif deRisk == "unlucky" then
          notes[#notes + 1] = string.format(
            "Disenchant (%s iLvl %d): %s (-10%% unlucky, EV %s) vs %s vend",
            deInfo.category, deInfo.itemLevel,
            ns.Pricing.FormatCopperPlain(deInfo.riskAdjustedTotal),
            ns.Pricing.FormatCopperPlain(deInfo.expectedTotal),
            ns.Pricing.FormatCopperPlain(deInfo.vendorTotal)
          )
        else
          notes[#notes + 1] = string.format(
            "Disenchant (%s iLvl %d): ~%s/ea (%s) vs %s vend",
            deInfo.category, deInfo.itemLevel,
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

  -- === Real Pareto routeBounds (4 corner/anchor presets over cached matrix M) ===
  local minRecipesBound = finalPass.minPossibleRecipes
  local presetDefs = {
    { id = "afk", goldSpeed = 0, afkWeight = 100, maxRecipes = (minRecipesBound > 0) and minRecipesBound or nil },
    { id = "balanced", goldSpeed = 50, afkWeight = 35, maxRecipes = nil },
    { id = "cheapest", goldSpeed = 0, afkWeight = 0, maxRecipes = nil },
    { id = "fastest", goldSpeed = 100, afkWeight = 0, maxRecipes = nil },
  }

  local presetSummaries = {}
  local minCostBound, maxCostBound = huge, -huge
  local minTimeBound, maxTimeBound = huge, -huge
  local maxRecipesBound = minRecipesBound

  for pIdx = 1, #presetDefs do
    local pd = presetDefs[pIdx]
    local pGph = goldSpeedToGph(pd.goldSpeed)
    local pChosen = solveViterbiOnMatrix(finalPass.matrix, pGph, pd.afkWeight, pd.maxRecipes)
    local pNet, pTime, pCnt, pCrafts = computePresetTotals(pChosen, estQtyFinal, pGph)
    presetSummaries[pd.id] = {
      id = pd.id,
      netCost = pNet,
      craftTimeMs = pTime,
      recipeCount = pCnt,
      totalCrafts = pCrafts,
      maxRecipes = pd.maxRecipes,
      goldSpeed = pd.goldSpeed,
      afkWeight = pd.afkWeight,
    }
    if pNet < minCostBound then minCostBound = pNet end
    if pNet > maxCostBound then maxCostBound = pNet end
    if pTime < minTimeBound then minTimeBound = pTime end
    if pTime > maxTimeBound then maxTimeBound = pTime end
    if pCnt > maxRecipesBound then maxRecipesBound = pCnt end
  end

  if minCostBound == huge then
    minCostBound = netCost
    maxCostBound = netCost
    minTimeBound = totalCraftTimeMs
    maxTimeBound = totalCraftTimeMs
  end

  -- === Guarded 1..4 Gold-Sorted Style Options (exact mirror of optimizer.ts) ===
  local styleOptions = {}
  do
    local cheapestPreset = presetSummaries.cheapest
    local styleCandidates = {
      {
        netCost = cheapestPreset.netCost,
        craftTimeMs = cheapestPreset.craftTimeMs,
        recipeCount = cheapestPreset.recipeCount,
        totalCrafts = cheapestPreset.totalCrafts,
        maxRecipes = nil,
        goldSpeed = 0,
        afkWeight = 0,
      },
      {
        netCost = presetSummaries.balanced.netCost,
        craftTimeMs = presetSummaries.balanced.craftTimeMs,
        recipeCount = presetSummaries.balanced.recipeCount,
        totalCrafts = presetSummaries.balanced.totalCrafts,
        maxRecipes = nil,
        goldSpeed = 50,
        afkWeight = 35,
      },
      {
        netCost = presetSummaries.fastest.netCost,
        craftTimeMs = presetSummaries.fastest.craftTimeMs,
        recipeCount = presetSummaries.fastest.recipeCount,
        totalCrafts = presetSummaries.fastest.totalCrafts,
        maxRecipes = nil,
        goldSpeed = 100,
        afkWeight = 0,
      },
      {
        netCost = presetSummaries.afk.netCost,
        craftTimeMs = presetSummaries.afk.craftTimeMs,
        recipeCount = presetSummaries.afk.recipeCount,
        totalCrafts = presetSummaries.afk.totalCrafts,
        maxRecipes = presetSummaries.afk.maxRecipes,
        goldSpeed = 0,
        afkWeight = 100,
      },
    }

    local extraProbes = {
      { goldSpeed = 0, afkWeight = 35, maxRecipes = nil },
      { goldSpeed = 0, afkWeight = 100, maxRecipes = nil },
      { goldSpeed = 20, afkWeight = 0, maxRecipes = nil },
      { goldSpeed = 100, afkWeight = 65, maxRecipes = nil },
    }

    for i = 1, #extraProbes do
      local ep = extraProbes[i]
      local pGph = goldSpeedToGph(ep.goldSpeed)
      local pChosen = solveViterbiOnMatrix(finalPass.matrix, pGph, ep.afkWeight, ep.maxRecipes)
      local pNet, pTime, pCnt, pCrafts = computePresetTotals(pChosen, estQtyFinal, pGph)
      styleCandidates[#styleCandidates + 1] = {
        netCost = pNet,
        craftTimeMs = pTime,
        recipeCount = pCnt,
        totalCrafts = pCrafts,
        maxRecipes = ep.maxRecipes,
        goldSpeed = ep.goldSpeed,
        afkWeight = ep.afkWeight,
      }
    end

    local cheapRecCnt = cheapestPreset.recipeCount
    if minRecipesBound > 0 and cheapRecCnt > minRecipesBound + 1 then
      local rawMrs = {
        minRecipesBound + 1,
        minRecipesBound + 2,
        minRecipesBound + 3,
        math_floor((minRecipesBound + cheapRecCnt) / 2),
        round(cheapRecCnt * 0.72),
      }
      local seenMr = {}
      local boundedMrs = {}
      for i = 1, #rawMrs do
        local mr = rawMrs[i]
        if mr > minRecipesBound and mr < cheapRecCnt and not seenMr[mr] then
          seenMr[mr] = true
          boundedMrs[#boundedMrs + 1] = mr
        end
      end
      table_sort(boundedMrs)
      if #boundedMrs > 0 then
        local maxMr = boundedMrs[#boundedMrs]
        local _, _, _, _, _, byCapMap = solveViterbiOnMatrix(finalPass.matrix, 0, 20, maxMr, boundedMrs)
        for i = 1, #boundedMrs do
          local mr = boundedMrs[i]
          local chosenMap = (byCapMap and byCapMap[mr]) or solveViterbiOnMatrix(finalPass.matrix, 0, 20, mr)
          local pNet, pTime, pCnt, pCrafts = computePresetTotals(chosenMap, estQtyFinal, 0)
          styleCandidates[#styleCandidates + 1] = {
            netCost = pNet,
            craftTimeMs = pTime,
            recipeCount = pCnt,
            totalCrafts = pCrafts,
            maxRecipes = mr,
            goldSpeed = 0,
            afkWeight = 20,
          }
        end
      end
    end

    local dedupCands = {}
    for i = 1, #styleCandidates do
      local c = styleCandidates[i]
      local dup = false
      for j = 1, #dedupCands do
        local x = dedupCands[j]
        if x.netCost == c.netCost and x.craftTimeMs == c.craftTimeMs and x.recipeCount == c.recipeCount then
          dup = true
          break
        end
      end
      if not dup then
        dedupCands[#dedupCands + 1] = c
      end
    end

    local anchorCand = dedupCands[1]
    local paretoCands = {}
    for i = 1, #dedupCands do
      local a = dedupCands[i]
      if a == anchorCand then
        paretoCands[#paretoCands + 1] = a
      elseif a.netCost >= anchorCand.netCost then
        local dominated = false
        for j = 1, #dedupCands do
          local b = dedupCands[j]
          if
            b ~= a
            and b.netCost <= a.netCost
            and b.craftTimeMs <= a.craftTimeMs
            and b.recipeCount <= a.recipeCount
            and (b.netCost < a.netCost or b.craftTimeMs < a.craftTimeMs or b.recipeCount < a.recipeCount)
          then
            dominated = true
            break
          end
        end
        if not dominated then
          paretoCands[#paretoCands + 1] = a
        end
      end
    end

    local maxSafeCost = (anchorCand.netCost > 0)
      and math_max(round(anchorCand.netCost * 1.45), anchorCand.netCost + 100000)
      or 100000
    local maxSafeTime = anchorCand.craftTimeMs + math_max(round(anchorCand.craftTimeMs * 0.2), 600000)

    local safeCands = {}
    for i = 1, #paretoCands do
      local c = paretoCands[i]
      if c == anchorCand or (c.netCost <= maxSafeCost and c.craftTimeMs <= maxSafeTime) then
        safeCands[#safeCands + 1] = c
      end
    end

    local minTimeSave = math_max(round(anchorCand.craftTimeMs * 0.08), 180000)
    local nearFastTol = math_max(round(anchorCand.craftTimeMs * 0.03), 120000)
    local cheapRecCap = (anchorCand.netCost > 0)
      and math_max(round(anchorCand.netCost * 1.12), anchorCand.netCost + 30000)
      or 30000
    local minAfkCostGap = (anchorCand.netCost > 0)
      and math_max(round(anchorCand.netCost * 0.03), 15000)
      or 15000

    local fasterPool = {}
    local absMinTime = huge
    for i = 1, #safeCands do
      local c = safeCands[i]
      if c ~= anchorCand and (anchorCand.craftTimeMs - c.craftTimeMs) >= minTimeSave then
        fasterPool[#fasterPool + 1] = c
        if c.craftTimeMs < absMinTime then
          absMinTime = c.craftTimeMs
        end
      end
    end
    local fastestCand = nil
    if #fasterPool > 0 then
      local nearFastest = {}
      for i = 1, #fasterPool do
        local c = fasterPool[i]
        if (c.craftTimeMs - absMinTime) <= nearFastTol then
          nearFastest[#nearFastest + 1] = c
        end
      end
      table_sort(nearFastest, function(a, b)
        if a.netCost ~= b.netCost then return a.netCost < b.netCost end
        if a.recipeCount ~= b.recipeCount then return a.recipeCount < b.recipeCount end
        if a.craftTimeMs ~= b.craftTimeMs then return a.craftTimeMs < b.craftTimeMs end
        return a.totalCrafts < b.totalCrafts
      end)
      fastestCand = nearFastest[1]
    end

    local afkPool = {}
    for i = 1, #safeCands do
      local c = safeCands[i]
      if c ~= anchorCand and c.recipeCount <= anchorCand.recipeCount - 2 then
        afkPool[#afkPool + 1] = c
      end
    end
    local afkCand = nil
    if #afkPool > 0 then
      table_sort(afkPool, function(a, b)
        if a.recipeCount ~= b.recipeCount then return a.recipeCount < b.recipeCount end
        if a.netCost ~= b.netCost then return a.netCost < b.netCost end
        if a.craftTimeMs ~= b.craftTimeMs then return a.craftTimeMs < b.craftTimeMs end
        return a.totalCrafts < b.totalCrafts
      end)
      afkCand = afkPool[1]
    end

    local fewerCand = nil
    if afkCand then
      local fewerPool = {}
      for i = 1, #safeCands do
        local c = safeCands[i]
        if
          c ~= anchorCand
          and c ~= afkCand
          and c ~= fastestCand
          and c.netCost <= cheapRecCap
          and c.recipeCount <= anchorCand.recipeCount - 2
          and c.craftTimeMs <= anchorCand.craftTimeMs + 300000
          and c.recipeCount >= afkCand.recipeCount + 2
          and (afkCand.netCost - c.netCost) >= minAfkCostGap
        then
          fewerPool[#fewerPool + 1] = c
        end
      end
      if #fewerPool > 0 then
        table_sort(fewerPool, function(a, b)
          if a.recipeCount ~= b.recipeCount then return a.recipeCount < b.recipeCount end
          if a.netCost ~= b.netCost then return a.netCost < b.netCost end
          if a.craftTimeMs ~= b.craftTimeMs then return a.craftTimeMs < b.craftTimeMs end
          return a.totalCrafts < b.totalCrafts
        end)
        fewerCand = fewerPool[1]
      end
    end

    local function toStyleOption(id, label, c)
      return {
        id = id,
        label = label,
        netCost = c.netCost,
        craftTimeMs = c.craftTimeMs,
        recipeCount = c.recipeCount,
        totalCrafts = c.totalCrafts,
        maxRecipes = c.maxRecipes,
        goldSpeed = c.goldSpeed,
        afkWeight = c.afkWeight,
      }
    end

    styleOptions[1] = toStyleOption("cheapest", "Cheapest", anchorCand)
    if fewerCand then
      styleOptions[#styleOptions + 1] = toStyleOption("fewer_recipes", "Fewer recipes", fewerCand)
    end
    if fastestCand and fastestCand ~= afkCand then
      styleOptions[#styleOptions + 1] = toStyleOption("fastest", "Fastest", fastestCand)
    elseif fastestCand and fastestCand == afkCand then
      styleOptions[#styleOptions + 1] = toStyleOption("fastest", "Fastest", fastestCand)
      afkCand = nil
    end
    if afkCand then
      styleOptions[#styleOptions + 1] = toStyleOption("afk", "Most AFK", afkCand)
    end

    local STYLE_ID_ORDER = {
      cheapest = 0,
      fewer_recipes = 1,
      fastest = 2,
      afk = 3,
    }
    table_sort(styleOptions, function(a, b)
      if a.netCost ~= b.netCost then return a.netCost < b.netCost end
      if a.id == "cheapest" and b.id ~= "cheapest" then return true end
      if b.id == "cheapest" and a.id ~= "cheapest" then return false end
      if a.craftTimeMs ~= b.craftTimeMs then return a.craftTimeMs < b.craftTimeMs end
      if a.recipeCount ~= b.recipeCount then return a.recipeCount < b.recipeCount end
      return (STYLE_ID_ORDER[a.id] or 9) < (STYLE_ID_ORDER[b.id] or 9)
    end)
  end

  local routeBounds = {
    minCost = minCostBound,
    maxCost = maxCostBound,
    minTimeMs = minTimeBound,
    maxTimeMs = maxTimeBound,
    minRecipes = minRecipesBound,
    maxRecipes = maxRecipesBound,
    presets = presetSummaries,
    styleOptions = styleOptions,
  }

  -- === Subtle Per-Step Alternatives via O(1) Prefix Sums + 3D Pareto Skyline (<1ms) ===
  local prefixByRecipeId = {}
  local allPrefixEntries = {}
  local altGrossMemo = {}
  local altReplMemo = {}
  local NIL_SENT = false
  local recipeUsesCount = {}
  for i = 1, #steps do
    local rid = steps[i].recipeId
    recipeUsesCount[rid] = (recipeUsesCount[rid] or 0) + 1
  end

  local function getAltGross(r, skill)
    local key = r[R_ID] * 8 + skillBucket(skill)
    local hit = altGrossMemo[key]
    if hit ~= nil then return hit == NIL_SENT and nil or hit end
    local v = craftGrossCost(r, skill, estQtyFinal, admittedPatterns, effectiveTimeGph)
    altGrossMemo[key] = (v == nil) and NIL_SENT or v
    return v
  end

  local function getAltRepl(itemId, skill)
    local key = itemId * 8 + skillBucket(skill)
    local hit = altReplMemo[key]
    if hit ~= nil then return hit == NIL_SENT and nil or hit end
    local v = quoteMaterial(itemId, skill, estQtyFinal, admittedPatterns, effectiveTimeGph, nil)
    altReplMemo[key] = (v == nil) and NIL_SENT or v
    return v
  end

  for rIdx = 1, #finalEligiblePool do
    local r = finalEligiblePool[rIdx]
    local rid = r[R_ID]
    if not rodMilestoneIds[rid] and not prefixByRecipeId[rid] then
      local lo = math_max(fromSkill, r[R_MIN])
      local hi = math_min(toSkill, r[R_GREY])
      if hi > lo then
        local len = hi - lo
        local validCount = { [0] = 0 }
        local pMean = { [0] = 0 }
        local pVar = { [0] = 0 }
        local pExp = { [0] = 0 }
        local pGrossExp = { [0] = 0 }
        local pCreditExp = { [0] = 0 }

        local estBatchUnits = math_max(1, math_min(20, len)) * r[R_OUTQTY]
        local resaleVal = getDpResalePerUnit(r, estBatchUnits)
        local patCost = 0
        if r[R_SOURCE] ~= "trainer" then
          patCost = getPatternAcquisitionCost(r) or 0
        end

        for k = 0, len - 1 do
          local s = lo + k
          local p = Solver.SkillUpProbability(r, s, workingOvertimeRank)
          local gross = (p > 0) and getAltGross(r, s) or nil
          if p > 0 and gross ~= nil then
            local mean = 1 / p
            local variance = (p >= 1.0) and 0 or ((1 - p) / (p * p))
            local exp = (riskZ <= 0 or variance <= 0) and mean or (mean + riskZ * 0.28 * math_sqrt(variance))
            local res = r[R_RESULT]
            local outId = res and res[RES_ID] or nil
            local cFrac = 0
            if outId and usedAsMaterial[outId] then
              local map = finalPass.creditFracByItem[outId]
              if map and map[s] then cFrac = map[s] end
            end
            local credTot = resaleVal * r[R_OUTQTY] * exp
            if cFrac > 0 and outId then
              local produced = exp * r[R_OUTQTY]
              local credU = produced * cFrac
              local surpU = math_max(0, produced - credU)
              local replCost = getAltRepl(outId, math_max(s, r[R_MIN]))
              local unitCredit = math_max(resaleVal, replCost or round(gross / r[R_OUTQTY]))
              credTot = credU * unitCredit + surpU * resaleVal
            end
            validCount[k + 1] = validCount[k] + 1
            pMean[k + 1] = pMean[k] + mean
            pVar[k + 1] = pVar[k] + variance
            pExp[k + 1] = pExp[k] + exp
            pGrossExp[k + 1] = pGrossExp[k] + gross * exp
            pCreditExp[k + 1] = pCreditExp[k] + credTot
          else
            validCount[k + 1] = validCount[k]
            pMean[k + 1] = pMean[k]
            pVar[k + 1] = pVar[k]
            pExp[k + 1] = pExp[k]
            pGrossExp[k + 1] = pGrossExp[k]
            pCreditExp[k + 1] = pCreditExp[k]
          end
        end

        local pe = {
          recipe = r,
          recipeId = rid,
          recipeName = r[R_NAME],
          lo = lo,
          hi = hi,
          castMs = (r[R_CASTMS] and r[R_CASTMS] > 0) and r[R_CASTMS] or 3000,
          hasResult = (r[R_RESULT] ~= nil),
          isNonStack = isNonStackable(r),
          isPattern = (r[R_SOURCE] ~= "trainer"),
          patternCost = patCost,
          validCount = validCount,
          pMean = pMean,
          pVar = pVar,
          pExp = pExp,
          pGrossExp = pGrossExp,
          pCreditExp = pCreditExp,
        }
        prefixByRecipeId[rid] = pe
        allPrefixEntries[#allPrefixEntries + 1] = pe
      end
    end
  end

  local function evalSpan(pe, s1, s2, includePatCost)
    if s1 < pe.lo or s2 > pe.hi or s2 <= s1 then return nil end
    local a = s1 - pe.lo
    local b = s2 - pe.lo
    if (pe.validCount[b] - pe.validCount[a]) ~= (s2 - s1) then return nil end
    local sumMean = pe.pMean[b] - pe.pMean[a]
    local sumVar = pe.pVar[b] - pe.pVar[a]
    local sumExp = pe.pExp[b] - pe.pExp[a]
    if sumExp <= 0 then return nil end
    local baseCrafts = math_max(1, math_ceil(sumMean + riskZ * math_sqrt(sumVar)))
    local crafts = (extraMatBufferPct > 0)
      and math_max(1, math_ceil((baseCrafts * (100 + extraMatBufferPct)) / 100))
      or baseCrafts
    local craftTimeMs = round(crafts * pe.castMs)
    local scale = crafts / sumExp
    local estNet = round(((pe.pGrossExp[b] - pe.pCreditExp[b]) - (pe.pGrossExp[a] - pe.pCreditExp[a])) * scale)
      + (includePatCost and pe.patternCost or 0)
    return crafts, craftTimeMs, estNet
  end

  for i = 1, #steps do
    local st = steps[i]
    if not st.isMilestone and st.toSkill > st.fromSkill then
      local curPe = prefixByRecipeId[st.recipeId]
      local curCrafts, _, curEst = nil, nil, nil
      if curPe then
        curCrafts, _, curEst = evalSpan(curPe, st.fromSkill, st.toSkill, false)
      end
      if curPe and curCrafts then
        local rawCands = {}
        local seenKey = {}

        local function pushCandidates(spanFrom, spanTo, baseNet, baseEst, baseTimeMs, deltaRecipes, excludeRid, mergesPrev, mergesNext, curNonStack, curNoRes)
          local costTol = math_max(10, round(math_abs(baseNet) * 0.02))
          for pIdx = 1, #allPrefixEntries do
            local pe = allPrefixEntries[pIdx]
            if (excludeRid == nil or pe.recipeId ~= excludeRid) and pe.lo <= spanFrom and pe.hi >= spanTo then
              local k = pe.recipeId .. ":" .. spanFrom .. ":" .. spanTo
              if not seenKey[k] then
                local alreadyUsed = (recipeUsesCount[pe.recipeId] or 0) > 0
                local evCrafts, evTime, evEst = evalSpan(pe, spanFrom, spanTo, pe.isPattern and not alreadyUsed)
                if evCrafts then
                  local deltaCost = evEst - baseEst
                  local deltaTimeMs = evTime - baseTimeMs
                  local isCheaper = (deltaCost <= -costTol)
                  local isFaster = (deltaTimeMs <= -5000)
                  local isMoreAfk = (deltaRecipes < 0) or (curNonStack and not pe.isNonStack) or (curNoRes and pe.hasResult)
                  if isCheaper or isFaster or isMoreAfk then
                    local badges = {}
                    if isCheaper then badges[#badges + 1] = "cheaper" end
                    if isFaster then badges[#badges + 1] = "faster" end
                    if isMoreAfk then badges[#badges + 1] = "more_afk" end
                    seenKey[k] = true
                    rawCands[#rawCands + 1] = {
                      recipeId = pe.recipeId,
                      recipeName = pe.recipeName,
                      fromSkill = spanFrom,
                      toSkill = spanTo,
                      crafts = evCrafts,
                      craftTimeMs = evTime,
                      netCost = baseNet + deltaCost,
                      deltaCost = deltaCost,
                      deltaTimeMs = deltaTimeMs,
                      deltaRecipes = deltaRecipes,
                      badges = badges,
                      mergesWithPrev = mergesPrev or nil,
                      mergesWithNext = mergesNext or nil,
                      isPattern = pe.isPattern or nil,
                      patternCost = pe.isPattern and pe.patternCost or nil,
                    }
                  end
                end
              end
            end
          end
        end

        pushCandidates(st.fromSkill, st.toSkill, st.netCost, curEst, st.craftTimeMs, 0, st.recipeId, false, false, curPe.isNonStack, not curPe.hasResult)

        if i > 1 and not steps[i - 1].isMilestone and steps[i - 1].toSkill == st.fromSkill then
          local prev = steps[i - 1]
          local prevPe = prefixByRecipeId[prev.recipeId]
          if prevPe then
            local pCrafts, _, pEst = evalSpan(prevPe, prev.fromSkill, prev.toSkill, false)
            if pCrafts then
              pushCandidates(prev.fromSkill, st.toSkill, prev.netCost + st.netCost, pEst + curEst, prev.craftTimeMs + st.craftTimeMs, -1, nil, true, false, prevPe.isNonStack or curPe.isNonStack, (not prevPe.hasResult) or (not curPe.hasResult))
            end
          end
        end

        if i < #steps and not steps[i + 1].isMilestone and steps[i + 1].fromSkill == st.toSkill then
          local nxt = steps[i + 1]
          local nxtPe = prefixByRecipeId[nxt.recipeId]
          if nxtPe then
            local nCrafts, _, nEst = evalSpan(nxtPe, nxt.fromSkill, nxt.toSkill, false)
            if nCrafts then
              pushCandidates(st.fromSkill, nxt.toSkill, st.netCost + nxt.netCost, curEst + nEst, st.craftTimeMs + nxt.craftTimeMs, -1, nil, false, true, curPe.isNonStack or nxtPe.isNonStack, (not curPe.hasResult) or (not nxtPe.hasResult))
            end
          end
        end

        if #rawCands > 0 then
          local skyline = {}
          for aIdx = 1, #rawCands do
            local a = rawCands[aIdx]
            local dominated = false
            for bIdx = 1, #rawCands do
              if aIdx ~= bIdx then
                local b = rawCands[bIdx]
                if
                  b.netCost <= a.netCost
                  and b.craftTimeMs <= a.craftTimeMs
                  and b.deltaRecipes <= a.deltaRecipes
                  and (b.netCost < a.netCost or b.craftTimeMs < a.craftTimeMs or b.deltaRecipes < a.deltaRecipes)
                then
                  dominated = true
                  break
                end
              end
            end
            if not dominated then
              skyline[#skyline + 1] = a
            end
          end
          table_sort(skyline, function(a, b)
            if a.deltaRecipes ~= b.deltaRecipes then return a.deltaRecipes < b.deltaRecipes end
            if a.netCost ~= b.netCost then return a.netCost < b.netCost end
            if a.craftTimeMs ~= b.craftTimeMs then return a.craftTimeMs < b.craftTimeMs end
            if a.recipeId ~= b.recipeId then return a.recipeId < b.recipeId end
            if a.fromSkill ~= b.fromSkill then return a.fromSkill < b.fromSkill end
            return a.toSkill < b.toSkill
          end)
          if #skyline > 0 then
            local capped = {}
            local lim = math_min(#skyline, MAX_ALTERNATIVES_PER_STEP)
            for cIdx = 1, lim do capped[cIdx] = skyline[cIdx] end
            st.alternatives = capped
          end
        end
      end
    end
  end

  if priceSourceKind == "blizzard" or priceSourceKind == "scan" then
    local thinParts = {}
    for i = 1, #ahShoppingList do
      local x = ahShoppingList[i]
      if x.ahVolume and x.ahVolume > 0 and x.toBuy > x.ahVolume and #thinParts < 3 then
        thinParts[#thinParts + 1] = string.format("%s (need %d, %d listed)", x.name, x.toBuy, x.ahVolume)
      end
    end
    if #thinParts > 0 then
      warnings[#warnings + 1] = "Thin AH supply for " .. table_concat(thinParts, ", ") .. " - slippage priced in."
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
      includeVendorSellBack = includeVendorSellBack,
      timeValueGoldPerHour = timeValueGoldPerHour,
      includeDisenchant = includeDisenchant,
      deRisk = deRisk,
      extraMatBufferPct = extraMatBufferPct,
      maxRecipes = maxRecipesOpt,
      goldSpeed = goldSpeed,
      afkWeight = (afkWeight > 0) and afkWeight or nil,
      pinnedSegments = (#normalizedPins > 0) and normalizedPins or nil,
      useBags = useBags,
      bagAware = bagAware,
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
    routeBounds = routeBounds,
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
