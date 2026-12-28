-- Engine.lua — Forever Craft Data Pack registration bridge and default empty tables.
-- Keeps the Lua 5.1 addon engine 100% free, open-source, and decoupled from external
-- recipe, item, price, and route Data Packs (e.g. ForeverCraft_Data).
local _, ns = ...

ns.ADDON_VERSION = "1.4.0"
ns.ENGINE_API_VERSION = 2
ns.DATA_PACK_VERSION = nil
ns.DATA_GENERATED_AT = nil
ns.SNAPSHOT_UPDATED_AT = nil
ns.SNAPSHOT_HOUSE = nil
ns.DataPackLoaded = false
ns.DataPackMeta = nil

-- Safe empty defaults until a Data Pack registers
ns.PROFESSIONS = {}
ns.PROFESSION_MAP = {}
ns.PROFESSION_BY_NAME = {}
ns.ALT_PRESETS = {}
ns.BALANCE_PRESETS = {
  { id = "fastest", label = "Fastest", greenTolerance = "none", trainerOnly = true, rngRisk = "safe" },
  { id = "balanced", label = "Balanced", greenTolerance = "full", trainerOnly = true, rngRisk = "safe" },
  { id = "cheapest", label = "Cheapest", greenTolerance = "full", trainerOnly = false, rngRisk = "expected" },
}
ns.V2_BALANCE_PRESETS = {
  { id = "afk", label = "Most AFK", goldSpeed = 0, afkWeight = 100, useMinRecipes = true },
  { id = "balanced", label = "Balanced", goldSpeed = 50, afkWeight = 35, useMinRecipes = false },
  { id = "cheapest", label = "Cheapest", goldSpeed = 0, afkWeight = 0, useMinRecipes = false },
  { id = "fastest", label = "Fastest", goldSpeed = 100, afkWeight = 0, useMinRecipes = false },
}
ns.ENCHANTING_ROD_MILESTONES = {}
ns.PROFESSION_TOOLS = {}
ns.ARTISAN_QUESTS = {}
ns.ZONE_ROUTING = {}
ns.TRANSIT_HUBS = {}
ns.Items = {}
ns.RecipesByProfession = {}
ns.ScanItemsByProfession = {}
ns.PriceSnapshots = {}
ns.DefaultPrices = {
  house = "none",
  updatedAt = "",
  source = "blizzard",
  itemCount = 0,
  prices = {},
}

local function resolveRegionalSnapshot(snapshots, fallback)
  local validFallback = (type(fallback) == "table" and type(fallback.prices) == "table") and fallback or nil
  if type(snapshots) ~= "table" or next(snapshots) == nil then
    return validFallback
  end
  local region = "eu"
  if GetCurrentRegionName then
    local ok, reg = pcall(GetCurrentRegionName)
    if ok and type(reg) == "string" then
      local lower = reg:lower()
      if lower == "us" or lower == "eu" then
        region = lower
      end
    end
  end
  local faction = "alliance"
  if UnitFactionGroup then
    local ok, fac = pcall(UnitFactionGroup, "player")
    if ok and fac == "Horde" then
      faction = "horde"
    end
  end
  -- Prefer PvP snapshot for player's region + faction, then Normal, then any matching region, then fallback
  local candidates = (faction == "horde")
    and { region .. "-113", region .. "-114", "eu-113", "eu-110", "us-113", "us-110" }
    or { region .. "-110", region .. "-111", "eu-110", "us-110", "eu-113" }
  for i = 1, #candidates do
    local snap = snapshots[candidates[i]]
    if snap and snap.prices then
      return snap
    end
  end
  if validFallback then
    return validFallback
  end
  for _, snap in pairs(snapshots) do
    if type(snap) == "table" and type(snap.prices) == "table" then
      return snap
    end
  end
  return validFallback
end

