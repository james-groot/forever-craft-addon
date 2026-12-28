-- Solver.lua — Exact Lua 5.1 mirror of forever-craft-site/src/lib/optimizer.ts (Engine v2)
-- True (skill, recipe) Viterbi DP with O(1) top-2 min-switch trick on flat 1D buffers,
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
local string_format = string.format
local huge = math.huge

local NIL_SENTINEL = {}

local C = {
  SWITCH_PENALTY_COPPER = 8,
  AH_CUT_MULTIPLIER = 0.95,
  LIQUID_RESALE_MIN_SOLD_PER_DAY = 15,
  LIQUID_RESALE_MIN_VOL = 10,
  MAX_DP_SEGMENTS = 25,
  MAX_ALTERNATIVES_PER_STEP = 5,
  -- Recipe tuple indices (must match scripts/build-addon.ts)
  R_ID = 1,
  R_NAME = 2,
  R_MIN = 3,
  R_YELLOW = 4,
  R_GREY = 5,
  R_MATS = 6,
  R_OUTQTY = 7,
  R_RESULT = 8,
  R_SOURCE = 9,
  R_PATID = 10,
  R_PATNAME = 11,
  R_PATVPRICE = 12,
  R_PATLIM = 13,
  R_FACTION = 14,
  R_COOLDOWN = 15,
  R_STATIONS = 16,
  R_NOTE = 17,
  R_CASTMS = 18,
  -- Item tuple indices: { name, sellPrice, vendorPrice, limitedVendor, isBop, isBag }
  I_SELL = 2,
  I_VENDOR = 3,
  I_BOP = 5,
  I_ISBAG = 6,
  -- Result tuple indices: { itemId, name, sellPrice, quality, isLiquidCandidate, itemLevel, deClass, nonStackable }
  RES_ID = 1,
  RES_NAME = 2,
  RES_SELL = 3,
  RES_QUAL = 4,
  RES_LIQUID = 5,
  RES_ILVL = 6,
  RES_DECLASS = 7,
  RES_NONSTACK = 8,
}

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

local STYLE_ID_ORDER = {
  cheapest = 0,
  fewer_recipes = 1,
  fastest = 2,
  afk = 3,
}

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

local function isFinite(x)
  return type(x) == "number" and x == x and x ~= huge and x ~= -huge
end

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

local function safeOutQty(r)
  local q = r[C.R_OUTQTY]
  return (q and q > 0) and q or 1
end

local function curveMinPrice(curve)
  if not curve then
    return nil
  end
  local t = type(curve)
  if t == "number" then
    return isFinite(curve) and round(curve) or nil
  end
  if t == "table" then
    local c1 = curve[1]
    return isFinite(c1) and c1 or nil
  end
  return nil
end

local function curveConservativeSale(curve)
  if not curve then
    return nil
  end
  local t = type(curve)
  if t == "number" then
    return isFinite(curve) and round(curve) or nil
  end
  if t == "table" then
    local c1 = curve[1]
    if not isFinite(c1) then
      return nil
    end
    local c6 = curve[6]
    if isFinite(c6) then
      return math_min(c1, c6)
    end
    return c1
  end
  return nil
end

local function curveVolume(curve)
  if type(curve) == "table" then
    local v = curve[7]
    return isFinite(v) and v or 0
  end
  return 0
end

local function switchPenaltyForAfk(afkWeight)
  if afkWeight <= 0 then
    return C.SWITCH_PENALTY_COPPER
  end
  return C.SWITCH_PENALTY_COPPER + afkWeight * 200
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

local function cmpShoppingItem(a, b)
  if a.totalCost ~= b.totalCost then return a.totalCost > b.totalCost end
  return a.itemId < b.itemId
end

local function cmpPatternCandidate(a, b)
  if a.netSavings ~= b.netSavings then
    return a.netSavings > b.netSavings
  end
  return a.recipe[C.R_ID] < b.recipe[C.R_ID]
end

local function cmpNearFastest(a, b)
  if a.netCost ~= b.netCost then return a.netCost < b.netCost end
  if a.recipeCount ~= b.recipeCount then return a.recipeCount < b.recipeCount end
  if a.craftTimeMs ~= b.craftTimeMs then return a.craftTimeMs < b.craftTimeMs end
  return a.totalCrafts < b.totalCrafts
end

local function cmpAfkPool(a, b)
  if a.recipeCount ~= b.recipeCount then return a.recipeCount < b.recipeCount end
  if a.netCost ~= b.netCost then return a.netCost < b.netCost end
  if a.craftTimeMs ~= b.craftTimeMs then return a.craftTimeMs < b.craftTimeMs end
  return a.totalCrafts < b.totalCrafts
end

local function cmpStyleOption(a, b)
  if a.netCost ~= b.netCost then return a.netCost < b.netCost end
  if a.id == "cheapest" and b.id ~= "cheapest" then return true end
  if b.id == "cheapest" and a.id ~= "cheapest" then return false end
  if a.craftTimeMs ~= b.craftTimeMs then return a.craftTimeMs < b.craftTimeMs end
  if a.recipeCount ~= b.recipeCount then return a.recipeCount < b.recipeCount end
  return (STYLE_ID_ORDER[a.id] or 9) < (STYLE_ID_ORDER[b.id] or 9)
end

local function cmpSkylineAlt(a, b)
  if a.deltaRecipes ~= b.deltaRecipes then return a.deltaRecipes < b.deltaRecipes end
  if a.netCost ~= b.netCost then return a.netCost < b.netCost end
  if a.craftTimeMs ~= b.craftTimeMs then return a.craftTimeMs < b.craftTimeMs end
  if a.recipeId ~= b.recipeId then return a.recipeId < b.recipeId end
  if a.fromSkill ~= b.fromSkill then return a.fromSkill < b.fromSkill end
  return a.toSkill < b.toSkill
end

function Solver.SkillUpProbability(recipe, skill, workingOvertimeRank)
  local minS = recipe[C.R_MIN]
  local greyS = recipe[C.R_GREY]
  if not isFinite(skill) or skill < minS or skill >= greyS then
    return 0
  end
  local yellowS = recipe[C.R_YELLOW]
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
  local rawRank = isFinite(workingOvertimeRank) and workingOvertimeRank or 0
  local clampedRank = math_max(0, math_min(5, round(rawRank)))
  local mult = 1 + clampedRank * 0.04
  return math_min(1.0, base * mult)
end

function Solver.SkillUpStatsAtSkill(recipe, skill, workingOvertimeRank)
  local p = Solver.SkillUpProbability(recipe, skill, workingOvertimeRank)
  if not (p > 0) then
    return 0, huge, huge
  end
  local mean = 1 / p
  local variance = (p >= 1.0) and 0 or ((1 - p) / (p * p))
  return p, mean, variance
end

function Solver.RiskAdjustedCraftsAtSkill(recipe, skill, workingOvertimeRank, rngRisk)
  local p, mean, variance = Solver.SkillUpStatsAtSkill(recipe, skill, workingOvertimeRank)
  if not (p > 0) then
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
  local vp = item[C.I_VENDOR]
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
  local category = res[C.RES_DECLASS]
  local ilvl = res[C.RES_ILVL]
  local qual = res[C.RES_QUAL] or 1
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
    local cons = curveConservativeSale(curve)
    local unitAhNet = cons and math_floor(cons * C.AH_CUT_MULTIPLIER) or 0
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

----------------------------------------------------------------------
-- HOISTED OPTIMIZER ENGINE HELPERS (keeps OptimizeRoute well under Lua 5.1 limits)
----------------------------------------------------------------------
local function isNonStackable(ctx, r)
  local rid = r[C.R_ID]
  local hit = ctx.nonStackMemo[rid]
  if hit ~= nil then
    return hit
  end
  local res = r[C.R_RESULT]
  local val = false
  if res then
    local resId = res[C.RES_ID]
    local resIt = resId and ctx.Items[resId] or nil
    local resIsBag = resIt and resIt[C.I_ISBAG] == true or false
    val = (res[C.RES_NONSTACK] == true) or resIsBag
  end
  ctx.nonStackMemo[rid] = val
  return val
end

local function getDeEval(ctx, recipe, forceEval)
  if (not ctx.includeDisenchant and not forceEval) or not recipe[C.R_RESULT] then
    return nil
  end
  local rid = recipe[C.R_ID]
  local hit = ctx.deEvalMemo[rid]
  if hit ~= nil then
    if hit == NIL_SENTINEL then
      return nil
    end
    return hit
  end
  local res = recipe[C.R_RESULT]
  local it = ctx.Items[res[C.RES_ID]]
  local isBop = it and it[C.I_BOP] == true or false
  local ev = evaluateDisenchantResult(res, ctx.priceLookup, isBop)
  ctx.deEvalMemo[rid] = (ev ~= nil) and ev or NIL_SENTINEL
  return ev
end

local function getDirectQuote(ctx, itemId, estQty)
  if ctx.excludedItems[itemId] then
    return nil, nil
  end
  local item = ctx.Items[itemId]
  local vendorPrice = getVendorPrice(item, ctx.vendorDiscountPct)
  local curve = ctx.priceLookup(itemId)
  local ahPrice = curve and ctx.UnitCostForQuantity(curve, estQty) or nil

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

  if ctx.bagAware then
    local owned = ctx.ownedCounts[itemId] or 0
    if owned > 0 then
      local qty = math_max(1, estQty or 1)
      local salvage = math_min(baseCost, math_max(0, item and item[C.I_SELL] or 0))
      if owned >= qty then
        return salvage, baseSource
      end
      local blended = round((owned * salvage + (qty - owned) * baseCost) / qty)
      return blended, baseSource
    end
  end

  return baseCost, baseSource
end

local function getPatternAcquisitionCost(ctx, recipe)
  local rid = recipe[C.R_ID]
  local cachedCost = ctx.patCostMemo[rid]
  if cachedCost ~= nil then
    if cachedCost == NIL_SENTINEL then
      return nil, nil
    end
    return cachedCost, ctx.patSrcMemo[rid]
  end

  local src = recipe[C.R_SOURCE]
  local cost, buySrc = nil, nil
  if src == "trainer" then
    cost, buySrc = 0, "vendor"
  elseif src ~= "bop_or_rep" then
    local patId = recipe[C.R_PATID]
    local ahCurve = patId and ctx.priceLookup(patId) or nil
    local ahPrice = curveMinPrice(ahCurve)

    if src == "vendor_pattern" then
      local patVP = recipe[C.R_PATVPRICE]
      if not recipe[C.R_PATLIM] and patVP and patVP > 0 then
        local mult = math_max(0.7, 1 - math_max(0, ctx.vendorDiscountPct) / 100)
        local vPrice = math_max(1, round(patVP * mult))
        if ahPrice and ahPrice < vPrice then
          cost, buySrc = ahPrice, "ah"
        else
          cost, buySrc = vPrice, "vendor"
        end
      elseif ahPrice then
        cost, buySrc = ahPrice, "ah"
      elseif patVP and patVP > 0 then
        cost, buySrc = patVP * 3, "vendor"
      end
    elseif ahPrice then
      cost, buySrc = ahPrice, "ah"
    end
  end

  if cost ~= nil then
    ctx.patCostMemo[rid] = cost
    ctx.patSrcMemo[rid] = buySrc
  else
    ctx.patCostMemo[rid] = NIL_SENTINEL
  end
  return cost, buySrc
end

local function getResaleUnitValue(ctx, recipe)
  local rid = recipe[C.R_ID]
  local cachedVal = ctx.resaleValMemo[rid]
  if cachedVal ~= nil then
    return cachedVal, ctx.resaleSrcMemo[rid]
  end

  local val, src = 0, "none"
  local res = recipe[C.R_RESULT]
  if res then
    local resId = res[C.RES_ID]
    local disp = ctx.itemDispositions[resId]
    if disp == "keep" then
      val, src = 0, "keep"
    else
      local rawVendorSell = math_max(0, res[C.RES_SELL] or 0)
      if disp == "vendor" then
        val = rawVendorSell
        src = (rawVendorSell > 0) and "vendor" or "none"
      else
        local vendorSell = ctx.includeVendorSellBack and rawVendorSell or 0
        if disp == "ah" then
          local curve = ctx.priceLookup(resId)
          local cons = curveConservativeSale(curve)
          local netAh = cons and math_floor(cons * C.AH_CUT_MULTIPLIER) or 0
          if netAh > 0 then
            val, src = netAh, "ah"
          else
            val = vendorSell
            src = (vendorSell > 0) and "vendor" or "none"
          end
        elseif disp == "de" then
          val = vendorSell
          src = (vendorSell > 0) and "vendor" or "none"
        else
          local pickedAh = false
          if ctx.includeAhResale and res[C.RES_LIQUID] then
            local curve = ctx.priceLookup(resId)
            if curve then
              local liqCurve = curve
              if curveVolume(curve) <= 0 and ns.DefaultPrices and ns.DefaultPrices.prices then
                liqCurve = ns.DefaultPrices.prices[resId]
              end
              local vol = curveVolume(liqCurve)
              if type(liqCurve) == "table" and vol >= C.LIQUID_RESALE_MIN_VOL then
                local spd = liqCurve[8]
                local isLiquid
                if spd == nil then
                  isLiquid = (vol >= 50)
                else
                  isLiquid = (spd >= C.LIQUID_RESALE_MIN_SOLD_PER_DAY)
                end
                if isLiquid then
                  local cons = curveConservativeSale(curve)
                  local netAh = cons and math_floor(cons * C.AH_CUT_MULTIPLIER) or 0
                  if netAh > vendorSell then
                    val, src = netAh, "ah"
                    pickedAh = true
                  end
                end
              end
            end
          end
          if not pickedAh then
            if vendorSell > 0 then
              val, src = vendorSell, "vendor"
            else
              val, src = 0, "none"
            end
          end
        end
      end
    end
  end

  ctx.resaleValMemo[rid] = val
  ctx.resaleSrcMemo[rid] = src
  return val, src
