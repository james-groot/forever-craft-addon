-- PriceSource.lua — Live AH price adapters (aux, Auctionator, TSM), built-in AH scanner,
-- and bundled fallback snapshot for Forever Craft.
local _, ns = ...

local PriceSource = {}
ns.PriceSource = PriceSource

local scanState = {
  active = false,
  mode = nil, -- "full" | "targeted"
  queue = nil,
  index = 0,
  total = 0,
  waitingForResult = false,
  waitStart = 0,
  listingsByItem = {},
  scannedCount = 0,
  lastProgressText = "",
}

local ahOpen = false
local scanFrame = nil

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

--- Safe lookup for Auctionator v1 API
local function queryAuctionator(itemId)
  if not Auctionator or not Auctionator.API or not Auctionator.API.v1 then
    return nil
  end
  local ok, price = pcall(Auctionator.API.v1.GetAuctionPriceByItemID, "ForeverCraft", itemId)
  if ok and type(price) == "number" and price > 0 then
    return price
  end
  return nil
end

--- Safe lookup for TradeSkillMaster (TSM) API
local function queryTSM(itemId)
  if not TSM_API or not TSM_API.GetCustomPriceValue then
    return nil
  end
  local itemStr = "i:" .. tostring(itemId)
  local ok, price = pcall(TSM_API.GetCustomPriceValue, "dbminbuyout", itemStr)
  if ok and type(price) == "number" and price > 0 then
    return price
  end
  ok, price = pcall(TSM_API.GetCustomPriceValue, "dbmarket", itemStr)
  if ok and type(price) == "number" and price > 0 then
    return price
  end
  return nil
end

--- Safe lookup for aux / auxForever SavedVariables & history API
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
    return raw
  end
  if type(raw) == "string" then
    -- aux stores "market_value#next_push#daily_min"
    local first = raw:match("^(%d+)")
    local n = first and tonumber(first)
    if n and n > 0 then
      return n
    end
  end
  return nil
end

local function queryAux(itemId)
  local key = tostring(itemId) .. ":0"

  -- 1. Check global aux SavedVariables table (aux-addon / auxForever)
  local auxGlobal = _G.aux
  if type(auxGlobal) == "table" then
    if type(auxGlobal.faction) == "table" then
      local fData = auxGlobal.faction[getAuxFactionKey()]
      if type(fData) == "table" and type(fData.history) == "table" then
        local v = parseAuxHistoryValue(fData.history[key])
        if v then
          return v
        end
      end
    end
    -- Some aux forks expose aux.history.value / market_value
    if type(auxGlobal.history) == "table" then
      local fn = auxGlobal.history.value or auxGlobal.history.market_value
      if type(fn) == "function" then
        local ok, v = pcall(fn, key)
        if ok and type(v) == "number" and v > 0 then
          return v
        end
      end
    end
  end

  -- 2. Check aux_data SavedVariables (used by some Classic forks)
  local auxData = _G.aux_data
  if type(auxData) == "table" and type(auxData.faction) == "table" then
    local fData = auxData.faction[getAuxFactionKey()]
    if type(fData) == "table" and type(fData.history) == "table" then
      local v = parseAuxHistoryValue(fData.history[key])
      if v then
        return v
      end
    end
  end

  return nil
end