--- Register an external Data Pack (e.g. ForeverCraft_Data) into the engine.
function ns.RegisterDataPack(pack)
  if type(pack) ~= "table" then
    return false
  end

  if type(pack.version) == "string" then
    ns.DATA_PACK_VERSION = pack.version
  end
  if type(pack.generatedAt) == "string" then
    ns.DATA_GENERATED_AT = pack.generatedAt
  end

  if type(pack.PROFESSIONS) == "table" then
    ns.PROFESSIONS = pack.PROFESSIONS
    ns.PROFESSION_MAP = {}
    ns.PROFESSION_BY_NAME = {}
    for i = 1, #ns.PROFESSIONS do
      local p = ns.PROFESSIONS[i]
      if p and p.slug then
        ns.PROFESSION_MAP[p.slug] = p
      end
      if p and p.name then
        ns.PROFESSION_BY_NAME[p.name] = p
      end
    end
  end

  if type(pack.ALT_PRESETS) == "table" then
    ns.ALT_PRESETS = pack.ALT_PRESETS
  end
  if type(pack.BALANCE_PRESETS) == "table" then
    ns.BALANCE_PRESETS = pack.BALANCE_PRESETS
  end
  if type(pack.ENCHANTING_ROD_MILESTONES) == "table" then
    ns.ENCHANTING_ROD_MILESTONES = pack.ENCHANTING_ROD_MILESTONES
  end
  if type(pack.PROFESSION_TOOLS) == "table" then
    ns.PROFESSION_TOOLS = pack.PROFESSION_TOOLS
  end
  if type(pack.ARTISAN_QUESTS) == "table" then
    ns.ARTISAN_QUESTS = pack.ARTISAN_QUESTS
  end
  if type(pack.ZONE_ROUTING) == "table" then
    ns.ZONE_ROUTING = pack.ZONE_ROUTING
  end
  if type(pack.TRANSIT_HUBS) == "table" then
    ns.TRANSIT_HUBS = pack.TRANSIT_HUBS
  end
  if type(pack.Items) == "table" then
    ns.Items = pack.Items
  end
  if type(pack.RecipesByProfession) == "table" then
    ns.RecipesByProfession = pack.RecipesByProfession
  end
  if type(pack.ScanItemsByProfession) == "table" then
    ns.ScanItemsByProfession = pack.ScanItemsByProfession
  end
  if type(pack.PriceSnapshots) == "table" then
    ns.PriceSnapshots = pack.PriceSnapshots
  end

  local picked = resolveRegionalSnapshot(pack.PriceSnapshots, pack.DefaultPrices)
  if type(picked) == "table" and type(picked.prices) == "table" then
    ns.DefaultPrices = picked
    ns.SNAPSHOT_UPDATED_AT = picked.updatedAt or pack.snapshotUpdatedAt
    ns.SNAPSHOT_HOUSE = picked.house or pack.snapshotHouse
  end

  local hasRecipes = false
  for _, list in pairs(ns.RecipesByProfession) do
    if type(list) == "table" and #list > 0 then
      hasRecipes = true
      break
    end
  end

  ns.DataPackLoaded = hasRecipes and (#ns.PROFESSIONS > 0)
  ns.DataPackMeta = {
    name = pack.name or "Forever Craft Data Pack",
    version = ns.DATA_PACK_VERSION or ns.ADDON_VERSION,
    generatedAt = ns.DATA_GENERATED_AT,
    recipeCount = pack.recipeCount or 0,
    itemCount = pack.itemCount or 0,
  }

  if ns.DataPackLoaded and ns.OnDataPackLoaded then
    ns.OnDataPackLoaded()
  end
  return ns.DataPackLoaded
end

function ns.RefreshDefaultSnapshotForPlayer()
  if type(ns.PriceSnapshots) == "table" and next(ns.PriceSnapshots) ~= nil then
    local picked = resolveRegionalSnapshot(ns.PriceSnapshots, ns.DefaultPrices)
    if type(picked) == "table" and type(picked.prices) == "table" then
      ns.DefaultPrices = picked
      ns.SNAPSHOT_UPDATED_AT = picked.updatedAt or ns.SNAPSHOT_UPDATED_AT
      ns.SNAPSHOT_HOUSE = picked.house or ns.SNAPSHOT_HOUSE
    end
  end
end

-- Public registration API for external Data Pack addons (e.g. ForeverCraft_Data)
_G.ForeverCraft = _G.ForeverCraft or {}
_G.ForeverCraft.RegisterDataPack = ns.RegisterDataPack
_G.ForeverCraft.IsDataPackLoaded = function()
  return ns.DataPackLoaded == true
end
_G.ForeverCraft.GetDataPackMeta = function()
  return ns.DataPackMeta
end
_G.ForeverCraft.GetEngineVersion = function()
  return ns.ADDON_VERSION
end

-- If a Data Pack loaded before Engine.lua and queued its payload, consume it now
if type(_G.ForeverCraftPendingDataPack) == "table" then
  local pending = _G.ForeverCraftPendingDataPack
  _G.ForeverCraftPendingDataPack = nil
  ns.RegisterDataPack(pending)
end
