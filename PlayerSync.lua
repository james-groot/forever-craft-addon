-- PlayerSync.lua — Live character profession, skill, faction, bag+bank, and TradeSkill integration
-- Supports both WoW: Forever 1.60.1 (GetProfessions / C_TradeSkillUI / C_Container) and Classic Era APIs.
local _, ns = ...

local PlayerSync = {}
ns.PlayerSync = PlayerSync

local playerSkills = {} -- [professionSlug] = { skill = number, maxSkill = number }
local bagCounts = {} -- [itemId] = count (live bags 0..4)
local prevBagCounts = {} -- snapshot before last refresh for in-mail delta reconciliation
local mergedOwned = {} -- [itemId] = bags + cached bank
local knownRecipesByProf = {} -- [professionSlug] = { ids = {}, names = {}, scanned = true }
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
    if openSlug and openSlug ~= "__other__" then
      PlayerSync.RefreshKnownRecipes(openSlug)
    end
  end
  return playerSkills
end

local function getKnownStore(slug, createIfMissing)
  if not slug then
    return nil
  end
  local store = knownRecipesByProf[slug]
  if not store and ForeverCraftCharDB and type(ForeverCraftCharDB.knownRecipes) == "table" and type(ForeverCraftCharDB.knownRecipes[slug]) == "table" then
    store = ForeverCraftCharDB.knownRecipes[slug]
    knownRecipesByProf[slug] = store
  end
  if not store and createIfMissing then
    store = { ids = {}, names = {}, scanned = false }
    knownRecipesByProf[slug] = store
    if ForeverCraftCharDB then
      ForeverCraftCharDB.knownRecipes = ForeverCraftCharDB.knownRecipes or {}
      ForeverCraftCharDB.knownRecipes[slug] = store
    end
  end
  return store
end

--- Scan currently open TradeSkill / Professions window to cache all known recipes for this profession.
function PlayerSync.RefreshKnownRecipes(profSlug)
  local slug = profSlug or openProfessionSlug
  if not slug or slug == "__other__" then
    return false
  end

  local ids = {}
  local names = {}
  local scanned = false

  -- 1. Modern WoW: Forever 1.60.1+ C_TradeSkillUI
  if C_TradeSkillUI and C_TradeSkillUI.GetAllRecipeIDs and C_TradeSkillUI.GetRecipeInfo then
    local okIds, allIds = pcall(C_TradeSkillUI.GetAllRecipeIDs)
    if okIds and type(allIds) == "table" and #allIds > 0 then
      scanned = true
      for i = 1, #allIds do
        local rid = allIds[i]
        local okInfo, info = pcall(C_TradeSkillUI.GetRecipeInfo, rid)
        if okInfo and type(info) == "table" and info.learned == true then
          ids[rid] = true
          if type(info.name) == "string" and info.name ~= "" then
            names[info.name:lower()] = true
          end
        end
      end
    end
  end

  -- 2. Legacy Classic Era TradeSkill fallback
  if not scanned and GetNumTradeSkills and GetTradeSkillInfo then
    local okNum, num = pcall(GetNumTradeSkills)
    if okNum and type(num) == "number" and num > 0 then
      scanned = true
      for i = 1, num do
        local okInfo, name, skillType = pcall(GetTradeSkillInfo, i)
        if okInfo and type(name) == "string" and name ~= "" and skillType ~= "header" then
          names[name:lower()] = true
          if GetTradeSkillRecipeLink then
            local okLink, link = pcall(GetTradeSkillRecipeLink, i)
            if okLink and type(link) == "string" then
              local spellId = tonumber(link:match("enchant:(%d+)")) or tonumber(link:match("spell:(%d+)"))
              if spellId then
                ids[spellId] = true
              end
            end
          end
        end
      end
    end
  end

  if scanned then
    local store = getKnownStore(slug, true)
    if store then
      -- Preserve any manually marked recipes while refreshing live knowns
      for k, v in pairs(ids) do store.ids[k] = v end
      for k, v in pairs(names) do store.names[k] = v end
      store.scanned = true
    end
  end
  return scanned
end

--- Manually mark a recipe known (or toggle) in local cache (e.g. clicking "I Learned It").
function PlayerSync.MarkRecipeKnown(profSlug, recipeId, recipeName, knownFlag)
  local slug = profSlug or openProfessionSlug
  if not slug then
    return
  end
  local store = getKnownStore(slug, true)
  if not store then
    return
  end
  local val = (knownFlag == nil) and true or (knownFlag == true)
  if recipeId then
    store.ids[recipeId] = val or nil
  end
  if type(recipeName) == "string" and recipeName ~= "" then
    store.names[recipeName:lower()] = val or nil
  end
