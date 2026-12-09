-- PlayerSync.lua — Live character profession, skill, faction, bag+bank, and TradeSkill integration
-- Supports both WoW: Forever 1.60.1 (GetProfessions / C_TradeSkillUI / C_Container) and Classic Era APIs.
local _, ns = ...

local PlayerSync = {}
ns.PlayerSync = PlayerSync

local playerSkills = {} -- [professionSlug] = { skill = number, maxSkill = number }
local bagCounts = {} -- [itemId] = count (live bags 0..4)
local prevBagCounts = {} -- snapshot before last refresh for in-mail delta reconciliation
local mergedOwned = {} -- [itemId] = bags + cached bank
local syncFrame = nil
local pendingBagRefresh = false
local bagRefreshTimer = 0
local openProfessionSlug = nil
local bagsInitialized = false
local isBankOpen = false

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

local function findProfession(name, skillLineId)
  if skillLineId and ns.PROFESSIONS then
    for i = 1, #ns.PROFESSIONS do
      local p = ns.PROFESSIONS[i]
      if p.id == skillLineId then
        return p
      end
    end
  end
  if name and ns.PROFESSION_BY_NAME then
    local exact = ns.PROFESSION_BY_NAME[name]
    if exact then
      return exact
    end
    local lower = name:lower()
    if ns.PROFESSIONS then
      for i = 1, #ns.PROFESSIONS do
        local p = ns.PROFESSIONS[i]
        if p.name:lower() == lower or p.slug == lower then
          return p
        end
      end
    end
  end
  return nil
end

-- Compat shims between Forever 1.60 / Classic Era 1.15+ (C_Container) and legacy Classic globals
local function getNumSlots(bag)
  if C_Container and C_Container.GetContainerNumSlots then
    local ok, n = pcall(C_Container.GetContainerNumSlots, bag)
    return (ok and type(n) == "number") and n or 0
  elseif GetContainerNumSlots then
    local ok, n = pcall(GetContainerNumSlots, bag)
    return (ok and type(n) == "number") and n or 0
  end
  return 0
end

local function getSlotItem(bag, slot)
  if C_Container and C_Container.GetContainerItemInfo then
    local ok, info = pcall(C_Container.GetContainerItemInfo, bag, slot)
    if ok and type(info) == "table" and info.itemID then
      return info.itemID, info.stackCount or 1
    end
    return nil, 0
  elseif GetContainerItemInfo then
    local ok, _, count, _, _, _, _, link, _, _, itemId = pcall(GetContainerItemInfo, bag, slot)
    if not ok then
      return nil, 0
    end
    if not itemId and link then
      itemId = tonumber(link:match("item:(%d+)"))
    end
    if itemId then
      return itemId, count or 1
    end
  end
  return nil, 0
end

function PlayerSync.GetPlayerFaction()
  if UnitFactionGroup then
    local f = UnitFactionGroup("player")
    if f == "Horde" then
      return "horde"
    end
  end
  return "alliance"
end

