-- Waypoints.lua — Trainer map pins (native Blizzard UiMapPoint + SuperTrack + TomTom)
-- and faction-aware flight path / boat / zeppelin / tram travel routing for WoW: Forever.
local _, ns = ...

local Waypoints = {}
ns.Waypoints = Waypoints

local CONTINENT_EK = 1415
local CONTINENT_KAL = 1414

-- Exact Classic / WoW: Forever UiMapIDs, continents, regions & nearest Flight Masters per trainer zone
local ZONE_ROUTING = {
  ["Stormwind Mage Quarter"] = { mapId = 1453, continent = "ek", region = "south_ek", fpA = "Stormwind", fpH = "Stormwind" },
  ["Stormwind Old Town"] = { mapId = 1453, continent = "ek", region = "south_ek", fpA = "Stormwind", fpH = "Stormwind" },
  ["Stormwind Trade District"] = { mapId = 1453, continent = "ek", region = "south_ek", fpA = "Stormwind", fpH = "Stormwind" },
  ["Stormwind Cathedral Square"] = { mapId = 1453, continent = "ek", region = "south_ek", fpA = "Stormwind", fpH = "Stormwind" },
  ["Ironforge Great Forge"] = { mapId = 1455, continent = "ek", region = "mid_ek", fpA = "Ironforge", fpH = "Ironforge" },
  ["Ironforge Tinker Town"] = { mapId = 1455, continent = "ek", region = "mid_ek", fpA = "Ironforge", fpH = "Ironforge" },
  ["Darnassus Craftsmen's Terrace"] = { mapId = 1457, continent = "kalimdor", region = "north_kal", fpA = "Rut'theran Village (Darnassus)", fpH = "Darnassus" },
  ["Orgrimmar, The Drag"] = { mapId = 1454, continent = "kalimdor", region = "mid_kal", fpA = "Orgrimmar", fpH = "Orgrimmar" },
  ["Orgrimmar Valley of Honor"] = { mapId = 1454, continent = "kalimdor", region = "mid_kal", fpA = "Orgrimmar", fpH = "Orgrimmar" },
  ["Orgrimmar Valley of Spirits"] = { mapId = 1454, continent = "kalimdor", region = "mid_kal", fpA = "Orgrimmar", fpH = "Orgrimmar" },
  ["Undercity Magic Quarter"] = { mapId = 1458, continent = "ek", region = "north_ek", fpA = "Undercity", fpH = "Undercity" },
  ["Undercity Apothecarium"] = { mapId = 1458, continent = "ek", region = "north_ek", fpA = "Undercity", fpH = "Undercity" },
  ["Thunder Bluff"] = { mapId = 1456, continent = "kalimdor", region = "mid_kal", fpA = "Thunder Bluff", fpH = "Thunder Bluff" },
  ["Theramore Isle, Dustwallow Marsh"] = { mapId = 1445, continent = "kalimdor", region = "south_kal", fpA = "Theramore Isle", fpH = "Brackenwall Village" },
  ["Brackenwall Village, Dustwallow Marsh"] = { mapId = 1445, continent = "kalimdor", region = "south_kal", fpA = "Theramore Isle", fpH = "Brackenwall Village" },
  ["Tarren Mill, Hillsbrad Foothills"] = { mapId = 1424, continent = "ek", region = "north_ek", fpA = "Southshore", fpH = "Tarren Mill" },
  ["Aerie Peak, The Hinterlands"] = { mapId = 1425, continent = "ek", region = "north_ek", fpA = "Aerie Peak", fpH = "Revantusk Village" },
  ["Camp Mojache, Feralas"] = { mapId = 1444, continent = "kalimdor", region = "south_kal", fpA = "Feathermoon Stronghold", fpH = "Camp Mojache" },
  ["Feathermoon Stronghold, Feralas"] = { mapId = 1444, continent = "kalimdor", region = "south_kal", fpA = "Feathermoon Stronghold", fpH = "Camp Mojache" },
  ["Stonard, Swamp of Sorrows"] = { mapId = 1435, continent = "ek", region = "south_ek", fpA = "Darkshire / Nethergarde", fpH = "Stonard" },
  ["Booty Bay, Stranglethorn Vale"] = { mapId = 1434, continent = "ek", region = "south_ek", fpA = "Booty Bay", fpH = "Booty Bay" },
  ["Gadgetzan, Tanaris"] = { mapId = 1446, continent = "kalimdor", region = "south_kal", fpA = "Gadgetzan", fpH = "Gadgetzan" },
  ["Elwynn Forest, Tower of Azora"] = { mapId = 1429, continent = "ek", region = "south_ek", fpA = "Stormwind (ride SE to Tower of Azora)", fpH = "Stormwind" },
  ["Stonetalon Mountains, Sun Rock Retreat"] = { mapId = 1442, continent = "kalimdor", region = "mid_kal", fpA = "Stonetalon Peak", fpH = "Sun Rock Retreat" },
  ["Uldaman, Badlands"] = { mapId = 1418, continent = "ek", region = "mid_ek", fpA = "Thelsamar (ride S to Badlands)", fpH = "Kargath (Badlands)", fallbackX = 42.5, fallbackY = 13.5 },
  ["Silverwind Refuge, Ashenvale"] = { mapId = 1440, continent = "kalimdor", region = "north_kal", fpA = "Astranaar (ride SE)", fpH = "Splintertree Post" },
  ["Shadowprey Village, Desolace"] = { mapId = 1443, continent = "kalimdor", region = "south_kal", fpA = "Nijel's Point", fpH = "Shadowprey Village" },
  ["Stromgarde Keep, Arathi Highlands"] = { mapId = 1417, continent = "ek", region = "north_ek", fpA = "Refuge Pointe (ride SW to Stromgarde)", fpH = "Hammerfall" },
  ["Hammerfall, Arathi Highlands"] = { mapId = 1417, continent = "ek", region = "north_ek", fpA = "Refuge Pointe", fpH = "Hammerfall" },
}