function PriceSource.DetectExternalAddons()
  local found = {}
  if Auctionator and Auctionator.API and Auctionator.API.v1 then
    found[#found + 1] = "Auctionator"
  end
  if _G.aux or _G.aux_data then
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

  local snapDate = (ns.DefaultPrices and ns.DefaultPrices.updatedAt or ""):sub(1, 10)
  return "Snapshot (" .. (snapDate ~= "" and snapDate or "bundled") .. ")", "snapshot"
end

--- Returns (lookupFn, sourceKind) for Solver.OptimizeRoute.
function PriceSource.BuildPriceLookup()
  local saved = getSavedScan()
  local savedPrices = saved and saved.prices or nil
  local now = time and time() or 0
  local scanIsFresh = saved and saved.updatedAt and (now - saved.updatedAt) < 86400

  local hasAuctionator = Auctionator and Auctionator.API and Auctionator.API.v1 ~= nil
  local hasAux = (_G.aux ~= nil or _G.aux_data ~= nil)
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
    -- 1. Fresh local scan (true order-book curve!)
    if scanIsFresh and savedPrices and savedPrices[itemId] then
      curve = savedPrices[itemId]
    end

    -- 2. Live external AH addon bridges (Auctionator -> aux -> TSM)
    if not curve and hasAuctionator then
      local p = queryAuctionator(itemId)
      if p then
        curve = CurveFromScalar(p, 50)
      end
    end
    if not curve and hasAux then
      local p = queryAux(itemId)
      if p then
        curve = CurveFromScalar(p, 50)
      end
    end
    if not curve and hasTSM then
      local p = queryTSM(itemId)
      if p then
        curve = CurveFromScalar(p, 50)
      end
    end

    -- 3. Older local scan
    if not curve and savedPrices and savedPrices[itemId] then
      curve = savedPrices[itemId]
    end

    -- 4. Bundled default snapshot
    if not curve and defaultPrices[itemId] then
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

local function notifyUpdate()
  if ns.OnPricesUpdated then
    ns.OnPricesUpdated()
  end
end

local function commitScannedListings()
  if not ForeverCraftDB then
    return 0
  end
  ForeverCraftDB.scans = ForeverCraftDB.scans or {}
  local key = getRealmKey()
  local record = ForeverCraftDB.scans[key]
  if not record then
    record = { prices = {}, updatedAt = 0, itemCount = 0 }
    ForeverCraftDB.scans[key] = record
  end

  local updated = 0
  for itemId, listings in pairs(scanState.listingsByItem) do
    local curve = ns.Pricing.BuildCurveFromListings(listings)
    if curve then
      record.prices[itemId] = curve
      updated = updated + 1
    end
  end

  local count = 0
  for _ in pairs(record.prices) do
    count = count + 1
  end
  record.itemCount = count
  record.updatedAt = time and time() or 0
  return updated
end

local function finishScan(cancelled)
  local updated = commitScannedListings()
  scanState.active = false
  scanState.waitingForResult = false
  scanState.queue = nil
  scanState.listingsByItem = {}
  scanState.lastProgressText = ""

  if ns.Print then
    if cancelled then
      ns.Print(string.format("AH scan paused (%d items saved).", updated))
    else
      ns.Print(string.format("AH scan complete! Updated live order books for %d crafting items.", updated))
    end
  end
  notifyUpdate()
end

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
        local list = scanState.listingsByItem[itemId]
        if not list then
          list = {}
          scanState.listingsByItem[itemId] = list
        end
        list[#list + 1] = {
          unitPrice = buyoutPrice / count,
          quantity = count,
        }
        recorded = recorded + 1
      end
    end
  end
  return recorded
end

function PriceSource.CancelScan()
  if scanState.active then
    finishScan(true)
  end
end

--- Start a live AH scan.
--- If getAll is off cooldown and forceTargeted is false, runs a fast ~3s full AH scan.
--- Otherwise runs a targeted scan of only the active profession's non-vendor crafting mats.
function PriceSource.StartScan(professionSlug, forceTargeted)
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
  if not CanSendAuctionQuery or not QueryAuctionItems then
    if ns.Print then
      ns.Print("Auction House query API unavailable.")
    end
    return
  end

  local canQuery, canQueryAll = CanSendAuctionQuery()
  scanState.listingsByItem = {}
  scanState.scannedCount = 0

  if canQueryAll and not forceTargeted then
    scanState.active = true
    scanState.mode = "full"
    scanState.waitingForResult = true
    scanState.waitStart = GetTime and GetTime() or 0
    scanState.lastProgressText = "Scanning full AH..."
    notifyUpdate()
    QueryAuctionItems("", nil, nil, 0, nil, nil, true, false, nil)
    return
  end

  -- Targeted profession mat scan (fast, works even while getAll is on 15-min cooldown)
  local ids = (ns.ScanItemsByProfession and ns.ScanItemsByProfession[professionSlug]) or {}
  local queue = {}
  local Items = ns.Items or {}
  for i = 1, #ids do
    local id = ids[i]
    local item = Items[id]
    if item and item[1] and item[1] ~= "" then
      queue[#queue + 1] = { id = id, name = item[1] }
    end
  end

  if #queue == 0 then
    if ns.Print then
      ns.Print("No scan items found for " .. tostring(professionSlug))
    end
    return
  end

  scanState.active = true
  scanState.mode = "targeted"
  scanState.queue = queue
  scanState.index = 0
  scanState.total = #queue
  scanState.waitingForResult = false
  scanState.waitStart = GetTime and GetTime() or 0
  scanState.lastProgressText = string.format("Scanning 0/%d...", #queue)
  notifyUpdate()

  if canQuery then
    PriceSource.StepTargetedScan()
  end
end

function PriceSource.StepTargetedScan()
  if not scanState.active or scanState.mode ~= "targeted" or scanState.waitingForResult then
    return
  end
  if not ahOpen then
    finishScan(true)
    return
  end
  if not CanSendAuctionQuery or not CanSendAuctionQuery() then
    return
  end

  scanState.index = scanState.index + 1
  if scanState.index > scanState.total then
    finishScan(false)
    return
  end

  local entry = scanState.queue[scanState.index]
  scanState.waitingForResult = true
  scanState.waitStart = GetTime and GetTime() or 0
  scanState.lastProgressText = string.format("Scanning %d/%d...", scanState.index, scanState.total)
  notifyUpdate()

  QueryAuctionItems(entry.name, nil, nil, 0, nil, nil, false, true, nil)
end

--- Search a single item directly in the open Auction House (default UI, Auctionator, or aux).
function PriceSource.SearchItemInAH(itemName)
  if not itemName or itemName == "" then
    return false
  end
  if not ahOpen then
    if ns.Print then
      ns.Print("Open an Auctioneer to search for: " .. itemName)
    end
    return false
  end

  -- Default Blizzard Classic Auction Frame
  if BrowseName and BrowseName.SetText and AuctionFrameBrowse_Search then
    BrowseName:SetText(itemName)
    if CanSendAuctionQuery and CanSendAuctionQuery() then
      AuctionFrameBrowse_Search()
      return true
    end
  end

  -- Fallback direct API query
  if QueryAuctionItems and CanSendAuctionQuery and CanSendAuctionQuery() then
    QueryAuctionItems(itemName, nil, nil, 0, nil, nil, false, true, nil)
    return true
  end

  return false
end

--- Hook WoW Auction House events once frame API is available.
function PriceSource.Init()
  if not CreateFrame then
    return
  end
  scanFrame = CreateFrame("Frame")
  scanFrame:RegisterEvent("AUCTION_HOUSE_SHOW")
  scanFrame:RegisterEvent("AUCTION_HOUSE_CLOSED")
  scanFrame:RegisterEvent("AUCTION_ITEM_LIST_UPDATE")

  scanFrame:SetScript("OnEvent", function(_, event)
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
    elseif event == "AUCTION_ITEM_LIST_UPDATE" then
      if not scanState.active or not scanState.waitingForResult then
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
        scanState.waitingForResult = false
        -- Next query fires cleanly in OnUpdate when CanSendAuctionQuery() is ready
      end
    end
  end)

  local elapsedAcc = 0
  scanFrame:SetScript("OnUpdate", function(_, elapsed)
    if not scanState.active then
      return
    end
    elapsedAcc = elapsedAcc + elapsed
    if elapsedAcc < 0.12 then
      return
    end
    elapsedAcc = 0

    local now = GetTime and GetTime() or 0
    if scanState.mode == "targeted" then
      if scanState.waitingForResult then
        -- Safety timeout if server drops a query response
        if (now - scanState.waitStart) > 4.0 then
          scanState.waitingForResult = false
        end
      else
        PriceSource.StepTargetedScan()
      end
    elseif scanState.mode == "full" then
      -- Safety timeout for full scan (some servers take up to 15s)
      if (now - scanState.waitStart) > 25.0 then
        collectCurrentAuctionPage(nil)
        finishScan(false)
      end
    end
  end)
end
