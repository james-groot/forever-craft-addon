-- Waypoints.lua — Trainer map pins (native Blizzard UiMapPoint + SuperTrack + TomTom)
-- and faction-aware flight path / boat / zeppelin / tram travel routing for WoW: Forever.
-- Route & transit coordinates are supplied dynamically by the registered Data Pack (Data_Routes.lua).
local _, ns = ...

local Waypoints = {}
ns.Waypoints = Waypoints

local CONTINENT_EK = 1415
local CONTINENT_KAL = 1414
local lastTomTomUid = nil
local recipeByIdCache = {}
local timelineCache = {
  result = nil,
  liveSkill = nil,
  liveMaxSkill = nil,
  playerMapId = nil,
  playerContinent = nil,
  timeline = nil,
}

local function plainNumber(v)
  if ns.PlainNumber then
    return ns.PlainNumber(v)
  end
  if type(v) ~= "number" then
    return nil
  end
  if issecretvalue and issecretvalue(v) then
    return nil
  end
  if canaccessvalue and not canaccessvalue(v) then
    return nil
  end
  if v ~= v or v == math.huge or v == -math.huge then
    return nil
  end
  return v
end

function Waypoints.InvalidateCache()
  recipeByIdCache = {}
  timelineCache.result = nil
  timelineCache.timeline = nil
end

local function getRecipeByIdMap(profession)
  local profRecipes = ns.RecipesByProfession and ns.RecipesByProfession[profession] or nil
  if not profRecipes then
    return nil
  end
  local cached = recipeByIdCache[profession]
  if cached and cached.source == profRecipes then
    return cached.byId
  end
  local byId = {}
  for i = 1, #profRecipes do
    byId[profRecipes[i][1]] = profRecipes[i]
  end
  recipeByIdCache[profession] = { source = profRecipes, byId = byId }
  return byId
end

local function getZoneRouting()
  return ns.ZONE_ROUTING or {}
end

local function getTransitHubs()
  return ns.TRANSIT_HUBS or {}
end

local function parseCoords(coordsStr, zoneInfo)
  if type(coordsStr) == "string" then
    local xs, ys = coordsStr:match("(%d+%.?%d*)%s*,%s*(%d+%.?%d*)")
    if xs and ys then
      return tonumber(xs), tonumber(ys)
    end
  end
  if zoneInfo and zoneInfo.fallbackX and zoneInfo.fallbackY then
    return zoneInfo.fallbackX, zoneInfo.fallbackY
  end
  return nil, nil
end

--- Determine player's current mapId and continent ("ek" | "kalimdor" | nil)
function Waypoints.GetPlayerLocation()
  if not C_Map or not C_Map.GetBestMapForUnit then
    return nil, nil
  end
  local ok, rawMapId = pcall(C_Map.GetBestMapForUnit, "player")
  local mapId = ok and plainNumber(rawMapId) or nil
  if not mapId then
    return nil, nil
  end
  local continent = nil
  if C_Map.GetMapInfo then
    local cur = mapId
    for _ = 1, 6 do
      if cur == CONTINENT_EK then
        continent = "ek"
        break
      elseif cur == CONTINENT_KAL then
        continent = "kalimdor"
        break
      end
      local okInfo, info = pcall(C_Map.GetMapInfo, cur)
      local parentId = (okInfo and type(info) == "table") and plainNumber(info.parentMapID) or nil
      if not parentId or parentId == cur or parentId == 0 then
        break
      end
      cur = parentId
    end
  end
  return mapId, continent
end

