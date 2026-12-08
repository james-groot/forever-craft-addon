-- Core.lua — Forever Craft lifecycle, SavedVariables defaults, event orchestration & slash commands
local addonName, ns = ...

local DEFAULT_OPTIONS = {
  profession = "tailoring",
  fromSkill = 1,
  toSkill = 230,
  workingOvertimeRank = 5,
  vendorDiscountPct = 0,
  trainerOnly = true,
  greenTolerance = "full",
  rngRisk = "expected",
  includeAhResale = false,
  timeValueGoldPerHour = 0,
  includeDisenchant = false,
  deRisk = "expected",
  useBags = true,
  autoSkill = true,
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
  if type(ForeverCraftCharDB.options) ~= "table" then
    ForeverCraftCharDB.options = {}
  end
  for k, v in pairs(DEFAULT_OPTIONS) do
    if ForeverCraftCharDB.options[k] == nil then
      ForeverCraftCharDB.options[k] = v
    end
  end
  if type(ForeverCraftCharDB.bankCounts) ~= "table" then
    ForeverCraftCharDB.bankCounts = {}
  end
end

function ns.SyncCharacterToWizard(switchToLearnedProf)
  if not ns.PlayerSync or not ForeverCraftCharDB then
    return
  end
  ns.PlayerSync.RefreshSkills()
  ns.PlayerSync.RefreshBags()

  local opts = ForeverCraftCharDB.options
  local currentSkill = ns.PlayerSync.GetProfessionSkill(opts.profession)

  if switchToLearnedProf and not currentSkill then
    local firstProf, firstSkill = ns.PlayerSync.GetFirstLearnedProfession()
    if firstProf then
      opts.profession = firstProf
      currentSkill = firstSkill
    end
  end

  if currentSkill and (opts.autoSkill or switchToLearnedProf) then
    if currentSkill < 300 then
      opts.fromSkill = math.max(1, math.min(299, currentSkill))
      if opts.toSkill <= opts.fromSkill then
        opts.toSkill = 300
      end
    end
  end

  ns.RecomputeAndRender()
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

  if ns.UI and ns.UI.IsShown() then
    ns.UI.Render(result)
  end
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
    ns.SyncCharacterToWizard(true)
    return
  end
  if reason == "skill" and opts.autoSkill and ns.PlayerSync then
    local liveSkill = ns.PlayerSync.GetProfessionSkill(opts.profession)
    if liveSkill and liveSkill < 300 then
      opts.fromSkill = math.max(1, math.min(299, liveSkill))
      if opts.toSkill <= opts.fromSkill then
        opts.toSkill = 300
      end
    end
  end
  if ns.UI and ns.UI.IsShown() then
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
      ns.SyncCharacterToWizard(true)
      ns.UI.Show()
      ns.Print("Synced character professions, skill level, and bags.")
    elseif cmd == "export" or cmd == "import" then
      ns.UI.Show()
      ns.UI.OpenModal("config")
    elseif cmd == "reset" then
      if ForeverCraftDB then
        ForeverCraftDB.framePos = nil
        ForeverCraftDB.minimapAngle = 220
      end
      if ns.MinimapButton and ns.MinimapButton.UpdatePosition then
        ns.MinimapButton.UpdatePosition(220)
      end
      if ns.UI and ns.UI.ResetPosition then
        ns.UI.ResetPosition()
      end
      ns.Print("Window & minimap button position reset.")
    elseif cmd == "help" then
      ns.Print("Commands: /fc (toggle), /fc scan (live AH scan), /fc scanprof (targeted mat scan), /fc sync, /fc export, /fc reset")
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
    ns.Print("Loaded v" .. tostring(ns.ADDON_VERSION or "1.0.1") .. " - click the |cfff2c95cFC|r minimap button or type |cffeef1f8/fc|r.")
  end)
end