end

local function getDpResalePerUnit(ctx, recipe, estBatchUnits)
  local rid = recipe[C.R_ID]
  local staticHit = ctx.dpResaleStaticMemo[rid]
  if staticHit ~= nil then
    return staticHit
  end
  local res = recipe[C.R_RESULT]
  local disp = res and ctx.itemDispositions[res[C.RES_ID]] or nil
  if disp == "keep" then
    ctx.dpResaleStaticMemo[rid] = 0
    return 0
  end
  local baseVal = getResaleUnitValue(ctx, recipe)
  if disp == "vendor" or disp == "ah" then
    ctx.dpResaleStaticMemo[rid] = baseVal
    return baseVal
  end
  local forceDe = (disp == "de")
  if not ctx.includeDisenchant and not forceDe then
    ctx.dpResaleStaticMemo[rid] = baseVal
    return baseVal
  end
  local deEval = getDeEval(ctx, recipe, forceDe)
  if not deEval then
    ctx.dpResaleStaticMemo[rid] = baseVal
    return baseVal
  end
  if ctx.deRisk == "unlucky" then
    local val = math_max(0, deEval.evPerItem * 0.90)
    if not forceDe then val = math_max(baseVal, val) end
    ctx.dpResaleStaticMemo[rid] = val
    return val
  elseif ctx.deZ == 0 or deEval.varPerItem <= 0 then
    local val = math_max(0, deEval.evPerItem)
    if not forceDe then val = math_max(baseVal, val) end
    ctx.dpResaleStaticMemo[rid] = val
    return val
  end
  local floorPerUnit = math_max(0, deEval.evPerItem - ctx.deZ * math_sqrt(deEval.varPerItem / math_max(1, estBatchUnits)))
  if forceDe then
    return floorPerUnit
  end
  return math_max(baseVal, floorPerUnit)
end

local function getTimePenaltyPerCraft(recipe, gph)
  if gph <= 0 then
    return 0
  end
  local castMs = (recipe[C.R_CASTMS] and recipe[C.R_CASTMS] > 0) and recipe[C.R_CASTMS] or 3000
  return (castMs * gph) / 360
end

local function quoteMaterial(ctx, itemId, atSkill, estQtyMap, allowedPatterns, timeGphForSub, visited, directMemo)
  local estQty = estQtyMap[itemId] or 50
  local directCost, directSource
  if directMemo then
    local dHit = directMemo[itemId]
    if dHit ~= nil then
      if dHit ~= NIL_SENTINEL then
        directCost = dHit
        directSource = directMemo[-itemId]
      end
    else
      directCost, directSource = getDirectQuote(ctx, itemId, estQty)
      if directCost ~= nil then
        directMemo[itemId] = directCost
        directMemo[-itemId] = directSource
      else
        directMemo[itemId] = NIL_SENTINEL
      end
    end
  else
    directCost, directSource = getDirectQuote(ctx, itemId, estQty)
  end

  local producer = ctx.producerByItem[itemId]
  if
    producer
    and producer[C.R_MIN] <= atSkill
    and (not visited or not visited[itemId])
    and (producer[C.R_SOURCE] == "trainer" or allowedPatterns[producer[C.R_ID]])
  then
    local mats = producer[C.R_MATS]
    local outQty = safeOutQty(producer)
    local allowConversion = true
    if directCost and #mats == 1 and mats[1][2] >= 3 then
      local rawCurve = ctx.priceLookup(mats[1][1])
      local rawVol = curveVolume(rawCurve)
      local neededRaw = (estQty * mats[1][2]) / outQty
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
        if ctx.producerByItem[mid] then
          if not nextVisited then
            nextVisited = copySetWith(visited, itemId)
          end
          subCost = quoteMaterial(ctx, mid, atSkill, estQtyMap, allowedPatterns, timeGphForSub, nextVisited, directMemo)
        elseif directMemo then
          local dHit = directMemo[mid]
          if dHit ~= nil then
            subCost = (dHit ~= NIL_SENTINEL) and dHit or nil
          else
            local dc, ds = getDirectQuote(ctx, mid, estQtyMap[mid] or 50)
            if dc ~= nil then
              directMemo[mid] = dc
              directMemo[-mid] = ds
              subCost = dc
            else
              directMemo[mid] = NIL_SENTINEL
            end
          end
        else
          subCost = getDirectQuote(ctx, mid, estQtyMap[mid] or 50)
        end
        if not subCost then
          valid = false
          break
        end
        craftTotal = craftTotal + subCost * mats[i][2]
      end
      if valid then
        local craftUnit = round((craftTotal + getTimePenaltyPerCraft(producer, timeGphForSub)) / outQty)
        if not directCost or craftUnit <= directCost then
          return craftUnit, "crafted", producer
        end
      end
    end
  end

  return directCost, directSource, nil
end

local function craftGrossCost(ctx, recipe, atSkill, estQtyMap, allowedPatterns, timeGphForSub, directMemo)
  local total = 0
  local mats = recipe[C.R_MATS]
  for i = 1, #mats do
    local qCost = quoteMaterial(ctx, mats[i][1], atSkill, estQtyMap, allowedPatterns, timeGphForSub, nil, directMemo)
    if not qCost then
      return nil
    end
    total = total + qCost * mats[i][2]
  end
  return total
end

local function buildCreditFractions(ctx, downstreamDemand)
  local fracs = {}
  local fromSkill = ctx.fromSkill
  local toSkill = ctx.toSkill
  local producerByItem = ctx.producerByItem
  local otRank = ctx.workingOvertimeRank
  local rngRisk = ctx.rngRisk

  for outId, budget in pairs(downstreamDemand) do
    if budget > 0 then
      local producer = producerByItem[outId]
      if producer then
        local remaining = budget
        local lo = math_max(fromSkill, producer[C.R_MIN])
        local hi = math_min(toSkill, producer[C.R_GREY])
        local outQty = safeOutQty(producer)
        local perSkill = {}
        local anySet = false
        for s = lo, hi - 1 do
          if remaining <= 0 then
            break
          end
          local exp = Solver.RiskAdjustedCraftsAtSkill(producer, s, otRank, rngRisk)
          if exp < huge then
            local produced = exp * outQty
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