end

--- Return sorted list of relevant crafting reagents owned for a profession in bags/bank(/alts).
--- Each entry: { itemId = number, name = string, count = number }
function PlayerSync.GetRelevantMatsForProfession(professionSlug, includeAlts)
  local list = {}
  local owned = PlayerSync.GetOwnedCounts(includeAlts == true)
  if not owned or next(owned) == nil then
    return list
  end
  local recipes = ns.RecipesByProfession and ns.RecipesByProfession[professionSlug]
  if not recipes then
    return list
  end
  local seen = {}
  local items = ns.Items or {}
  for i = 1, #recipes do
    local mats = recipes[i][6]
    if mats then
      for j = 1, #mats do
        local matId = mats[j][1]
        if matId and not seen[matId] then
          seen[matId] = true
          local cnt = owned[matId] or 0
          if cnt > 0 then
            local it = items[matId]
            local name = (type(it) == "table" and it[1]) or mats[j][3] or ("Item " .. tostring(matId))
            list[#list + 1] = { itemId = matId, name = name, count = cnt }
          end
        end
      end
    end
  end
  table.sort(list, function(a, b)
    if a.count ~= b.count then
      return a.count > b.count
    end
    return a.name < b.name
  end)
  return list
end

--- Check if player owns any relevant crafting reagents for a profession in bags/bank(/alts).
function PlayerSync.HasRelevantMatsForProfession(professionSlug, includeAlts)
  local list = PlayerSync.GetRelevantMatsForProfession(professionSlug, includeAlts)
  return #list > 0, #list
end

--- Check if player already owns every required shopping item for a solved route.
function PlayerSync.HasAllMatsForResult(result, includeAlts)
  if not result then
    return false
  end
  local owned = PlayerSync.GetOwnedCounts(includeAlts == true)
  local totalItems = 0
  local function checkList(list)
    if not list then return true end
    for i = 1, #list do
      local it = list[i]
      if not it.isPattern then
        totalItems = totalItems + 1
        if (owned[it.itemId] or 0) < (it.quantity or 0) then
          return false
        end
      end
    end
    return true
  end
  local okAh = checkList(result.ahShoppingList)
  local okVend = checkList(result.vendorShoppingList)
  return totalItems > 0 and okAh and okVend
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

local function getRealmFactionKey()
  local realm = (GetRealmName and GetRealmName()) or "Unknown"
  local faction = (UnitFactionGroup and UnitFactionGroup("player")) or "Alliance"
  return realm .. "-" .. faction
end

local function getCharName()
  if UnitName then
    local ok, n = pcall(UnitName, "player")
    if ok and type(n) == "string" and n ~= "" then
      return n
    end
  end
  return "Player"
end

function PlayerSync.GetCurrentCharacterName()
  return getCharName()
end

function PlayerSync.GetRealmFactionKey()
  return getRealmFactionKey()
end

function PlayerSync.GetPlayerLevel()
  if UnitLevel then
    local ok, lvl = pcall(UnitLevel, "player")
    if ok and type(lvl) == "number" and lvl > 0 then
      return lvl
    end
  end
  return nil
end

function PlayerSync.GetPlayerMoney()
  if GetMoney then
    local ok, copper = pcall(GetMoney)
    if ok and type(copper) == "number" and copper >= 0 then
      return copper
    end
  end
  return 0
end

local function syncAltInventoryCache()
  if type(ForeverCraftDB) ~= "table" then
    return
  end
  ForeverCraftDB.altInventory = ForeverCraftDB.altInventory or {}
  local rfKey = getRealmFactionKey()
  ForeverCraftDB.altInventory[rfKey] = ForeverCraftDB.altInventory[rfKey] or {}
  local me = getCharName()
  local copyBags = {}
  for id, cnt in pairs(bagCounts) do
    if cnt > 0 then copyBags[id] = cnt end
  end
  local copyBank = {}
  local bank = ForeverCraftCharDB and ForeverCraftCharDB.bankCounts
  if bank then
    for id, cnt in pairs(bank) do
      if cnt > 0 then copyBank[id] = cnt end
    end
  end
  ForeverCraftDB.altInventory[rfKey][me] = {
    bags = copyBags,
    bank = copyBank,
    updatedAt = time and time() or 0,
  }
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
  syncAltInventoryCache()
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

function PlayerSync.GetOwnedCounts(includeAlts)
  if not includeAlts then
    return mergedOwned
  end
  local out = {}
  for id, cnt in pairs(mergedOwned) do
    out[id] = cnt
  end
  local rfTable = ForeverCraftDB and ForeverCraftDB.altInventory and ForeverCraftDB.altInventory[getRealmFactionKey()]
  if type(rfTable) == "table" then
    local me = getCharName()
    for charName, rec in pairs(rfTable) do
      if charName ~= me and type(rec) == "table" then
        if type(rec.bags) == "table" then
          for id, cnt in pairs(rec.bags) do
            if cnt > 0 then out[id] = (out[id] or 0) + cnt end
          end
        end
        if type(rec.bank) == "table" then
          for id, cnt in pairs(rec.bank) do
            if cnt > 0 then out[id] = (out[id] or 0) + cnt end
          end
        end
      end
    end
  end
  return out
end

function PlayerSync.GetAltBreakdown(itemId)
  local list = {}
  if not itemId then return list end
  local rfTable = ForeverCraftDB and ForeverCraftDB.altInventory and ForeverCraftDB.altInventory[getRealmFactionKey()]
  if type(rfTable) ~= "table" then return list end
  local me = getCharName()
  for charName, rec in pairs(rfTable) do
    if charName ~= me and type(rec) == "table" then
      local total = ((rec.bags and rec.bags[itemId]) or 0) + ((rec.bank and rec.bank[itemId]) or 0)
      if total > 0 then
        list[#list + 1] = { name = charName, count = total }
      end
    end
  end
  table.sort(list, function(a, b)
    if a.count ~= b.count then return a.count > b.count end
    return a.name < b.name
  end)
  return list
end

function PlayerSync.GetFreeBagSlots()
  local free = 0
  local maxBag = (type(NUM_BAG_SLOTS) == "number" and NUM_BAG_SLOTS > 0) and NUM_BAG_SLOTS or 4
  for b = 0, maxBag do
    local n, bagType = nil, 0
    if C_Container and C_Container.GetContainerNumFreeSlots then
      local ok, f, bt = pcall(C_Container.GetContainerNumFreeSlots, b)
      if ok then n, bagType = f, bt end
    elseif GetContainerNumFreeSlots then
      local ok, f, bt = pcall(GetContainerNumFreeSlots, b)
      if ok then n, bagType = f, bt end
    end
    -- Only count general bags (bagType == 0) so profession/ammo bags don't distort gear-slot capacity
    if type(n) == "number" and n > 0 and (bagType == nil or bagType == 0) then
      free = free + n
    end
  end
  return free > 0 and free or 24
end

local function isItemLinkEnchanted(link)
  if type(link) ~= "string" then return false end
  -- Classic/Forever item link format: item:itemId:enchantId:gem1:...
  local enchId = tonumber(link:match("item:%d+:(%d*)"))
  return enchId ~= nil and enchId > 0
end

--- Inspect player bags for specific itemIds with safety metadata (locked, bound, enchanted).
function PlayerSync.FindBagSlotsForItems(targetMap)
  local matches = {}
  if type(targetMap) ~= "table" then return matches end
  local bagIds = getPlayerBagIds()
  for bIdx = 1, #bagIds do
    local bag = bagIds[bIdx]
    local slots = getNumSlots(bag)
    for slot = 1, slots do
      local itemId, stack, isLocked, isBound, link = nil, 0, false, false, nil
      if C_Container and C_Container.GetContainerItemInfo then
        local ok, info = pcall(C_Container.GetContainerItemInfo, bag, slot)
        if ok and type(info) == "table" and info.itemID then
          itemId = info.itemID
          stack = info.stackCount or 1
          isLocked = info.isLocked == true
          isBound = info.isBound == true
          link = info.hyperlink
        end
      elseif GetContainerItemInfo then
        local ok, _, cnt, locked, _, _, _, itemLink, _, _, id = pcall(GetContainerItemInfo, bag, slot)
        if ok then
          link = itemLink
          itemId = id or (itemLink and tonumber(itemLink:match("item:(%d+)")))
          stack = cnt or 1
          isLocked = locked == true
        end
      end
      if itemId and stack > 0 and targetMap[itemId] then
        matches[#matches + 1] = {
          bag = bag,
          slot = slot,
          itemId = itemId,
          count = stack,
          isLocked = isLocked,
          isBound = isBound,
          hasEnchant = isItemLinkEnchanted(link),
          link = link,
        }
      end
    end
  end
  return matches
end

--- Inspect open bank bags for items needed in bags (for 1-click Bank Withdraw bar).
function PlayerSync.FindBankSlotsForItems(neededMap)
  local matches = {}
  if not isBankOpen or type(neededMap) ~= "table" then return matches end
  local bankBags = getBankBagIds()
  for bIdx = 1, #bankBags do
    local bag = bankBags[bIdx]
    local slots = getNumSlots(bag)
    for slot = 1, slots do
      local itemId, stack = getSlotItem(bag, slot)
      if itemId and stack > 0 and neededMap[itemId] and neededMap[itemId] > 0 then
        matches[#matches + 1] = {
          bag = bag,
          slot = slot,
          itemId = itemId,
          count = stack,
        }
      end
    end
  end
  return matches
end

function PlayerSync.IsBankOpen()
  return isBankOpen
end

--- Hardware-click helper: select and craft N of a recipe in the open TradeSkill window.
--- Must ONLY be called from a user OnClick handler (never from an event/timer).
function PlayerSync.CraftRecipe(recipeName, recipeId, count)
  if not recipeName then return false end
  local qty = math.max(1, math.floor(tonumber(count) or 1))
  -- 1. Modern WoW: Forever 1.60.1+ C_TradeSkillUI
  if C_TradeSkillUI and C_TradeSkillUI.CraftRecipe then
    local targetId = recipeId
    if targetId and C_TradeSkillUI.GetRecipeInfo then
      local okInfo, info = pcall(C_TradeSkillUI.GetRecipeInfo, targetId)
      if not (okInfo and type(info) == "table" and info.learned) then
        targetId = nil
      end
    end
    if not targetId and C_TradeSkillUI.GetAllRecipeIDs and C_TradeSkillUI.GetRecipeInfo then
      local okIds, ids = pcall(C_TradeSkillUI.GetAllRecipeIDs)
      if okIds and type(ids) == "table" then
        local lower = recipeName:lower()
        for i = 1, #ids do
          local okInfo, info = pcall(C_TradeSkillUI.GetRecipeInfo, ids[i])
          if okInfo and type(info) == "table" and info.learned and info.name and info.name:lower() == lower then
            targetId = ids[i]
            break
          end
        end
      end
    end
    if targetId then
      if C_TradeSkillUI.OpenRecipe then
        pcall(C_TradeSkillUI.OpenRecipe, targetId)
      end
      local okCraft = pcall(C_TradeSkillUI.CraftRecipe, targetId, qty)
      if okCraft then return true end
    end
  end
  -- 2. Legacy Classic Era DoTradeSkill
  if GetNumTradeSkills and GetTradeSkillInfo and DoTradeSkill then
    local num = GetNumTradeSkills() or 0
    local lower = recipeName:lower()
    for i = 1, num do
      local name, skillType = GetTradeSkillInfo(i)
      if name and skillType ~= "header" and name:lower() == lower then
        if SelectTradeSkill then pcall(SelectTradeSkill, i) end
        local okCraft = pcall(DoTradeSkill, i, qty)
        if okCraft then return true end
      end
    end
  end
  return PlayerSync.SelectTradeSkillByName(recipeName, recipeId)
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

--- Check if a recipe is known in the open TradeSkill window or cached known recipes.
--- Returns true if known, false if known-list was scanned and recipe is absent, or nil if never scanned.
function PlayerSync.IsRecipeKnown(recipeId, recipeName, profSlug)
  local slug = profSlug or openProfessionSlug or (ForeverCraftCharDB and ForeverCraftCharDB.options and ForeverCraftCharDB.options.profession)
  local store = slug and getKnownStore(slug, false) or nil
  if store then
    if recipeId and store.ids[recipeId] == true then
      return true
    end
    if type(recipeName) == "string" and recipeName ~= "" and store.names[recipeName:lower()] == true then
      return true
    end
  end

  if recipeId and C_TradeSkillUI and C_TradeSkillUI.GetRecipeInfo then
    local ok, info = pcall(C_TradeSkillUI.GetRecipeInfo, recipeId)
    if ok and type(info) == "table" then
      if info.learned == true then
        return true
      end
      if openProfessionSlug and slug == openProfessionSlug and info.learned == false then
        return false
      end
    end
  end

  if store and store.scanned then
    return false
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
