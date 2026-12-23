-- Core.lua — Forever Craft lifecycle, SavedVariables persistence, Route Lock-In &
-- change-warning guards, cashflow phasing, per-item overrides, event orchestration,
-- and slash commands.
local addonName, ns = ...

local DEFAULT_OPTIONS = {
  profession = "tailoring",
  fromSkill = 1,
  toSkill = 300,
  workingOvertimeRank = 0,
  vendorDiscountPct = 0,
  trainerOnly = true,
  greenTolerance = "full",
  rngRisk = "safe",
  includeAhResale = false,
  includeVendorSellBack = true,
  timeValueGoldPerHour = 0,
  includeDisenchant = false,
  deRisk = "expected",
  extraMatBufferPct = 0,
  useBags = true,
  bagAware = false,
  useAlts = false,
  autoSkill = true,
  autoStopCraft = true,
  hideDoneShop = false,
  cashflowBudget = 0, -- 0 = All, -1 = Bag-Safe, -2 = My Gold, >0 = copper cap (e.g. 300000 = 30g)
  activePhaseIdx = 1,
}

-- Transient change-warning / undo state (never silently alters a route with bought mats!)
ns.pendingChange = nil -- { label, applyFn, protectedMats, isUnlockOnly }
ns.orphanWarning = nil -- { label, items, undoFn }
ns.lockedScanNotice = nil -- string shown when Scan AH ran while locked

function ns.Print(msg)
  if DEFAULT_CHAT_FRAME and DEFAULT_CHAT_FRAME.AddMessage then
    DEFAULT_CHAT_FRAME:AddMessage("|cfff2c95c[Forever Craft]|r " .. tostring(msg))
  end
end

function ns.SafeRegisterEvent(frame, eventName)
  if not frame or not frame.RegisterEvent or not eventName then
    return false
  end
  if C_EventUtils and C_EventUtils.IsEventValid and not C_EventUtils.IsEventValid(eventName) then
    return false
  end
  local ok = pcall(frame.RegisterEvent, frame, eventName)
  return ok
end

local function deepCopy(val, seen)
  if type(val) ~= "table" then
    return val
  end
  seen = seen or {}
  if seen[val] then
    return seen[val]
  end
  local copy = {}
  seen[val] = copy
  for k, v in pairs(val) do
    copy[deepCopy(k, seen)] = deepCopy(v, seen)
  end
  return copy
end

local function initSavedVariables()
  if type(ForeverCraftDB) ~= "table" then
    ForeverCraftDB = {}
  end
  if type(ForeverCraftDB.scans) ~= "table" then
    ForeverCraftDB.scans = {}
  end
  if type(ForeverCraftDB.altInventory) ~= "table" then
    ForeverCraftDB.altInventory = {}
  end
  if type(ForeverCraftDB.altActiveRoutes) ~= "table" then
    ForeverCraftDB.altActiveRoutes = {}
  end
  if ForeverCraftDB.minimapAngle == nil then
    ForeverCraftDB.minimapAngle = 220
  end

  if type(ForeverCraftCharDB) ~= "table" then
    ForeverCraftCharDB = {}
  end
  local hadExistingOptions = type(ForeverCraftCharDB.options) == "table" and ForeverCraftCharDB.options.profession ~= nil
  if type(ForeverCraftCharDB.options) ~= "table" then
    ForeverCraftCharDB.options = {}
  end
  if hadExistingOptions and ForeverCraftCharDB.initialized == nil then
    ForeverCraftCharDB.initialized = true
  end
  for k, v in pairs(DEFAULT_OPTIONS) do
    if ForeverCraftCharDB.options[k] == nil then
      ForeverCraftCharDB.options[k] = v
    end
  end
  if type(ForeverCraftCharDB.bankCounts) ~= "table" then
    ForeverCraftCharDB.bankCounts = {}
  end
  if type(ForeverCraftCharDB.manualChecked) ~= "table" then
    ForeverCraftCharDB.manualChecked = {}
  end
  if type(ForeverCraftCharDB.inMailCounts) ~= "table" then
    ForeverCraftCharDB.inMailCounts = {}
  end
  if type(ForeverCraftCharDB.extraTopUps) ~= "table" then
    ForeverCraftCharDB.extraTopUps = {}
  end
  if type(ForeverCraftCharDB.itemDispositions) ~= "table" then
    ForeverCraftCharDB.itemDispositions = {}
  end
  if type(ForeverCraftCharDB.excludedItems) ~= "table" then
    ForeverCraftCharDB.excludedItems = {}
  end
  if type(ForeverCraftCharDB.pinnedSegments) ~= "table" then
    ForeverCraftCharDB.pinnedSegments = {}
  end
end

local function getOwnedForOptions(opts)
  if not ns.PlayerSync then
    return {}
  end
  return ns.PlayerSync.GetOwnedCounts(opts and opts.useAlts == true)
end

