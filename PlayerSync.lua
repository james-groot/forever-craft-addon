-- PlayerSync.lua — Live character profession, skill, faction, bag+bank, and TradeSkill integration
local _, ns = ...

local PlayerSync = {}
ns.PlayerSync = PlayerSync

local playerSkills = {} -- [professionSlug] = { skill = number, maxSkill = number }
local bagCounts = {} -- [itemId] = count (live bags 0..4)
local mergedOwned = {} -- [itemId] = bags + cached bank
local syncFrame = nil
local pendingBagRefresh = false
local bagRefreshTimer = 0

-- Compat shims between Classic Era 1.15+/Forever 1.60 (C_Container) and legacy Classic globals
local function getNumSlots(bag)
  if C_Container and C_Container.GetContainerNumSlots then
    return C_Container.GetContainerNumSlots(bag) or 0
  elseif GetContainerNumSlots then
    return GetContainerNumSlots(bag) or 0
  end
  return 0
end

local function getSlotItem(bag, slot)
  if C_Container and C_Container.GetContainerItemInfo then
    local info = C_Container.GetContainerItemInfo(bag, slot)
    if info and info.itemID then
      return info.itemID, info.stackCount or 1
    end
    return nil, 0
  elseif GetContainerItemInfo then
    local _, count, _, _, _, _, link, _, _, itemId = GetContainerItemInfo(bag, slot)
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

  if GetNumSkillLines and GetSkillLineInfo then
    local num = GetNumSkillLines() or 0
    for i = 1, num do
      local name, isHeader, _, skillRank, _, _, skillMaxRank = GetSkillLineInfo(i)
      if name and not isHeader and ns.PROFESSION_BY_NAME then
        local prof = ns.PROFESSION_BY_NAME[name]
        if prof then
          updated[prof.slug] = {
            skill = skillRank or 1,
            maxSkill = skillMaxRank or 75,
          }
        end
      end
    end
  end

  -- Also check active open TradeSkill window (instant update during crafting!)
  if GetTradeSkillLine then
    local tsName, tsRank, tsMax = GetTradeSkillLine()
    if tsName and tsName ~= "UNKNOWN" and ns.PROFESSION_BY_NAME then
      local prof = ns.PROFESSION_BY_NAME[tsName]
      if prof and tsRank then
        updated[prof.slug] = {
          skill = tsRank,
          maxSkill = tsMax or 300,
        }
      end
    end
  end

  playerSkills = updated
  return playerSkills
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

function PlayerSync.RefreshBags()
  local counts = {}
  for bag = 0, 4 do
    local slots = getNumSlots(bag)
    for slot = 1, slots do
      local itemId, stack = getSlotItem(bag, slot)
      if itemId and stack > 0 then
        counts[itemId] = (counts[itemId] or 0) + stack
      end
    end
  end
  bagCounts = counts
  rebuildMergedOwned()
  return mergedOwned
end

function PlayerSync.RefreshBank()
  if not ForeverCraftCharDB then
    return
  end
  local bank = {}
  -- Main bank container (-1) + bank bags (5..11)
  local bankBags = { -1, 5, 6, 7, 8, 9, 10, 11 }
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

function PlayerSync.GetOwnedCounts()
  return mergedOwned
end

--- Select a recipe in the open Blizzard TradeSkill window so the player can click Craft immediately.
function PlayerSync.SelectTradeSkillByName(recipeName)
  if not recipeName or not GetNumTradeSkills or not GetTradeSkillInfo or not SelectTradeSkill then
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
  syncFrame = CreateFrame("Frame")
  syncFrame:RegisterEvent("PLAYER_ENTERING_WORLD")
  syncFrame:RegisterEvent("SKILL_LINES_CHANGED")
  syncFrame:RegisterEvent("TRADE_SKILL_SHOW")
  syncFrame:RegisterEvent("TRADE_SKILL_UPDATE")
  syncFrame:RegisterEvent("BAG_UPDATE")
  syncFrame:RegisterEvent("BANKFRAME_OPENED")
  syncFrame:RegisterEvent("PLAYERBANKSLOTS_CHANGED")

  syncFrame:SetScript("OnEvent", function(_, event)
    if event == "PLAYER_ENTERING_WORLD" then
      PlayerSync.RefreshSkills()
      PlayerSync.RefreshBags()
      if ns.OnPlayerSynced then
        ns.OnPlayerSynced("init")
      end
    elseif event == "SKILL_LINES_CHANGED" or event == "TRADE_SKILL_SHOW" or event == "TRADE_SKILL_UPDATE" then
      PlayerSync.RefreshSkills()
      if ns.OnPlayerSynced then
        ns.OnPlayerSynced("skill")
      end
    elseif event == "BAG_UPDATE" then
      pendingBagRefresh = true
      bagRefreshTimer = 0.25
    elseif event == "BANKFRAME_OPENED" or event == "PLAYERBANKSLOTS_CHANGED" then
      PlayerSync.RefreshBank()
      if ns.OnPlayerSynced then
        ns.OnPlayerSynced("bags")
      end
    end
  end)

  syncFrame:SetScript("OnUpdate", function(_, elapsed)
    if not pendingBagRefresh then
      return
    end
    bagRefreshTimer = bagRefreshTimer - elapsed
    if bagRefreshTimer <= 0 then
      pendingBagRefresh = false
      PlayerSync.RefreshBags()
      if ns.OnPlayerSynced then
        ns.OnPlayerSynced("bags")
      end
    end
  end)
end
