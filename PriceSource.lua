-- PriceSource.lua — Live AH price adapters (auxForever, aux, Auctionator, TSM),
-- Smart 2-Stage Profession-Only AH Scanner (WoW: Forever 1.60.1 / 12.0),
-- frame-sliced optional Full Replicate fallback, and legacy 1.15.x scanner.
local _, ns = ...

local PriceSource = {}
ns.PriceSource = PriceSource

local STAGE1_BATCH_SIZE = 75
local REPLICATE_ROWS_PER_FRAME = 3000
local EXTERNAL_FALLBACK_VOL = 100
local MAX_THROTTLE_RETRIES = 3

-- Recipe / Item / Result tuple indices (matches Solver.lua & Data Pack)
local R_MIN = 3
local R_GREY = 5
local R_MATS = 6
local R_RESULT = 8
local R_SOURCE = 9
local R_PATID = 10
local R_FACTION = 14
local R_COOLDOWN = 15

local I_NAME = 1
local I_VENDOR = 3
local I_BOP = 5

local RES_ID = 1
local RES_QUAL = 4
local RES_LIQUID = 5
local RES_ILVL = 6
local RES_DECLASS = 7

local UNCOMMON_DE_MATS = {
  { 15, { 10940, 10938 } },
  { 20, { 10940, 10939, 10978 } },
  { 25, { 10940, 10998, 10978 } },
  { 30, { 11083, 11082, 11084 } },
  { 35, { 11083, 11134, 11138 } },
  { 40, { 11137, 11135, 11139 } },
  { 45, { 11137, 11174, 11177 } },
  { 50, { 11176, 11175, 11178 } },
  { 55, { 11176, 16202, 14343 } },
  { 60, { 16204, 16203, 14344 } },
  { 999, { 16204, 16203, 14344 } },
}

local RARE_DE_SHARDS = {
  { 25, 10978 },
  { 30, 11084 },
  { 35, 11138 },
  { 40, 11139 },
  { 45, 11177 },
  { 50, 11178 },
  { 55, 14343 },
  { 999, 14344 },
}

local scanState = {
  active = false,
  mode = nil, -- "smart" | "full" | "targeted"
  stage = "idle", -- "idle" | "stage1" | "stage2" | "full" | "replicating_parse" | "targeted"
  api = nil, -- "modern" | "legacy"
  queue = nil,
  index = 0,
  total = 0,
  done = 0,
  scopeCount = 0,
  refinedCount = 0,
  batches = nil,
  batchIndex = 0,
  batchRetries = 0,
  waitingForResult = false,
  waitStart = 0,
  lastQueryAt = 0,
  throttledReady = true,
  stage1Browse = {},
  stage1Zero = {},
  listingsByItem = {},
  replicateIdx = 0,
  replicateTotal = 0,
  scannedCount = 0,
  lastProgressText = "",
  scopeMeta = nil,
}

local ahOpen = false
local scanFrame = nil

local function safeRegisterEvent(frame, eventName)
  if ns.SafeRegisterEvent then
    return ns.SafeRegisterEvent(frame, eventName)
  end
  if not frame or not frame.RegisterEvent or not eventName then
    return false
  end
  if C_EventUtils and C_EventUtils.IsEventValid and not C_EventUtils.IsEventValid(eventName) then
    return false
  end
  return pcall(frame.RegisterEvent, frame, eventName)
end

local function hasModernAH()
  return type(C_AuctionHouse) == "table"
    and (type(C_AuctionHouse.SearchForItemKeys) == "function"
      or type(C_AuctionHouse.ReplicateItems) == "function"
      or type(C_AuctionHouse.SendSearchQuery) == "function")
end

local function isThrottleReady()
  if not C_AuctionHouse or type(C_AuctionHouse.IsThrottledMessageSystemReady) ~= "function" then
    return true
  end
  local ok, ready = pcall(C_AuctionHouse.IsThrottledMessageSystemReady)
  return ok and ready == true
end

local function getRealmKey()
  local realm = (GetRealmName and GetRealmName()) or "Unknown"
  local faction = (UnitFactionGroup and UnitFactionGroup("player")) or "Alliance"
  return realm .. "-" .. faction
end
PriceSource.GetRealmKey = getRealmKey

local function getSavedScan()
  if not ForeverCraftDB or not ForeverCraftDB.scans then
    return nil
  end
  return ForeverCraftDB.scans[getRealmKey()]
end

local function buildPriceSorts()
  if Enum and Enum.AuctionHouseSortOrder then
    return { { sortOrder = Enum.AuctionHouseSortOrder.Price, reverseSort = false } }
  end
  return {}
end

local function makeItemKey(itemId)
  if C_AuctionHouse and type(C_AuctionHouse.MakeItemKey) == "function" then
    local ok, key = pcall(C_AuctionHouse.MakeItemKey, itemId)
    if ok and type(key) == "table" then
      return key
    end
  end
  return { itemID = itemId, itemLevel = 0, itemSuffix = 0, battlePetSpeciesID = 0 }
end

--- Safe lookup for Auctionator v1 API (returns price, timestamp or nil)
local function queryAuctionator(itemId, now)
  if not Auctionator or not Auctionator.API or not Auctionator.API.v1 then
    return nil, nil
  end
  local ok, price = pcall(Auctionator.API.v1.GetAuctionPriceByItemID, "ForeverCraft", itemId)
  if not ok or type(price) ~= "number" or price <= 0 then
    return nil, nil
  end
  local ts = nil
  if type(Auctionator.API.v1.GetAuctionAgeByItemID) == "function" then
    local okAge, ageDays = pcall(Auctionator.API.v1.GetAuctionAgeByItemID, "ForeverCraft", itemId)
    if okAge and type(ageDays) == "number" and ageDays >= 0 then
      ts = now - ageDays * 86400
    end
  end
  return price, ts
end

--- Safe lookup for TradeSkillMaster (TSM) API (returns price, timestamp or nil)
local function queryTSM(itemId)
  if not TSM_API or not TSM_API.GetCustomPriceValue then
    return nil, nil
  end
  local itemStr = "i:" .. tostring(itemId)
  local ok, price = pcall(TSM_API.GetCustomPriceValue, "dbminbuyout", itemStr)
  if ok and type(price) == "number" and price > 0 then
    return price, nil
  end
  ok, price = pcall(TSM_API.GetCustomPriceValue, "dbmarket", itemStr)
  if ok and type(price) == "number" and price > 0 then
    return price, nil
  end
  return nil, nil
end

--- Safe lookup for auxForever public API & legacy aux SavedVariables
local auxFactionKeyCache = nil
local function getAuxFactionKey()
  if auxFactionKeyCache then
    return auxFactionKeyCache
  end
  local realm = (GetRealmName and GetRealmName()) or ""
  local faction = (UnitFactionGroup and UnitFactionGroup("player")) or ""
  auxFactionKeyCache = realm .. "|" .. faction
  return auxFactionKeyCache