--- Unified shopping item status combining bags+bank(+alts), session AH purchases in mail,
--- manual check-offs, and any bad-RNG top-up quantities.
function ns.GetEffectiveShoppingItem(item)
  if not item then
    return nil
  end
  local opts = ForeverCraftCharDB and ForeverCraftCharDB.options
  local useBags = opts and opts.useBags ~= false
  local manualMap = ForeverCraftCharDB and ForeverCraftCharDB.manualChecked or {}
  local mailMap = ForeverCraftCharDB and ForeverCraftCharDB.inMailCounts or {}
  local topUpMap = ForeverCraftCharDB and ForeverCraftCharDB.extraTopUps or {}

  local owned = item.owned or 0
  if ns.PlayerSync then
    local liveMap = getOwnedForOptions(opts)
    if liveMap and liveMap[item.itemId] ~= nil then
      owned = liveMap[item.itemId]
    end
  end

  local inMail = mailMap[item.itemId] or 0
  local extraQty = topUpMap[item.itemId] or 0
  local needed = (item.quantity or 0) + extraQty
  local have = (useBags and owned or 0) + inMail
  local isManual = manualMap[item.itemId] == true
  local remaining = isManual and 0 or math.max(0, needed - have)
  local isDone = isManual or (remaining <= 0)
  local remainingCost = (item.unitPrice or 0) * remaining

  return {
    itemId = item.itemId,
    name = item.name,
    source = item.source,
    unitPrice = item.unitPrice or 0,
    isPattern = item.isPattern,
    owned = owned,
    inMail = inMail,
    extraQty = extraQty,
    needed = needed,
    have = have,
    remaining = remaining,
    isManual = isManual,
    isDone = isDone,
    remainingCost = remainingCost,
  }
end

----------------------------------------------------------------------
-- ROUTE LOCK-IN & CHANGE-WARNING SYSTEM (v1.4.0)
----------------------------------------------------------------------
function ns.IsRouteLocked(professionSlug)
  local locked = ForeverCraftCharDB and ForeverCraftCharDB.lockedRoute
  if type(locked) ~= "table" or not locked.steps or #locked.steps == 0 then
    return false
  end
  local targetProf = professionSlug or (ForeverCraftCharDB.options and ForeverCraftCharDB.options.profession)
  return locked.profession == targetProf
end

--- Collect mats the player explicitly bought (in-mail) or manually checked off on this route
--- so we warn clearly before stranding purchases — without false warnings on incidental bag items.
function ns.GetProtectedRouteMats(result)
  local list = {}
  local seen = {}
  if not result then
    return list
  end
  local manualMap = ForeverCraftCharDB and ForeverCraftCharDB.manualChecked or {}
  local mailMap = ForeverCraftCharDB and ForeverCraftCharDB.inMailCounts or {}
  local ownedMap = getOwnedForOptions(ForeverCraftCharDB and ForeverCraftCharDB.options)

  local function scan(shopList)
    if not shopList then return end
    for i = 1, #shopList do
      local it = shopList[i]
      if not seen[it.itemId] then
        local inMail = mailMap[it.itemId] or 0
        local owned = ownedMap[it.itemId] or 0
        local checked = manualMap[it.itemId] == true
        if inMail > 0 or checked then
          local committedQty = (inMail > 0) and math.min(it.quantity or 0, inMail) or (it.quantity or 1)
          seen[it.itemId] = true
          list[#list + 1] = {
            itemId = it.itemId,
            name = it.name,
            qty = (committedQty > 0) and committedQty or (it.quantity or 1),
            inMail = inMail,
            checked = checked,
            owned = owned,
          }
        end
      end
    end
  end
  scan(result.ahShoppingList)
  scan(result.vendorShoppingList)
  return list
end