local function buildSkillBuckets(ctx, pool)
  local buckets = {}
  if not pool or #pool == 0 then
    return buckets
  end
  local fromSkill = ctx.fromSkill
  local toSkill = ctx.toSkill
  local rodMilestoneIds = ctx.rodMilestoneIds
  local seen = {}
  for i = 1, #pool do
    local r = pool[i]
    local rid = r[C.R_ID]
    if not rodMilestoneIds[rid] and not seen[rid] then
      seen[rid] = true
      local lo = math_max(fromSkill, r[C.R_MIN])
      local hi = math_min(toSkill, r[C.R_GREY])
      for s = lo, hi - 1 do
        local b = buckets[s]
        if not b then
          b = {}
          buckets[s] = b
        end
        b[#b + 1] = r
      end
    end
  end
  return buckets
end

local function computeMinSegments(ctx, matrix)
  if matrix.minSegments ~= nil then
    return matrix.minSegments
  end
  local totalSegs = 0
  local fromSkill = ctx.fromSkill
  local toSkill = ctx.toSkill
  local cellCount = matrix.cellCount
  local cellRIdx = matrix.cellRIdx
  local bySkillPos = matrix.bySkillPos
  local s = fromSkill
  while s < toSkill do
    local m = cellCount[s] or 0
    if m == 0 then
      s = s + 1
    else
      local rIdxs = cellRIdx[s]
      local farthest = s + 1
      for i = 1, m do
        local rIdx = rIdxs[i]
        local cur = s + 1
        while cur < toSkill do
          local nm = bySkillPos[cur]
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
  matrix.minSegments = totalSegs
  return totalSegs
end

local function buildCostMatrix(ctx, eligibleRecipes, eligBySkill, fallbackRecipes, fallbackBySkill, allowedPatterns, creditFracByItem, estQtyMap, prevRecipeCrafts, timeGphForSub)
  local R_ID, R_MIN, R_YELLOW, R_GREY = C.R_ID, C.R_MIN, C.R_YELLOW, C.R_GREY
  local R_OUTQTY, R_RESULT, R_SOURCE, R_CASTMS, RES_ID = C.R_OUTQTY, C.R_RESULT, C.R_SOURCE, C.R_CASTMS, C.RES_ID

  local fromSkill = ctx.fromSkill
  local toSkill = ctx.toSkill
  local usedAsMaterial = ctx.usedAsMaterial
  local rodMilestoneIds = ctx.rodMilestoneIds
  local mandatoryBySkill = ctx.mandatoryBySkill
  local pinAtSkill = ctx.pinAtSkill
  local hasInterMat = ctx.recipeHasInterMat
  local otMult = ctx.otMult
  local riskZ = ctx.riskZ
  local riskZScale = riskZ * 0.28
  local minAllowedProb = ctx.minAllowedProb

  local poolIdxById = {}
  local poolRecipes = {}
  local poolRids = {}
  local poolCastMs = {}
  local poolHasResult = {}
  local poolIsNonStack = {}
  local poolCount = 0

  local function registerPool(r)
    local rid = r[R_ID]
    local existing = poolIdxById[rid]
    if existing ~= nil then
      return existing
    end
    poolCount = poolCount + 1
    poolRecipes[poolCount] = r
    poolRids[poolCount] = rid
    poolCastMs[poolCount] = (r[R_CASTMS] and r[R_CASTMS] > 0) and r[R_CASTMS] or 3000
    poolHasResult[poolCount] = (r[R_RESULT] ~= nil)
    poolIsNonStack[poolCount] = isNonStackable(ctx, r)
    poolIdxById[rid] = poolCount
    return poolCount
  end

  for i = 1, #eligibleRecipes do registerPool(eligibleRecipes[i]) end
  if fallbackRecipes then
    for i = 1, #fallbackRecipes do registerPool(fallbackRecipes[i]) end
  end
  for _, r in pairs(mandatoryBySkill) do registerPool(r) end
  for _, r in pairs(pinAtSkill) do registerPool(r) end

  local grossMemo = {}
  local replMemo = {}
  local directMemo = {}
  local dpResaleStaticMemo = ctx.dpResaleStaticMemo
  local cellCount = {}
  local cellRIdx = {}
  local cellGoldObj = {}
  local cellExpCrafts = {}
  local isMandatorySkill = {}
  local bySkillPos = {}
  local pinScratch = { nil }

  for s = fromSkill, toSkill - 1 do
    local sBucket = skillBucket(s)
    local mandatory = mandatoryBySkill[s]
    if mandatory then
      local gross = craftGrossCost(ctx, mandatory, s, estQtyMap, allowedPatterns, timeGphForSub, directMemo) or 0
      local rIdx = poolIdxById[mandatory[R_ID]] or registerPool(mandatory)
      cellCount[s] = 1
      cellRIdx[s] = { rIdx }
      cellGoldObj[s] = { gross }
      cellExpCrafts[s] = { 1 }
      isMandatorySkill[s] = true
      bySkillPos[s] = { [rIdx] = 1 }
    else
      local pinned = pinAtSkill[s]
      local startPass = 1
      if pinned then
        pinScratch[1] = pinned
        startPass = 0
      end

      -- Pass 0 = pin (bypassGreen), 1 = elig(green), 2 = elig(all), 3 = fallback(green), 4 = fallback(all)
      for passIdx = startPass, 4 do
        local bucket, enforceGreen, bypassGreen
        if passIdx == 0 then
          bucket, enforceGreen, bypassGreen = pinScratch, false, true
        elseif passIdx == 1 then
          bucket, enforceGreen, bypassGreen = eligBySkill[s], true, false
        elseif passIdx == 2 then
          bucket, enforceGreen, bypassGreen = eligBySkill[s], false, false
        elseif passIdx == 3 then
          bucket, enforceGreen, bypassGreen = fallbackBySkill and fallbackBySkill[s] or nil, true, false
        else
          bucket, enforceGreen, bypassGreen = fallbackBySkill and fallbackBySkill[s] or nil, false, false
        end

        if bucket then
          local rIdxs, golds, exps, posMap
          local cnt = 0
          for i = 1, #bucket do
            local r = bucket[i]
            local minS = r[R_MIN]
            local greyS = r[R_GREY]
            local p = nil
            if s >= minS and s < greyS then
              local yellowS = r[R_YELLOW]
              if s < yellowS then
                p = 1.0
              else
                local denom = greyS - yellowS
                if denom > 0 then
                  local base = (greyS - s) / denom
                  if base > 0 then
                    p = base * otMult
                    if p > 1.0 then p = 1.0 end
                  end
                end
              end
            end
            if p then
              local res = r[R_RESULT]
              local outId = res and res[RES_ID] or nil
              local creditFrac = 0
              if outId and usedAsMaterial[outId] then
                local map = creditFracByItem[outId]
                if map and map[s] then
                  creditFrac = map[s]
                end
              end
              local rid = r[R_ID]
              local isNeededIntermediate = (creditFrac > 0) and (not rodMilestoneIds[rid])
              if bypassGreen or not enforceGreen or p >= minAllowedProb or isNeededIntermediate then
                local meanCrafts = 1 / p
                local expCrafts = (p >= 1.0 or riskZ <= 0) and meanCrafts
                  or (meanCrafts + riskZScale * math_sqrt((1 - p) / (p * p)))
                if expCrafts < huge then
                  local gKey = hasInterMat[rid] and (rid * 8 + sBucket) or (rid * 8 + 7)
                  local grossPerCraft = grossMemo[gKey]
                  if grossPerCraft == nil then
                    grossPerCraft = craftGrossCost(ctx, r, s, estQtyMap, allowedPatterns, timeGphForSub, directMemo)
                    grossMemo[gKey] = (grossPerCraft ~= nil) and grossPerCraft or NIL_SENTINEL
                  elseif grossPerCraft == NIL_SENTINEL then
                    grossPerCraft = nil
                  end
                  if grossPerCraft then
                    local outQty = r[R_OUTQTY]
                    if not outQty or outQty <= 0 then outQty = 1 end
                    local spanLo = (fromSkill > minS) and fromSkill or minS
                    local spanHi = (toSkill < greyS) and toSkill or greyS
                    local resaleVal = dpResaleStaticMemo[rid]
                    if resaleVal == nil then
                      local prevCrafts = prevRecipeCrafts[rid]
                      local estBatchCrafts = (prevCrafts ~= nil) and math_max(expCrafts, prevCrafts)
                        or math_max(expCrafts, math_min(20, math_max(1, spanHi - spanLo)))
                      resaleVal = getDpResalePerUnit(ctx, r, estBatchCrafts * outQty)
                    end
                    local effectiveCreditTotal = resaleVal * outQty * expCrafts
                    if isNeededIntermediate and outId then
                      local producedUnits = expCrafts * outQty
                      local creditedUnits = producedUnits * creditFrac
                      local surplusUnits = math_max(0, producedUnits - creditedUnits)
                      local replSkill = (s > minS) and s or minS
                      local rKey = outId * 8 + skillBucket(replSkill)
                      local replCost = replMemo[rKey]
                      if replCost == nil then
                        replCost = quoteMaterial(ctx, outId, replSkill, estQtyMap, allowedPatterns, timeGphForSub, nil, directMemo)
                        replMemo[rKey] = (replCost ~= nil) and replCost or NIL_SENTINEL
                      elseif replCost == NIL_SENTINEL then
                        replCost = nil
                      end
                      local unitCredit = math_max(resaleVal, replCost or round(grossPerCraft / outQty))
                      effectiveCreditTotal = creditedUnits * unitCredit + surplusUnits * resaleVal
                    end
                    local patternAmortizedCost = 0
                    local validPat = true
                    if r[R_SOURCE] ~= "trainer" then
                      local pCost = getPatternAcquisitionCost(ctx, r)
                      if not pCost and not allowedPatterns[rid] then
                        validPat = false
                      elseif pCost and not allowedPatterns[rid] then
                        patternAmortizedCost = pCost / math_min(20, math_max(1, spanHi - spanLo))
                      end
                    end
                    if validPat then
                      local rIdx = poolIdxById[rid] or registerPool(r)
                      if cnt == 0 then
                        rIdxs, golds, exps, posMap = {}, {}, {}, {}
                      end
                      cnt = cnt + 1
                      rIdxs[cnt] = rIdx
                      golds[cnt] = grossPerCraft * expCrafts - effectiveCreditTotal + patternAmortizedCost
                      exps[cnt] = expCrafts
                      posMap[rIdx] = cnt
                    end
                  end
                end
              end
            end
          end
          if cnt > 0 then
            cellCount[s] = cnt
            cellRIdx[s] = rIdxs
            cellGoldObj[s] = golds
            cellExpCrafts[s] = exps
            bySkillPos[s] = posMap
            break
          end
        end
      end
    end
  end

  return {
    poolRecipes = poolRecipes,
    poolRids = poolRids,
    poolCastMs = poolCastMs,
    poolHasResult = poolHasResult,
    poolIsNonStack = poolIsNonStack,
    poolCount = poolCount,
    cellCount = cellCount,
    cellRIdx = cellRIdx,
    cellGoldObj = cellGoldObj,
    cellExpCrafts = cellExpCrafts,
    isMandatorySkill = isMandatorySkill,
    bySkillPos = bySkillPos,
    minSegments = nil,
  }
end

local function ensureDpBuffers(ctx, needed)
  local dpPrev = ctx.dpPrev
  local dpCurr = ctx.dpCurr
  local cap = ctx.dpCap
  if needed > cap then
    for i = cap + 1, needed do
      dpPrev[i] = huge
      dpCurr[i] = huge
    end
    ctx.dpCap = needed
  end
  return dpPrev, dpCurr
end

local function solveViterbiOnMatrix(ctx, matrix, timeGph, afk, maxRecipesCap, extraCaps)
  local fromSkill = ctx.fromSkill
  local toSkill = ctx.toSkill
  local swPen = switchPenaltyForAfk(afk)
  local chosenBySkill = {}
  local skillCost = {}
  local gaps = {}
  local totalEstimatedCost = 0
  local byCap = nil

  local cellCount = matrix.cellCount
  local cellRIdx = matrix.cellRIdx
  local cellGoldObj = matrix.cellGoldObj
  local cellExpCrafts = matrix.cellExpCrafts
  local isMandatorySkill = matrix.isMandatorySkill
  local bySkillPos = matrix.bySkillPos
  local poolRecipes = matrix.poolRecipes
  local poolRids = matrix.poolRids
  local poolCastMs = matrix.poolCastMs
  local poolHasResult = matrix.poolHasResult
  local poolIsNonStack = matrix.poolIsNonStack
  local P = matrix.poolCount

  local blocks = {}
  local gapStart = nil
  local blkStart = nil
  for s = fromSkill, toSkill - 1 do
    if (cellCount[s] or 0) == 0 then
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

  if #blocks == 0 or P == 0 then
    return chosenBySkill, gaps, skillCost, 0, nil, nil
  end

  -- Precompute per-recipe time & AFK friction per craft once per solve
  local timePerCraft = ctx.timePerCraft
  local fricPerCraft = ctx.fricPerCraft
  for rIdx = 1, P do
    timePerCraft[rIdx] = (timeGph > 0) and ((poolCastMs[rIdx] * timeGph) / 360) or 0
    fricPerCraft[rIdx] = frictionPerCraftForAfk(poolHasResult[rIdx], poolIsNonStack[rIdx], afk)
  end

  local clampedMaxRecipes = nil
  local remainingBudget = maxRecipesCap
  local blkMins = nil
  local suffixMin = nil
  if maxRecipesCap ~= nil then
    local minTotal = computeMinSegments(ctx, matrix)
    if maxRecipesCap < minTotal then
      clampedMaxRecipes = minTotal
      remainingBudget = minTotal
    end
    blkMins = {}
    for bIdx = 1, #blocks do
      local blk = blocks[bIdx]
      local bm = 0
      local bs = blk.start
      while bs < blk.stop do
        local rIdxs = cellRIdx[bs]
        local m = cellCount[bs]
        local far = bs + 1
        for i = 1, m do
          local rIdx = rIdxs[i]
          local cur = bs + 1
          while cur < blk.stop and bySkillPos[cur] and bySkillPos[cur][rIdx] do
            cur = cur + 1
          end
          if cur > far then far = cur end
        end
        bm = bm + 1
        bs = far
      end
      blkMins[bIdx] = bm
    end
    suffixMin = { [#blocks + 1] = 0 }
    for bIdx = #blocks, 1, -1 do
      suffixMin[bIdx] = suffixMin[bIdx + 1] + blkMins[bIdx]
    end
  end

  local backBuf = ctx.backBuf
  local rowBase = ctx.rowBase
  local ncBuf = ctx.ncBuf
  local top1Idx = ctx.top1Idx
  local top1Cost = ctx.top1Cost
  local top2Idx = ctx.top2Idx
  local top2Cost = ctx.top2Cost

  for bIdx = 1, #blocks do
    local blk = blocks[bIdx]
    local len = blk.stop - blk.start
    if remainingBudget == nil then
      -- Unconstrained O(1) top-2 Viterbi DP on flat reused arrays
      local dpPrev, dpCurr = ensureDpBuffers(ctx, P)
      local cursor = 0

      for off = 1, len do
        local s = blk.start + off - 1
        local m = cellCount[s]
        local rIdxs = cellRIdx[s]
        local golds = cellGoldObj[s]
        local exps = cellExpCrafts[s]
        local isMand = isMandatorySkill[s]
        rowBase[off] = cursor

        if off == 1 then
          for i = 1, m do
            local rIdx = rIdxs[i]
            local nc = isMand and golds[i] or (golds[i] + exps[i] * timePerCraft[rIdx] + exps[i] * fricPerCraft[rIdx])
            dpCurr[rIdx] = nc
            backBuf[cursor + i] = -1
          end
        else
          local prevS = s - 1
          local prevM = cellCount[prevS]
          local prevRIdxs = cellRIdx[prevS]
          local b1Idx, b1Cost, b1Rid = -1, huge, huge
          local b2Idx, b2Cost, b2Rid = -1, huge, huge
          for i = 1, prevM do
            local rIdx = prevRIdxs[i]
            local cost = dpPrev[rIdx]
            if cost < huge then
              local rid = poolRids[rIdx]
              if cost < b1Cost or (cost == b1Cost and rid < b1Rid) then
                b2Idx, b2Cost, b2Rid = b1Idx, b1Cost, b1Rid
                b1Idx, b1Cost, b1Rid = rIdx, cost, rid
              elseif cost < b2Cost or (cost == b2Cost and rid < b2Rid) then
                b2Idx, b2Cost, b2Rid = rIdx, cost, rid
              end
            end
          end

          for i = 1, m do
            local rIdx = rIdxs[i]
            local nc = isMand and golds[i] or (golds[i] + exps[i] * timePerCraft[rIdx] + exps[i] * fricPerCraft[rIdx])
            local stayCost = dpPrev[rIdx]
            local otherIdx = (rIdx ~= b1Idx) and b1Idx or b2Idx
            local otherCost = (rIdx ~= b1Idx) and b1Cost or b2Cost
            local swCost = (otherIdx >= 0) and (otherCost + swPen) or huge

            if stayCost <= swCost then
              dpCurr[rIdx] = stayCost + nc
              backBuf[cursor + i] = rIdx
            else
              dpCurr[rIdx] = swCost + nc
              backBuf[cursor + i] = otherIdx
            end
          end

          for i = 1, prevM do
            dpPrev[prevRIdxs[i]] = huge
          end
        end

        cursor = cursor + m
        dpPrev, dpCurr = dpCurr, dpPrev
      end

      local lastS = blk.stop - 1
      local lastM = cellCount[lastS]
      local lastRIdxs = cellRIdx[lastS]
      local endIdx, endCost, endRid = -1, huge, huge
      for i = 1, lastM do
        local rIdx = lastRIdxs[i]
        local cost = dpPrev[rIdx]
        if cost < huge then
          local rid = poolRids[rIdx]
          if cost < endCost or (cost == endCost and rid < endRid) then
            endIdx, endCost, endRid = rIdx, cost, rid
          end
        end
        dpPrev[rIdx] = huge
      end

      local cur = endIdx
      if cur >= 0 then
        for off = len, 1, -1 do
          local s = blk.start + off - 1
          local pos = bySkillPos[s][cur]
          if not pos then break end
          chosenBySkill[s] = poolRecipes[cur]
          local sc = isMandatorySkill[s] and cellGoldObj[s][pos]
            or (cellGoldObj[s][pos] + cellExpCrafts[s][pos] * timePerCraft[cur] + cellExpCrafts[s][pos] * fricPerCraft[cur])
          skillCost[s] = sc
          totalEstimatedCost = totalEstimatedCost + sc
          cur = backBuf[rowBase[off] + pos]
        end
      end
    else
      -- Bounded-layer DP: flat ping-pong dp[seg * P + rIdx] & single packed backBuf
      local blkMin = blkMins[bIdx]
      local availBudget = remainingBudget - suffixMin[bIdx + 1]
      local K = math_max(blkMin, math_min(C.MAX_DP_SEGMENTS, availBudget))
      local dpPrev, dpCurr = ensureDpBuffers(ctx, K * P)
      local cursor = 0

      for off = 1, len do
        local s = blk.start + off - 1
        local m = cellCount[s]
        local rIdxs = cellRIdx[s]
        local golds = cellGoldObj[s]
        local exps = cellExpCrafts[s]
        local isMand = isMandatorySkill[s]
        local curMaxSeg = (off < K) and off or K
        rowBase[off] = cursor

        -- Hoist cellNodeCost outside the `for seg = 1, curMaxSeg` loop!
        for i = 1, m do
          local rIdx = rIdxs[i]
          ncBuf[i] = isMand and golds[i] or (golds[i] + exps[i] * timePerCraft[rIdx] + exps[i] * fricPerCraft[rIdx])
        end

        if off == 1 then
          for i = 1, m do
            local rIdx = rIdxs[i]
            dpCurr[rIdx] = ncBuf[i]
            backBuf[cursor + i] = 0 -- prevSeg=0, prevIdx=-1 => 0*65536 + (-1+1) = 0
          end
        else
          local prevS = s - 1
          local prevM = cellCount[prevS]
          local prevRIdxs = cellRIdx[prevS]
          local prevMaxSeg = ((off - 1) < K) and (off - 1) or K
          local topLim = (prevMaxSeg < K - 1) and prevMaxSeg or (K - 1)

          for seg = 1, topLim do
            local b1I, b1C, b1R = -1, huge, huge
            local b2I, b2C, b2R = -1, huge, huge
            local base = (seg - 1) * P
            for i = 1, prevM do
              local rIdx = prevRIdxs[i]
              local cost = dpPrev[base + rIdx]
              if cost < huge then
                local rid = poolRids[rIdx]
                if cost < b1C or (cost == b1C and rid < b1R) then
                  b2I, b2C, b2R = b1I, b1C, b1R
                  b1I, b1C, b1R = rIdx, cost, rid
                elseif cost < b2C or (cost == b2C and rid < b2R) then
                  b2I, b2C, b2R = rIdx, cost, rid
                end
              end
            end
            top1Idx[seg] = b1I
            top1Cost[seg] = b1C
            top2Idx[seg] = b2I
            top2Cost[seg] = b2C
          end

          -- Layer seg == 1: stay-only (no switching into layer 1)
          for i = 1, m do
            local rIdx = rIdxs[i]
            local stayCost = dpPrev[rIdx]
            if stayCost < huge then
              dpCurr[rIdx] = stayCost + ncBuf[i]
              backBuf[cursor + i] = 65537 + rIdx -- 1 * 65536 + (rIdx + 1)
            end
          end

          -- Layers seg = 2 .. curMaxSeg: tight branch-minimized inner loop
          for seg = 2, curMaxSeg do
            local base = (seg - 1) * P
            local bOff = cursor + (seg - 1) * m
            local prevSeg = seg - 1
            local segCodeBase = seg * 65536 + 1
            local t1I = (prevSeg <= topLim) and top1Idx[prevSeg] or -1

            if t1I >= 0 then
              local t1Sw = top1Cost[prevSeg] + swPen
              local t2I = top2Idx[prevSeg]
              local t2Sw = (t2I >= 0) and (top2Cost[prevSeg] + swPen) or huge
              local prevCodeT1 = prevSeg * 65536 + (t1I + 1)
              local prevCodeT2 = prevSeg * 65536 + (t2I + 1)
              for i = 1, m do
                local rIdx = rIdxs[i]
                local idx = base + rIdx
                local stayCost = dpPrev[idx]
                if rIdx ~= t1I then
                  if stayCost <= t1Sw then
                    dpCurr[idx] = stayCost + ncBuf[i]
                    backBuf[bOff + i] = segCodeBase + rIdx
                  else
                    dpCurr[idx] = t1Sw + ncBuf[i]
                    backBuf[bOff + i] = prevCodeT1
                  end
                else
                  if stayCost <= t2Sw then
                    if stayCost < huge then
                      dpCurr[idx] = stayCost + ncBuf[i]
                      backBuf[bOff + i] = segCodeBase + rIdx
                    end
                  else
                    dpCurr[idx] = t2Sw + ncBuf[i]
                    backBuf[bOff + i] = prevCodeT2
                  end
                end
              end
            else
              for i = 1, m do
                local rIdx = rIdxs[i]
                local idx = base + rIdx
                local stayCost = dpPrev[idx]
                if stayCost < huge then
                  dpCurr[idx] = stayCost + ncBuf[i]
                  backBuf[bOff + i] = segCodeBase + rIdx
                end
              end
            end
          end

          for seg = 1, prevMaxSeg do
            local base = (seg - 1) * P
            for i = 1, prevM do
              dpPrev[base + prevRIdxs[i]] = huge
            end
          end
        end

        cursor = cursor + curMaxSeg * m
        dpPrev, dpCurr = dpCurr, dpPrev
      end

      local lastS = blk.stop - 1
      local lastM = cellCount[lastS]
      local lastRIdxs = cellRIdx[lastS]
      local lastMaxSeg = (len < K) and len or K
      local endSeg, endIdx, endCost, endRid = 1, -1, huge, huge
      for seg = 1, lastMaxSeg do
        local base = (seg - 1) * P
        for i = 1, lastM do
          local rIdx = lastRIdxs[i]
          local cost = dpPrev[base + rIdx]
          if cost < huge then
            local rid = poolRids[rIdx]
            if cost < endCost or (cost == endCost and (seg < endSeg or (seg == endSeg and rid < endRid))) then
              endSeg, endIdx, endCost, endRid = seg, rIdx, cost, rid
            end
          end
        end
      end

      if endIdx >= 0 then
        local curSeg, curIdx = endSeg, endIdx
        for off = len, 1, -1 do
          local s = blk.start + off - 1
          local pos = bySkillPos[s][curIdx]
          if not pos then break end
          chosenBySkill[s] = poolRecipes[curIdx]
          local sc = isMandatorySkill[s] and cellGoldObj[s][pos]
            or (cellGoldObj[s][pos] + cellExpCrafts[s][pos] * timePerCraft[curIdx] + cellExpCrafts[s][pos] * fricPerCraft[curIdx])
          skillCost[s] = sc
          totalEstimatedCost = totalEstimatedCost + sc
          local code = backBuf[rowBase[off] + (curSeg - 1) * cellCount[s] + pos]
          curSeg = math_floor(code / 65536)
          curIdx = (code % 65536) - 1
        end
      end

      if extraCaps and #extraCaps > 0 and #blocks == 1 then
        byCap = {}
        for ecIdx = 1, #extraCaps do
          local capRaw = extraCaps[ecIdx]
          local capK = math_max(blkMin, math_min(lastMaxSeg, capRaw))
          local cEndSeg, cEndIdx, cEndCost, cEndRid = 1, -1, huge, huge
          for seg = 1, capK do
            local base = (seg - 1) * P
            for i = 1, lastM do
              local rIdx = lastRIdxs[i]
              local cost = dpPrev[base + rIdx]
              if cost < huge then
                local rid = poolRids[rIdx]
                if cost < cEndCost or (cost == cEndCost and (seg < cEndSeg or (seg == cEndSeg and rid < cEndRid))) then
                  cEndSeg, cEndIdx, cEndCost, cEndRid = seg, rIdx, cost, rid
                end
              end
            end
          end
          local capChosen = {}
          if cEndIdx >= 0 then
            local cs, ci = cEndSeg, cEndIdx
            for off = len, 1, -1 do
              local s = blk.start + off - 1
              local pos = bySkillPos[s][ci]
              if not pos then break end
              capChosen[s] = poolRecipes[ci]
              local code = backBuf[rowBase[off] + (cs - 1) * cellCount[s] + pos]
              cs = math_floor(code / 65536)
              ci = (code % 65536) - 1
            end
          end
          byCap[capRaw] = capChosen
        end
      end

      for seg = 1, lastMaxSeg do
        local base = (seg - 1) * P
        for i = 1, lastM do
          dpPrev[base + lastRIdxs[i]] = huge
        end
      end

      remainingBudget = math_max(0, remainingBudget - endSeg)
    end
  end

  return chosenBySkill, gaps, skillCost, totalEstimatedCost, clampedMaxRecipes, byCap
end

local function mapsEqual(a, b)
  for k, v in pairs(a) do
    if b[k] ~= v then return false end
  end
  for k, v in pairs(b) do
    if a[k] ~= v then return false end
  end
  return true
end

local function runPass(ctx, eligibleRecipes, eligBySkill, fallbackRecipes, fallbackBySkill, allowedPatterns, downstreamDemand, estQtyMap, prevRecipeCrafts)
  local creditFracByItem = buildCreditFractions(ctx, downstreamDemand)
  local matrix = buildCostMatrix(
    ctx,
    eligibleRecipes,
    eligBySkill,
    fallbackRecipes,
    fallbackBySkill,
    allowedPatterns,
    creditFracByItem,
    estQtyMap,
    prevRecipeCrafts,
    ctx.effectiveTimeGph
  )
  local minPossibleRecipes = computeMinSegments(ctx, matrix)
  local chosenBySkill, gaps, skillCost, totalEstimatedCost, clampedMaxRecipes = solveViterbiOnMatrix(
    ctx,
    matrix,
    ctx.effectiveTimeGph,
    ctx.afkWeight,
    ctx.maxRecipesOpt
  )

  local nextDemand = {}
  local nextQty = {}
  local nextRecipeCrafts = {}
  local fromSkill = ctx.fromSkill
  local toSkill = ctx.toSkill
  local mandatoryBySkill = ctx.mandatoryBySkill
  local usedAsMaterial = ctx.usedAsMaterial
  local producerByItem = ctx.producerByItem
  local otRank = ctx.workingOvertimeRank
  local rngRisk = ctx.rngRisk
  local effGph = ctx.effectiveTimeGph

  local runDirectMemo = {}
  local function addRawDemand(itemId, qty, atSkill, visited)
    local _, qSource, craftRec = quoteMaterial(ctx, itemId, atSkill, estQtyMap, allowedPatterns, effGph, visited, runDirectMemo)
    if qSource == "crafted" and craftRec and (not visited or not visited[itemId]) then
      -- PARITY: mirrors optimizer.ts:1325+1354 (both add crafted intermediate demand)
      nextDemand[itemId] = (nextDemand[itemId] or 0) + qty
      local subCrafts = qty / safeOutQty(craftRec)
      local nextVisited = copySetWith(visited, itemId)
      local mats = craftRec[C.R_MATS]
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
      local exp = mandatoryBySkill[s] and 1 or Solver.RiskAdjustedCraftsAtSkill(r, s, otRank, rngRisk)
      nextRecipeCrafts[r[C.R_ID]] = (nextRecipeCrafts[r[C.R_ID]] or 0) + exp
      local mats = r[C.R_MATS]
      for i = 1, #mats do
        local matId = mats[i][1]
        local matQty = exp * mats[i][2]
        if usedAsMaterial[matId] then
          local producer = producerByItem[matId]
          if producer and producer[C.R_MIN] <= s then
            -- PARITY: mirrors optimizer.ts:1354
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

local function solveConverged(ctx, eligibleRecipes, allowedPatterns, fallbackRecipes, fallbackBySkill)
  local eligBySkill = buildSkillBuckets(ctx, eligibleRecipes)
  local demand = {}
  local estQty = {}
  local prevCrafts = {}
  local result
  for pass = 1, 3 do
    result = runPass(
      ctx,
      eligibleRecipes,
      eligBySkill,
      fallbackRecipes,
      fallbackBySkill,
      allowedPatterns,
      demand,
      estQty,
      prevCrafts
    )
    if
      pass == 2
      and mapsEqual(demand, result.downstreamDemand)
      and mapsEqual(estQty, result.estPurchaseQty)
      and mapsEqual(prevCrafts, result.recipeCrafts)
    then
      break
    end
    demand = result.downstreamDemand
    estQty = result.estPurchaseQty
    prevCrafts = result.recipeCrafts
  end
  return result
end

local function mergeChosenSteps(ctx, chosenBySkill)
  local merged = {}
  local rngSkillPoints = 0
  local fromSkill = ctx.fromSkill
  local toSkill = ctx.toSkill
  local mandatoryBySkill = ctx.mandatoryBySkill
  local otRank = ctx.workingOvertimeRank
  local riskZ = ctx.riskZ
  local extraMatBufferPct = ctx.extraMatBufferPct

  for s = fromSkill, toSkill - 1 do
    local r = chosenBySkill[s]
    if r then
      local isMilestone = mandatoryBySkill[s] ~= nil
      local p, mean, variance
      if isMilestone then
        p, mean, variance = 1, 1, 0
      else
        p, mean, variance = Solver.SkillUpStatsAtSkill(r, s, otRank)
      end
      if not isMilestone and p < 1.0 then
        rngSkillPoints = rngSkillPoints + 1
      end

      local last = merged[#merged]
      if
        last
        and last.recipe[C.R_ID] == r[C.R_ID]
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

local function computePresetTotals(ctx, chosenBySkill, estQtyRef, admittedPatterns, timeGphForSub)
  local mSteps = mergeChosenSteps(ctx, chosenBySkill)
  local avail = {}
  local ahTot = {}
  local vendTot = {}
  local boughtPats = {}
  local prodConsumed = {}
  local usedAsMaterial = ctx.usedAsMaterial
  local itemDispositions = ctx.itemDispositions
  local includeDisenchant = ctx.includeDisenchant
  local includeVendorSellBack = ctx.includeVendorSellBack
  local deRisk = ctx.deRisk
  local priceLookup = ctx.priceLookup
  local UnitCostForQuantity = ctx.UnitCostForQuantity
  local Items = ctx.Items
  local vendorDiscountPct = ctx.vendorDiscountPct

  local function addBuy(itemId, qty, src, isPat, fixedUnitPrice)
    if qty <= 0 then return end
    local target = (src == "vendor") and vendTot or ahTot
    local prev = target[itemId]
    if prev then
      prev.qty = prev.qty + qty
    else
      target[itemId] = { qty = qty, isPattern = isPat, unitPrice = fixedUnitPrice }
    end
  end

  local presetDirectMemo = {}
  local function resolveRaw(itemId, qty, atSkill, visited)
    local qCost, qSource, craftRec = quoteMaterial(ctx, itemId, atSkill, estQtyRef, admittedPatterns, timeGphForSub, visited, presetDirectMemo)
    if not qCost then return end
    if qSource == "crafted" and craftRec and (not visited or not visited[itemId]) then
      local subCrafts = math_ceil(qty / safeOutQty(craftRec))
      local nv = copySetWith(visited, itemId)
      local mats = craftRec[C.R_MATS]
      for j = 1, #mats do
        resolveRaw(mats[j][1], subCrafts * mats[j][2], atSkill, nv)
      end
      return
    end
    addBuy(itemId, qty, (qSource == "vendor") and "vendor" or "ah", false, nil)
  end

  for i = 1, #mSteps do
    local st = mSteps[i]
    local r = st.recipe
    local patId = r[C.R_PATID]
    if r[C.R_SOURCE] ~= "trainer" and patId and not boughtPats[patId] then
      local pCost, pSrc = getPatternAcquisitionCost(ctx, r)
      if pCost then
        boughtPats[patId] = true
        addBuy(patId, 1, pSrc, true, pCost)
      end
    end
    local mats = r[C.R_MATS]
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
            if lot.pc then
              lot.pc.consumed = lot.pc.consumed + take
            end
          end
        end
      end
      if rem > 0 then
        resolveRaw(matId, rem, st.fromSkill, nil)
      end
    end
    local produced = st.crafts * safeOutQty(r)
    local pc = { r = r, crafts = st.crafts, isMilestone = st.isMilestone, produced = produced, consumed = 0 }
    prodConsumed[#prodConsumed + 1] = pc
    local resTuple = r[C.R_RESULT]
    if resTuple and usedAsMaterial[resTuple[C.RES_ID]] then
      local outId = resTuple[C.RES_ID]
      local list = avail[outId]
      if not list then list = {}; avail[outId] = list end
      list[#list + 1] = { remaining = produced, pc = pc }
    end
  end

  local grossAh, vendSup, patCost = 0, 0, 0
  for itemId, e in pairs(ahTot) do
    local curve = priceLookup(itemId)
    local up = (e.isPattern and e.unitPrice) or (curve and UnitCostForQuantity(curve, e.qty)) or 0
    local tot = up * e.qty
    if e.isPattern then patCost = patCost + tot else grossAh = grossAh + tot end
  end
  for itemId, e in pairs(vendTot) do
    local up = (e.isPattern and e.unitPrice) or getVendorPrice(Items[itemId], vendorDiscountPct) or 0
    local tot = up * e.qty
    if e.isPattern then patCost = patCost + tot else vendSup = vendSup + tot end
  end

  local recovery = 0
  local craftTimeMs = 0
  local presetTotalCrafts = 0
  for i = 1, #prodConsumed do
    local pc = prodConsumed[i]
    presetTotalCrafts = presetTotalCrafts + pc.crafts
    local castMs = (pc.r[C.R_CASTMS] and pc.r[C.R_CASTMS] > 0) and pc.r[C.R_CASTMS] or 3000
    craftTimeMs = craftTimeMs + round(pc.crafts * castMs)
    if not pc.isMilestone then
      local surplus = math_max(0, pc.produced - pc.consumed)
      if surplus > 0 then
        local resTuple = pc.r[C.R_RESULT]
        local resId = resTuple and resTuple[C.RES_ID] or nil
        local dispOverride = resId and itemDispositions[resId] or nil
        local forceDe = (dispOverride == "de")
        local baseVal = getResaleUnitValue(ctx, pc.r)
        local stepRec = (dispOverride == "keep") and 0 or (surplus * baseVal)
        if (includeDisenchant or forceDe) and dispOverride ~= "keep" and dispOverride ~= "vendor" and dispOverride ~= "ah" then
          local deEval = getDeEval(ctx, pc.r, forceDe)
          if deEval then
            local rawVendorPerItem = (resTuple and resTuple[C.RES_SELL]) and math_max(0, resTuple[C.RES_SELL]) or 0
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

local function buildRouteBoundsAndStyles(ctx, finalPass, admittedPatterns, netCost, totalCraftTimeMs)
  local estQtyFinal = finalPass.estPurchaseQty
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
    local pChosen
    if pGph == ctx.effectiveTimeGph and pd.afkWeight == ctx.afkWeight and pd.maxRecipes == ctx.maxRecipesOpt then
      pChosen = finalPass.chosenBySkill
    else
      pChosen = solveViterbiOnMatrix(ctx, finalPass.matrix, pGph, pd.afkWeight, pd.maxRecipes)
    end
    local pNet, pTime, pCnt, pCrafts = computePresetTotals(ctx, pChosen, estQtyFinal, admittedPatterns, pGph)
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

  local styleOptions = {}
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
    local pChosen
    if pGph == ctx.effectiveTimeGph and ep.afkWeight == ctx.afkWeight and ep.maxRecipes == ctx.maxRecipesOpt then
      pChosen = finalPass.chosenBySkill
    else
      pChosen = solveViterbiOnMatrix(ctx, finalPass.matrix, pGph, ep.afkWeight, ep.maxRecipes)
    end
    local pNet, pTime, pCnt, pCrafts = computePresetTotals(ctx, pChosen, estQtyFinal, admittedPatterns, pGph)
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
      local _, _, _, _, _, byCapMap = solveViterbiOnMatrix(ctx, finalPass.matrix, 0, 20, maxMr, boundedMrs)
      for i = 1, #boundedMrs do
        local mr = boundedMrs[i]
        local chosenMap = (byCapMap and byCapMap[mr]) or solveViterbiOnMatrix(ctx, finalPass.matrix, 0, 20, mr)
        local pNet, pTime, pCnt, pCrafts = computePresetTotals(ctx, chosenMap, estQtyFinal, admittedPatterns, 0)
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
    table_sort(nearFastest, cmpNearFastest)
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
    table_sort(afkPool, cmpAfkPool)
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
      table_sort(fewerPool, cmpAfkPool)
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

  table_sort(styleOptions, cmpStyleOption)

  return {
    minCost = minCostBound,
    maxCost = maxCostBound,
    minTimeMs = minTimeBound,
    maxTimeMs = maxTimeBound,
    minRecipes = minRecipesBound,
    maxRecipes = maxRecipesBound,
    presets = presetSummaries,
    styleOptions = styleOptions,
  }
end

local function attachStepAlternatives(ctx, steps, finalEligiblePool, finalPass, admittedPatterns)
  local fromSkill = ctx.fromSkill
  local toSkill = ctx.toSkill
  local rodMilestoneIds = ctx.rodMilestoneIds
  local usedAsMaterial = ctx.usedAsMaterial
  local otRank = ctx.workingOvertimeRank
  local riskZ = ctx.riskZ
  local extraMatBufferPct = ctx.extraMatBufferPct
  local estQtyFinal = finalPass.estPurchaseQty
  local effGph = ctx.effectiveTimeGph

  local prefixByRecipeId = {}
  local allPrefixEntries = {}
  local altGrossMemo = {}
  local altReplMemo = {}
  local altDirectMemo = {}
  local recipeUsesCount = {}
  for i = 1, #steps do
    local rid = steps[i].recipeId
    recipeUsesCount[rid] = (recipeUsesCount[rid] or 0) + 1
  end

  local function getAltGross(r, skill)
    local rid = r[C.R_ID]
    local key = ctx.recipeHasInterMat[rid] and (rid * 8 + skillBucket(skill)) or (rid * 8 + 7)
    local hit = altGrossMemo[key]
    if hit ~= nil then
      if hit == NIL_SENTINEL then return nil end
      return hit
    end
    local v = craftGrossCost(ctx, r, skill, estQtyFinal, admittedPatterns, effGph, altDirectMemo)
    altGrossMemo[key] = (v ~= nil) and v or NIL_SENTINEL
    return v
  end

  local function getAltRepl(itemId, skill)
    local key = itemId * 8 + skillBucket(skill)
    local hit = altReplMemo[key]
    if hit ~= nil then
      if hit == NIL_SENTINEL then return nil end
      return hit
    end
    local v = quoteMaterial(ctx, itemId, skill, estQtyFinal, admittedPatterns, effGph, nil, altDirectMemo)
    altReplMemo[key] = (v ~= nil) and v or NIL_SENTINEL
    return v
  end

  for rIdx = 1, #finalEligiblePool do
    local r = finalEligiblePool[rIdx]
    local rid = r[C.R_ID]
    if not rodMilestoneIds[rid] and not prefixByRecipeId[rid] then
      local lo = math_max(fromSkill, r[C.R_MIN])
      local hi = math_min(toSkill, r[C.R_GREY])
      if hi > lo then
        local len = hi - lo
        local outQty = safeOutQty(r)
        local validCount = { [0] = 0 }
        local pMean = { [0] = 0 }
        local pVar = { [0] = 0 }
        local pExp = { [0] = 0 }
        local pGrossExp = { [0] = 0 }
        local pCreditExp = { [0] = 0 }

        local estBatchUnits = math_max(1, math_min(20, len)) * outQty
        local resaleVal = getDpResalePerUnit(ctx, r, estBatchUnits)
        local patCost = 0
        if r[C.R_SOURCE] ~= "trainer" then
          patCost = getPatternAcquisitionCost(ctx, r) or 0
        end

        for k = 0, len - 1 do
          local s = lo + k
          local p = Solver.SkillUpProbability(r, s, otRank)
          local gross = (p > 0) and getAltGross(r, s) or nil
          -- PARITY: mirrors optimizer.ts alternatives prefix loop (checks p > 0 without minAllowedProb)
          if p > 0 and gross ~= nil then
            local mean = 1 / p
            local variance = (p >= 1.0) and 0 or ((1 - p) / (p * p))
            local exp = (riskZ <= 0 or variance <= 0) and mean or (mean + riskZ * 0.28 * math_sqrt(variance))
            local res = r[C.R_RESULT]
            local outId = res and res[C.RES_ID] or nil
            local cFrac = 0
            if outId and usedAsMaterial[outId] then
              local map = finalPass.creditFracByItem[outId]
              if map and map[s] then cFrac = map[s] end
            end
            local credTot = resaleVal * outQty * exp
            if cFrac > 0 and outId then
              local produced = exp * outQty
              local credU = produced * cFrac
              local surpU = math_max(0, produced - credU)
              local replCost = getAltRepl(outId, math_max(s, r[C.R_MIN]))
              local unitCredit = math_max(resaleVal, replCost or round(gross / outQty))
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
          recipeName = r[C.R_NAME],
          lo = lo,
          hi = hi,
          castMs = (r[C.R_CASTMS] and r[C.R_CASTMS] > 0) and r[C.R_CASTMS] or 3000,
          hasResult = (r[C.R_RESULT] ~= nil),
          isNonStack = isNonStackable(ctx, r),
          isPattern = (r[C.R_SOURCE] ~= "trainer"),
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
          table_sort(skyline, cmpSkylineAlt)
          if #skyline > 0 then
            local capped = {}
            local lim = math_min(#skyline, C.MAX_ALTERNATIVES_PER_STEP)
            for cIdx = 1, lim do capped[cIdx] = skyline[cIdx] end
            st.alternatives = capped
          end
        end
      end
    end
  end
end

local function buildCompletedEmptyResult(ctx)
  local emptyPreset = function(id, gs, afk)
    return {
      id = id,
      netCost = 0,
      craftTimeMs = 0,
      recipeCount = 0,
      totalCrafts = 0,
      maxRecipes = nil,
      goldSpeed = gs,
      afkWeight = afk,
    }
  end
  return {
    options = {
      profession = ctx.profession,
      fromSkill = ctx.fromSkill,
      toSkill = ctx.toSkill,
      faction = ctx.faction,
      workingOvertimeRank = ctx.workingOvertimeRank,
      vendorDiscountPct = ctx.vendorDiscountPct,
      trainerOnly = ctx.trainerOnly,
      greenTolerance = ctx.greenTolerance,
      rngRisk = ctx.rngRisk,
      includeAhResale = ctx.includeAhResale,
      includeVendorSellBack = ctx.includeVendorSellBack,
      timeValueGoldPerHour = ctx.timeValueGoldPerHour,
      includeDisenchant = ctx.includeDisenchant,
      deRisk = ctx.deRisk,
      extraMatBufferPct = ctx.extraMatBufferPct,
      maxRecipes = ctx.maxRecipesOpt,
      goldSpeed = ctx.goldSpeed,
      afkWeight = (ctx.afkWeight > 0) and ctx.afkWeight or nil,
      pinnedSegments = nil,
      useBags = ctx.useBags,
      bagAware = ctx.bagAware,
    },
    steps = {},
    ahShoppingList = {},
    vendorShoppingList = {},
    totals = {
      netCost = 0,
      outOfPocketNet = 0,
      bagSavings = 0,
      grossAhCost = 0,
      vendorSuppliesCost = 0,
      patternCost = 0,
      vendorSellBack = 0,
      ahResaleValue = 0,
      deRecoveryValue = 0,
      totalCrafts = 0,
      estimatedCraftTimeMs = 0,
      routeSigmaCrafts = 0,
      rngSkillPoints = 0,
    },
    gaps = {},
    warnings = {},
    routeBounds = {
      minCost = 0,
      maxCost = 0,
      minTimeMs = 0,
      maxTimeMs = 0,
      minRecipes = 0,
      maxRecipes = 0,
      presets = {
        afk = emptyPreset("afk", 0, 100),
        balanced = emptyPreset("balanced", 50, 35),
        cheapest = emptyPreset("cheapest", 0, 0),
        fastest = emptyPreset("fastest", 100, 0),
      },
      styleOptions = {
        {
          id = "cheapest",
          label = "Cheapest",
          netCost = 0,
          craftTimeMs = 0,
          recipeCount = 0,
          totalCrafts = 0,
          maxRecipes = nil,
          goldSpeed = 0,
          afkWeight = 0,
        },
      },
    },
  }
end

local function reconcileRouteAndSteps(ctx, merged, finalPass, admittedPatterns)
  local Items = ctx.Items
  local usedAsMaterial = ctx.usedAsMaterial
  local itemDispositions = ctx.itemDispositions
  local ownedCounts = ctx.ownedCounts
  local useBags = ctx.useBags
  local vendorDiscountPct = ctx.vendorDiscountPct
  local includeDisenchant = ctx.includeDisenchant
  local includeVendorSellBack = ctx.includeVendorSellBack
  local deRisk = ctx.deRisk
  local priceLookup = ctx.priceLookup
  local UnitCostForQuantity = ctx.UnitCostForQuantity
  local estQtyFinal = finalPass.estPurchaseQty
  local effGph = ctx.effectiveTimeGph

  local producedByStepIdx = {}
  local availableIntermediates = {}
  local ahTotals = {}
  local vendorTotals = {}

  local function recordPurchase(itemId, name, qty, source, isPattern, note, fixedUnitPrice)
    if qty <= 0 then
      return
    end
    local target = (source == "vendor") and vendorTotals or ahTotals
    local prev = target[itemId]
    if prev then
      prev.qty = prev.qty + qty
    else
      target[itemId] = { qty = qty, name = name, isPattern = isPattern, note = note, unitPrice = fixedUnitPrice }
    end
  end

  local function resolveRawPurchase(itemId, name, qty, atSkill, visited)
    local qCost, qSource, craftRec = quoteMaterial(ctx, itemId, atSkill, estQtyFinal, admittedPatterns, effGph, visited)
    if not qCost then
      return 0, "ah", 0
    end
    if qSource == "crafted" and craftRec and (not visited or not visited[itemId]) then
      local subCrafts = math_ceil(qty / safeOutQty(craftRec))
      local nextVisited = copySetWith(visited, itemId)
      local subCost = 0
      local mats = craftRec[C.R_MATS]
      for i = 1, #mats do
        local sc = resolveRawPurchase(mats[i][1], mats[i][3], subCrafts * mats[i][2], atSkill, nextVisited)
        subCost = subCost + sc
      end
      return subCost, "crafted", (qty > 0 and round(subCost / qty) or qCost)
    end

    local buySource = (qSource == "vendor") and "vendor" or "ah"
    recordPurchase(itemId, name, qty, buySource, false, nil, nil)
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
    local patId = r[C.R_PATID]
    if r[C.R_SOURCE] ~= "trainer" and patId and not purchasedPatterns[patId] then
      local pCost, pSource = getPatternAcquisitionCost(ctx, r)
      if pCost then
        patCost = pCost
        purchasedPatterns[patId] = true
        recordPurchase(patId, r[C.R_PATNAME] or ("Pattern: " .. r[C.R_NAME]), 1, pSource, true, r[C.R_NOTE], pCost)
      end
    end
    stepPatternCost[i] = patCost

    local matsBreakdown = {}
    local directCost = 0
    local mats = r[C.R_MATS]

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
        unitCost = totalNeeded > 0 and round((consumedCost + resTotal) / totalNeeded) or 0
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

    local res = r[C.R_RESULT]
    if res and usedAsMaterial[res[C.RES_ID]] then
      local outId = res[C.RES_ID]
      local produced = st.crafts * safeOutQty(r)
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
      -- Include stepTransferredIn[i] so 2-hop intermediate chains transfer full cost downstream
      list[#list + 1] = { stepIdx = i, remaining = produced, remainingCost = directCost + stepTransferredIn[i] }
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
    local unitPrice = (entry.isPattern and entry.unitPrice) or (curve and UnitCostForQuantity(curve, entry.qty)) or 0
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
      ahVolume = (type(curve) == "table") and curve[7] or nil,
      isPattern = entry.isPattern,
      note = entry.note,
    }
  end

  for itemId, entry in pairs(vendorTotals) do
    local unitPrice = (entry.isPattern and entry.unitPrice) or getVendorPrice(Items[itemId], vendorDiscountPct) or 0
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

  table_sort(ahShoppingList, cmpShoppingItem)
  table_sort(vendorShoppingList, cmpShoppingItem)

  local profMeta = ns.PROFESSION_MAP and ns.PROFESSION_MAP[ctx.profession]
  local trainerFaction = (ctx.faction == "horde") and "horde" or "alliance"
  local trainers = profMeta and profMeta.trainers and profMeta.trainers[trainerFaction]

  local maxStepMinSkill = 0
  for i = 1, #merged do
    if merged[i].recipe[C.R_MIN] > maxStepMinSkill then
      maxStepMinSkill = merged[i].recipe[C.R_MIN]
    end
  end
  local toSkill = ctx.toSkill
  local fromSkill = ctx.fromSkill
  local isQuestArtisan = (ctx.profession == "cooking" or ctx.profession == "first-aid")
  local artisanTriggerSkill = isQuestArtisan and 225 or 200
  local needsJourneyman = (toSkill > 75) or (maxStepMinSkill >= 50)
  local needsExpert = (toSkill > 150) or (maxStepMinSkill >= 125)
  local needsArtisan = (toSkill > 225) or ((not isQuestArtisan) and (maxStepMinSkill >= 200))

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
  local FormatCopperPlain = ns.Pricing and ns.Pricing.FormatCopperPlain

  for i = 1, #merged do
    local st = merged[i]
    local r = st.recipe
    local outQty = safeOutQty(r)
    totalCrafts = totalCrafts + st.crafts
    local castMs = (r[C.R_CASTMS] and r[C.R_CASTMS] > 0) and r[C.R_CASTMS] or 3000
    local stepCastMs = round(st.crafts * castMs)
    totalCraftTimeMs = totalCraftTimeMs + stepCastMs

    local prodInfo = producedByStepIdx[i]
    local totalProduced = st.crafts * outQty
    local consumedUnits = prodInfo and prodInfo.consumed or 0
    local surplusUnits = math_max(0, totalProduced - consumedUnits)

    local resTuple = r[C.R_RESULT]
    local resId = resTuple and resTuple[C.RES_ID] or nil
    local resItemRec = resId and Items[resId] or nil
    local resIsBag = resItemRec and resItemRec[C.I_ISBAG] == true or false
    local resNonStack = (resTuple and resTuple[C.RES_NONSTACK] == true) or resIsBag
    local dispOverride = resId and itemDispositions[resId] or nil
    local forceDe = (dispOverride == "de")

    local resaleVal, resaleSrc = getResaleUnitValue(ctx, r)
    local deEval = ((includeDisenchant or forceDe) and not st.isMilestone and dispOverride ~= "keep" and dispOverride ~= "ah")
      and getDeEval(ctx, r, forceDe)
      or nil
    local rawVendorPerItem = (resTuple and resTuple[C.RES_SELL]) and math_max(0, resTuple[C.RES_SELL]) or 0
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
          notes[#notes + 1] = string_format(
            "Craft all %dx up front (%dx for skill + %dx for later steps - 0g waste)",
            totalToCraft, totalProduced, extra
          )
        else
          notes[#notes + 1] = string_format("All %dx reused in later steps (0g waste)", totalProduced)
        end
      else
        notes[#notes + 1] = string_format("%dx reused downstream, %dx vendored", consumedUnits, surplusUnits)
      end
    end
    if deInfo and surplusUnits > 0 and FormatCopperPlain then
      if activeResaleKind == "de" then
        if deRisk == "safe" then
          notes[#notes + 1] = string_format(
            "Disenchant (%s iLvl %d): %s -1s floor (EV %s) vs %s vend",
            deInfo.category, deInfo.itemLevel,
            FormatCopperPlain(deInfo.riskAdjustedTotal),
            FormatCopperPlain(deInfo.expectedTotal),
            FormatCopperPlain(deInfo.vendorTotal)
          )
        elseif deRisk == "unlucky" then
          notes[#notes + 1] = string_format(
            "Disenchant (%s iLvl %d): %s (-10%% unlucky, EV %s) vs %s vend",
            deInfo.category, deInfo.itemLevel,
            FormatCopperPlain(deInfo.riskAdjustedTotal),
            FormatCopperPlain(deInfo.expectedTotal),
            FormatCopperPlain(deInfo.vendorTotal)
          )
        else
          notes[#notes + 1] = string_format(
            "Disenchant (%s iLvl %d): ~%s/ea (%s) vs %s vend",
            deInfo.category, deInfo.itemLevel,
            FormatCopperPlain(deInfo.evPerItem),
            FormatCopperPlain(deInfo.expectedTotal),
            FormatCopperPlain(deInfo.vendorTotal)
          )
        end
      elseif deInfo.skipReason == "small_batch_risk" then
        notes[#notes + 1] = string_format(
          "Keep vendor (%s): -1s DE floor %s < vendor on %dx",
          FormatCopperPlain(deInfo.vendorTotal),
          FormatCopperPlain(deInfo.riskAdjustedTotal),
          surplusUnits
        )
      end
    end
    if ctx.profession == "enchanting" and not r[C.R_RESULT] then
      notes[#notes + 1] = "Overwrite on own bracer/boots/cloak (0g sell-back)"
    end
    if r[C.R_SOURCE] ~= "trainer" then
      notes[#notes + 1] = r[C.R_NOTE]
        or (r[C.R_SOURCE] == "vendor_pattern"
          and ("Vendor pattern: " .. (r[C.R_PATNAME] or r[C.R_NAME]))
          or ("AH pattern: " .. (r[C.R_PATNAME] or r[C.R_NAME])))
    end
    if r[C.R_STATIONS] and #r[C.R_STATIONS] > 0 then
      notes[#notes + 1] = "Requires " .. table_concat(r[C.R_STATIONS], ", ")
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
      recipeId = r[C.R_ID],
      recipeName = r[C.R_NAME],
      recipeMinSkill = r[C.R_MIN],
      yellowSkill = r[C.R_YELLOW],
      greySkill = r[C.R_GREY],
      outputQuantity = outQty,
      extraCrafted = prodInfo and prodInfo.extraCraftedDownstream or 0,
      castTimeMs = castMs,
      craftTimeMs = stepCastMs,
      resultItemId = resId,
      resultName = resTuple and resTuple[C.RES_NAME] or nil,
      resultSellPrice = vendorPerItem,
      resultNonStackable = resNonStack,
      resultIsBag = resIsBag,
      surplusUnits = surplusUnits,
      consumedUnits = consumedUnits,
      dispositionOverride = dispOverride,
      canAutoVendor = canAutoVendor,
      sourceType = r[C.R_SOURCE],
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

  return steps, ahShoppingList, vendorShoppingList, {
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
  }
end

local function screenPatternsAndSolve(ctx, trainerRecipes, patternRecipes, admittedPatterns, fallbackPool, fallbackBySkill)
  local baseAdmitted = {}
  local baseCount = 0
  for rId in pairs(admittedPatterns) do
    baseAdmitted[rId] = true
    baseCount = baseCount + 1
  end
  local baseline = solveConverged(ctx, trainerRecipes, baseAdmitted, fallbackPool, fallbackBySkill)
  local currentSkillCost = {}
  for s, c in pairs(baseline.skillCost) do currentSkillCost[s] = c end
  local activePool = {}
  local seenActive = {}
  for i = 1, #trainerRecipes do
    activePool[#activePool + 1] = trainerRecipes[i]
    seenActive[trainerRecipes[i][C.R_ID]] = true
  end
  local addedAny = false
  for rId in pairs(admittedPatterns) do
    local r = ctx.recipeById[rId]
    if r and not seenActive[rId] then
      activePool[#activePool + 1] = r
      seenActive[rId] = true
      addedAny = true
    end
  end
  for s = ctx.fromSkill, ctx.toSkill - 1 do
    local r = baseline.chosenBySkill[s]
    if r and r[C.R_SOURCE] ~= "trainer" and not admittedPatterns[r[C.R_ID]] then
      admittedPatterns[r[C.R_ID]] = true
      addedAny = true
      if not seenActive[r[C.R_ID]] then
        activePool[#activePool + 1] = r
        seenActive[r[C.R_ID]] = true
      end
    end
  end

  local fromSkill = ctx.fromSkill
  local toSkill = ctx.toSkill
  local mandatoryBySkill = ctx.mandatoryBySkill
  local otRank = ctx.workingOvertimeRank
  local minAllowedProb = ctx.minAllowedProb
  local rngRisk = ctx.rngRisk
  local effGph = ctx.effectiveTimeGph
  local baseEstQty = baseline.estPurchaseQty

  -- Memoize pattern craftGrossCost per (recipeId, skillBucket, patternGen)
  local patGrossMemo = {}
  local patDirectMemo = {}
  local patMemoGen = 0

  local function cachedPatGross(p, s)
    local rid = p[C.R_ID]
    local key = (ctx.recipeHasInterMat[rid] and (rid * 8 + skillBucket(s)) or (rid * 8 + 7)) * 32 + patMemoGen
    local hit = patGrossMemo[key]
    if hit ~= nil then
      if hit == NIL_SENTINEL then return nil end
      return hit
    end
    local val = craftGrossCost(ctx, p, s, baseEstQty, admittedPatterns, effGph, patDirectMemo)
    patGrossMemo[key] = (val ~= nil) and val or NIL_SENTINEL
    return val
  end

  local function evaluatePatternSavings(p, recordUpdates)
    local totalSavings = 0
    local updates = recordUpdates and {} or nil
    local lo = math_max(fromSkill, p[C.R_MIN])
    local hi = math_min(toSkill, p[C.R_GREY])
    local outQty = safeOutQty(p)
    local estBatchUnits = math_max(1, math_min(20, hi - lo)) * outQty
    local resaleVal = getDpResalePerUnit(ctx, p, estBatchUnits)
    local timePenalty = getTimePenaltyPerCraft(p, effGph)

    for s = lo, hi - 1 do
      if not mandatoryBySkill[s] then
        if Solver.SkillUpProbability(p, s, otRank) >= minAllowedProb then
          local baseCost = currentSkillCost[s]
          if baseCost ~= nil then
            local exp = Solver.RiskAdjustedCraftsAtSkill(p, s, otRank, rngRisk)
            local gross = cachedPatGross(p, s)
            if gross then
              local pSkillCost = (gross - resaleVal * outQty + timePenalty) * exp
              if pSkillCost < baseCost then
                totalSavings = totalSavings + (baseCost - pSkillCost)
                if updates then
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
    if not admittedPatterns[p[C.R_ID]] and p[C.R_GREY] > fromSkill and p[C.R_MIN] < toSkill then
      local pCost = getPatternAcquisitionCost(ctx, p)
      if pCost then
        local grossSavings = evaluatePatternSavings(p, false)
        if grossSavings > pCost then
          candidates[#candidates + 1] = { recipe = p, netSavings = grossSavings - pCost }
        end
      end
    end
  end

  table_sort(candidates, cmpPatternCandidate)

  local maxChecks = math_min(12, #candidates)
  for idx = 1, maxChecks do
    local p = candidates[idx].recipe
    local pCost = getPatternAcquisitionCost(ctx, p)
    if pCost then
      local marginalSavings, updates = evaluatePatternSavings(p, true)
      if marginalSavings > pCost then
        admittedPatterns[p[C.R_ID]] = true
        addedAny = true
        patMemoGen = patMemoGen + 1
        if not seenActive[p[C.R_ID]] then
          activePool[#activePool + 1] = p
          seenActive[p[C.R_ID]] = true
        end
        for u = 1, #updates do
          currentSkillCost[updates[u][1]] = updates[u][2]
        end
      end
    end
  end

  if not addedAny and baseCount == 0 then
    return activePool, baseline
  end
  return activePool, solveConverged(ctx, activePool, admittedPatterns, fallbackPool, fallbackBySkill)
end

--- Main optimizer entrypoint (Engine v2 Viterbi DP).
function Solver.OptimizeRoute(priceLookup, priceSourceKind, options, ownedCounts)
  if type(options) ~= "table" then
    options = {}
  end
  if type(priceLookup) ~= "function" then
    priceLookup = function() return nil end
  end

  local UnitCostForQuantity = ns.Pricing and ns.Pricing.UnitCostForQuantity
    or function(curve) return curveMinPrice(curve) end
  local Items = ns.Items or {}

  local profession = (type(options.profession) == "string" and options.profession ~= "") and options.profession or "tailoring"
  local rawFrom = isFinite(options.fromSkill) and math_floor(options.fromSkill) or 1
  local rawTo = isFinite(options.toSkill) and math_floor(options.toSkill) or 300
  local isAlreadyComplete = (rawFrom >= rawTo) or (rawFrom >= 300)
  local fromSkill = isAlreadyComplete and clamp(rawFrom, 1, 300) or math_max(1, math_min(299, rawFrom))
  local toSkill = isAlreadyComplete and clamp(rawTo, 1, 300) or math_max(fromSkill + 1, math_min(300, rawTo))

  local faction = options.faction or "alliance"
  local workingOvertimeRank = isFinite(options.workingOvertimeRank) and clamp(round(options.workingOvertimeRank), 0, 5) or 5
  local vendorDiscountPct = isFinite(options.vendorDiscountPct) and options.vendorDiscountPct or 0
  local trainerOnly = options.trainerOnly ~= false
  local greenTolerance = options.greenTolerance or "full"
  local rngRisk = options.rngRisk or "expected"
  local includeAhResale = options.includeAhResale == true
  local tvRaw = options.timeValueGoldPerHour or 0
  local timeValueGoldPerHour = (tvRaw == 30 or tvRaw == 60 or tvRaw == 120) and tvRaw or 0

  local hasGoldSpeed = isFinite(options.goldSpeed)
  local goldSpeed = hasGoldSpeed and clamp(round(options.goldSpeed), 0, 100) or nil
  local effectiveTimeGph = hasGoldSpeed and goldSpeedToGph(options.goldSpeed) or timeValueGoldPerHour
  local afkWeight = isFinite(options.afkWeight) and clamp(round(options.afkWeight), 0, 100) or 0
  local maxRecipesOpt = (isFinite(options.maxRecipes) and options.maxRecipes >= 1) and math_floor(options.maxRecipes) or nil

  local includeVendorSellBack = options.includeVendorSellBack ~= false
  local includeDisenchant = options.includeDisenchant == true
  local deRisk = (options.deRisk == "safe" or options.deRisk == "unlucky") and options.deRisk or "expected"
  local deZ = (deRisk == "safe") and 1 or 0
  local extraMatBufferPct = (isFinite(options.extraMatBufferPct) and options.extraMatBufferPct > 0)
    and clamp(round(options.extraMatBufferPct), 0, 50) or 0
  local riskZ = RNG_RISK_Z[rngRisk] or 0
  local minAllowedProb = GREEN_MIN_PROB[greenTolerance] or 0.01
  local useBags = options.useBags == true
  local bagAware = options.bagAware == true and useBags
  local itemDispositions = type(options.itemDispositions) == "table" and options.itemDispositions or {}
  local excludedItems = type(options.excludedItems) == "table" and options.excludedItems or {}
  ownedCounts = type(ownedCounts) == "table" and ownedCounts or {}

  local ctx = {
    priceLookup = priceLookup,
    priceSourceKind = priceSourceKind,
    UnitCostForQuantity = UnitCostForQuantity,
    Items = Items,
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
    goldSpeed = goldSpeed,
    effectiveTimeGph = effectiveTimeGph,
    afkWeight = afkWeight,
    maxRecipesOpt = maxRecipesOpt,
    includeVendorSellBack = includeVendorSellBack,
    includeDisenchant = includeDisenchant,
    deRisk = deRisk,
    deZ = deZ,
    extraMatBufferPct = extraMatBufferPct,
    riskZ = riskZ,
    minAllowedProb = minAllowedProb,
    useBags = useBags,
    bagAware = bagAware,
    itemDispositions = itemDispositions,
    excludedItems = excludedItems,
    ownedCounts = ownedCounts,
    deEvalMemo = {},
    nonStackMemo = {},
    resaleValMemo = {},
    resaleSrcMemo = {},
    dpResaleStaticMemo = {},
    patCostMemo = {},
    patSrcMemo = {},
    otMult = 1 + workingOvertimeRank * 0.04,
    dpPrev = {},
    dpCurr = {},
    dpCap = 0,
    backBuf = {},
    rowBase = {},
    ncBuf = {},
    timePerCraft = {},
    fricPerCraft = {},
    top1Idx = {},
    top1Cost = {},
    top2Idx = {},
    top2Cost = {},
  }

  if isAlreadyComplete then
    return buildCompletedEmptyResult(ctx)
  end

  local rawRecipes = (ns.RecipesByProfession and ns.RecipesByProfession[profession]) or {}

  -- Filter recipes by faction & exclude long cooldowns (>= 1h)
  local profRecipes = {}
  local recipeById = {}
  for i = 1, #rawRecipes do
    local r = rawRecipes[i]
    local rf = r[C.R_FACTION]
    local cd = r[C.R_COOLDOWN]
    if (not rf or faction == "neutral" or rf == faction) and (not cd or cd < 3600000) then
      profRecipes[#profRecipes + 1] = r
      recipeById[r[C.R_ID]] = r
    end
  end

  -- Identify intermediate items (outputs consumed by another recipe in this profession)
  local usedAsMaterial = {}
  for i = 1, #profRecipes do
    local mats = profRecipes[i][C.R_MATS]
    for j = 1, #mats do
      usedAsMaterial[mats[j][1]] = true
    end
  end

  -- Map itemId -> best trainer/accessible producer recipe (lowest minSkill)
  local producerByItem = {}
  for i = 1, #profRecipes do
    local r = profRecipes[i]
    local res = r[C.R_RESULT]
    if res and usedAsMaterial[res[C.RES_ID]] and r[C.R_SOURCE] ~= "bop_or_rep" then
      local outId = res[C.RES_ID]
      local existing = producerByItem[outId]
      if
        not existing
        or (r[C.R_SOURCE] == "trainer" and existing[C.R_SOURCE] ~= "trainer")
        or (r[C.R_SOURCE] == existing[C.R_SOURCE] and r[C.R_MIN] < existing[C.R_MIN])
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
      if r and r[C.R_SOURCE] ~= "bop_or_rep" then
        local segFrom = isFinite(seg.fromSkill) and math_floor(seg.fromSkill) or fromSkill
        local segTo = isFinite(seg.toSkill) and math_floor(seg.toSkill) or fromSkill
        local lo = math_max(fromSkill, segFrom)
        local hi = math_min(toSkill, segTo)
        if hi > lo then
          normalizedPins[#normalizedPins + 1] = { fromSkill = lo, toSkill = hi, recipeId = r[C.R_ID] }
          pinnedRecipes[r[C.R_ID]] = true
          for s = lo, hi - 1 do
            if not mandatoryBySkill[s] and r[C.R_MIN] <= s and s < r[C.R_GREY] then
              pinAtSkill[s] = r
            end
          end
        end
      end
    end
  end

  -- Precompute which recipes use any craftable intermediate material (lets buildCostMatrix skip per-bucket cost evals)
  local recipeHasInterMat = {}
  for i = 1, #profRecipes do
    local r = profRecipes[i]
    local mats = r[C.R_MATS]
    for j = 1, #mats do
      if producerByItem[mats[j][1]] then
        recipeHasInterMat[r[C.R_ID]] = true
        break
      end
    end
  end

  ctx.profRecipes = profRecipes
  ctx.recipeById = recipeById
  ctx.usedAsMaterial = usedAsMaterial
  ctx.producerByItem = producerByItem
  ctx.recipeHasInterMat = recipeHasInterMat
  ctx.mandatoryBySkill = mandatoryBySkill
  ctx.rodMilestoneIds = rodMilestoneIds
  ctx.pinAtSkill = pinAtSkill
  ctx.pinnedRecipes = pinnedRecipes

  local warnings = {}

  -- Partition trainer recipes & pattern recipes
  local trainerRecipes = {}
  local patternRecipes = {}
  local unlimitedVendorPatterns = {}
  for i = 1, #profRecipes do
    local r = profRecipes[i]
    local src = r[C.R_SOURCE]
    if src == "trainer" then
      trainerRecipes[#trainerRecipes + 1] = r
    elseif src == "vendor_pattern" or src == "drop_pattern" then
      local pCost = getPatternAcquisitionCost(ctx, r)
      if pCost then
        patternRecipes[#patternRecipes + 1] = r
        if src == "vendor_pattern" and not r[C.R_PATLIM] then
          unlimitedVendorPatterns[#unlimitedVendorPatterns + 1] = r
        end
      end
    end
  end

  local fallbackPool = {}
  for i = 1, #unlimitedVendorPatterns do fallbackPool[#fallbackPool + 1] = unlimitedVendorPatterns[i] end
  for i = 1, #patternRecipes do fallbackPool[#fallbackPool + 1] = patternRecipes[i] end
  local fallbackBySkill = buildSkillBuckets(ctx, fallbackPool)

  local admittedPatterns = {}
  for rId in pairs(pinnedRecipes) do
    local r = recipeById[rId]
    if r and r[C.R_SOURCE] ~= "trainer" then
      admittedPatterns[rId] = true
    end
  end

  local finalPass
  local finalEligiblePool = {}

  if trainerOnly then
    local seenPool = {}
    for i = 1, #trainerRecipes do
      finalEligiblePool[#finalEligiblePool + 1] = trainerRecipes[i]
      seenPool[trainerRecipes[i][C.R_ID]] = true
    end
    for rId in pairs(admittedPatterns) do
      local r = recipeById[rId]
      if r and not seenPool[rId] then
        finalEligiblePool[#finalEligiblePool + 1] = r
        seenPool[rId] = true
      end
    end
    finalPass = solveConverged(ctx, finalEligiblePool, admittedPatterns, fallbackPool, fallbackBySkill)
    local usedGapPattern = false
    for s = fromSkill, toSkill - 1 do
      local r = finalPass.chosenBySkill[s]
      if r and r[C.R_SOURCE] ~= "trainer" and not pinnedRecipes[r[C.R_ID]] then
        admittedPatterns[r[C.R_ID]] = true
        usedGapPattern = true
      end
    end
    if usedGapPattern then
      warnings[#warnings + 1] =
        "No trainer recipe exists for part of this range - cheapest vendor/AH pattern added automatically."
    end
  else
    finalEligiblePool, finalPass = screenPatternsAndSolve(
      ctx,
      trainerRecipes,
      patternRecipes,
      admittedPatterns,
      fallbackPool,
      fallbackBySkill
    )
  end

  if finalPass.clampedMaxRecipes ~= nil then
    warnings[#warnings + 1] = string_format(
      "Minimum possible recipes for this skill range is %d - segment cap adjusted automatically.",
      finalPass.clampedMaxRecipes
    )
  end

  local merged, rngSkillPoints, totalVarianceSum = mergeChosenSteps(ctx, finalPass.chosenBySkill)
  local steps, ahShoppingList, vendorShoppingList, totals = reconcileRouteAndSteps(ctx, merged, finalPass, admittedPatterns)
  totals.routeSigmaCrafts = round1(math_sqrt(totalVarianceSum))
  totals.rngSkillPoints = rngSkillPoints

  local routeBounds = buildRouteBoundsAndStyles(ctx, finalPass, admittedPatterns, totals.netCost, totals.estimatedCraftTimeMs)
  attachStepAlternatives(ctx, steps, finalEligiblePool, finalPass, admittedPatterns)

  if priceSourceKind == "blizzard" or priceSourceKind == "scan" then
    local thinParts = {}
    for i = 1, #ahShoppingList do
      local x = ahShoppingList[i]
      if x.ahVolume and x.ahVolume > 0 and x.toBuy > x.ahVolume and #thinParts < 3 then
        thinParts[#thinParts + 1] = string_format("%s (need %d, %d listed)", x.name, x.toBuy, x.ahVolume)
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
    totals = totals,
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
  local opts = (type(result) == "table" and type(result.options) == "table") and result.options or {}
  local totals = (type(result) == "table" and type(result.totals) == "table") and result.totals or {}
  local routeFrom = isFinite(opts.fromSkill) and opts.fromSkill or 1
  local routeTo = isFinite(opts.toSkill) and opts.toSkill or 300

  if type(result) ~= "table" or type(result.steps) ~= "table" or #result.steps == 0 then
    return {
      phases = {},
      peakWalletCopper = 0,
      allAtOnceCopper = 0,
      reachableSkill = routeTo,
    }
  end

  ownedCounts = type(ownedCounts) == "table" and ownedCounts or {}
  local useBags = opts.useBags == true
  local rawBudget = tonumber(budgetCopper)
  local budget = isFinite(rawBudget) and rawBudget or 0
  local rawSlots = tonumber(freeBagSlots)
  local safeBagCap = math_max(6, math_min(28, (isFinite(rawSlots) and rawSlots or 24) - 4))
  local Items = ns.Items or {}
  local vendorDiscountPct = isFinite(opts.vendorDiscountPct) and opts.vendorDiscountPct or 0
  local faction = opts.faction or "alliance"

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
  local routeRecipeIds = {}
  for i = 1, #result.steps do
    local st = result.steps[i]
    if st.recipeId then
      routeRecipeIds[st.recipeId] = true
    end
    local mats = st.materials or {}
    for j = 1, #mats do
      allConsumedIds[mats[j].itemId] = true
    end
  end

  local allAtOnceGross = (totals.grossAhCost or 0) + (totals.vendorSuppliesCost or 0) + (totals.patternCost or 0)
  local allAtOnce = useBags and math_max(0, allAtOnceGross - (totals.bagSavings or 0)) or allAtOnceGross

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
    return {
      phases = {
        {
          index = 1,
          label = string_format("All (%d->%d)", routeFrom, routeTo),
          fromSkill = routeFrom,
          toSkill = routeTo,
          steps = result.steps,
          ahShoppingList = result.ahShoppingList or {},
          vendorShoppingList = result.vendorShoppingList or {},
          spendCopper = allAtOnce,
          sellBackCopper = sellBackTotal,
          netCopper = allAtOnce - sellBackTotal,
          peakBagSlots = 0,
          sellableOutputs = sellable,
          fitsBudget = true,
          cumulativeMinWallet = allAtOnce,
        },
      },
      peakWalletCopper = allAtOnce,
      allAtOnceCopper = allAtOnce,
      reachableSkill = routeTo,
    }
  end

  -- Helper to expand crafted intermediate materials for a step into raw buyable mats
  -- Filtered by faction, cooldown (<1h), and trainer/route-admitted patterns
  local prof = opts.profession or "tailoring"
  local profRecipes = ns.RecipesByProfession and ns.RecipesByProfession[prof] or {}
  local producerByItem = {}
  local recipeById = {}
  for i = 1, #profRecipes do
    local r = profRecipes[i]
    local rf = r[C.R_FACTION]
    local cd = r[C.R_COOLDOWN]
    if (not rf or faction == "neutral" or rf == faction) and (not cd or cd < 3600000) then
      recipeById[r[C.R_ID]] = r
      local res = r[C.R_RESULT]
      if res and (r[C.R_SOURCE] == "trainer" or routeRecipeIds[r[C.R_ID]] or (r[C.R_PATID] and shopIsPattern[r[C.R_PATID]])) then
        local outId = res[C.RES_ID]
        local ex = producerByItem[outId]
        if
          not ex
          or (r[C.R_SOURCE] == "trainer" and ex[C.R_SOURCE] ~= "trainer")
          or (r[C.R_SOURCE] == ex[C.R_SOURCE] and r[C.R_MIN] < ex[C.R_MIN])
        then
          producerByItem[outId] = r
        end
      end
    end
  end

  local function rawMatsForStep(st, availableInter)
    local rawAh = {}
    local rawVendor = {}
    local stepSkill = st.fromSkill or routeFrom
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
        if prod and prod[C.R_MIN] <= stepSkill and prod[C.R_MATS] and #prod[C.R_MATS] > 0 then
          local nextV = copySetWith(visited, itemId)
          local subCrafts = math_ceil(qty / safeOutQty(prod))
          for j = 1, #prod[C.R_MATS] do
            local sm = prod[C.R_MATS][j]
            addRaw(sm[1], sm[3], subCrafts * sm[2], nextV)
          end
          return
        end
      end
      local src = shopSource[itemId]
      if not src then
        local it = Items[itemId]
        src = (it and it[C.I_VENDOR] and it[C.I_VENDOR] > 0) and "vendor" or "ah"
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
    if r and r[C.R_SOURCE] ~= "trainer" and r[C.R_PATID] and (st.patternCost or 0) > 0 then
      local patId = r[C.R_PATID]
      local pSrc = shopSource[patId] or "ah"
      local bucket = (pSrc == "vendor") and rawVendor or rawAh
      if not bucket[patId] then
        bucket[patId] = { qty = 1, name = shopName[patId] or r[C.R_PATNAME] or ("Pattern: " .. st.recipeName), isPattern = true }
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
          local span = math_max(0, s.toSkill - s.fromSkill)
          local doneCrafts = 0
          for b = 1, nBatches do
            local take = (b == nBatches) and remCrafts or math_min(remCrafts, batchSize)
            local bFrom = math_min(s.toSkill, s.fromSkill + math_floor((span * doneCrafts) / s.crafts))
            doneCrafts = doneCrafts + take
            local bTo = (b == nBatches) and s.toSkill or math_min(s.toSkill, math_max(bFrom, s.fromSkill + math_floor((span * doneCrafts) / s.crafts)))
            pieces[#pieces + 1] = cloneStepSlice(s, bFrom, bTo, take, b, nBatches)
            remCrafts = remCrafts - take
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
  local reachableSkill = routeFrom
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

      -- Record ONLY actual crafts produced by this step (never add extraCrafted here:
      -- extraCrafted raw mats are billed to downstream consuming steps via rawMatsForStep).
      if st.resultItemId and allConsumedIds[st.resultItemId] then
        local produced = (st.crafts or 0) * (st.outputQuantity or 1)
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
        local uPrice = shopUnitPrice[itemId]
        if uPrice == nil then
          if src == "vendor" then
            uPrice = getVendorPrice(Items[itemId], vendorDiscountPct) or 0
          else
            local defCurve = ns.DefaultPrices and ns.DefaultPrices.prices and ns.DefaultPrices.prices[itemId]
            uPrice = (defCurve and ns.Pricing and ns.Pricing.UnitCostForQuantity(defCurve, rec.qty)) or 0
          end
        end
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
      table_sort(out, cmpShoppingItem)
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
      batchTag = string_format(" #%d", g.steps[1].batchIdx)
    end

    phases[#phases + 1] = {
      index = pIdx,
      label = string_format("P%d: %d-%d%s", pIdx, pFrom, pTo, batchTag),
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
    alerts[#alerts + 1] = string_format(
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
          qMissing[#qMissing + 1] = string_format("%dx %s", qi.count - have, qi.name)
        end
      end
      if #qMissing > 0 then
        alerts[#alerts + 1] = "Artisan quest mats: " .. table_concat(qMissing, ", ")
      end
    end
  end

  return alerts
end