end

local function parseAuxHistoryValue(raw)
  if type(raw) == "number" and raw > 0 then
    return raw, nil
  end
  if type(raw) == "string" then
    -- aux stores "market_value#next_push#daily_min"
    local first = raw:match("^(%d+)")
    local n = first and tonumber(first)
    if n and n > 0 then
      return n, nil
    end
  end
  return nil, nil
end

local function queryAux(itemId, now)
  -- 0. Official auxForever public API (WoW: Forever 1.60.1+)
  local auxForever = _G.AuxForeverAPI
  if type(auxForever) == "table" then
    local price = nil
    if type(auxForever.GetLatestPrice) == "function" then
      local ok, v = pcall(auxForever.GetLatestPrice, itemId)
      if ok and type(v) == "number" and v > 0 then
        price = v
      end
    end
    if not price and type(auxForever.GetUsualPrice) == "function" then
      local ok, v = pcall(auxForever.GetUsualPrice, itemId)
      if ok and type(v) == "number" and v > 0 then
        price = v
      end
    end
    if price then
      local ts = nil
      if type(auxForever.GetPriceTimestamp) == "function" then
        local okTs, rawTs = pcall(auxForever.GetPriceTimestamp, itemId)
        if okTs and type(rawTs) == "number" and rawTs > 0 then
          ts = rawTs
        end
      elseif type(auxForever.GetLatestAge) == "function" then
        local okAge, ageSec = pcall(auxForever.GetLatestAge, itemId)
        if okAge and type(ageSec) == "number" and ageSec >= 0 then
          ts = now - ageSec
        end
      end
      return price, ts
    end
  end

  local key = tostring(itemId) .. ":0"

  -- 1. Check global aux SavedVariables table (aux-addon / auxForever)
  local auxGlobal = _G.aux
  if type(auxGlobal) == "table" then
    if type(auxGlobal.faction) == "table" then
      local fData = auxGlobal.faction[getAuxFactionKey()]
      if type(fData) == "table" and type(fData.history) == "table" then
        local v, ts = parseAuxHistoryValue(fData.history[key])
        if v then
          return v, ts
        end
      end
    end
    if type(auxGlobal.history) == "table" then
      local fn = auxGlobal.history.value or auxGlobal.history.market_value
      if type(fn) == "function" then
        local ok, v = pcall(fn, key)
        if ok and type(v) == "number" and v > 0 then
          return v, nil
        end
      end
    end
  end

  -- 2. Check aux_data SavedVariables (used by some Classic forks)
  local auxData = _G.aux_data
  if type(auxData) == "table" and type(auxData.faction) == "table" then
    local fData = auxData.faction[getAuxFactionKey()]
    if type(fData) == "table" and type(fData.history) == "table" then
      local v, ts = parseAuxHistoryValue(fData.history[key])
      if v then
        return v, ts
      end
    end
  end

  return nil, nil
end