--- Resolve the nearest capital-city trainer for the player's current map/continent.
--- Priority: exact same mapId -> same continent -> default trainer.
function Waypoints.ResolveNearestTrainer(trainer, knownMapId, knownContinent)
  if not trainer then
    return nil
  end
  local alts = trainer.alternates
  if type(alts) ~= "table" or #alts == 0 then
    return trainer
  end
  local playerMapId, playerContinent = knownMapId, knownContinent
  if playerMapId == nil and playerContinent == nil then
    playerMapId, playerContinent = Waypoints.GetPlayerLocation()
  else
    if playerMapId == false then playerMapId = nil end
    if playerContinent == false then playerContinent = nil end
  end
  if not playerMapId and not playerContinent then
    return trainer
  end
  local ZONE_ROUTING = getZoneRouting()
  local sameContinentMatch = nil
  local candidates = { trainer }
  for i = 1, #alts do
    candidates[#candidates + 1] = alts[i]
  end
  for i = 1, #candidates do
    local cand = candidates[i]
    local z = cand and cand.zone and ZONE_ROUTING[cand.zone] or nil
    if z then
      if playerMapId and z.mapId == playerMapId then
        return cand
      end
      if not sameContinentMatch and playerContinent and z.continent == playerContinent then
        sameContinentMatch = cand
      end
    end
  end
  return sameContinentMatch or trainer
end

--- Open the World Map focused on mapId (guarded against combat lockdown & API variants).
function Waypoints.OpenMapAt(mapId)
  mapId = plainNumber(mapId)
  if not mapId then
    return false
  end
  if InCombatLockdown and InCombatLockdown() then
    return false
  end
  local opened = false
  if C_Map and C_Map.OpenWorldMap then
    local ok = pcall(C_Map.OpenWorldMap, mapId)
    opened = ok
  elseif OpenWorldMap then
    local ok = pcall(OpenWorldMap, mapId)
    opened = ok
  end
  if not opened and WorldMapFrame and WorldMapFrame.IsShown and WorldMapFrame:IsShown() then
    opened = true
  end
  if not opened and ToggleWorldMap then
    local ok = pcall(ToggleWorldMap)
    opened = ok
  end
  if WorldMapFrame and WorldMapFrame.SetMapID then
    pcall(WorldMapFrame.SetMapID, WorldMapFrame, mapId)
  end
  return opened
end

--- Build a concise, faction-aware travel plan (flight path + boat/zeppelin/tram) to a trainer.
--- Returns { mapId, x, y, title, routeText, transitHub, isSameZone, isCrossContinent }
function Waypoints.BuildTrainerPlan(trainer, faction, knownMapId, knownContinent)
  if not trainer then
    return nil
  end
  local ZONE_ROUTING = getZoneRouting()
  local TRANSIT_HUBS = getTransitHubs()
  local trainerName = tostring(trainer.name or "Trainer")
  local trainerZone = tostring(trainer.zone or "Unknown")
  local z = trainer.zone and ZONE_ROUTING[trainer.zone] or nil
  local x, y = parseCoords(trainer.coords, z)
  local fac = (faction == "horde") and "horde" or "alliance"
  local fp = (z and (fac == "horde" and z.fpH or z.fpA)) or trainerZone

  local playerMapId, playerContinent = knownMapId, knownContinent
  if playerMapId == nil and playerContinent == nil then
    playerMapId, playerContinent = Waypoints.GetPlayerLocation()
  else
    if playerMapId == false then playerMapId = nil end
    if playerContinent == false then playerContinent = nil end
  end
  local targetMapId = z and z.mapId or nil
  local targetContinent = z and z.continent or nil
  local targetRegion = z and z.region or nil

  local isSameZone = (playerMapId ~= nil and targetMapId ~= nil and playerMapId == targetMapId)
  local isCrossContinent = (playerContinent ~= nil and targetContinent ~= nil and playerContinent ~= targetContinent)
  local transitHub = nil
  local routeText

  if isSameZone then
    routeText = nil
  elseif fac == "alliance" and playerMapId == 1453 and targetMapId == 1429 then
    routeText = "Ride southeast out of Stormwind to " .. trainerZone .. (trainer.coords and (" (" .. tostring(trainer.coords) .. ")") or "") .. "."
  elseif fac == "alliance" and playerMapId == 1453 and targetMapId == 1455 and TRANSIT_HUBS.sw_tram then
    transitHub = TRANSIT_HUBS.sw_tram
    routeText = transitHub.short .. "."
  elseif fac == "alliance" and playerMapId == 1455 and targetMapId == 1453 and TRANSIT_HUBS.if_tram then
    transitHub = TRANSIT_HUBS.if_tram
    routeText = transitHub.short .. "."
  elseif isCrossContinent then
    if fac == "alliance" then
      if playerContinent == "ek" and targetContinent == "kalimdor" then
        if playerMapId == 1434 and targetRegion == "south_kal" then
          transitHub = TRANSIT_HUBS.bootybay_ratchet
          routeText = "Take the boat from Booty Bay to Ratchet, then fly to " .. fp .. "."
        elseif targetRegion == "north_kal" then
          transitHub = TRANSIT_HUBS.menethil_auberdine
          local base = transitHub and transitHub.short or "Fly to Menethil Harbor and take the boat to Auberdine"
          if targetMapId == 1457 then
            routeText = base .. ", then boat to Rut'theran Village and take the portal up to Darnassus."
          else
            routeText = base .. ", then fly to " .. fp .. "."
          end
        else
          transitHub = TRANSIT_HUBS.menethil_theramore
          local base = transitHub and transitHub.short or "Fly to Menethil Harbor and take the boat to Theramore"
          if targetMapId == 1445 then
            routeText = base .. "."
          else
            routeText = base .. ", then fly to " .. fp .. "."
          end
        end
      else
        -- Alliance Kalimdor -> EK
        local departPrefix = ""
        if playerMapId == 1457 then
          transitHub = TRANSIT_HUBS.auberdine_menethil
          departPrefix = "Take the portal to Rut'theran Village, boat to Auberdine, then boat to Menethil Harbor"
        elseif playerMapId == 1438 or playerMapId == 1439 or playerMapId == 1440 then
          transitHub = TRANSIT_HUBS.auberdine_menethil
        elseif targetMapId == 1434 then
          transitHub = TRANSIT_HUBS.ratchet_bootybay
        else
          transitHub = TRANSIT_HUBS.theramore_menethil
        end
        local baseTrip = (departPrefix ~= "") and departPrefix or (transitHub and transitHub.short or "Take a boat to Eastern Kingdoms")
        if targetMapId == 1434 and transitHub == TRANSIT_HUBS.ratchet_bootybay then
          routeText = baseTrip .. "."
        else
          routeText = baseTrip .. ", then fly to " .. fp .. "."
        end
      end
    else
      -- Horde cross-continent
      if playerContinent == "ek" and targetContinent == "kalimdor" then
        if playerMapId == 1434 or playerMapId == 1435 then
          transitHub = TRANSIT_HUBS.gromgol_org
        else
          transitHub = TRANSIT_HUBS.tirisfal_org
        end
        local base = transitHub and transitHub.short or "Take the zeppelin to Orgrimmar"
        if targetMapId == 1454 then
          routeText = base .. "."
        else
          routeText = base .. ", then fly to " .. fp .. "."
        end
      else
        -- Horde Kalimdor -> EK
        if targetRegion == "south_ek" then
          transitHub = TRANSIT_HUBS.org_gromgol
        else
          transitHub = TRANSIT_HUBS.org_undercity
        end
        local base = transitHub and transitHub.short or "Take the zeppelin to Eastern Kingdoms"
        if targetMapId == 1458 then
          routeText = base .. "."
        else
          routeText = base .. ", then fly to " .. fp .. "."
        end
      end
    end
  elseif playerContinent == nil and targetContinent == "kalimdor" and fac == "alliance" then
    if targetRegion == "north_kal" then
      transitHub = TRANSIT_HUBS.menethil_auberdine
      routeText = "If you are in Eastern Kingdoms, " .. (transitHub and transitHub.short or "take the boat to Auberdine") .. ", then fly to " .. fp .. "."
    else
      transitHub = TRANSIT_HUBS.menethil_theramore
      local base = transitHub and transitHub.short or "take the boat to Theramore"
      if targetMapId == 1445 then
        routeText = "If you are in Eastern Kingdoms, " .. base .. "."
      else
        routeText = "If you are in Eastern Kingdoms, " .. base .. ", then fly to " .. fp .. "."
      end
    end
  elseif playerContinent == nil and targetContinent == "ek" and fac == "horde" then
    transitHub = (targetRegion == "south_ek") and TRANSIT_HUBS.org_gromgol or TRANSIT_HUBS.org_undercity
    routeText = "If you are in Kalimdor, " .. (transitHub and transitHub.short or "take the zeppelin to Eastern Kingdoms") .. ", then fly to " .. fp .. "."
  else
    routeText = "Fly to " .. fp .. ", then head to " .. trainerZone .. "."
  end

  local tierTitle = (type(trainer.tier) == "string" and trainer.tier ~= "")
    and (trainer.tier:sub(1, 1):upper() .. trainer.tier:sub(2))
    or "Trainer"
  local title = string.format("%s (%s)", trainerName, tierTitle)
  return {
    mapId = targetMapId,
    x = x,
    y = y,
    title = title,
    trainer = trainer,
    routeText = routeText,
    transitHub = transitHub,
    isSameZone = isSameZone,
    isCrossContinent = isCrossContinent,
  }
end

--- Drop a live waypoint pin on Blizzard's native map + SuperTrack arrow (and TomTom if installed).
function Waypoints.SetPin(mapId, x, y, title)
  mapId = plainNumber(mapId)
  x = plainNumber(x)
  y = plainNumber(y)
  if not mapId or not x or not y then
    return false
  end
  local nx = (x > 1) and (x / 100) or x
  local ny = (y > 1) and (y / 100) or y
  nx = math.max(0, math.min(1, nx))
  ny = math.max(0, math.min(1, ny))
  local setAny = false

  -- 1. Native Blizzard Map Pin + SuperTrack directional arrow (WoW: Forever 1.60.1+)
  if C_Map and C_Map.SetUserWaypoint and UiMapPoint and UiMapPoint.CreateFromCoordinates then
    local canSet = true
    if C_Map.CanSetUserWaypointOnMap then
      local okCan, res = pcall(C_Map.CanSetUserWaypointOnMap, mapId)
      if okCan and res == false then
        canSet = false
      end
    end
    if canSet then
      local okPt, pt = pcall(UiMapPoint.CreateFromCoordinates, mapId, nx, ny)
      if okPt and pt then
        local okSet = pcall(C_Map.SetUserWaypoint, pt)
        if okSet then
          setAny = true
          if C_SuperTrack and C_SuperTrack.SetSuperTrackedUserWaypoint then
            pcall(C_SuperTrack.SetSuperTrackedUserWaypoint, true)
          elseif C_SuperTrackManager and C_SuperTrackManager.SetSuperTrackedUserWaypoint then
            pcall(C_SuperTrackManager.SetSuperTrackedUserWaypoint, true)
          end
        end
      end
    end
  end

  -- 2. TomTom integration (if installed)
  if _G.TomTom and type(_G.TomTom.AddWaypoint) == "function" then
    if lastTomTomUid and type(_G.TomTom.RemoveWaypoint) == "function" then
      pcall(_G.TomTom.RemoveWaypoint, _G.TomTom, lastTomTomUid)
      lastTomTomUid = nil
    end
    local okTT, uid = pcall(_G.TomTom.AddWaypoint, _G.TomTom, mapId, nx, ny, {
      title = title or "Forever Craft Trainer",
      persistent = false,
      minimap = true,
      world = true,
    })
    if okTT and uid ~= nil then
      lastTomTomUid = uid
      setAny = true
    end
  end

  return setAny
end

--- Clear any active native Blizzard user waypoint pin and tracked TomTom waypoint.
function Waypoints.ClearPin()
  if C_Map and C_Map.ClearUserWaypoint then
    pcall(C_Map.ClearUserWaypoint)
  end
  if C_SuperTrack and C_SuperTrack.SetSuperTrackedUserWaypoint then
    pcall(C_SuperTrack.SetSuperTrackedUserWaypoint, false)
  elseif C_SuperTrackManager and C_SuperTrackManager.SetSuperTrackedUserWaypoint then
    pcall(C_SuperTrackManager.SetSuperTrackedUserWaypoint, false)
  end
  if lastTomTomUid and _G.TomTom and type(_G.TomTom.RemoveWaypoint) == "function" then
    pcall(_G.TomTom.RemoveWaypoint, _G.TomTom, lastTomTomUid)
  end
  lastTomTomUid = nil
end

--- Resolve the appropriate profession trainer for learning a recipe at reqSkill.
function Waypoints.GetTrainerForSkill(professionSlug, faction, reqSkill, knownMapId, knownContinent)
  local profMeta = ns.PROFESSION_MAP and ns.PROFESSION_MAP[professionSlug]
  local fac = (faction == "horde") and "horde" or "alliance"
  local trainers = profMeta and profMeta.trainers and profMeta.trainers[fac]
  if not trainers then
    return nil
  end
  local s = tonumber(reqSkill) or 1
  local isQuestArtisan = (professionSlug == "cooking" or professionSlug == "first-aid")
  local chosen
  if isQuestArtisan then
    if s >= 225 then
      chosen = trainers.artisan or trainers.journeyman or trainers.apprentice
    elseif s >= 50 then
      chosen = trainers.journeyman or trainers.apprentice
    else
      chosen = trainers.apprentice or trainers.journeyman
    end
  else
    if s >= 200 then
      chosen = trainers.artisan or trainers.expert or trainers.journeyman or trainers.apprentice
    elseif s >= 125 then
      chosen = trainers.expert or trainers.artisan or trainers.journeyman or trainers.apprentice
    elseif s >= 50 then
      chosen = trainers.journeyman or trainers.expert or trainers.apprentice
    else
      chosen = trainers.apprentice or trainers.journeyman or trainers.expert
    end
  end
  return Waypoints.ResolveNearestTrainer(chosen, knownMapId, knownContinent)
end

--- Pin a trainer (or Shift-click to pin the departure boat/zeppelin/tram hub instead),
--- open the World Map focused on that zone outside combat, and print travel route.
function Waypoints.PinTrainer(trainer, faction, pinTransitInstead)
  local plan = Waypoints.BuildTrainerPlan(trainer, faction)
  if not plan then
    return false
  end

  local pinned = false
  if pinTransitInstead and plan.transitHub then
    local h = plan.transitHub
    pinned = Waypoints.SetPin(h.mapId, h.x, h.y, h.label)
    if h.mapId then
      Waypoints.OpenMapAt(h.mapId)
    end
    if ns.Print then
      local hx = tonumber(h.x)
      local hy = tonumber(h.y)
      local coordStr = (hx and hy) and string.format(" (%.1f, %.1f)", hx, hy) or ""
      local prefix = pinned and "Pinned transit: " or "Transit: "
      ns.Print(string.format("%s|cfff2c95c%s|r%s%s", prefix, tostring(h.label or "Transit Hub"), coordStr, plan.routeText and (" - " .. plan.routeText) or ""))
    end
    return pinned
  end

  if plan.mapId and plan.x and plan.y then
    pinned = Waypoints.SetPin(plan.mapId, plan.x, plan.y, plan.title)
  end
  if plan.mapId then
    Waypoints.OpenMapAt(plan.mapId)
  end

  local link = ""
  if pinned and C_Map and C_Map.GetUserWaypointHyperlink then
    local okL, hl = pcall(C_Map.GetUserWaypointHyperlink)
    if okL and type(hl) == "string" and hl ~= "" then
      link = " " .. hl
    end
  end

  if ns.Print then
    local px = tonumber(plan.x)
    local py = tonumber(plan.y)
    local coordTag = (px and py) and string.format(" (%.1f, %.1f)", px, py) or ""
    local msg = string.format(
      "Trainer: |cfff2c95c%s|r - %s%s%s",
      tostring(trainer.name or "Trainer"),
      tostring(trainer.zone or "Unknown"),
      coordTag,
      link
    )
    ns.Print(msg)
    if plan.routeText and plan.routeText ~= "" then
      ns.Print("|cffcfd5e2How to get there:|r " .. plan.routeText)
    end
    if not pinned and plan.x and plan.y then
      ns.Print("|cff7c8496Note: Native map pins are restricted on this map — use the coords above or install TomTom.|r")
    elseif plan.transitHub and plan.isCrossContinent then
      ns.Print("|cff7c8496Tip: Shift-click [Pin] to drop your arrow on the departure dock/zeppelin instead.|r")
    end
  end
  return pinned
end

local TIER_LABELS = {
  apprentice = "Apprentice",
  journeyman = "Journeyman",
  expert = "Expert",
  artisan = "Artisan",
}

--- Build an ordered timeline of explicit actions: Craft steps interleaved with explicit
--- Trainer / Travel action rows at the exact skill caps & unlock gates.
--- Uses liveMaxSkill (75 / 150 / 225 / 300) when learned so trained tiers auto-check off
--- and unlearned cap upgrades (e.g. sitting at 75/75) become the active GOLD action!
function Waypoints.BuildActionTimeline(result, liveSkill, liveMaxSkill)
  if not result or not result.steps or #result.steps == 0 then
    return {}
  end

  local playerMapId, playerContinent = Waypoints.GetPlayerLocation()
  if timelineCache.timeline
    and timelineCache.result == result
    and timelineCache.liveSkill == liveSkill
    and timelineCache.liveMaxSkill == liveMaxSkill
    and timelineCache.playerMapId == playerMapId
    and timelineCache.playerContinent == playerContinent
  then
    return timelineCache.timeline
  end

  local timeline = {}
  local opts = result.options or {}
  local profession = opts.profession or "tailoring"
  local fromSkill = opts.fromSkill or 1
  local toSkill = opts.toSkill or 300
  local faction = (opts.faction == "horde") and "horde" or "alliance"

  local profMeta = ns.PROFESSION_MAP and ns.PROFESSION_MAP[profession]
  local profName = profMeta and profMeta.name or profession
  local trainers = profMeta and profMeta.trainers and profMeta.trainers[faction]
  local isQuestArtisan = (profession == "cooking" or profession == "first-aid")
  local artisanGate = isQuestArtisan and 225 or 200

  local locMapArg = playerMapId or false
  local locContArg = playerContinent or false
  local function makeTrainerAction(t, atSkill, capBefore)
    t = Waypoints.ResolveNearestTrainer(t, locMapArg, locContArg)
    local isDone = false
    if liveMaxSkill ~= nil then
      isDone = (liveMaxSkill >= t.cap)
    elseif liveSkill ~= nil then
      isDone = (capBefore == 0) and (liveSkill > 1) or (liveSkill > capBefore)
    end
    local plan = Waypoints.BuildTrainerPlan(t, faction, locMapArg, locContArg)
    local tierLabel = TIER_LABELS[t.tier] or "Trainer"
    return {
      kind = "trainer",
      trainer = t,
      tier = t.tier,
      tierLabel = tierLabel,
      profName = profName,
      atSkill = atSkill,
      cap = t.cap,
      capBefore = capBefore,
      plan = plan,
      title = string.format("Train %s %s (cap %d)", tierLabel, profName, t.cap or 300),
      shortTitle = string.format("Train %s (%s)", tierLabel, tostring(t.name or "Trainer")),
      isDone = isDone,
      isCurrent = false,
    }
  end

  local maxStepMinSkill = 0
  for i = 1, #result.steps do
    local ms = result.steps[i].recipeMinSkill or result.steps[i].fromSkill or 0
    if ms > maxStepMinSkill then
      maxStepMinSkill = ms
    end
  end

  local inserted = {}
  local wantApprentice = trainers and trainers.apprentice and (fromSkill == 1)
  local wantJourneyman = trainers and trainers.journeyman
    and (toSkill > 75 or maxStepMinSkill >= 50)
    and (fromSkill <= 75 or (liveMaxSkill ~= nil and liveMaxSkill < 150))
  local wantExpert = trainers and trainers.expert
    and (isQuestArtisan and (toSkill > 150) or (toSkill > 150 or maxStepMinSkill >= 125))
    and (fromSkill <= 150 or (liveMaxSkill ~= nil and liveMaxSkill < 225))
  local wantArtisan = trainers and trainers.artisan
    and (isQuestArtisan and (toSkill > 225) or (toSkill > 225 or maxStepMinSkill >= 200))
    and (fromSkill <= 225 or (liveMaxSkill ~= nil and liveMaxSkill < 300))

  -- Cached recipe lookup for exact non-linear orange/yellow/green craft splitting
  local recipeById = getRecipeByIdMap(profession) or {}
  local otRank = opts.workingOvertimeRank or 0

  local function expectedCraftsOverRange(st, lo, hi)
    local r = recipeById[st.recipeId]
    if r and ns.Solver and ns.Solver.SkillUpStatsAtSkill then
      local sum = 0
      for s = lo, hi - 1 do
        local _, mean = ns.Solver.SkillUpStatsAtSkill(r, s, otRank)
        if mean and mean < math.huge then
          sum = sum + mean
        end
      end
      if sum > 0 then
        return sum
      end
    end
    return math.max(1, hi - lo)
  end

  local function scaleMaterials(mats, partCrafts)
    if not mats then return nil end
    local out = {}
    for i = 1, #mats do
      local m = mats[i]
      out[i] = {
        itemId = m.itemId,
        name = m.name,
        countPerCraft = m.countPerCraft,
        totalCount = partCrafts * (m.countPerCraft or 1),
        source = m.source,
        unitCost = m.unitCost,
      }
    end
    return out
  end

  local function makeCraftPart(st, partFrom, partTo, explicitCrafts, isFirstPart)
    if partFrom == st.fromSkill and partTo == st.toSkill then
      return st
    end
    local totalCrafts = math.max(1, st.crafts or 1)
    local partCrafts = explicitCrafts or math.max(1, math.floor(totalCrafts * ((partTo - partFrom) / math.max(1, st.toSkill - st.fromSkill)) + 0.5))
    local ratio = partCrafts / totalCrafts
    local expPart = expectedCraftsOverRange(st, partFrom, partTo)
    return {
      fromSkill = partFrom,
      toSkill = partTo,
      recipeId = st.recipeId,
      recipeName = st.recipeName,
      recipeMinSkill = st.recipeMinSkill,
      yellowSkill = st.yellowSkill,
      greySkill = st.greySkill,
      outputQuantity = st.outputQuantity,
      extraCrafted = isFirstPart and (st.extraCrafted or 0) or 0,
      castTimeMs = st.castTimeMs,
      craftTimeMs = math.floor((st.craftTimeMs or 0) * ratio + 0.5),
      resultItemId = st.resultItemId,
      resultName = st.resultName,
      resultSellPrice = st.resultSellPrice,
      resultNonStackable = st.resultNonStackable,
      resultIsBag = st.resultIsBag,
      surplusUnits = st.surplusUnits and math.max(0, math.floor(st.surplusUnits * ratio + 0.5)) or nil,
      consumedUnits = st.consumedUnits and math.floor(st.consumedUnits * ratio + 0.5) or nil,
      dispositionOverride = st.dispositionOverride,
      canAutoVendor = st.canAutoVendor,
      sourceType = st.sourceType,
      crafts = partCrafts,
      expectedCrafts = math.floor(expPart * 10 + 0.5) / 10,
      craftSigma = math.floor((st.craftSigma or 0) * math.sqrt(ratio) * 10 + 0.5) / 10,
      grossCost = math.floor((st.grossCost or 0) * ratio + 0.5),
      resaleCredit = math.floor((st.resaleCredit or 0) * ratio + 0.5),
      intermediateCredit = math.floor((st.intermediateCredit or 0) * ratio + 0.5),
      patternCost = isFirstPart and (st.patternCost or 0) or 0,
      netCost = math.floor((st.netCost or 0) * ratio + 0.5),
      resaleSource = st.resaleSource,
      disenchant = isFirstPart and st.disenchant or nil,
      alternatives = isFirstPart and st.alternatives or nil,
      materials = scaleMaterials(st.materials, partCrafts),
      notes = isFirstPart and st.notes or {},
      trainer = nil,
      isMilestone = st.isMilestone,
    }
  end

  local function splitAtCap(s, capSkill)
    if s.crafts <= 1 then
      return { s }
    end
    local exp1 = expectedCraftsOverRange(s, s.fromSkill, capSkill)
    local exp2 = expectedCraftsOverRange(s, capSkill, s.toSkill)
    local share1 = exp1 / math.max(0.001, exp1 + exp2)
    local c1 = math.max(1, math.min(s.crafts - 1, math.floor(s.crafts * share1 + 0.5)))
    local c2 = math.max(1, s.crafts - c1)
    return {
      makeCraftPart(s, s.fromSkill, capSkill, c1, true),
      makeCraftPart(s, capSkill, s.toSkill, c2, false),
    }
  end

  local function pushCraft(stPart)
    local craftDone = (liveSkill ~= nil and liveSkill >= stPart.toSkill)
    timeline[#timeline + 1] = {
      kind = "craft",
      step = stPart,
      isDone = craftDone,
      isCurrent = false,
    }
  end

  -- Pre-split any crafting step that crosses a hard skill cap (75, 150, 225) when the step
  -- started below the tier's unlock skill, using exact non-linear expected craft proportions.
  local splitSteps = {}
  local caps = {
    { cap = 75, unlock = 50, want = wantJourneyman },
    { cap = 150, unlock = 125, want = wantExpert },
    { cap = 225, unlock = artisanGate, want = wantArtisan },
  }
  for i = 1, #result.steps do
    local queue = { result.steps[i] }
    for cIdx = 1, #caps do
      local c = caps[cIdx]
      if c.want then
        local nextQueue = {}
        for q = 1, #queue do
          local s = queue[q]
          local rMin = s.recipeMinSkill or s.fromSkill
          -- Only split at cap if this recipe didn't already require the next trainer from the start
          if s.fromSkill < c.cap and s.toSkill > c.cap and rMin < c.unlock then
            local parts = splitAtCap(s, c.cap)
            for p = 1, #parts do
              nextQueue[#nextQueue + 1] = parts[p]
            end
          else
            nextQueue[#nextQueue + 1] = s
          end
        end
        queue = nextQueue
      end
    end
    for q = 1, #queue do
      splitSteps[#splitSteps + 1] = queue[q]
    end
  end

  for i = 1, #splitSteps do
    local st = splitSteps[i]
    local rMin = st.recipeMinSkill or st.fromSkill

    if wantApprentice and not inserted.apprentice and i == 1 then
      timeline[#timeline + 1] = makeTrainerAction(trainers.apprentice, 1, 0)
      inserted.apprentice = true
    end
    if wantJourneyman and not inserted.journeyman and (rMin >= 50 or st.fromSkill >= 75 or st.toSkill > 75) then
      timeline[#timeline + 1] = makeTrainerAction(trainers.journeyman, math.max(50, math.min(75, st.fromSkill)), 75)
      inserted.journeyman = true
    end
    if wantExpert and not inserted.expert and ((not isQuestArtisan and rMin >= 125) or st.fromSkill >= 150 or st.toSkill > 150) then
      timeline[#timeline + 1] = makeTrainerAction(trainers.expert, math.max(125, math.min(150, st.fromSkill)), 150)
      inserted.expert = true
    end
    if wantArtisan and not inserted.artisan and ((not isQuestArtisan and rMin >= 200) or st.fromSkill >= 225 or st.toSkill > 225) then
      timeline[#timeline + 1] = makeTrainerAction(trainers.artisan, math.max(artisanGate, math.min(225, st.fromSkill)), 225)
      inserted.artisan = true
    end

    pushCraft(st)
  end

  -- Highlight the first non-done action when the character actually has this profession tracked
  if liveSkill ~= nil or liveMaxSkill ~= nil then
    for i = 1, #timeline do
      if not timeline[i].isDone then
        timeline[i].isCurrent = true
        break
      end
    end
  end

  timelineCache.result = result
  timelineCache.liveSkill = liveSkill
  timelineCache.liveMaxSkill = liveMaxSkill
  timelineCache.playerMapId = playerMapId
  timelineCache.playerContinent = playerContinent
  timelineCache.timeline = timeline

  return timeline
end

ns.BuildActionTimeline = Waypoints.BuildActionTimeline

--- Find the next relevant trainer for the active route (starting at or after currentSkill).
function Waypoints.GetNextTrainer(result, currentSkill, currentMaxSkill)
  if not result or not result.steps then
    return nil
  end
  local timeline = Waypoints.BuildActionTimeline(result, currentSkill, currentMaxSkill)
  for i = 1, #timeline do
    local item = timeline[i]
    if item.kind == "trainer" and not item.isDone then
      return item.trainer, item
    end
  end
  return nil
end