-- Transit hub waypoints (boats, zeppelins, tram) for Shift-click departure pin
local TRANSIT_HUBS = {
  menethil_theramore = {
    mapId = 1437, x = 5.0, y = 63.5,
    label = "Menethil Harbor South Dock (Boat -> Theramore)",
    short = "Fly to Menethil Harbor (Wetlands) -> South Dock Boat to Theramore",
  },
  menethil_auberdine = {
    mapId = 1437, x = 4.6, y = 57.1,
    label = "Menethil Harbor North Dock (Boat -> Auberdine)",
    short = "Fly to Menethil Harbor (Wetlands) -> North Dock Boat to Auberdine",
  },
  auberdine_menethil = {
    mapId = 1439, x = 32.4, y = 43.8,
    label = "Auberdine Dock (Boat -> Menethil Harbor)",
    short = "Fly to Auberdine (Darkshore) -> Boat to Menethil Harbor",
  },
  theramore_menethil = {
    mapId = 1445, x = 71.6, y = 56.5,
    label = "Theramore Dock (Boat -> Menethil Harbor)",
    short = "Fly to Theramore Isle -> Boat to Menethil Harbor",
  },
  bootybay_ratchet = {
    mapId = 1434, x = 25.9, y = 73.1,
    label = "Booty Bay Dock (Boat -> Ratchet)",
    short = "Fly to Booty Bay -> Boat to Ratchet (Barrens)",
  },
  ratchet_bootybay = {
    mapId = 1413, x = 63.7, y = 38.6,
    label = "Ratchet Dock (Boat -> Booty Bay)",
    short = "Fly to Ratchet (Barrens) -> Boat to Booty Bay",
  },
  tirisfal_org = {
    mapId = 1420, x = 60.7, y = 58.8,
    label = "Undercity Zeppelin Tower (Zep -> Orgrimmar)",
    short = "Zeppelin outside Undercity (Tirisfal 60.7, 58.8) -> Orgrimmar",
  },
  gromgol_org = {
    mapId = 1434, x = 31.4, y = 29.7,
    label = "Grom'gol Zeppelin Tower (Zep -> Orgrimmar)",
    short = "Zeppelin at Grom'gol (STV 31.4, 29.7) -> Orgrimmar",
  },
  org_undercity = {
    mapId = 1411, x = 50.8, y = 13.8,
    label = "Orgrimmar Zeppelin Tower (Zep -> Undercity)",
    short = "Zeppelin outside Orgrimmar (Durotar 50.8, 13.8) -> Undercity",
  },
  org_gromgol = {
    mapId = 1411, x = 50.6, y = 12.7,
    label = "Orgrimmar Zeppelin Tower (Zep -> Grom'gol)",
    short = "Zeppelin outside Orgrimmar (Durotar 50.6, 12.7) -> Grom'gol (STV)",
  },
  sw_tram = {
    mapId = 1453, x = 69.4, y = 30.2,
    label = "Deeprun Tram (Stormwind -> Ironforge)",
    short = "Deeprun Tram in Dwarven District (or Fly) -> Ironforge",
  },
  if_tram = {
    mapId = 1455, x = 76.5, y = 51.2,
    label = "Deeprun Tram (Ironforge -> Stormwind)",
    short = "Deeprun Tram in Tinker Town (or Fly) -> Stormwind",
  },
}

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
  local ok, mapId = pcall(C_Map.GetBestMapForUnit, "player")
  if not ok or not mapId then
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
      if not okInfo or not info or not info.parentMapID or info.parentMapID == cur or info.parentMapID == 0 then
        break
      end
      cur = info.parentMapID
    end
  end
  return mapId, continent