function PlayerSync.RefreshSkills()
  local updated = {}
  local openSlug = nil

  -- 1. Modern WoW: Forever 1.60.1+ / Retail API: GetProfessions() + GetProfessionInfo()
  if GetProfessions and GetProfessionInfo then
    local ok, p1, p2, arch, fish, cook, firstAid = pcall(GetProfessions)
    if ok then
      local indices = { p1, p2, arch, fish, cook, firstAid }
      for i = 1, 6 do
        local idx = indices[i]
        if idx then
          local okInfo, name, _, skillLevel, maxSkillLevel, _, _, skillLine = pcall(GetProfessionInfo, idx)
          if okInfo then
            local prof = findProfession(name, skillLine)
            if prof and (skillLevel or 0) > 0 then
              updated[prof.slug] = {
                skill = skillLevel,
                maxSkill = maxSkillLevel or 75,
              }
            end
          end
        end
      end
    end
  end

  -- 2. Modern C_TradeSkillUI skill line enumeration (catches secondary/expanded lines)
  if C_TradeSkillUI and C_TradeSkillUI.GetAllProfessionTradeSkillLines and C_TradeSkillUI.GetProfessionInfoBySkillLineID then
    local okLines, lineIds = pcall(C_TradeSkillUI.GetAllProfessionTradeSkillLines)
    if okLines and type(lineIds) == "table" then
      for i = 1, #lineIds do
        local okP, info = pcall(C_TradeSkillUI.GetProfessionInfoBySkillLineID, lineIds[i])
        if okP and type(info) == "table" and info.skillLevel and info.skillLevel > 0 then
          local prof = findProfession(info.professionName, info.professionID or lineIds[i])
          if prof and not updated[prof.slug] then
            updated[prof.slug] = {
              skill = info.skillLevel,
              maxSkill = info.maxSkillLevel or 75,
            }
          end
        end
      end
    end
  end

  -- 3. Legacy Classic Era fallback: GetNumSkillLines() + GetSkillLineInfo()
  if GetNumSkillLines and GetSkillLineInfo then
    local okNum, num = pcall(GetNumSkillLines)
    if okNum and type(num) == "number" then
      for i = 1, num do
        local okLine, name, isHeader, _, skillRank, _, _, skillMaxRank = pcall(GetSkillLineInfo, i)
        if okLine and name and not isHeader and skillRank and skillRank > 0 then
          local prof = findProfession(name, nil)
          if prof and not updated[prof.slug] then
            updated[prof.slug] = {
              skill = skillRank,
              maxSkill = skillMaxRank or 75,
            }
          end
        end
      end
    end
  end

  -- 4. Active open TradeSkill / Professions window (instant update during crafting!)
  local foundAnyOpenProf = false
  if C_TradeSkillUI and C_TradeSkillUI.GetBaseProfessionInfo then
    local okBase, info = pcall(C_TradeSkillUI.GetBaseProfessionInfo)
    if okBase and type(info) == "table" and ((info.professionID and info.professionID > 0) or (info.professionName and info.professionName ~= "")) then
      foundAnyOpenProf = true
      local prof = findProfession(info.professionName, info.professionID)
      if prof and info.skillLevel and info.skillLevel > 0 then
        openSlug = prof.slug
        updated[prof.slug] = {
          skill = info.skillLevel,
          maxSkill = info.maxSkillLevel or 300,
        }
      elseif not prof then
        openSlug = "__other__"
      end
    end
  elseif GetTradeSkillLine then
    local okTs, tsName, tsRank, tsMax = pcall(GetTradeSkillLine)
    if okTs and tsName and tsName ~= "UNKNOWN" then
      foundAnyOpenProf = true
      local prof = findProfession(tsName, nil)
      if prof and tsRank and tsRank > 0 then
        openSlug = prof.slug
        updated[prof.slug] = {
          skill = tsRank,
          maxSkill = tsMax or 300,
        }
      elseif not prof then
        openSlug = "__other__"
      end
    end
  end

  playerSkills = updated
  if foundAnyOpenProf then
    openProfessionSlug = openSlug
  end
  return playerSkills
end

function PlayerSync.GetOpenProfessionSlug()
  return openProfessionSlug
end

function PlayerSync.GetProfessionSkill(slug)
  local rec = playerSkills[slug]
  return rec and rec.skill or nil, rec and rec.maxSkill or nil
end

function PlayerSync.GetLearnedProfessions()
  return playerSkills
end

function PlayerSync.GetFirstLearnedProfession()
  if not ns.PROFESSIONS then
    return nil
  end
  for i = 1, #ns.PROFESSIONS do
    local slug = ns.PROFESSIONS[i].slug
    if playerSkills[slug] then
      return slug, playerSkills[slug].skill
    end
  end
  return nil, nil
end

local function rebuildMergedOwned()
  local out = {}
  for id, cnt in pairs(bagCounts) do
    out[id] = cnt
  end
  local bank = ForeverCraftCharDB and ForeverCraftCharDB.bankCounts
  if bank then
    for id, cnt in pairs(bank) do
      out[id] = (out[id] or 0) + cnt
    end
  end
  mergedOwned = out
end

