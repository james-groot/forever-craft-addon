-- Core.lua — Forever Craft lifecycle, SavedVariables persistence, shopping state,
-- event orchestration, and slash commands.
local addonName, ns = ...

local DEFAULT_OPTIONS = {
  profession = "tailoring",
  fromSkill = 1,
  toSkill = 230,
  workingOvertimeRank = 5,
  vendorDiscountPct = 0,
  trainerOnly = true,
  greenTolerance = "full",
  rngRisk = "safe",
  includeAhResale = false,
  timeValueGoldPerHour = 0,
  includeDisenchant = false,
  deRisk = "expected",
  useBags = true,
  autoSkill = true,
  autoStopCraft = true,
  hideDoneShop = false,
}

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

local function initSavedVariables()
  if type(ForeverCraftDB) ~= "table" then
    ForeverCraftDB = {}
  end
  if type(ForeverCraftDB.scans) ~= "table" then
    ForeverCraftDB.scans = {}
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
end

--- Unified shopping item status combining bags+bank, session AH purchases in mail,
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

function ns.ToggleManualCheck(itemId)
  if not ForeverCraftCharDB or not itemId then
    return
  end
  ForeverCraftCharDB.manualChecked = ForeverCraftCharDB.manualChecked or {}
  if ForeverCraftCharDB.manualChecked[itemId] then
    ForeverCraftCharDB.manualChecked[itemId] = nil
  else
    ForeverCraftCharDB.manualChecked[itemId] = true
  end
  ns.RefreshAllViews()
end

function ns.RecordInMailPurchase(itemId, qty)
  if not ForeverCraftCharDB or not itemId or not qty or qty <= 0 then
    return
  end
  ForeverCraftCharDB.inMailCounts = ForeverCraftCharDB.inMailCounts or {}
  ForeverCraftCharDB.inMailCounts[itemId] = (ForeverCraftCharDB.inMailCounts[itemId] or 0) + qty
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
  local owned = ns.PlayerSync.GetOwnedCounts()
  local n = 0
  for _ in pairs(owned) do
    n = n + 1
  end
  return n
end

--- Sync character skills, bags, and faction.
--- Never hijacks the user's selected profession tab — only auto-picks a profession on first-time init.
function ns.SyncCharacterToWizard(isUserTriggered, allowInitialPick)
  if not ns.PlayerSync or not ForeverCraftCharDB then
    return nil
  end
  ns.PlayerSync.RefreshSkills()
  ns.PlayerSync.RefreshBags()

  local opts = ForeverCraftCharDB.options
  local currentSkill, currentMax = ns.PlayerSync.GetProfessionSkill(opts.profession)

  -- Only pick a learned profession automatically on brand-new first-time setup
  -- (retry on first SKILL_LINES_CHANGED if cold login fired before GetProfessions populated)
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
  if currentSkill and (opts.autoSkill or isUserTriggered) then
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
    if matchedProf then
      ns.Print(string.format(
        "Synced |cff34d399%s (%d/%d)|r · %d item stacks in bags/bank (%s).",
        pName,
        currentSkill,
        currentMax or 300,
        matCount,
        factionLbl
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
  if not result then
    return
  end
  if ns.UI and ns.UI.IsShown and ns.UI.IsShown() then
    ns.UI.Render(result)
  end
  if ns.AHDrawer and ns.AHDrawer.Refresh then
    ns.AHDrawer.Refresh(result)
  end
  if ns.CraftCompanion and ns.CraftCompanion.Refresh then
    ns.CraftCompanion.Refresh(result)
  end
end

function ns.RecomputeAndRender()
  if not ForeverCraftCharDB or not ns.Solver or not ns.PriceSource then
    return
  end
  local opts = ForeverCraftCharDB.options
  local faction = ns.PlayerSync and ns.PlayerSync.GetPlayerFaction() or "alliance"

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
    timeValueGoldPerHour = opts.timeValueGoldPerHour,
    includeDisenchant = opts.includeDisenchant,
    deRisk = opts.deRisk,
    useBags = opts.useBags,
  }

  local priceLookup, sourceKind = ns.PriceSource.BuildPriceLookup()
  local owned = ns.PlayerSync and ns.PlayerSync.GetOwnedCounts() or {}
  local result = ns.Solver.OptimizeRoute(priceLookup, sourceKind, solverOpts, owned)
  ns.lastResult = result

  ns.RefreshAllViews()
end

function ns.OnPricesUpdated()
  ns.RecomputeAndRender()
end

function ns.OnPlayerSynced(reason)
  if not ForeverCraftCharDB then
    return
  end
  local opts = ForeverCraftCharDB.options

  if reason == "init" then
    ns.SyncCharacterToWizard(false, true)
    -- Restore Mini-HUD if the player left it open last session
    if ForeverCraftCharDB.miniShown and ns.CraftCompanion and ns.CraftCompanion.ShowMini then
      ns.CraftCompanion.ShowMini()
    end
    return
  end

  if reason == "zone" then
    -- Continent/zone changed (e.g. took a boat/portal): refresh travel routes if visible
    ns.RefreshAllViews()
    return
  end

  -- Complete deferred first-time profession pick if cold login had empty GetProfessions()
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
    -- Never overwrite an alt's custom toSkill (e.g. 230/250/275) to 300 on passive autoSkill updates!
    if opts.autoSkill and liveSkill and liveSkill < opts.toSkill then
      opts.fromSkill = math.max(1, math.min(299, liveSkill))
    end
  end

  local needsCompute = (ns.UI and ns.UI.IsShown and ns.UI.IsShown())
    or (ns.AHDrawer and ns.AHDrawer.IsActive and ns.AHDrawer.IsActive())
    or (ns.CraftCompanion and ns.CraftCompanion.IsActive and ns.CraftCompanion.IsActive())
    or (reason == "skill" or reason == "tradeskill_show")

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
      ns.Print("Commands: /fc (toggle), /fc mini (toggle Mini-HUD), /fc trainer (pin next trainer), /fc scan (AH scan), /fc sync, /fc export, /fc reset")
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
    -- Register slash commands & minimap button first so /fc is always reachable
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
    ns.Print("Loaded v" .. tostring(ns.ADDON_VERSION or "1.2.0") .. " - click |cfff2c95cFC|r minimap button or type |cffeef1f8/fc|r.")
  end)
end