end

--- Build a concise, faction-aware travel plan (flight path + boat/zeppelin/tram) to a trainer.
--- Returns { mapId, x, y, title, routeText, transitHub, isSameZone, isCrossContinent }
function Waypoints.BuildTrainerPlan(trainer, faction)
  if not trainer then
    return nil
  end
  local z = ZONE_ROUTING[trainer.zone]
  local x, y = parseCoords(trainer.coords, z)
  local fac = (faction == "horde") and "horde" or "alliance"
  local fp = z and (fac == "horde" and z.fpH or z.fpA) or trainer.zone

  local playerMapId, playerContinent = Waypoints.GetPlayerLocation()
  local targetMapId = z and z.mapId or nil
  local targetContinent = z and z.continent or nil
  local targetRegion = z and z.region or nil

  local isSameZone = (playerMapId ~= nil and targetMapId ~= nil and playerMapId == targetMapId)
  local isCrossContinent = (playerContinent ~= nil and targetContinent ~= nil and playerContinent ~= targetContinent)
  local transitHub = nil
  local routeText

  if isSameZone then
    routeText = string.format("Same zone: head to %s (%s)", trainer.zone, trainer.coords or "map pin")
  elseif fac == "alliance" and playerMapId == 1453 and targetMapId == 1429 then
    routeText = "Ride out of Stormwind SE to " .. trainer.zone .. (trainer.coords and (" (" .. trainer.coords .. ")") or "")
  elseif fac == "alliance" and playerMapId == 1453 and targetMapId == 1455 then
    transitHub = TRANSIT_HUBS.sw_tram
    routeText = transitHub.short .. " -> " .. trainer.zone
  elseif fac == "alliance" and playerMapId == 1455 and targetMapId == 1453 then
    transitHub = TRANSIT_HUBS.if_tram
    routeText = transitHub.short .. " -> " .. trainer.zone
  elseif isCrossContinent then
    if fac == "alliance" then
      if playerContinent == "ek" and targetContinent == "kalimdor" then
        if playerMapId == 1434 and targetRegion == "south_kal" then
          transitHub = TRANSIT_HUBS.bootybay_ratchet
          routeText = "Take Booty Bay Boat -> Ratchet (Barrens) -> Fly to " .. fp
        elseif targetRegion == "north_kal" then
          transitHub = TRANSIT_HUBS.menethil_auberdine
          if targetMapId == 1457 then
            routeText = transitHub.short .. " -> Boat to Rut'theran Village -> Pink portal to Darnassus"
          else
            routeText = transitHub.short .. " -> Fly to " .. fp
          end
        else
          transitHub = TRANSIT_HUBS.menethil_theramore
          if targetMapId == 1445 then
            routeText = transitHub.short .. " (trainer is in Theramore!)"
          else
            routeText = transitHub.short .. " -> Fly to " .. fp
          end
        end
      else
        -- Alliance Kalimdor -> EK
        local departPrefix = ""
        if playerMapId == 1457 then
          transitHub = TRANSIT_HUBS.auberdine_menethil
          departPrefix = "Pink portal to Rut'theran Village -> Boat to Auberdine -> Boat to Menethil Harbor"
        elseif playerMapId == 1438 or playerMapId == 1439 or playerMapId == 1440 then
          transitHub = TRANSIT_HUBS.auberdine_menethil
        elseif targetMapId == 1434 then
          transitHub = TRANSIT_HUBS.ratchet_bootybay
        else
          transitHub = TRANSIT_HUBS.theramore_menethil
        end
        local baseTrip = (departPrefix ~= "") and departPrefix or transitHub.short
        if targetMapId == 1434 and transitHub == TRANSIT_HUBS.ratchet_bootybay then
          routeText = baseTrip .. " (trainer is in Booty Bay!)"
        else
          routeText = baseTrip .. " -> Fly to " .. fp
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
        if targetMapId == 1454 then
          routeText = transitHub.short
        else
          routeText = transitHub.short .. " -> Fly to " .. fp
        end
      else
        -- Horde Kalimdor -> EK
        if targetRegion == "south_ek" then
          transitHub = TRANSIT_HUBS.org_gromgol
        else
          transitHub = TRANSIT_HUBS.org_undercity
        end
        if targetMapId == 1458 then
          routeText = transitHub.short
        else
          routeText = transitHub.short .. " -> Fly to " .. fp
        end
      end
    end
  elseif playerContinent == nil and targetContinent == "kalimdor" and fac == "alliance" then
    if targetRegion == "north_kal" then
      transitHub = TRANSIT_HUBS.menethil_auberdine
      routeText = "From EK: " .. transitHub.short .. " -> " .. fp
    else
      transitHub = TRANSIT_HUBS.menethil_theramore
      routeText = "From EK: " .. transitHub.short .. " -> " .. fp
    end
  elseif playerContinent == nil and targetContinent == "ek" and fac == "horde" then
    transitHub = (targetRegion == "south_ek") and TRANSIT_HUBS.org_gromgol or TRANSIT_HUBS.org_undercity
    routeText = "From Kalimdor: " .. transitHub.short .. " -> " .. fp
  else
    routeText = "Fly to " .. fp .. " -> " .. trainer.zone .. (trainer.coords and (" (" .. trainer.coords .. ")") or "")
  end

  local title = string.format("%s (%s)", trainer.name, trainer.tier and (trainer.tier:sub(1, 1):upper() .. trainer.tier:sub(2)) or "Trainer")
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
  if not mapId or not x or not y then
    return false
  end
  local nx = (x > 1) and (x / 100) or x
  local ny = (y > 1) and (y / 100) or y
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
    local okTT = pcall(_G.TomTom.AddWaypoint, _G.TomTom, mapId, nx, ny, {
      title = title or "Forever Craft Trainer",
      persistent = false,
      minimap = true,
      world = true,
    })
    if okTT then
      setAny = true
    end
  end

  return setAny