local function getPlayerBagIds()
  local maxBag = (type(NUM_BAG_SLOTS) == "number" and NUM_BAG_SLOTS > 0) and NUM_BAG_SLOTS or 4
  local ids = {}
  for b = 0, maxBag do
    ids[#ids + 1] = b
  end
  if Enum and Enum.BagIndex and Enum.BagIndex.ReagentBag then
    local rb = Enum.BagIndex.ReagentBag
    if rb > maxBag then
      ids[#ids + 1] = rb
    end
  end
  return ids
end

local function getBankBagIds()
  local ids = {}
  local seen = {}
  local function add(id)
    if type(id) == "number" and not seen[id] then
      seen[id] = true
      ids[#ids + 1] = id
    end
  end
  if Enum and Enum.BagIndex then
    if Enum.BagIndex.Bank then add(Enum.BagIndex.Bank) end
    for i = 1, 7 do
      if Enum.BagIndex["BankBag_" .. i] then add(Enum.BagIndex["BankBag_" .. i]) end
    end
    for i = 1, 6 do
      if Enum.BagIndex["CharacterBankTab_" .. i] then add(Enum.BagIndex["CharacterBankTab_" .. i]) end
    end
  end
  if #ids == 0 then
    local fallback = { -1, 5, 6, 7, 8, 9, 10, 11 }
    for i = 1, #fallback do add(fallback[i]) end
  end
  return ids
end

function PlayerSync.RefreshBags()
  prevBagCounts = bagCounts
  local counts = {}
  local bagIds = getPlayerBagIds()
  for bIdx = 1, #bagIds do
    local bag = bagIds[bIdx]
    local slots = getNumSlots(bag)
    for slot = 1, slots do
      local itemId, stack = getSlotItem(bag, slot)
      if itemId and stack > 0 then
        counts[itemId] = (counts[itemId] or 0) + stack
      end
    end
  end
  bagCounts = counts

  -- Reconcile session in-mail counts ONLY after initial bag snapshot & outside bank withdrawals
  if bagsInitialized and not isBankOpen and ForeverCraftCharDB and type(ForeverCraftCharDB.inMailCounts) == "table" then
    local mail = ForeverCraftCharDB.inMailCounts
    for itemId, pendingQty in pairs(mail) do
      if pendingQty and pendingQty > 0 then
        local gained = (bagCounts[itemId] or 0) - (prevBagCounts[itemId] or 0)
        if gained > 0 then
          local rem = pendingQty - gained
          if rem <= 0 then
            mail[itemId] = nil
          else
            mail[itemId] = rem
          end
        end
      end
    end
  end
  bagsInitialized = true

  rebuildMergedOwned()
  return mergedOwned
end

function PlayerSync.RefreshBank()
  if not ForeverCraftCharDB then
    return
  end
  local bank = {}
  local bankBags = getBankBagIds()
  for bIdx = 1, #bankBags do
    local bag = bankBags[bIdx]
    local slots = getNumSlots(bag)
    for slot = 1, slots do
      local itemId, stack = getSlotItem(bag, slot)
      if itemId and stack > 0 then
        bank[itemId] = (bank[itemId] or 0) + stack
      end
    end
  end
  ForeverCraftCharDB.bankCounts = bank
  rebuildMergedOwned()
end

function PlayerSync.GetBagCounts()
  return bagCounts
end

function PlayerSync.GetOwnedCounts()
  return mergedOwned
end

--- Compute how many crafts of a recipe (list of { itemId, countPerCraft } or { id, cnt }) are craftable from live bags right now.
function PlayerSync.GetCraftableFromBags(mats)
  if not mats or #mats == 0 then
    return 0
  end
  local maxCrafts = math.huge
  for i = 1, #mats do
    local m = mats[i]
    local itemId = m.itemId or m[1]
    local perCraft = m.countPerCraft or m[2] or 1
    if perCraft > 0 then
      local have = bagCounts[itemId] or 0
      local possible = math.floor(have / perCraft)
      if possible < maxCrafts then
        maxCrafts = possible
      end
    end
  end
  return (maxCrafts == math.huge) and 0 or maxCrafts
end

--- Check if a recipe is known in the open TradeSkill window (best-effort; returns nil if unknown/window closed).
function PlayerSync.IsRecipeKnown(recipeId)
  if not recipeId then
    return nil
  end
  if C_TradeSkillUI and C_TradeSkillUI.GetRecipeInfo then
    local ok, info = pcall(C_TradeSkillUI.GetRecipeInfo, recipeId)
    if ok and type(info) == "table" then
      return info.learned == true
    end
  end
  return nil
end

--- Select a recipe in the open Blizzard Professions / TradeSkill window so the player can click Craft immediately.
function PlayerSync.SelectTradeSkillByName(recipeName, recipeId)
  if not recipeName then
    return false
  end

  -- 1. Modern WoW: Forever 1.60.1+ / Retail C_TradeSkillUI
  if C_TradeSkillUI and C_TradeSkillUI.OpenRecipe then
    if recipeId then
      local okInfo, info = pcall(C_TradeSkillUI.GetRecipeInfo, recipeId)
      if okInfo and type(info) == "table" and info.learned then
        local okOpen, opened = pcall(C_TradeSkillUI.OpenRecipe, recipeId)
        if okOpen and opened then
          return true
        end
      end
    end
    if C_TradeSkillUI.GetAllRecipeIDs and C_TradeSkillUI.GetRecipeInfo then
      local okIds, ids = pcall(C_TradeSkillUI.GetAllRecipeIDs)
      if okIds and type(ids) == "table" then
        local target = recipeName:lower()
        for i = 1, #ids do
          local id = ids[i]
          local okInfo, info = pcall(C_TradeSkillUI.GetRecipeInfo, id)
          if okInfo and type(info) == "table" and info.learned and info.name and info.name:lower() == target then
            local okOpen, opened = pcall(C_TradeSkillUI.OpenRecipe, id)
            if okOpen and opened then
              return true
            end
          end
        end
      end
    end
  end

  -- 2. Legacy Classic Era TradeSkillFrame fallback
  if not GetNumTradeSkills or not GetTradeSkillInfo or not SelectTradeSkill then
    return false
  end
  local num = GetNumTradeSkills() or 0
  if num == 0 then
    return false
  end
  local target = recipeName:lower()
  for i = 1, num do
    local name, skillType = GetTradeSkillInfo(i)
    if name and skillType ~= "header" and name:lower() == target then
      SelectTradeSkill(i)
      if TradeSkillFrame_SetSelection then
        TradeSkillFrame_SetSelection(i)
      end
      if TradeSkillFrame_Update then
        TradeSkillFrame_Update()
      end
      return true
    end
  end
  return false
end

function PlayerSync.Init()
  if not CreateFrame then
    return
  end
  if syncFrame then
    return
  end
  syncFrame = CreateFrame("Frame")
  safeRegisterEvent(syncFrame, "PLAYER_ENTERING_WORLD")
  safeRegisterEvent(syncFrame, "SKILL_LINES_CHANGED")
  safeRegisterEvent(syncFrame, "CHAT_MSG_SKILL")
  safeRegisterEvent(syncFrame, "TRADE_SKILL_SHOW")
  safeRegisterEvent(syncFrame, "TRADE_SKILL_CLOSE")
  safeRegisterEvent(syncFrame, "TRADE_SKILL_UPDATE")
  safeRegisterEvent(syncFrame, "TRADE_SKILL_DATA_SOURCE_CHANGED")
  safeRegisterEvent(syncFrame, "TRADE_SKILL_LIST_UPDATE")
  safeRegisterEvent(syncFrame, "BAG_UPDATE")
  safeRegisterEvent(syncFrame, "BAG_UPDATE_DELAYED")
  safeRegisterEvent(syncFrame, "BANKFRAME_OPENED")
  safeRegisterEvent(syncFrame, "BANKFRAME_CLOSED")
  safeRegisterEvent(syncFrame, "PLAYERBANKSLOTS_CHANGED")
  safeRegisterEvent(syncFrame, "MAIL_CLOSED")

  syncFrame:SetScript("OnEvent", function(_, event, arg1, arg2)
    if event == "PLAYER_ENTERING_WORLD" then
      local isFirstLoad = (arg1 == nil and arg2 == nil) or (arg1 == true) or (arg2 == true)
      PlayerSync.RefreshSkills()
      PlayerSync.RefreshBags()
      if isFirstLoad and ns.OnPlayerSynced then
        ns.OnPlayerSynced("init")
      elseif ns.OnPlayerSynced then
        ns.OnPlayerSynced("zone")
      end
    elseif event == "TRADE_SKILL_CLOSE" then
      openProfessionSlug = nil
      if ns.CraftCompanion and ns.CraftCompanion.OnTradeSkillClosed then
        ns.CraftCompanion.OnTradeSkillClosed()
      end
    elseif
      event == "SKILL_LINES_CHANGED"
      or event == "CHAT_MSG_SKILL"
      or event == "TRADE_SKILL_SHOW"
      or event == "TRADE_SKILL_UPDATE"
      or event == "TRADE_SKILL_DATA_SOURCE_CHANGED"
      or event == "TRADE_SKILL_LIST_UPDATE"
    then
      PlayerSync.RefreshSkills()
      if ns.OnPlayerSynced then
        ns.OnPlayerSynced(event == "TRADE_SKILL_SHOW" and "tradeskill_show" or "skill")
      end
    elseif event == "BAG_UPDATE" or event == "BAG_UPDATE_DELAYED" then
      pendingBagRefresh = true
      bagRefreshTimer = 0.2
    elseif event == "BANKFRAME_OPENED" or event == "PLAYERBANKSLOTS_CHANGED" then
      isBankOpen = true
      PlayerSync.RefreshBank()
      if ns.OnPlayerSynced then
        ns.OnPlayerSynced("bags")
      end
    elseif event == "BANKFRAME_CLOSED" then
      PlayerSync.RefreshBank()
      isBankOpen = false
      if ns.OnPlayerSynced then
        ns.OnPlayerSynced("bags")
      end
    elseif event == "MAIL_CLOSED" then
      pendingBagRefresh = true
      bagRefreshTimer = 0.25
    end
  end)

  syncFrame:SetScript("OnUpdate", function(_, elapsed)
    if not pendingBagRefresh then
      return
    end
    bagRefreshTimer = bagRefreshTimer - elapsed
    if bagRefreshTimer <= 0 then
      pendingBagRefresh = false
      if isBankOpen then
        PlayerSync.RefreshBank()
      end
      PlayerSync.RefreshBags()
      if ns.OnPlayerSynced then
        ns.OnPlayerSynced("bags")
      end
    end
  end)
end