local function formatMatPreview(items, maxShow)
  local parts = {}
  local limit = math.min(#items, maxShow or 3)
  for i = 1, limit do
    parts[#parts + 1] = string.format("%dx %s", items[i].qty, items[i].name)
  end
  if #items > limit then
    parts[#parts + 1] = string.format("+%d more", #items - limit)
  end
  return table.concat(parts, ", ")
end

function ns.LockCurrentRoute(reason)
  if not ForeverCraftCharDB or not ns.lastResult or not ns.lastResult.steps or #ns.lastResult.steps == 0 then
    return false
  end
  local snap = deepCopy(ns.lastResult)
  snap.phasePlan = nil -- recomputed dynamically on budget/bag updates
  snap.profession = snap.options and snap.options.profession or ForeverCraftCharDB.options.profession
  snap.lockedAt = time and time() or 0
  snap.lockReason = reason or "manual"
  ForeverCraftCharDB.lockedRoute = snap
  ns.pendingChange = nil
  ns.orphanWarning = nil
  ns.lockedScanNotice = nil

  if reason == "auto_purchase" then
    ns.Print("|cfff2c95cRoute auto-locked|r after buying mats so filter changes or AH scans won't strand your purchases. Click |cffeef1f8Unlock|r anytime to re-plan.")
  elseif reason == "auto_check" then
    ns.Print("|cfff2c95cRoute auto-locked|r after checking off a shopping item. Click |cffeef1f8Unlock|r anytime to re-plan.")
  elseif reason == "manual" then
    ns.Print("|cff34d399Route locked!|r Your recipe steps and shopping list are protected while you buy and craft.")
  end

  ns.RecomputeAndRender()
  return true
end

function ns.AutoLockRouteOnPurchase(reason)
  if not ForeverCraftCharDB or ns.IsRouteLocked() then
    return
  end
  if ns.lastResult and ns.lastResult.steps and #ns.lastResult.steps > 0 then
    ns.LockCurrentRoute(reason or "auto_purchase")
  end
end

function ns.UnlockRouteNow(silent)
  if not ForeverCraftCharDB then
    return
  end
  ForeverCraftCharDB.lockedRoute = nil
  ns.pendingChange = nil
  ns.lockedScanNotice = nil
  if not silent then
    ns.Print("Route unlocked — solver is back in live planning mode (owned mats in bags are prioritized).")
  end
  ns.RecomputeAndRender()
end

function ns.RequestUnlockRoute()
  if not ns.IsRouteLocked() then
    return
  end
  local protected = ns.GetProtectedRouteMats(ForeverCraftCharDB.lockedRoute)
  if #protected > 0 then
    ns.pendingChange = {
      label = "Unlock Route",
      isUnlockOnly = true,
      protectedMats = protected,
      applyFn = nil,
    }
    ns.Print("|cfff2c95cWarning:|r You already have/bought mats for this locked route (" .. formatMatPreview(protected, 3) .. "). Confirm Unlock in the window if you want to re-plan.")
    ns.RefreshAllViews()
  else
    ns.UnlockRouteNow(false)
  end
end

--- Guarded option mutation:
--- 1. If the route is LOCKED, NEVER silently rewrite it — show an inline warning banner naming protected mats.
--- 2. If UNLOCKED, detect whether the change orphaned any bought/owned/checked mats and show a warning + [Undo Change]!
function ns.RequestOptionChange(label, applyFn)
  if type(applyFn) ~= "function" then
    return
  end
  if ns.IsRouteLocked() then
    local protected = ns.GetProtectedRouteMats(ForeverCraftCharDB.lockedRoute)
    ns.pendingChange = {
      label = label or "settings",
      isUnlockOnly = false,
      protectedMats = protected,
      applyFn = applyFn,
    }
    if #protected > 0 then
      ns.Print(string.format(
        "|cfff2c95cRoute Locked:|r Switching to %s may leave mats you already bought unused (%s). Confirm at the top of the window to unlock.",
        tostring(label or "this option"),
        formatMatPreview(protected, 3)
      ))
    else
      ns.Print(string.format(
        "|cfff2c95cRoute Locked:|r Confirm 'Unlock & Switch' at the top of the window to change to %s.",
        tostring(label or "this option")
      ))
    end
    ns.RefreshAllViews()
    return
  end

  -- Unlocked Plan Mode: snapshot before change so we can warn & offer 1-click Undo if owned/bought mats get dropped!
  local prevOpts = deepCopy(ForeverCraftCharDB and ForeverCraftCharDB.options or {})
  local prevDisps = deepCopy(ForeverCraftCharDB and ForeverCraftCharDB.itemDispositions or {})
  local prevPins = deepCopy(ForeverCraftCharDB and ForeverCraftCharDB.pinnedSegments or {})
  local prevProtected = ns.GetProtectedRouteMats(ns.lastResult)

  ns.pendingChange = nil
  ns.orphanWarning = nil
  applyFn()
  ns.RecomputeAndRender()

  if #prevProtected > 0 and ns.lastResult then
    local newQtyById = {}
    local function addMap(list)
      if not list then return end
      for i = 1, #list do
        newQtyById[list[i].itemId] = (newQtyById[list[i].itemId] or 0) + (list[i].quantity or 0)
      end
    end
    addMap(ns.lastResult.ahShoppingList)
    addMap(ns.lastResult.vendorShoppingList)

    local orphaned = {}
    for i = 1, #prevProtected do
      local p = prevProtected[i]
      local newNeed = newQtyById[p.itemId] or 0
      -- Warn whenever an item we checked off, bought in mail, or already hold for the previous route is dropped!
      if newNeed == 0 or (p.inMail > 0 and newNeed < p.inMail) then
        orphaned[#orphaned + 1] = p
      end
    end

    if #orphaned > 0 then
      ns.orphanWarning = {
        label = label or "filter change",
        items = orphaned,
        undoFn = function()
          if ForeverCraftCharDB then
            ForeverCraftCharDB.options = prevOpts
            ForeverCraftCharDB.itemDispositions = prevDisps
            ForeverCraftCharDB.pinnedSegments = prevPins
          end
          ns.orphanWarning = nil
          ns.RecomputeAndRender()
        end,
      }
      ns.Print(string.format(
        "|cfff2c95cNote:|r Switching to %s no longer uses %s you already bought or checked off. Click Undo at the top of the window if you want to revert.",
        tostring(label or "this option"),
        formatMatPreview(orphaned, 3)
      ))
      ns.RefreshAllViews()
    end
  end
end

function ns.ConfirmPendingChange()
  local pending = ns.pendingChange
  if not pending then
    return
  end
  ns.pendingChange = nil
  if ForeverCraftCharDB then
    ForeverCraftCharDB.lockedRoute = nil
  end
  ns.lockedScanNotice = nil
  if pending.applyFn then
    pending.applyFn()
  end
  ns.RecomputeAndRender()
end

function ns.CancelPendingChange()
  ns.pendingChange = nil
  ns.RefreshAllViews()
end

function ns.UndoLastRouteChange()
  local w = ns.orphanWarning
  if w and w.undoFn then
    w.undoFn()
  else
    ns.orphanWarning = nil
    ns.RefreshAllViews()
  end
end

function ns.DismissOrphanWarning()
  ns.orphanWarning = nil
  ns.RefreshAllViews()
end

----------------------------------------------------------------------
-- SHOPPING, DISPOSITIONS, EXCLUSIONS & PHASES
----------------------------------------------------------------------
function ns.ToggleManualCheck(itemId)
  if not ForeverCraftCharDB or not itemId then
    return
  end
  ForeverCraftCharDB.manualChecked = ForeverCraftCharDB.manualChecked or {}
  if ForeverCraftCharDB.manualChecked[itemId] then
    ForeverCraftCharDB.manualChecked[itemId] = nil
    ns.RefreshAllViews()
  else
    ForeverCraftCharDB.manualChecked[itemId] = true
    ns.AutoLockRouteOnPurchase("auto_check")
    ns.RefreshAllViews()
  end
end

function ns.RecordInMailPurchase(itemId, qty)
  if not ForeverCraftCharDB or not itemId or not qty or qty <= 0 then
    return
  end
  ForeverCraftCharDB.inMailCounts = ForeverCraftCharDB.inMailCounts or {}
  ForeverCraftCharDB.inMailCounts[itemId] = (ForeverCraftCharDB.inMailCounts[itemId] or 0) + qty
  ns.AutoLockRouteOnPurchase("auto_purchase")
  ns.RefreshAllViews()
end

function ns.ClearInMailCounts()
  if not ForeverCraftCharDB then
    return
  end
  ForeverCraftCharDB.inMailCounts = {}
  ForeverCraftCharDB.extraTopUps = {}
  ns.RefreshAllViews()
end

function ns.ClearManualChecks()
  if not ForeverCraftCharDB then
    return
  end
  ForeverCraftCharDB.manualChecked = {}
  ForeverCraftCharDB.extraTopUps = {}
  ns.RefreshAllViews()
end

function ns.HasShoppingOverrides()
  if not ForeverCraftCharDB then
    return false
  end
  return (type(ForeverCraftCharDB.manualChecked) == "table" and next(ForeverCraftCharDB.manualChecked) ~= nil)
    or (type(ForeverCraftCharDB.extraTopUps) == "table" and next(ForeverCraftCharDB.extraTopUps) ~= nil)
end

function ns.AddExtraTopUp(itemId, qty)
  if not ForeverCraftCharDB or not itemId or not qty or qty <= 0 then
    return
  end
  ForeverCraftCharDB.extraTopUps = ForeverCraftCharDB.extraTopUps or {}
  ForeverCraftCharDB.extraTopUps[itemId] = (ForeverCraftCharDB.extraTopUps[itemId] or 0) + qty
  if ForeverCraftCharDB.manualChecked then
    ForeverCraftCharDB.manualChecked[itemId] = nil
  end
  ns.RefreshAllViews()
end

function ns.ClearExtraTopUps()
  if not ForeverCraftCharDB then
    return
  end
  ForeverCraftCharDB.extraTopUps = {}
  ns.RefreshAllViews()
end

-- Per-Item Output Dispositions (Auto -> Keep -> Vendor -> DE -> AH)
function ns.SetItemDisposition(itemId, mode, itemName)
  if not ForeverCraftCharDB or not itemId then
    return
  end
  local lbl = (itemName or "item") .. " -> " .. tostring(mode or "Auto")
  ns.RequestOptionChange(lbl, function()
    ForeverCraftCharDB.itemDispositions = ForeverCraftCharDB.itemDispositions or {}
    if not mode or mode == "auto" then
      ForeverCraftCharDB.itemDispositions[itemId] = nil
    else
      ForeverCraftCharDB.itemDispositions[itemId] = mode
    end
  end)
end

function ns.CycleItemDisposition(itemId, isDeEligible, itemName)
  if not ForeverCraftCharDB or not itemId then
    return
  end
  local cur = ForeverCraftCharDB.itemDispositions and ForeverCraftCharDB.itemDispositions[itemId] or "auto"
  local order = isDeEligible
    and { "auto", "keep", "vendor", "de", "ah" }
    or { "auto", "keep", "vendor", "ah" }
  local nextMode = order[1]
  for i = 1, #order do
    if order[i] == cur then
      nextMode = order[(i % #order) + 1]
      break
    end
  end
  ns.SetItemDisposition(itemId, nextMode, itemName)
end

function ns.CountItemDispositions()
  local n = 0
  local map = ForeverCraftCharDB and ForeverCraftCharDB.itemDispositions
  if type(map) == "table" then
    for _ in pairs(map) do n = n + 1 end
  end
  return n
end

function ns.ClearItemDispositions()
  if not ForeverCraftCharDB then
    return
  end
  ns.RequestOptionChange("Reset item overrides", function()
    ForeverCraftCharDB.itemDispositions = {}
  end)
end

-- Session AH Mat Exclusions (Skip & Re-Route for 0-listed or price-spiked items!)
function ns.ExcludeItemAndReroute(itemId, itemName)
  if not ForeverCraftCharDB or not itemId then
    return
  end
  local hadLocked = ns.IsRouteLocked()
  ForeverCraftCharDB.excludedItems = ForeverCraftCharDB.excludedItems or {}
  ForeverCraftCharDB.excludedItems[itemId] = true
  if hadLocked then
    ForeverCraftCharDB.lockedRoute = nil
  end
  ns.pendingChange = nil
  ns.RecomputeAndRender()
  if hadLocked then
    -- Re-lock the freshly re-routed plan so previously bought mats stay protected!
    ns.LockCurrentRoute("reroute")
  end
  ns.Print(string.format(
    "|cfff2c95cSkipped & Re-routed around %s|r — updated shopping list to the next-cheapest path.",
    tostring(itemName or ("Item " .. tostring(itemId)))
  ))
end

function ns.CountExcludedItems()
  local n = 0
  local map = ForeverCraftCharDB and ForeverCraftCharDB.excludedItems
  if type(map) == "table" then
    for _ in pairs(map) do n = n + 1 end
  end
  return n
end

function ns.ClearExcludedItems()
  if not ForeverCraftCharDB then
    return
  end
  ns.RequestOptionChange("Restore skipped AH mats", function()
    ForeverCraftCharDB.excludedItems = {}
  end)
end

-- Engine v2: Pinned Step Segments (wrapped in RequestOptionChange for Route Lock + Undo!)
function ns.GetPinnedSegments(professionSlug)
  if not ForeverCraftCharDB or type(ForeverCraftCharDB.pinnedSegments) ~= "table" then
    return {}
  end
  local prof = professionSlug or (ForeverCraftCharDB.options and ForeverCraftCharDB.options.profession)
  return ForeverCraftCharDB.pinnedSegments[prof] or {}
end

function ns.PinStepAlternative(alt)
  if not ForeverCraftCharDB or type(alt) ~= "table" then
    return false
  end
  local fromS = tonumber(alt.fromSkill)
  local toS = tonumber(alt.toSkill)
  local recipeId = tonumber(alt.recipeId)
  if not fromS or not toS or not recipeId or toS <= fromS then
    return false
  end
  local lbl = "Pin " .. tostring(alt.recipeName or ("Recipe " .. tostring(recipeId)))
  ns.RequestOptionChange(lbl, function()
    ForeverCraftCharDB.pinnedSegments = ForeverCraftCharDB.pinnedSegments or {}
    local prof = ForeverCraftCharDB.options and ForeverCraftCharDB.options.profession or "tailoring"
    local existing = ForeverCraftCharDB.pinnedSegments[prof] or {}
    local updated = {}
    for i = 1, #existing do
      local seg = existing[i]
      if seg and (seg.toSkill <= fromS or seg.fromSkill >= toS) then
        updated[#updated + 1] = seg
      end
    end
    updated[#updated + 1] = {
      fromSkill = math.floor(fromS),
      toSkill = math.floor(toS),
      recipeId = math.floor(recipeId),
    }
    table.sort(updated, function(a, b)
      if a.fromSkill ~= b.fromSkill then
        return a.fromSkill < b.fromSkill
      end
      return a.toSkill < b.toSkill
    end)
    ForeverCraftCharDB.pinnedSegments[prof] = updated
  end)
  return true
end

function ns.ClearPinnedSegments(professionSlug)
  if not ForeverCraftCharDB then
    return
  end
  local prof = professionSlug or (ForeverCraftCharDB.options and ForeverCraftCharDB.options.profession)
  ns.RequestOptionChange("Clear pinned steps", function()
    if type(ForeverCraftCharDB.pinnedSegments) == "table" and prof then
      ForeverCraftCharDB.pinnedSegments[prof] = nil
    end
  end)
end

-- Cashflow Phase Helpers
function ns.GetResolvedBudgetCopper(opts)
  local b = opts and tonumber(opts.cashflowBudget) or 0
  if b == -2 then
    -- Live wallet gold ("My Gold"), floor 5g so tiny copper wallets still build sane phases
    local money = ns.PlayerSync and ns.PlayerSync.GetPlayerMoney() or 0
    return math.max(50000, money)
  end
  return b
end

function ns.SetCashflowBudget(budgetCopper)
  if not ForeverCraftCharDB or not ForeverCraftCharDB.options then
    return
  end
  -- Changing phase budget does NOT alter recipes; it only partitions the shopping/vendoring loops!
  ForeverCraftCharDB.options.cashflowBudget = tonumber(budgetCopper) or 0
  ForeverCraftCharDB.options.activePhaseIdx = 1
  ns.RecomputeAndRender()
end

function ns.SetActivePhase(phaseIdx)
  if not ForeverCraftCharDB or not ForeverCraftCharDB.options then
    return
  end
  ForeverCraftCharDB.options.activePhaseIdx = math.max(1, math.floor(tonumber(phaseIdx) or 1))
  ns.RefreshAllViews()
end

function ns.GetActivePhase(result)
  local plan = result and result.phasePlan
  if not plan or not plan.phases or #plan.phases == 0 then
    return nil
  end
  local opts = ForeverCraftCharDB and ForeverCraftCharDB.options
  local idx = (opts and opts.activePhaseIdx) or 1
  if idx < 1 or idx > #plan.phases then
    idx = 1
  end
  return plan.phases[idx], idx, #plan.phases
end

function ns.GetActiveShoppingLists(result)
  if not result then
    return {}, {}, nil
  end
  local phase = ns.GetActivePhase(result)
  if phase and result.phasePlan and #result.phasePlan.phases > 1 then
    return phase.ahShoppingList or {}, phase.vendorShoppingList or {}, phase
  end
  return result.ahShoppingList or {}, result.vendorShoppingList or {}, phase
end

--- Publish this character's remaining shopping needs to account-wide SavedVariables
--- so Bank Alts see a 1-click "Attach Mats for <Crafter>" strip at the Mailbox!
local function publishAltNeeds(result)
  if type(ForeverCraftDB) ~= "table" or not ns.PlayerSync or not result then
    return
  end
  ForeverCraftDB.altActiveRoutes = ForeverCraftDB.altActiveRoutes or {}
  local rfKey = ns.PlayerSync.GetRealmFactionKey()
  ForeverCraftDB.altActiveRoutes[rfKey] = ForeverCraftDB.altActiveRoutes[rfKey] or {}
  local me = ns.PlayerSync.GetCurrentCharacterName()

  local ahList, vendorList = ns.GetActiveShoppingLists(result)
  local needed = {}
  local anyNeeded = false
  local function addNeed(list)
    for i = 1, #list do
      local it = list[i]
      -- Compute personal bags+bank+mail deficit (excluding other alts so alts know what to mail!)
      local myOwned = (ns.PlayerSync.GetOwnedCounts(false)[it.itemId] or 0)
      local inMail = (ForeverCraftCharDB and ForeverCraftCharDB.inMailCounts and ForeverCraftCharDB.inMailCounts[it.itemId]) or 0
      local short = math.max(0, (it.quantity or 0) - myOwned - inMail)
      if short > 0 then
        needed[it.itemId] = { qty = short, name = it.name }
        anyNeeded = true
      end
    end
  end
  addNeed(ahList)
  addNeed(vendorList)

  if anyNeeded then
    ForeverCraftDB.altActiveRoutes[rfKey][me] = {
      profession = result.options and result.options.profession or "tailoring",
      isLocked = ns.IsRouteLocked(),
      updatedAt = time and time() or 0,
      needed = needed,
    }
  else
    ForeverCraftDB.altActiveRoutes[rfKey][me] = nil
  end
end

local function formatLearnedSummary()
  if not ns.PlayerSync or not ns.PROFESSIONS then
    return ""
  end
  local learned = ns.PlayerSync.GetLearnedProfessions()
  local parts = {}
  for i = 1, #ns.PROFESSIONS do
    local p = ns.PROFESSIONS[i]
    local rec = learned[p.slug]
    if rec then
      parts[#parts + 1] = string.format("%s %d/%d", p.name, rec.skill, rec.maxSkill)
    end
  end
  return table.concat(parts, ", ")
end

local function countOwnedEntries()
  if not ns.PlayerSync then
    return 0
  end
  local owned = getOwnedForOptions(ForeverCraftCharDB and ForeverCraftCharDB.options)
  local n = 0
  for _ in pairs(owned) do
    n = n + 1
  end
  return n
end

--- Sync character skills, bags, and faction.
--- Never hijacks the user's selected profession tab or breaks a locked route.
function ns.SyncCharacterToWizard(isUserTriggered, allowInitialPick)
  if not ns.PlayerSync or not ForeverCraftCharDB then
    return nil
  end
  ns.PlayerSync.RefreshSkills()
  ns.PlayerSync.RefreshBags()
  if ns.RefreshDefaultSnapshotForPlayer then
    ns.RefreshDefaultSnapshotForPlayer()
  end

  local opts = ForeverCraftCharDB.options
  local currentSkill, currentMax = ns.PlayerSync.GetProfessionSkill(opts.profession)

  if allowInitialPick and not ForeverCraftCharDB.initialized then
    local firstProf, firstSkill = ns.PlayerSync.GetFirstLearnedProfession()
    if not currentSkill and firstProf then
      opts.profession = firstProf
      currentSkill = firstSkill
      local _, m = ns.PlayerSync.GetProfessionSkill(firstProf)
      currentMax = m
    end
    if currentSkill or firstProf then
      ForeverCraftCharDB.initialized = true
    end
  end

  local matchedProf = currentSkill ~= nil
  if currentSkill and (opts.autoSkill or isUserTriggered) and not ns.IsRouteLocked() then
    if currentSkill < opts.toSkill then
      opts.fromSkill = math.max(1, math.min(299, currentSkill))
    elseif isUserTriggered and currentSkill < 300 then
      opts.fromSkill = math.max(1, math.min(299, currentSkill))
      opts.toSkill = 300
    end
  end

  ns.RecomputeAndRender()

  local pMeta = ns.PROFESSION_MAP and ns.PROFESSION_MAP[opts.profession]
  local pName = pMeta and pMeta.name or opts.profession
  local matCount = countOwnedEntries()
  local learnedSummary = formatLearnedSummary()
  local faction = ns.PlayerSync.GetPlayerFaction()
  local factionLbl = (faction == "horde") and "Horde" or "Alliance"

  if isUserTriggered then
    local lockSuffix = ns.IsRouteLocked() and " (Route Locked)" or ""
    if matchedProf then
      ns.Print(string.format(
        "Synced |cff34d399%s (%d/%d)|r · %d item stacks in bags/bank (%s)%s.",
        pName,
        currentSkill,
        currentMax or 300,
        matCount,
        factionLbl,
        lockSuffix
      ))
    elseif learnedSummary ~= "" then
      ns.Print(string.format(
        "|cfff2c95c%s|r not learned on this character — kept tab & synced %d bag/bank items. (Learned: %s)",
        pName,
        matCount,
        learnedSummary
      ))
    else
      ns.Print(string.format(
        "No crafting professions detected on this character — synced %d bag/bank items (%s).",
        matCount,
        factionLbl
      ))
    end
  end

  return {
    matchedProf = matchedProf,
    profName = pName,
    skill = currentSkill,
    maxSkill = currentMax,
    matCount = matCount,
    learnedSummary = learnedSummary,
  }
end

function ns.RefreshAllViews()
  local result = ns.lastResult
  if not result and ns.DataPackLoaded then
    return
  end
  if ns.UI and ns.UI.IsShown and ns.UI.IsShown() then
    ns.UI.Render(result)
  end
  if result and ns.AHDrawer and ns.AHDrawer.Refresh then
    ns.AHDrawer.Refresh(result)
  end
  if result and ns.CraftCompanion and ns.CraftCompanion.Refresh then
    ns.CraftCompanion.Refresh(result)
  end
end

function ns.RecomputeAndRender()
  if not ForeverCraftCharDB or not ns.Solver or not ns.PriceSource then
    return
  end
  if not ns.DataPackLoaded then
    ns.lastResult = nil
    ns.RefreshAllViews()
    return
  end

  local opts = ForeverCraftCharDB.options
  local owned = getOwnedForOptions(opts)
  local result

  if ns.IsRouteLocked(opts.profession) then
    -- Serve frozen locked route (recipes & quantities never drift), updating live owned counts & phases!
    result = deepCopy(ForeverCraftCharDB.lockedRoute)
    result.isLocked = true
    result.options.useBags = opts.useBags
    result.options.bagAware = (opts.useBags == true) and (opts.bagAware == true)
    result.options.useAlts = opts.useAlts
    local bagSavings = 0
    local function refreshOwned(list)
      if not list then return end
      for i = 1, #list do
        local it = list[i]
        it.owned = owned[it.itemId] or 0
        it.toBuy = opts.useBags and math.max(0, (it.quantity or 0) - it.owned) or (it.quantity or 0)
        it.remainingCost = (it.unitPrice or 0) * it.toBuy
        bagSavings = bagSavings + ((it.totalCost or 0) - it.remainingCost)
      end
    end
    refreshOwned(result.ahShoppingList)
    refreshOwned(result.vendorShoppingList)
    if result.totals then
      result.totals.bagSavings = bagSavings
      result.totals.outOfPocketNet = (result.totals.netCost or 0) - (opts.useBags and bagSavings or 0)
    end
  else
    local faction = ns.PlayerSync and ns.PlayerSync.GetPlayerFaction() or "alliance"
    local profPins = ForeverCraftCharDB.pinnedSegments and ForeverCraftCharDB.pinnedSegments[opts.profession] or nil
    local solverOpts = {
      profession = opts.profession,
      fromSkill = opts.fromSkill,
      toSkill = opts.toSkill,
      faction = faction,
      workingOvertimeRank = opts.workingOvertimeRank,
      vendorDiscountPct = opts.vendorDiscountPct,
      trainerOnly = opts.trainerOnly,
      greenTolerance = opts.greenTolerance,
      rngRisk = opts.rngRisk,
      includeAhResale = opts.includeAhResale,
      includeVendorSellBack = opts.includeVendorSellBack ~= false,
      timeValueGoldPerHour = opts.timeValueGoldPerHour,
      includeDisenchant = opts.includeDisenchant,
      deRisk = opts.deRisk,
      extraMatBufferPct = opts.extraMatBufferPct or 0,
      maxRecipes = opts.maxRecipes,
      goldSpeed = opts.goldSpeed,
      afkWeight = opts.afkWeight,
      pinnedSegments = (type(profPins) == "table" and #profPins > 0) and profPins or nil,
      useBags = opts.useBags,
      bagAware = (opts.useBags == true) and (opts.bagAware == true),
      itemDispositions = ForeverCraftCharDB.itemDispositions,
      excludedItems = ForeverCraftCharDB.excludedItems,
    }
    local priceLookup, sourceKind = ns.PriceSource.BuildPriceLookup()
    result = ns.Solver.OptimizeRoute(priceLookup, sourceKind, solverOpts, owned)
    result.isLocked = false
  end

  -- Partition into Cashflow Phases & attach Pre-Flight Readiness checks
  local budgetCopper = ns.GetResolvedBudgetCopper(opts)
  local freeSlots = ns.PlayerSync and ns.PlayerSync.GetFreeBagSlots() or 24
  result.phasePlan = ns.Solver.PartitionPhases(result, budgetCopper, freeSlots, owned)
  if opts.activePhaseIdx and result.phasePlan and result.phasePlan.phases then
    if opts.activePhaseIdx > #result.phasePlan.phases then
      opts.activePhaseIdx = math.max(1, #result.phasePlan.phases)
    end
  end

  local playerLevel = ns.PlayerSync and ns.PlayerSync.GetPlayerLevel() or nil
  result.preFlightAlerts = ns.Solver.GetPreFlightChecks(result, owned, playerLevel)

  ns.lastResult = result
  ns.currentResult = result
  publishAltNeeds(result)
  ns.RefreshAllViews()
end

ns.lastScanProgress = nil
function ns.OnScanProgress(progress)
  ns.lastScanProgress = progress
  if ns.UI and ns.UI.UpdateScanProgress then
    ns.UI.UpdateScanProgress(progress)
  end
  if ns.AHDrawer and ns.AHDrawer.UpdateScanProgress then
    ns.AHDrawer.UpdateScanProgress(progress)
  end
end

function ns.OnPricesUpdated()
  if ns.IsRouteLocked() then
    ns.lockedScanNotice = "AH prices updated. Route stayed locked to protect bought mats (click Unlock to re-optimize)."
    ns.Print("|cfff2c95cAH prices saved.|r Your active route stayed |cff34d399Locked|r so bought mats aren't stranded (click Unlock to re-optimize).")
  end
  ns.RecomputeAndRender()
end

function ns.OnDataPackLoaded()
  if ForeverCraftCharDB then
    ns.SyncCharacterToWizard(false, true)
  end
end

function ns.OnPlayerSynced(reason)
  if not ForeverCraftCharDB then
    return
  end
  local opts = ForeverCraftCharDB.options

  if reason == "init" then
    ns.SyncCharacterToWizard(false, true)
    if ForeverCraftCharDB.miniShown and ns.CraftCompanion and ns.CraftCompanion.ShowMini then
      ns.CraftCompanion.ShowMini()
    end
    return
  end

  if reason == "zone" then
    ns.RefreshAllViews()
    return
  end

  if not ForeverCraftCharDB.initialized and (reason == "skill" or reason == "tradeskill_show") then
    ns.SyncCharacterToWizard(false, true)
  end

  if reason == "tradeskill_show" and ns.CraftCompanion and ns.CraftCompanion.SetTradeSkillOpen then
    ns.CraftCompanion.SetTradeSkillOpen(true)
  end

  if (reason == "skill" or reason == "tradeskill_show") and ns.PlayerSync then
    local liveSkill = ns.PlayerSync.GetProfessionSkill(opts.profession)
    if ns.CraftCompanion and ns.CraftCompanion.OnSkillChanged then
      ns.CraftCompanion.OnSkillChanged(opts.profession, liveSkill, reason)
    end
    if not ns.IsRouteLocked() and opts.autoSkill and liveSkill and liveSkill < opts.toSkill then
      opts.fromSkill = math.max(1, math.min(299, liveSkill))
    end
    -- Auto-unlock when player reaches their locked target skill!
    if ns.IsRouteLocked() and liveSkill and ForeverCraftCharDB.lockedRoute and ForeverCraftCharDB.lockedRoute.options then
      if liveSkill >= (ForeverCraftCharDB.lockedRoute.options.toSkill or 300) then
        ns.Print("|cff34d399Target skill reached!|r Locked route complete.")
      end
    end
  end

  local needsCompute = (ns.UI and ns.UI.IsShown and ns.UI.IsShown())
    or (ns.AHDrawer and ns.AHDrawer.IsActive and ns.AHDrawer.IsActive())
    or (ns.CraftCompanion and ns.CraftCompanion.IsActive and ns.CraftCompanion.IsActive())
    or (reason == "skill" or reason == "tradeskill_show" or reason == "bags")

  if needsCompute then
    ns.RecomputeAndRender()
  end
end

local function registerSlashCommands()
  SLASH_FOREVERCRAFT1 = "/fc"
  SLASH_FOREVERCRAFT2 = "/forevercraft"
  SlashCmdList["FOREVERCRAFT"] = function(msg)
    local cmd = (msg or ""):lower():match("^%s*(%S*)")
    if cmd == "scan" then
      local opts = ForeverCraftCharDB and ForeverCraftCharDB.options
      ns.PriceSource.StartScan(opts and opts.profession or "tailoring", false)
    elseif cmd == "scanfast" or cmd == "scanprof" then
      local opts = ForeverCraftCharDB and ForeverCraftCharDB.options
      ns.PriceSource.StartScan(opts and opts.profession or "tailoring", true)
    elseif cmd == "sync" then
      ns.SyncCharacterToWizard(true, false)
      ns.UI.Show()
    elseif cmd == "lock" then
      if not ns.lastResult then ns.RecomputeAndRender() end
      ns.LockCurrentRoute("manual")
    elseif cmd == "unlock" then
      ns.RequestUnlockRoute()
      ns.UI.Show()
    elseif cmd == "mini" then
      if ns.CraftCompanion and ns.CraftCompanion.ToggleMini then
        ns.CraftCompanion.ToggleMini()
      end
    elseif cmd == "trainer" or cmd == "pin" then
      if not ns.lastResult then
        ns.RecomputeAndRender()
      end
      if ns.Waypoints and ns.lastResult then
        local opts = ForeverCraftCharDB and ForeverCraftCharDB.options
        local liveSkill, liveMaxSkill = nil, nil
        if ns.PlayerSync and opts then
          liveSkill, liveMaxSkill = ns.PlayerSync.GetProfessionSkill(opts.profession)
        end
        local tr = ns.Waypoints.GetNextTrainer(ns.lastResult, liveSkill, liveMaxSkill)
        if tr then
          local fac = ns.PlayerSync and ns.PlayerSync.GetPlayerFaction() or "alliance"
          ns.Waypoints.PinTrainer(tr, fac, IsShiftKeyDown and IsShiftKeyDown())
        else
          ns.Print("No upcoming trainer milestone in your current route.")
        end
      end
    elseif cmd == "export" or cmd == "import" then
      ns.UI.Show()
      ns.UI.OpenModal("config")
    elseif cmd == "reset" then
      if ForeverCraftDB then
        ForeverCraftDB.framePos = nil
        ForeverCraftDB.miniPos = nil
        ForeverCraftDB.minimapAngle = 220
      end
      if ns.MinimapButton and ns.MinimapButton.UpdatePosition then
        ns.MinimapButton.UpdatePosition(220)
      end
      if ns.UI and ns.UI.ResetPosition then
        ns.UI.ResetPosition()
      end
      if ns.CraftCompanion and ns.CraftCompanion.ResetMiniPosition then
        ns.CraftCompanion.ResetMiniPosition()
      end
      ns.Print("Window, Mini-HUD & minimap button positions reset.")
    elseif cmd == "help" then
      ns.Print("Commands: /fc (toggle), /fc lock, /fc unlock, /fc mini, /fc trainer, /fc scan, /fc sync, /fc export, /fc reset")
    else
      ns.UI.Toggle()
    end
  end
end

local function safeInit(label, fn)
  if type(fn) ~= "function" then
    return
  end
  local ok, err = pcall(fn)
  if not ok then
    ns.Print("|cffff6b6b" .. label .. " init warning:|r " .. tostring(err))
  end
end

if CreateFrame then
  local boot = CreateFrame("Frame")
  ns.SafeRegisterEvent(boot, "ADDON_LOADED")
  boot:SetScript("OnEvent", function(self, _, loadedName)
    if loadedName ~= addonName then
      return
    end
    self:UnregisterEvent("ADDON_LOADED")
    initSavedVariables()
    -- Attempt to load ForeverCraft_Data if installed as optional/LOD sibling
    if not ns.DataPackLoaded then
      if C_AddOns and C_AddOns.LoadAddOn then
        pcall(C_AddOns.LoadAddOn, "ForeverCraft_Data")
      elseif LoadAddOn then
        pcall(LoadAddOn, "ForeverCraft_Data")
      end
    end
    registerSlashCommands()
    if ns.MinimapButton then
      safeInit("MinimapButton", ns.MinimapButton.Init)
    end
    if ns.PriceSource then
      safeInit("PriceSource", ns.PriceSource.Init)
    end
    if ns.PlayerSync then
      safeInit("PlayerSync", ns.PlayerSync.Init)
    end
    if ns.AHDrawer then
      safeInit("AHDrawer", ns.AHDrawer.Init)
    end
    if ns.CraftCompanion then
      safeInit("CraftCompanion", ns.CraftCompanion.Init)
    end
    local packNote = ns.DataPackLoaded and "Data Pack active" or "No Data Pack loaded"
    ns.Print("Loaded v" .. tostring(ns.ADDON_VERSION or "1.4.0") .. " (" .. packNote .. ") - click |cfff2c95cFC|r minimap button or type |cffeef1f8/fc|r.")
  end)
end