function PriceSource.DetectExternalAddons()
  local found = {}
  if Auctionator and Auctionator.API and Auctionator.API.v1 then
    found[#found + 1] = "Auctionator"
  end
  if type(_G.AuxForeverAPI) == "table" then
    found[#found + 1] = "auxForever"
  elseif _G.aux or _G.aux_data then
    found[#found + 1] = "aux"
  end
  if TSM_API and TSM_API.GetCustomPriceValue then
    found[#found + 1] = "TSM"
  end
  return found
end

function PriceSource.FormatAge(timestamp)
  if not timestamp or timestamp <= 0 then
    return nil
  end
  local now = time and time() or 0
  local diff = math.max(0, now - timestamp)
  if diff < 60 then
    return "just now"
  elseif diff < 3600 then
    return math.floor(diff / 60) .. "m ago"
  elseif diff < 86400 * 2 then
    return math.floor(diff / 3600) .. "h ago"
  end
  return math.floor(diff / 86400) .. "d ago"
end

function PriceSource.GetScanProgress()
  local total = scanState.total or 0
  local done = scanState.done or 0
  local pct = 0
  if total > 0 then
    pct = math.max(0, math.min(100, math.floor((done / total) * 100 + 0.5)))
  elseif scanState.active and scanState.stage == "full" then
    pct = 15
  end
  return {
    scanning = scanState.active == true,
    stage = scanState.stage or "idle",
    stageLabel = scanState.lastProgressText or "",
    done = done,
    total = total,
    pct = pct,
    scopeCount = scanState.scopeCount or 0,
    refinedCount = scanState.refinedCount or 0,
  }
end

local function notifyProgress()
  if ns.OnScanProgress then
    ns.OnScanProgress(PriceSource.GetScanProgress())
  end
end

local function notifyUpdate()
  if ns.OnPricesUpdated then
    ns.OnPricesUpdated()
  end
end

--- Describe active primary price source for the UI status badge.
function PriceSource.GetStatusSummary()
  if scanState.active then
    return scanState.lastProgressText, "scanning"
  end

  local saved = getSavedScan()
  local now = time and time() or 0
  local hasFreshScan = saved and saved.updatedAt and (now - saved.updatedAt) < 86400 and saved.itemCount and saved.itemCount > 0

  if hasFreshScan then
    local age = PriceSource.FormatAge(saved.updatedAt)
    return string.format("Live AH (%s, %d items)", age or "now", saved.itemCount), "live"
  end

  local ext = PriceSource.DetectExternalAddons()
  if #ext > 0 then
    return "Live via " .. table.concat(ext, "/"), "live"
  end

  if saved and saved.updatedAt and saved.itemCount and saved.itemCount > 0 then
    local age = PriceSource.FormatAge(saved.updatedAt)
    return string.format("AH scan (%s)", age or "saved"), "stale"
  end

  return "Sample prices - Scan AH", "snapshot"
end

local function queryBestExternal(itemId, now, hasAuctionator, hasAux, hasTSM)
  local bestPrice, bestTs, bestSrc = nil, nil, nil
  local function consider(price, ts, src)
    if not price or price <= 0 then
      return
    end
    if not bestPrice then
      bestPrice, bestTs, bestSrc = price, ts, src
    elseif ts and (not bestTs or ts > bestTs) then
      bestPrice, bestTs, bestSrc = price, ts, src
    end
  end
  if hasAuctionator then
    local p, ts = queryAuctionator(itemId, now)
    consider(p, ts, "auctionator")
  end
  if hasAux then
    local p, ts = queryAux(itemId, now)
    consider(p, ts, "aux")
  end
  if hasTSM then
    local p, ts = queryTSM(itemId)
    consider(p, ts, "tsm")
  end
  return bestPrice, bestTs, bestSrc
end

--- Returns (lookupFn, sourceKind) for Solver.OptimizeRoute.
--- Compares timestamps so stale local scans never shadow fresher external addon prices,
--- and uses a sensible fallback volume on scalar external bridges so liquidity checks work.
function PriceSource.BuildPriceLookup()
  local saved = getSavedScan()
  local savedPrices = saved and saved.prices or nil
  local savedZero = saved and saved.zeroStock or nil
  local savedTs = saved and saved.updatedAt or 0
  local now = time and time() or 0
  local scanIsFresh = savedTs > 0 and (now - savedTs) < 86400

  local hasAuctionator = Auctionator and Auctionator.API and Auctionator.API.v1 ~= nil
  local hasAux = (type(_G.AuxForeverAPI) == "table" or _G.aux ~= nil or _G.aux_data ~= nil)
  local hasTSM = TSM_API and TSM_API.GetCustomPriceValue ~= nil
  local defaultPrices = (ns.DefaultPrices and ns.DefaultPrices.prices) or {}

  local CurveFromScalar = ns.Pricing.CurveFromScalar
  local cache = {}
  local NIL_MARK = false

  local sourceKind = scanIsFresh and "scan"
    or (hasAuctionator and "auctionator")
    or (hasAux and "aux")
    or (hasTSM and "tsm")
    or (ns.DefaultPrices and ns.DefaultPrices.source or "blizzard")

  local function lookup(itemId)
    local hit = cache[itemId]
    if hit ~= nil then
      return hit == NIL_MARK and nil or hit
    end

    local curve = nil
    local localCurve = savedPrices and savedPrices[itemId] or nil
    local localItemTs = (saved and saved.itemUpdatedAt and saved.itemUpdatedAt[itemId]) or savedTs
    local confirmedZero = scanIsFresh and savedZero and savedZero[itemId] == true

    local extPrice, extTs = queryBestExternal(itemId, now, hasAuctionator, hasAux, hasTSM)

    if localCurve and not confirmedZero then
      if extPrice and extTs and extTs > localItemTs then
        -- External addon has a strictly fresher timestamp than our local scan
        curve = CurveFromScalar(extPrice, EXTERNAL_FALLBACK_VOL)
      elseif scanIsFresh then
        curve = localCurve
      elseif extPrice then
        -- Local scan is stale (>= 24h) and external has no older timestamp
        if not extTs or extTs >= localItemTs then
          curve = CurveFromScalar(extPrice, EXTERNAL_FALLBACK_VOL)
        else
          curve = localCurve
        end
      else
        curve = localCurve
      end
    elseif not confirmedZero and extPrice then
      curve = CurveFromScalar(extPrice, EXTERNAL_FALLBACK_VOL)
    elseif not confirmedZero and defaultPrices[itemId] then
      curve = defaultPrices[itemId]
    end

    cache[itemId] = curve or NIL_MARK
    return curve
  end

  return lookup, sourceKind
end

function PriceSource.IsAuctionHouseOpen()
  return ahOpen
end

function PriceSource.IsScanning()
  return scanState.active
end

local function appendDeMatIds(ilvl, quality, targetSet)
  if not ilvl or ilvl <= 0 or not quality or quality < 2 then
    return
  end
  if quality == 2 then
    for i = 1, #UNCOMMON_DE_MATS do
      local row = UNCOMMON_DE_MATS[i]
      if ilvl <= row[1] then
        local ids = row[2]
        for j = 1, #ids do
          targetSet[ids[j]] = true
        end
        return
      end
    end
  elseif quality == 3 then
    for i = 1, #RARE_DE_SHARDS do
      local row = RARE_DE_SHARDS[i]
      if ilvl <= row[1] then
        targetSet[row[2]] = true
        if row[1] > 55 then
          targetSet[20725] = true
        end
        return
      end
    end
  else
    targetSet[ilvl <= 55 and 14344 or 20725] = true
  end
end

local function normalizeScanOpts(opts)
  local savedOpts = (ForeverCraftCharDB and ForeverCraftCharDB.options) or {}
  local tbl = (type(opts) == "table") and opts or {}
  local prof = (type(opts) == "string" and opts) or tbl.profession or savedOpts.profession or "tailoring"
  local fromSkill = math.max(1, math.min(299, math.floor(tbl.fromSkill or savedOpts.fromSkill or 1)))
  local toSkill = math.max(fromSkill + 1, math.min(300, math.floor(tbl.toSkill or savedOpts.toSkill or 300)))
  local faction = tbl.faction or (ns.PlayerSync and ns.PlayerSync.GetPlayerFaction and ns.PlayerSync.GetPlayerFaction()) or "alliance"
  local trainerOnly
  if tbl.trainerOnly ~= nil then
    trainerOnly = (tbl.trainerOnly == true)
  else
    trainerOnly = (savedOpts.trainerOnly ~= false)
  end
  local includeAhResale
  if tbl.includeAhResale ~= nil then
    includeAhResale = (tbl.includeAhResale == true)
  else
    includeAhResale = (savedOpts.includeAhResale == true)
  end
  local includeDisenchant
  if tbl.includeDisenchant ~= nil then
    includeDisenchant = (tbl.includeDisenchant == true)
  else
    includeDisenchant = (savedOpts.includeDisenchant == true)
  end
  return {
    profession = prof,
    fromSkill = fromSkill,
    toSkill = toSkill,
    faction = faction,
    trainerOnly = trainerOnly,
    includeAhResale = includeAhResale,
    includeDisenchant = includeDisenchant,
  }
end

local function isRecipeAlreadyLearned(recipeId)
  if C_TradeSkillUI and type(C_TradeSkillUI.GetRecipeInfo) == "function" then
    local ok, info = pcall(C_TradeSkillUI.GetRecipeInfo, recipeId)
    if ok and type(info) == "table" and info.learned == true then
      return true
    end
  end
  return false
end

--- Dynamically compute exact bracket AH item scope for a profession + options.
function PriceSource.GetScanScopeSummary(opts)
  local cfg = normalizeScanOpts(opts)
  local recipes = (ns.RecipesByProfession and ns.RecipesByProfession[cfg.profession]) or {}
  local Items = ns.Items or {}

  local scopeSet = {}
  local skippedVendorSet = {}
  local skippedBopSet = {}
  local skippedFaction = 0

  for i = 1, #recipes do
    local r = recipes[i]
    local cd = r[R_COOLDOWN]
    local inSkillBracket = (r[R_MIN] <= cfg.toSkill) and (r[R_GREY] > cfg.fromSkill)
    if inSkillBracket and (not cd or cd < 3600000) then
      local rf = r[R_FACTION]
      if rf and cfg.faction ~= "neutral" and rf ~= cfg.faction then
        skippedFaction = skippedFaction + 1
      else
        local isTrainer = (r[R_SOURCE] == "trainer")
        local allowedSource = (not cfg.trainerOnly) or isTrainer or isRecipeAlreadyLearned(r[1])
        if allowedSource then
          local mats = r[R_MATS]
          if mats then
            for j = 1, #mats do
              local matId = mats[j][1]
              local it = Items[matId]
              if it and it[I_VENDOR] and it[I_VENDOR] > 0 then
                skippedVendorSet[matId] = true
              elseif it and it[I_BOP] == true then
                skippedBopSet[matId] = true
              else
                scopeSet[matId] = true
              end
            end
          end

          if not cfg.trainerOnly and not isTrainer and r[R_PATID] then
            local patId = r[R_PATID]
            local patIt = Items[patId]
            if patIt and patIt[I_VENDOR] and patIt[I_VENDOR] > 0 then
              skippedVendorSet[patId] = true
            elseif patIt and patIt[I_BOP] == true then
              skippedBopSet[patId] = true
            else
              scopeSet[patId] = true
            end
          end

          local res = r[R_RESULT]
          if res then
            local resId = res[RES_ID]
            local resIt = Items[resId]
            local resBop = resIt and resIt[I_BOP] == true or false
            if cfg.includeAhResale and res[RES_LIQUID] == true and not resBop then
              scopeSet[resId] = true
            end
            if cfg.includeDisenchant and not resBop and res[RES_DECLASS] and res[RES_ILVL] and (res[RES_QUAL] or 1) >= 2 then
              appendDeMatIds(res[RES_ILVL], res[RES_QUAL], scopeSet)
            end
          end
        end
      end
    end
  end

  local itemIds = {}
  for id in pairs(scopeSet) do
    itemIds[#itemIds + 1] = id
  end
  table.sort(itemIds)

  local skippedVendor = 0
  for _ in pairs(skippedVendorSet) do skippedVendor = skippedVendor + 1 end
  local skippedBop = 0
  for _ in pairs(skippedBopSet) do skippedBop = skippedBop + 1 end

  local batches = math.ceil(#itemIds / STAGE1_BATCH_SIZE)
  local estStage2 = #itemIds > 0 and math.min(12, math.max(1, math.floor(#itemIds / 8))) or 0
  local estimatedSec = #itemIds > 0 and math.max(1, math.ceil(batches * 0.65 + estStage2 * 0.35)) or 0

  return {
    totalItems = #itemIds,
    itemIds = itemIds,
    professionSlug = cfg.profession,
    fromSkill = cfg.fromSkill,
    toSkill = cfg.toSkill,
    estimatedSec = estimatedSec,
    skippedVendor = skippedVendor,
    skippedBop = skippedBop,
    skippedFaction = skippedFaction,
  }
end

local function recordListing(itemId, unitPrice, quantity)
  if not itemId or not unitPrice or unitPrice <= 0 or not quantity or quantity <= 0 then
    return false
  end
  local list = scanState.listingsByItem[itemId]
  if not list then
    list = {}
    scanState.listingsByItem[itemId] = list
  end
  list[#list + 1] = {
    unitPrice = unitPrice,
    quantity = quantity,
  }
  return true
end

local function ensureScanRecord()
  if not ForeverCraftDB then
    return nil
  end
  ForeverCraftDB.scans = ForeverCraftDB.scans or {}
  local key = getRealmKey()
  local record = ForeverCraftDB.scans[key]
  if not record then
    record = { prices = {}, zeroStock = {}, itemUpdatedAt = {}, updatedAt = 0, itemCount = 0 }
    ForeverCraftDB.scans[key] = record
  end
  record.prices = record.prices or {}
  record.zeroStock = record.zeroStock or {}
  record.itemUpdatedAt = record.itemUpdatedAt or {}
  return record
end

local function recountSavedItems(record)
  local count = 0
  for _ in pairs(record.prices) do
    count = count + 1
  end
  record.itemCount = count
  return count
end

local function commitStage1Results()
  local record = ensureScanRecord()
  if not record then
    return 0
  end
  local now = time and time() or 0
  local updated = 0
  for itemId, info in pairs(scanState.stage1Browse) do
    if info.minPrice and info.minPrice > 0 and info.totalQuantity and info.totalQuantity > 0 then
      local curve = ns.Pricing.CurveFromScalar(info.minPrice, info.totalQuantity)
      if curve then
        record.prices[itemId] = curve
        record.zeroStock[itemId] = nil
        record.itemUpdatedAt[itemId] = now
        updated = updated + 1
      end
    end
  end
  for itemId in pairs(scanState.stage1Zero) do
    record.prices[itemId] = nil
    record.zeroStock[itemId] = true
    record.itemUpdatedAt[itemId] = now
  end
  recountSavedItems(record)
  record.stage = 1
  if updated > 0 or next(scanState.stage1Zero) ~= nil then
    record.updatedAt = now
  end
  return updated
end

local function commitScannedListings(stageTag)
  local record = ensureScanRecord()
  if not record then
    return 0
  end
  local now = time and time() or 0
  local updated = 0
  for itemId, listings in pairs(scanState.listingsByItem) do
    local curve = ns.Pricing.BuildCurveFromListings(listings)
    if curve then
      record.prices[itemId] = curve
      record.zeroStock[itemId] = nil
      record.itemUpdatedAt[itemId] = now
      updated = updated + 1
    end
  end
  recountSavedItems(record)
  if stageTag then
    record.stage = stageTag
  end
  if updated > 0 then
    record.updatedAt = now
  end
  return updated
end

local function resetScanState()
  scanState.active = false
  scanState.mode = nil
  scanState.stage = "idle"
  scanState.api = nil
  scanState.waitingForResult = false
  scanState.queue = nil
  scanState.batches = nil
  scanState.batchIndex = 0
  scanState.batchRetries = 0
  scanState.index = 0
  scanState.done = 0
  scanState.total = 0
  scanState.listingsByItem = {}
  scanState.stage1Browse = {}
  scanState.stage1Zero = {}
  scanState.replicateIdx = 0
  scanState.replicateTotal = 0
  scanState.lastProgressText = ""
end

local function finishScan(cancelled, suppressCommit)
  local updated = 0
  if not suppressCommit then
    if scanState.stage == "stage1" then
      updated = commitStage1Results()
    elseif scanState.stage == "stage2" then
      updated = commitScannedListings(2)
    else
      updated = commitScannedListings(scanState.mode == "full" and 2 or 1)
    end
  end
  local refinedCount = scanState.refinedCount or 0
  local scopeCount = scanState.scopeCount or 0
  resetScanState()
  notifyProgress()

  if ns.Print then
    if cancelled then
      ns.Print(string.format("AH scan paused (%d items saved).", updated))
    elseif refinedCount > 0 then
      ns.Print(string.format("Smart AH scan complete! %d bracket items checked, %d bulk curves refined.", scopeCount, refinedCount))
    else
      ns.Print(string.format("AH scan complete! Updated live prices for %d crafting items.", updated))
    end
  end
  notifyUpdate()
end

-- Modern C_AuctionHouse frame-sliced replicate collector (3,000 rows/frame)
local function processReplicateSlice()
  if not C_AuctionHouse or not C_AuctionHouse.GetReplicateItemInfo then
    return true
  end
  local Items = ns.Items or {}
  local idx = scanState.replicateIdx or 0
  local total = scanState.replicateTotal or 0
  local stopAt = math.min(total, idx + REPLICATE_ROWS_PER_FRAME)

  while idx < stopAt do
    local _, _, count, _, _, _, _, _, _, buyoutPrice, _, _, _, _, _, _, itemId = C_AuctionHouse.GetReplicateItemInfo(idx)
    if itemId and Items[itemId] and buyoutPrice and buyoutPrice > 0 and count and count > 0 then
      recordListing(itemId, buyoutPrice / count, count)
    end
    idx = idx + 1
  end

  scanState.replicateIdx = idx
  scanState.done = idx
  scanState.total = math.max(1, total)
  scanState.lastProgressText = string.format("Parsing AH %d/%d...", idx, total)
  notifyProgress()

  return idx >= total
end

-- Modern C_AuctionHouse targeted commodity collector with optional early exit
local function collectCommodityResults(itemId, stopAtQty)
  if not itemId or not C_AuctionHouse or not C_AuctionHouse.GetNumCommoditySearchResults or not C_AuctionHouse.GetCommoditySearchResultInfo then
    return 0
  end
  local num = C_AuctionHouse.GetNumCommoditySearchResults(itemId) or 0
  local recorded = 0
  local cumQty = 0
  for i = 1, num do
    local info = C_AuctionHouse.GetCommoditySearchResultInfo(itemId, i)
    if info and info.unitPrice and info.unitPrice > 0 and info.quantity and info.quantity > 0 then
      if recordListing(itemId, info.unitPrice, info.quantity) then
        recorded = recorded + 1
        cumQty = cumQty + info.quantity
        if stopAtQty and stopAtQty > 0 and cumQty >= stopAtQty then
          break
        end
      end
    end
  end
  return recorded
end

-- Modern C_AuctionHouse targeted non-commodity item collector
local function collectItemSearchResults(itemKey)
  if not itemKey or not itemKey.itemID or not C_AuctionHouse or not C_AuctionHouse.GetNumItemSearchResults or not C_AuctionHouse.GetItemSearchResultInfo then
    return 0
  end
  local itemId = itemKey.itemID
  local num = C_AuctionHouse.GetNumItemSearchResults(itemKey) or 0
  local recorded = 0
  for i = 1, num do
    local info = C_AuctionHouse.GetItemSearchResultInfo(itemKey, i)
    local qty = (info and info.quantity) or 1
    local buyout = info and info.buyoutAmount
    if buyout and buyout > 0 and qty > 0 then
      if recordListing(itemId, buyout / qty, qty) then
        recorded = recorded + 1
      end
    end
  end
  return recorded
end

-- Legacy Classic Era page collector
local function collectCurrentAuctionPage(onlyItemId)
  if not GetNumAuctionItems or not GetAuctionItemInfo then
    return 0
  end
  local batch = GetNumAuctionItems("list") or 0
  local Items = ns.Items or {}
  local recorded = 0

  for i = 1, batch do
    local _, _, count, _, _, _, _, _, _, buyoutPrice, _, _, _, _, _, _, itemId = GetAuctionItemInfo("list", i)
    if not itemId and GetAuctionItemLink then
      local link = GetAuctionItemLink("list", i)
      if link then
        itemId = tonumber(link:match("item:(%d+)"))
      end
    end
    if itemId and buyoutPrice and buyoutPrice > 0 and count and count > 0 then
      if (not onlyItemId and Items[itemId]) or (onlyItemId and itemId == onlyItemId) then
        if recordListing(itemId, buyoutPrice / count, count) then
          recorded = recorded + 1
        end
      end
    end
  end
  return recorded
end

local function buildProfessionQueue(professionSlug)
  local ids = (ns.ScanItemsByProfession and ns.ScanItemsByProfession[professionSlug]) or {}
  local queue = {}
  local Items = ns.Items or {}
  for i = 1, #ids do
    local id = ids[i]
    local item = Items[id]
    if item and item[I_NAME] and item[I_NAME] ~= "" then
      queue[#queue + 1] = { id = id, name = item[I_NAME] }
    end
  end
  return queue
end

local function buildStage2Queue()
  local res = ns.currentResult or ns.lastResult
  local shop = res and res.ahShoppingList or {}
  local queue = {}
  for i = 1, #shop do
    local it = shop[i]
    local itemId = it.itemId
    if itemId and not it.isPattern and not scanState.stage1Zero[itemId] then
      local browse = scanState.stage1Browse[itemId]
      local totalQty = (browse and browse.totalQuantity) or it.ahVolume or 0
      local neededQty = it.quantity or it.toBuy or 0
      if totalQty > 0 and (neededQty > 15 or totalQty < neededQty * 3) then
        queue[#queue + 1] = {
          id = itemId,
          name = it.name or ("Item " .. tostring(itemId)),
          neededQty = neededQty,
          totalCost = it.totalCost or 0,
        }
      end
    end
  end
  table.sort(queue, function(a, b)
    if a.totalCost ~= b.totalCost then
      return a.totalCost > b.totalCost
    end
    return a.id < b.id
  end)
  return queue
end

local function stepSmartStage1()
  if not scanState.active or scanState.mode ~= "smart" or scanState.stage ~= "stage1" or scanState.waitingForResult then
    return
  end
  if not ahOpen then
    finishScan(true)
    return
  end
  if not isThrottleReady() then
    return
  end
  local nextIdx = scanState.batchIndex + 1
  if not scanState.batches or nextIdx > #scanState.batches then
    -- Stage 1 finished: commit once and trigger solver ONCE so winning route informs Stage 2
    local s1Updated = commitStage1Results()
    scanState.done = scanState.total
    scanState.lastProgressText = string.format("Stage 1 saved (%d items)...", s1Updated)
    notifyProgress()
    notifyUpdate()

    -- Inspect winning route to selectively refine bulk/thin items in Stage 2
    local s2Queue = buildStage2Queue()
    if #s2Queue == 0 or not C_AuctionHouse or type(C_AuctionHouse.SendSearchQuery) ~= "function" then
      resetScanState()
      notifyProgress()
      if ns.Print then
        ns.Print(string.format("Smart AH scan complete! Updated %d bracket items (0 bulk curves needed).", s1Updated))
      end
      return
    end

    scanState.stage = "stage2"
    scanState.queue = s2Queue
    scanState.index = 0
    scanState.done = 0
    scanState.total = #s2Queue
    scanState.batchRetries = 0
    scanState.listingsByItem = {}
    scanState.waitingForResult = false
    scanState.lastProgressText = string.format("Refining curves 0/%d...", #s2Queue)
    notifyProgress()
    PriceSource.StepTargetedScan()
    return
  end

  local batch = scanState.batches[nextIdx]
  local itemKeys = {}
  for i = 1, #batch do
    itemKeys[i] = makeItemKey(batch[i])
  end

  scanState.batchIndex = nextIdx
  scanState.waitingForResult = true
  scanState.waitStart = GetTime and GetTime() or 0
  scanState.lastQueryAt = scanState.waitStart
  scanState.lastProgressText = string.format("Scanning batch %d/%d (%d items)...", nextIdx, #scanState.batches, scanState.scopeCount)
  notifyProgress()

  local ok = pcall(C_AuctionHouse.SearchForItemKeys, itemKeys, buildPriceSorts())
  if not ok then
    scanState.waitingForResult = false
  end
end

function PriceSource.CancelScan()
  if scanState.active then
    finishScan(true)
  end
end

--- Start the Smart 2-Stage Profession-Only AH Scanner.
function PriceSource.StartSmartScan(opts)
  if scanState.active then
    PriceSource.CancelScan()
    return
  end
  if not ahOpen then
    if ns.Print then
      ns.Print("Open an Auctioneer first to run a live AH scan.")
    end
    return
  end

  if hasModernAH() and type(C_AuctionHouse.SearchForItemKeys) == "function" then
    local scope = PriceSource.GetScanScopeSummary(opts)
    if scope.totalItems == 0 then
      if ns.Print then
        ns.Print("No AH items needed in bracket for " .. tostring(scope.professionSlug) .. ".")
      end
      return
    end

    local batches = {}
    for i = 1, #scope.itemIds, STAGE1_BATCH_SIZE do
      local batch = {}
      local stopAt = math.min(#scope.itemIds, i + STAGE1_BATCH_SIZE - 1)
      for j = i, stopAt do
        batch[#batch + 1] = scope.itemIds[j]
      end
      batches[#batches + 1] = batch
    end

    resetScanState()
    scanState.active = true
    scanState.api = "modern"
    scanState.mode = "smart"
    scanState.stage = "stage1"
    scanState.batches = batches
    scanState.batchIndex = 0
    scanState.batchRetries = 0
    scanState.done = 0
    scanState.total = #batches
    scanState.scopeCount = scope.totalItems
    scanState.refinedCount = 0
    scanState.scopeMeta = scope
    scanState.lastProgressText = string.format("Scanning batch 0/%d (%d items)...", #batches, scope.totalItems)
    notifyProgress()
    stepSmartStage1()
    return
  end

  -- Legacy or older modern fallback (no SearchForItemKeys)
  local cfg = normalizeScanOpts(opts)
  PriceSource.StartFullReplicateScan(cfg.profession)
end

--- Optional Shift-click Full Replicate scan (frame-sliced across 3,000 rows/frame).
function PriceSource.StartFullReplicateScan(professionSlug)
  if scanState.active then
    PriceSource.CancelScan()
    return
  end
  if not ahOpen then
    if ns.Print then
      ns.Print("Open an Auctioneer first to run a live AH scan.")
    end
    return
  end

  resetScanState()
  if hasModernAH() and type(C_AuctionHouse.ReplicateItems) == "function" then
    scanState.active = true
    scanState.api = "modern"
    scanState.mode = "full"
    scanState.stage = "full"
    scanState.waitingForResult = true
    scanState.waitStart = GetTime and GetTime() or 0
    scanState.lastProgressText = "Scanning full AH..."
    notifyProgress()
    local ok = pcall(C_AuctionHouse.ReplicateItems)
    if ok then
      if ForeverCraftDB then
        ForeverCraftDB.lastReplicateAt = time and time() or 0
      end
      return
    end
    resetScanState()
  end

  -- Legacy Classic Era getAll or targeted fallback
  if not CanSendAuctionQuery or not QueryAuctionItems then
    if ns.Print then
      ns.Print("Auction House query API unavailable on this client.")
    end
    return
  end

  local canQuery, canQueryAll = CanSendAuctionQuery()
  if canQueryAll then
    scanState.active = true
    scanState.api = "legacy"
    scanState.mode = "full"
    scanState.stage = "full"
    scanState.waitingForResult = true
    scanState.waitStart = GetTime and GetTime() or 0
    scanState.lastProgressText = "Scanning full AH..."
    notifyProgress()
    if SortAuctionItems then
      pcall(SortAuctionItems, "list", "unitprice")
    end
    QueryAuctionItems("", nil, nil, 0, nil, nil, true, false, nil)
    return
  end

  local queue = buildProfessionQueue(professionSlug or "tailoring")
  if #queue == 0 then
    if ns.Print then
      ns.Print("No scan items found for " .. tostring(professionSlug))
    end
    return
  end
  scanState.active = true
  scanState.api = "legacy"
  scanState.mode = "targeted"
  scanState.stage = "targeted"
  scanState.queue = queue
  scanState.index = 0
  scanState.done = 0
  scanState.total = #queue
  scanState.scopeCount = #queue
  scanState.waitingForResult = false
  scanState.waitStart = GetTime and GetTime() or 0
  scanState.lastProgressText = string.format("Scanning 0/%d...", #queue)
  notifyProgress()
  if canQuery then
    PriceSource.StepTargetedScan()
  end
end

--- Backward-compatible scan entrypoint.
--- Routes to Smart 2-Stage Scan unless forceTargeted == "full".
function PriceSource.StartScan(professionSlug, forceTargeted)
  if forceTargeted == "full" then
    PriceSource.StartFullReplicateScan(professionSlug)
    return
  end
  if hasModernAH() and type(C_AuctionHouse.SearchForItemKeys) == "function" then
    PriceSource.StartSmartScan({ profession = professionSlug })
    return
  end
  if not forceTargeted then
    PriceSource.StartFullReplicateScan(professionSlug)
    return
  end
  -- Legacy targeted scan fallback when SearchForItemKeys unavailable
  if scanState.active then
    PriceSource.CancelScan()
    return
  end
  if not ahOpen then
    if ns.Print then
      ns.Print("Open an Auctioneer first to run a live AH scan.")
    end
    return
  end
  local queue = buildProfessionQueue(professionSlug)
  if #queue == 0 then
    if ns.Print then
      ns.Print("No scan items found for " .. tostring(professionSlug))
    end
    return
  end
  resetScanState()
  if hasModernAH() and C_AuctionHouse.SendSearchQuery then
    scanState.active = true
    scanState.api = "modern"
    scanState.mode = "targeted"
    scanState.stage = "targeted"
    scanState.queue = queue
    scanState.index = 0
    scanState.done = 0
    scanState.total = #queue
    scanState.scopeCount = #queue
    scanState.lastProgressText = string.format("Scanning 0/%d...", #queue)
    notifyProgress()
    PriceSource.StepTargetedScan()
    return
  end
  if CanSendAuctionQuery and QueryAuctionItems then
    scanState.active = true
    scanState.api = "legacy"
    scanState.mode = "targeted"
    scanState.stage = "targeted"
    scanState.queue = queue
    scanState.index = 0
    scanState.done = 0
    scanState.total = #queue
    scanState.scopeCount = #queue
    scanState.lastProgressText = string.format("Scanning 0/%d...", #queue)
    notifyProgress()
    if CanSendAuctionQuery() then
      PriceSource.StepTargetedScan()
    end
  end
end

function PriceSource.StepTargetedScan()
  if not scanState.active or scanState.waitingForResult then
    return
  end
  if scanState.stage == "stage1" then
    stepSmartStage1()
    return
  end
  if scanState.stage ~= "stage2" and scanState.mode ~= "targeted" then
    return
  end
  if not ahOpen then
    finishScan(true)
    return
  end

  local now = GetTime and GetTime() or 0

  if scanState.api == "modern" then
    if not isThrottleReady() then
      return
    end
    scanState.index = scanState.index + 1
    if not scanState.queue or scanState.index > scanState.total then
      finishScan(false)
      return
    end
    local entry = scanState.queue[scanState.index]
    scanState.waitingForResult = true
    scanState.waitStart = now
    scanState.lastQueryAt = now
    if scanState.stage == "stage2" then
      scanState.lastProgressText = string.format("Refining curves %d/%d...", scanState.index, scanState.total)
    else
      scanState.lastProgressText = string.format("Scanning %d/%d...", scanState.index, scanState.total)
    end
    notifyProgress()

    local ok = pcall(C_AuctionHouse.SendSearchQuery, makeItemKey(entry.id), buildPriceSorts(), false)
    if not ok then
      scanState.waitingForResult = false
    end
    return
  end

  -- Legacy Classic Era step
  if not CanSendAuctionQuery or not CanSendAuctionQuery() then
    return
  end
  scanState.index = scanState.index + 1
  if not scanState.queue or scanState.index > scanState.total then
    finishScan(false)
    return
  end

  local entry = scanState.queue[scanState.index]
  scanState.waitingForResult = true
  scanState.waitStart = now
  scanState.lastProgressText = string.format("Scanning %d/%d...", scanState.index, scanState.total)
  notifyProgress()

  if SortAuctionItems then
    pcall(SortAuctionItems, "list", "unitprice")
  end
  QueryAuctionItems(entry.name, nil, nil, 0, nil, nil, false, true, nil)
end

--- Search a single item directly in the open Auction House (Forever C_AuctionHouse or Classic UI).
function PriceSource.SearchItemInAH(itemName, itemId)
  if not itemName or itemName == "" then
    return false
  end
  if not ahOpen then
    if ns.Print then
      ns.Print("Open an Auctioneer to search for: " .. itemName)
    end
    return false
  end

  if hasModernAH() then
    if AuctionHouseFrame and AuctionHouseFrame.SetDisplayMode and AuctionHouseFrameDisplayMode and AuctionHouseFrameDisplayMode.Buy then
      pcall(AuctionHouseFrame.SetDisplayMode, AuctionHouseFrame, AuctionHouseFrameDisplayMode.Buy)
    end
    if AuctionHouseFrame and AuctionHouseFrame.SearchBar and AuctionHouseFrame.SearchBar.SearchBox then
      local box = AuctionHouseFrame.SearchBar.SearchBox
      if box.SetText then
        pcall(box.SetText, box, itemName)
      end
      if AuctionHouseFrame.SearchBar.StartSearch then
        local ok = pcall(AuctionHouseFrame.SearchBar.StartSearch, AuctionHouseFrame.SearchBar)
        if ok then
          return true
        end
      end
    end
    if C_AuctionHouse.SendBrowseQuery then
      local ok = pcall(C_AuctionHouse.SendBrowseQuery, {
        searchString = itemName,
        sorts = {},
        filters = {},
      })
      if ok then
        return true
      end
    end
    if itemId and C_AuctionHouse.SendSearchQuery then
      local ok = pcall(C_AuctionHouse.SendSearchQuery, makeItemKey(itemId), {}, false)
      if ok then
        return true
      end
    end
  end

  if BrowseName and BrowseName.SetText and AuctionFrameBrowse_Search then
    BrowseName:SetText(itemName)
    if CanSendAuctionQuery and CanSendAuctionQuery() then
      AuctionFrameBrowse_Search()
      return true
    end
  end

  if QueryAuctionItems and CanSendAuctionQuery and CanSendAuctionQuery() then
    if SortAuctionItems then
      pcall(SortAuctionItems, "list", "unitprice")
    end
    QueryAuctionItems(itemName, nil, nil, 0, nil, nil, false, true, nil)
    return true
  end

  return false
end

--- Hook WoW Auction House events safely (never registers unknown events on Forever 1.60.1).
function PriceSource.Init()
  if not CreateFrame or scanFrame then
    return
  end
  scanFrame = CreateFrame("Frame")
  safeRegisterEvent(scanFrame, "AUCTION_HOUSE_SHOW")
  safeRegisterEvent(scanFrame, "AUCTION_HOUSE_CLOSED")
  -- Modern C_AuctionHouse events (WoW: Forever 1.60.1 / 12.0+)
  safeRegisterEvent(scanFrame, "AUCTION_HOUSE_BROWSE_RESULTS_UPDATED")
  safeRegisterEvent(scanFrame, "AUCTION_HOUSE_THROTTLED_SYSTEM_READY")
  safeRegisterEvent(scanFrame, "AUCTION_HOUSE_THROTTLED_MESSAGE_DROPPED")
  safeRegisterEvent(scanFrame, "REPLICATE_ITEM_LIST_UPDATE")
  safeRegisterEvent(scanFrame, "COMMODITY_SEARCH_RESULTS_UPDATED")
  safeRegisterEvent(scanFrame, "ITEM_SEARCH_RESULTS_UPDATED")
  -- Legacy Classic Era event (safely skipped when absent on Forever 1.60.1)
  safeRegisterEvent(scanFrame, "AUCTION_ITEM_LIST_UPDATE")

  scanFrame:SetScript("OnEvent", function(_, event, arg1)
    if event == "AUCTION_HOUSE_SHOW" then
      ahOpen = true
      notifyUpdate()
    elseif event == "AUCTION_HOUSE_CLOSED" then
      ahOpen = false
      if scanState.active then
        finishScan(true)
      else
        notifyUpdate()
      end
    elseif event == "AUCTION_HOUSE_THROTTLED_SYSTEM_READY" then
      scanState.throttledReady = true
      if scanState.active and scanState.api == "modern" and not scanState.waitingForResult then
        if scanState.stage == "stage1" then
          stepSmartStage1()
        elseif scanState.stage == "stage2" or scanState.stage == "targeted" then
          PriceSource.StepTargetedScan()
        end
      end
    elseif event == "AUCTION_HOUSE_THROTTLED_MESSAGE_DROPPED" then
      if scanState.active and scanState.api == "modern" and scanState.waitingForResult then
        scanState.waitingForResult = false
        if (scanState.batchRetries or 0) < MAX_THROTTLE_RETRIES then
          scanState.batchRetries = (scanState.batchRetries or 0) + 1
          if scanState.stage == "stage1" then
            scanState.batchIndex = math.max(0, scanState.batchIndex - 1)
          elseif scanState.stage == "stage2" or scanState.stage == "targeted" then
            scanState.index = math.max(0, scanState.index - 1)
          end
        else
          scanState.batchRetries = 0
        end
      end
    elseif event == "AUCTION_HOUSE_BROWSE_RESULTS_UPDATED" then
      if not scanState.active or scanState.api ~= "modern" or scanState.stage ~= "stage1" or not scanState.waitingForResult then
        return
      end
      local batch = scanState.batches and scanState.batches[scanState.batchIndex]
      if not batch then
        scanState.waitingForResult = false
        return
      end
      local returnedById = {}
      if C_AuctionHouse and type(C_AuctionHouse.GetBrowseResults) == "function" then
        local ok, results = pcall(C_AuctionHouse.GetBrowseResults)
        if ok and type(results) == "table" then
          for i = 1, #results do
            local r = results[i]
            local id = r and r.itemKey and r.itemKey.itemID
            if id then
              returnedById[id] = r
            end
          end
        end
      end
      for i = 1, #batch do
        local id = batch[i]
        local hit = returnedById[id]
        local qty = hit and tonumber(hit.totalQuantity) or 0
        local minPrice = hit and tonumber(hit.minPrice) or 0
        if hit and qty > 0 and minPrice > 0 then
          scanState.stage1Browse[id] = { minPrice = minPrice, totalQuantity = qty }
          scanState.stage1Zero[id] = nil
        else
          scanState.stage1Browse[id] = nil
          scanState.stage1Zero[id] = true
        end
      end
      scanState.done = scanState.batchIndex
      scanState.batchRetries = 0
      scanState.waitingForResult = false
      notifyProgress()
      stepSmartStage1()
    elseif event == "REPLICATE_ITEM_LIST_UPDATE" then
      if not scanState.active or scanState.api ~= "modern" or scanState.mode ~= "full" then
        return
      end
      scanState.replicateIdx = 0
      scanState.replicateTotal = (C_AuctionHouse and C_AuctionHouse.GetNumReplicateItems and C_AuctionHouse.GetNumReplicateItems()) or 0
      scanState.stage = "replicating_parse"
      scanState.waitingForResult = false
      scanState.done = 0
      scanState.total = math.max(1, scanState.replicateTotal)
      scanState.lastProgressText = string.format("Parsing AH 0/%d...", scanState.replicateTotal)
      notifyProgress()
      if processReplicateSlice() then
        finishScan(false)
      end
    elseif event == "COMMODITY_SEARCH_RESULTS_UPDATED" then
      if not scanState.active or scanState.api ~= "modern" or not scanState.waitingForResult then
        return
      end
      if scanState.stage ~= "stage2" and scanState.stage ~= "targeted" then
        return
      end
      local entry = scanState.queue and scanState.queue[scanState.index]
      if entry and (not arg1 or arg1 == entry.id) then
        local stopAt = (scanState.stage == "stage2") and math.max(1000, entry.neededQty or 0) or nil
        collectCommodityResults(arg1 or entry.id, stopAt)
        scanState.refinedCount = (scanState.refinedCount or 0) + 1
        scanState.done = scanState.index
        scanState.batchRetries = 0
        scanState.waitingForResult = false
        notifyProgress()
        PriceSource.StepTargetedScan()
      end
    elseif event == "ITEM_SEARCH_RESULTS_UPDATED" then
      if not scanState.active or scanState.api ~= "modern" or not scanState.waitingForResult then
        return
      end
      if scanState.stage ~= "stage2" and scanState.stage ~= "targeted" then
        return
      end
      local entry = scanState.queue and scanState.queue[scanState.index]
      if entry and type(arg1) == "table" and arg1.itemID == entry.id then
        collectItemSearchResults(arg1)
        scanState.refinedCount = (scanState.refinedCount or 0) + 1
        scanState.done = scanState.index
        scanState.batchRetries = 0
        scanState.waitingForResult = false
        notifyProgress()
        PriceSource.StepTargetedScan()
      end
    elseif event == "AUCTION_ITEM_LIST_UPDATE" then
      if not scanState.active or scanState.api ~= "legacy" or not scanState.waitingForResult then
        return
      end
      if scanState.mode == "full" then
        collectCurrentAuctionPage(nil)
        finishScan(false)
      elseif scanState.mode == "targeted" then
        local entry = scanState.queue and scanState.queue[scanState.index]
        if entry then
          collectCurrentAuctionPage(entry.id)
        end
        scanState.done = scanState.index
        scanState.waitingForResult = false
        notifyProgress()
      end
    end
  end)

  local elapsedAcc = 0
  scanFrame:SetScript("OnUpdate", function(_, elapsed)
    if not scanState.active then
      return
    end
    -- Frame-sliced replicate parsing runs EVERY frame (3,000 rows/frame) for zero FPS freeze!
    if scanState.stage == "replicating_parse" then
      if processReplicateSlice() then
        finishScan(false)
      end
      return
    end

    elapsedAcc = elapsedAcc + (elapsed or 0)
    if elapsedAcc < 0.12 then
      return
    end
    elapsedAcc = 0

    local now = GetTime and GetTime() or 0
    if scanState.stage == "stage1" then
      if scanState.waitingForResult then
        if (now - scanState.waitStart) > 4.0 then
          scanState.waitingForResult = false
          stepSmartStage1()
        end
      else
        stepSmartStage1()
      end
    elseif scanState.stage == "stage2" or scanState.mode == "targeted" then
      if scanState.waitingForResult then
        if (now - scanState.waitStart) > 4.0 then
          scanState.waitingForResult = false
          scanState.done = scanState.index
          notifyProgress()
          PriceSource.StepTargetedScan()
        end
      else
        PriceSource.StepTargetedScan()
      end
    elseif scanState.mode == "full" then
      if (now - scanState.waitStart) > 25.0 then
        if scanState.api == "modern" then
          scanState.replicateIdx = 0
          scanState.replicateTotal = (C_AuctionHouse and C_AuctionHouse.GetNumReplicateItems and C_AuctionHouse.GetNumReplicateItems()) or 0
          scanState.stage = "replicating_parse"
          if processReplicateSlice() then
            finishScan(false)
          end
        else
          collectCurrentAuctionPage(nil)
          finishScan(false)
        end
      end
    end
  end)
end