end

--- Pin a trainer (or Shift-click to pin the departure boat/zeppelin/tram hub instead) and print travel route.
function Waypoints.PinTrainer(trainer, faction, pinTransitInstead)
  local plan = Waypoints.BuildTrainerPlan(trainer, faction)
  if not plan then
    return false
  end

  local pinned = false
  if pinTransitInstead and plan.transitHub then
    local h = plan.transitHub
    pinned = Waypoints.SetPin(h.mapId, h.x, h.y, h.label)
    if ns.Print then
      ns.Print(string.format("Pinned transit: |cfff2c95c%s|r (%.1f, %.1f)  |cff80899d— %s|r", h.label, h.x, h.y, plan.routeText))
    end
    return pinned
  end

  if plan.mapId and plan.x and plan.y then
    pinned = Waypoints.SetPin(plan.mapId, plan.x, plan.y, plan.title)
  end

  local link = ""
  if pinned and C_Map and C_Map.GetUserWaypointHyperlink then
    local okL, hl = pcall(C_Map.GetUserWaypointHyperlink)
    if okL and type(hl) == "string" and hl ~= "" then
      link = " " .. hl
    end
  end

  if ns.Print then
    local coordTag = (plan.x and plan.y) and string.format(" (%.1f, %.1f)", plan.x, plan.y) or ""
    local msg = string.format(
      "Trainer: |cfff2c95c%s|r — %s%s%s",
      trainer.name,
      trainer.zone,
      coordTag,
      link
    )
    ns.Print(msg)
    ns.Print("|cffcfd5e2Route:|r " .. plan.routeText)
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
  local timeline = {}
  if not result or not result.steps or #result.steps == 0 then
    return timeline
  end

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

  local function makeTrainerAction(t, atSkill, capBefore)
    local isDone = false
    if liveMaxSkill ~= nil then
      isDone = (liveMaxSkill >= t.cap)
    elseif liveSkill ~= nil then
      isDone = (capBefore == 0) and (liveSkill > 1) or (liveSkill > capBefore)
    end
    local plan = Waypoints.BuildTrainerPlan(t, faction)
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
      title = string.format("Train %s %s (cap %d)", tierLabel, profName, t.cap),
      shortTitle = string.format("Train %s (%s)", tierLabel, t.name),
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

  -- Lookup full recipe tuple for exact non-linear orange/yellow/green craft splitting
  local recipeById = {}
  local profRecipes = ns.RecipesByProfession and ns.RecipesByProfession[profession] or nil
  if profRecipes then
    for i = 1, #profRecipes do
      recipeById[profRecipes[i][1]] = profRecipes[i]
    end
  end
  local otRank = opts.workingOvertimeRank or 5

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
