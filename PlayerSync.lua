-- PlayerSync.lua — Live character profession, skill, faction, bag+bank, and TradeSkill integration
-- Supports both WoW: Forever 1.60.1 (GetProfessions / C_TradeSkillUI / C_Container) and Classic Era APIs.
local _, ns = ...

local PlayerSync = {}
ns.PlayerSync = PlayerSync

local playerSkills = {} -- [professionSlug] = { skill = number, maxSkill = number }
local bagCounts = {} -- [itemId] = count (live bags 0..4)
local prevBagCounts = {} -- snapshot before last refresh for in-mail delta reconciliation
local mergedOwned = {} -- [itemId] = bags + cached bank
local mergedOwnedWithAlts = nil -- lazily built cache invalidated on bag/bank/world changes
local mergedOwnedWithAltsKey = nil
local knownRecipesByProf = {} -- [professionSlug] = { ids = {}, names = {}, manualIds = {}, manualNames = {}, scanned = true }
local syncFrame = nil
local pendingBagRefresh = false
local pendingBankRefresh = false
local pendingSkillRefresh = false
local pendingRecipeScan = false
local syncTimer = 0
local updateAttached = false
local openProfessionSlug = nil
local bagsInitialized = false
local isBankOpen = false
local isMailOpen = false
local mailClosedAt = 0

local function plainString(v)
  if ns.PlainString then
    return ns.PlainString(v)
  end
  if type(v) ~= "string" then
    return nil
  end
  if issecretvalue and issecretvalue(v) then
    return nil
  end
  if canaccessvalue and not canaccessvalue(v) then
    return nil
  end
  local ok, pos = pcall(string.find, v, "|K", 1, true)
  if not ok or pos ~= nil then
    return nil
  end
  return v
end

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

local function isForeignTradeSkill()
  if C_TradeSkillUI then
    if C_TradeSkillUI.IsTradeSkillLinked then
      local ok, linked = pcall(C_TradeSkillUI.IsTradeSkillLinked)
      if ok and linked then
        return true
      end
    end
    if C_TradeSkillUI.IsTradeSkillGuild then
      local ok, isGuild = pcall(C_TradeSkillUI.IsTradeSkillGuild)
      if ok and isGuild then
        return true
      end
    end
    if C_TradeSkillUI.IsNPCCrafting then
      local ok, isNpc = pcall(C_TradeSkillUI.IsNPCCrafting)
      if ok and isNpc then
        return true
      end
    end
  end
  if IsTradeSkillLinked then
    local ok, linked = pcall(IsTradeSkillLinked)
    if ok and linked then
      return true
    end
  end
  return false
end

local function isTradeSkillWindowReady()
  if C_TradeSkillUI and C_TradeSkillUI.IsTradeSkillReady then
    local ok, ready = pcall(C_TradeSkillUI.IsTradeSkillReady)
    if ok and not ready then
      return false
    end
  end
  return true
end

local function safeRegisterEvent(frame, eventName)
  if ns.SafeRegisterEvent then
    return ns.SafeRegisterEvent(frame, eventName)
  end
  if not frame or not frame.RegisterEvent or type(eventName) ~= "string" or eventName == "" then
    return false
  end
  if C_EventUtils and C_EventUtils.IsEventValid then
    local okValid, isValid = pcall(C_EventUtils.IsEventValid, eventName)
    if okValid and not isValid then
      return false
    end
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
    return (ok and plainNumber(n)) or 0
  elseif GetContainerNumSlots then
    local ok, n = pcall(GetContainerNumSlots, bag)
    return (ok and plainNumber(n)) or 0
  end
  return 0
end

local function getSlotItem(bag, slot)
  if C_Container and C_Container.GetContainerItemInfo then
    local ok, info = pcall(C_Container.GetContainerItemInfo, bag, slot)
    if ok and type(info) == "table" then
      local itemId = plainNumber(info.itemID)
      if itemId then
        return itemId, plainNumber(info.stackCount) or 1
      end
    end
    return nil, 0
  elseif GetContainerItemInfo then
    local ok, _, count, _, _, _, _, link, _, _, itemId = pcall(GetContainerItemInfo, bag, slot)
    if not ok then
      return nil, 0
    end
    local cleanId = plainNumber(itemId)
    local cleanLink = plainString(link)
    if not cleanId and cleanLink then
      cleanId = tonumber(cleanLink:match("item:(%d+)"))
    end
    if cleanId then
      return cleanId, plainNumber(count) or 1
    end
  end
  return nil, 0
end

function PlayerSync.GetPlayerFaction()
  if UnitFactionGroup then
    local ok, f = pcall(UnitFactionGroup, "player")
    if ok and plainString(f) == "Horde" then
      return "horde"
    end
  end
  return "alliance"
end

local function skillsDiffer(prevMap, nextMap)
  for slug, rec in pairs(nextMap) do
    local p = prevMap[slug]
    if not p or p.skill ~= rec.skill or p.maxSkill ~= rec.maxSkill then
      return true
    end
  end
  for slug in pairs(prevMap) do
    if not nextMap[slug] then
      return true
    end
  end
  return false
end

function PlayerSync.RefreshSkills(skipRecipeScan)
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
            local cleanName = plainString(name)
            local cleanSkill = plainNumber(skillLevel)
            local cleanMax = plainNumber(maxSkillLevel)
            local cleanLine = plainNumber(skillLine)
            local prof = findProfession(cleanName, cleanLine)
            if prof and cleanSkill and cleanSkill > 0 then
              updated[prof.slug] = {
                skill = cleanSkill,
                maxSkill = cleanMax or 75,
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
        local lid = plainNumber(lineIds[i])
        if lid then
          local okP, info = pcall(C_TradeSkillUI.GetProfessionInfoBySkillLineID, lid)
          if okP and type(info) == "table" then
            local cleanSkill = plainNumber(info.skillLevel)
            if cleanSkill and cleanSkill > 0 then
              local cleanName = plainString(info.professionName)
              local parentId = plainNumber(info.parentProfessionID)
              local profId = plainNumber(info.professionID)
              local prof = (parentId and findProfession(nil, parentId))
                or findProfession(cleanName, profId or lid)
              if prof and not updated[prof.slug] then
                updated[prof.slug] = {
                  skill = cleanSkill,
                  maxSkill = plainNumber(info.maxSkillLevel) or 75,
                }
              end
            end
          end
        end
      end
    end
  end

  -- 3. Legacy Classic Era fallback: GetNumSkillLines() + GetSkillLineInfo()
  if GetNumSkillLines and GetSkillLineInfo then
    local okNum, num = pcall(GetNumSkillLines)
    num = okNum and plainNumber(num) or nil
    if num then
      for i = 1, num do
        local okLine, name, isHeader, _, skillRank, _, _, skillMaxRank = pcall(GetSkillLineInfo, i)
        local cleanName = okLine and plainString(name) or nil
        local cleanRank = okLine and plainNumber(skillRank) or nil
        if cleanName and not isHeader and cleanRank and cleanRank > 0 then
          local prof = findProfession(cleanName, nil)
          if prof and not updated[prof.slug] then
            updated[prof.slug] = {
              skill = cleanRank,
              maxSkill = plainNumber(skillMaxRank) or 75,
            }
          end
        end
      end
    end
  end

  -- 4. Active open TradeSkill / Professions window (instant update during crafting; ignore linked/guild/NPC windows!)
  local foundAnyOpenProf = false
  local foreign = isForeignTradeSkill()
  if foreign then
    openProfessionSlug = nil
  elseif C_TradeSkillUI and C_TradeSkillUI.GetBaseProfessionInfo then
    if isTradeSkillWindowReady() then
      local okBase, info = pcall(C_TradeSkillUI.GetBaseProfessionInfo)
      if okBase and type(info) == "table" then
        local profId = plainNumber(info.professionID)
        local parentId = plainNumber(info.parentProfessionID)
        local profName = plainString(info.professionName)
        if (profId and profId > 0) or (parentId and parentId > 0) or (profName and profName ~= "") then
          foundAnyOpenProf = true
          local prof = (parentId and findProfession(nil, parentId))
            or findProfession(profName, profId)
          local cleanSkill = plainNumber(info.skillLevel)
          if prof and cleanSkill and cleanSkill > 0 then
            openSlug = prof.slug
            updated[prof.slug] = {
              skill = cleanSkill,
              maxSkill = plainNumber(info.maxSkillLevel) or 300,
            }
          elseif not prof then
            openSlug = "__other__"
          end
        end
      end
    end
  elseif GetTradeSkillLine then
    local okTs, tsName, tsRank, tsMax = pcall(GetTradeSkillLine)
    local cleanTsName = okTs and plainString(tsName) or nil
    if cleanTsName and cleanTsName ~= "UNKNOWN" then
      foundAnyOpenProf = true
      local prof = findProfession(cleanTsName, nil)
      local cleanRank = plainNumber(tsRank)
      if prof and cleanRank and cleanRank > 0 then
        openSlug = prof.slug
        updated[prof.slug] = {
          skill = cleanRank,
          maxSkill = plainNumber(tsMax) or 300,
        }
      elseif not prof then
        openSlug = "__other__"
      end
    end
  end

  local changed = skillsDiffer(playerSkills, updated)
  playerSkills = updated
  if foundAnyOpenProf then
    openProfessionSlug = openSlug
    if not skipRecipeScan and openSlug and openSlug ~= "__other__" then
      PlayerSync.RefreshKnownRecipes(openSlug)
    end
  end
  return playerSkills, changed
end

local function ensureKnownStoreShape(store)
  if type(store.ids) ~= "table" then
    store.ids = {}
  end
  if type(store.names) ~= "table" then
    store.names = {}
  end
  if type(store.manualIds) ~= "table" then
    store.manualIds = {}
  end
  if type(store.manualNames) ~= "table" then
    store.manualNames = {}
  end
  return store
end

local function getKnownStore(slug, createIfMissing)
  if not slug then
    return nil
  end
  local store = knownRecipesByProf[slug]
  if not store and ForeverCraftCharDB and type(ForeverCraftCharDB.knownRecipes) == "table" and type(ForeverCraftCharDB.knownRecipes[slug]) == "table" then
    store = ensureKnownStoreShape(ForeverCraftCharDB.knownRecipes[slug])
    knownRecipesByProf[slug] = store
  elseif store then
    ensureKnownStoreShape(store)
  end
  if not store and createIfMissing then
    store = { ids = {}, names = {}, manualIds = {}, manualNames = {}, scanned = false }
    knownRecipesByProf[slug] = store
    if ForeverCraftCharDB then
      if type(ForeverCraftCharDB.knownRecipes) ~= "table" then
        ForeverCraftCharDB.knownRecipes = {}
      end
      ForeverCraftCharDB.knownRecipes[slug] = store
    end
  end
  return store
end

--- Scan currently open TradeSkill / Professions window to cache all known recipes for this profession.
function PlayerSync.RefreshKnownRecipes(profSlug)
  local slug = profSlug or openProfessionSlug
  if not slug or slug == "__other__" or isForeignTradeSkill() or not isTradeSkillWindowReady() then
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
        local rid = plainNumber(allIds[i])
        if rid then
          local okInfo, info = pcall(C_TradeSkillUI.GetRecipeInfo, rid)
          if okInfo and type(info) == "table" and info.learned == true then
            ids[rid] = true
            local rName = plainString(info.name)
            if rName and rName ~= "" then
              names[rName:lower()] = true
            end
          end
        end
      end
    end
  end

  -- 2. Legacy Classic Era TradeSkill fallback
  if not scanned and GetNumTradeSkills and GetTradeSkillInfo then
    local okNum, num = pcall(GetNumTradeSkills)
    num = okNum and plainNumber(num) or nil
    if num and num > 0 then
      scanned = true
      for i = 1, num do
        local okInfo, name, skillType = pcall(GetTradeSkillInfo, i)
        local rName = okInfo and plainString(name) or nil
        if rName and rName ~= "" and skillType ~= "header" then
          names[rName:lower()] = true
          if GetTradeSkillRecipeLink then
            local okLink, link = pcall(GetTradeSkillRecipeLink, i)
            local cleanLink = okLink and plainString(link) or nil
            if cleanLink then
              local spellId = tonumber(cleanLink:match("enchant:(%d+)")) or tonumber(cleanLink:match("spell:(%d+)"))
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
      -- Replace live knowns cleanly while preserving separate manual overrides
      store.ids = ids
      store.names = names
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
    store.manualIds[recipeId] = val or nil
    if not val then
      store.ids[recipeId] = nil
    end
  end
  local rName = plainString(recipeName)
  if rName and rName ~= "" then
    local low = rName:lower()
    store.manualNames[low] = val or nil
    if not val then
      store.names[low] = nil
    end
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

local function getValidRealmAndFaction()
  local realm = nil
  if GetRealmName then
    local ok, r = pcall(GetRealmName)
    if ok then
      local sr = plainString(r)
      if sr and sr ~= "" and sr ~= "Unknown" then
        realm = sr
      end
    end
  end
  local faction = nil
  if UnitFactionGroup then
    local ok, f = pcall(UnitFactionGroup, "player")
    if ok then
      local sf = plainString(f)
      if sf == "Alliance" or sf == "Horde" then
        faction = sf
      end
    end
  end
  return realm, faction
end

local function getValidCharName()
  if UnitName then
    local ok, n = pcall(UnitName, "player")
    if ok then
      local sn = plainString(n)
      if sn and sn ~= "" and sn ~= "Unknown" and sn ~= UNKNOWNOBJECT then
        return sn
      end
    end
  end
  return nil
end

function PlayerSync.HasValidIdentity()
  local realm, faction = getValidRealmAndFaction()
  return realm ~= nil and faction ~= nil and getValidCharName() ~= nil
end

local function getRealmFactionKey()
  local realm, faction = getValidRealmAndFaction()
  return (realm or "Unknown") .. "-" .. (faction or "Alliance")
end

local function getCharName()
  return getValidCharName() or "Player"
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
    local n = ok and plainNumber(lvl) or nil
    if n and n > 0 then
      return n
    end
  end
  return nil
end

function PlayerSync.GetPlayerMoney()
  if GetMoney then
    local ok, copper = pcall(GetMoney)
    local n = ok and plainNumber(copper) or nil
    if n and n >= 0 then
      return n
    end
  end
  return 0
end

local function wipeTable(t)
  for k in pairs(t) do
    t[k] = nil
  end
end

local function syncAltInventoryCache()
  if type(ForeverCraftDB) ~= "table" or not PlayerSync.HasValidIdentity() then
    return
  end
  if not ns.hasEnteredWorld and next(bagCounts) == nil then
    return
  end
  ForeverCraftDB.altInventory = ForeverCraftDB.altInventory or {}
  local rfKey = getRealmFactionKey()
  local rfTable = ForeverCraftDB.altInventory[rfKey]
  if type(rfTable) ~= "table" then
    rfTable = {}
    ForeverCraftDB.altInventory[rfKey] = rfTable
  end
  local me = getCharName()
  local rec = rfTable[me]
  if type(rec) ~= "table" then
    rec = { bags = {}, bank = {}, updatedAt = 0 }
    rfTable[me] = rec
  end
  if type(rec.bags) ~= "table" then rec.bags = {} else wipeTable(rec.bags) end
  if type(rec.bank) ~= "table" then rec.bank = {} else wipeTable(rec.bank) end

  local itemsDb = (ns.DataPackLoaded and type(ns.Items) == "table") and ns.Items or nil
  for id, cnt in pairs(bagCounts) do
    if cnt > 0 and (not itemsDb or itemsDb[id] ~= nil) then
      rec.bags[id] = cnt
    end
  end
  local bank = ForeverCraftCharDB and ForeverCraftCharDB.bankCounts
  if bank then
    for id, cnt in pairs(bank) do
      if cnt > 0 and (not itemsDb or itemsDb[id] ~= nil) then
        rec.bank[id] = cnt
      end
    end
  end
  rec.updatedAt = time and time() or 0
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
  mergedOwnedWithAlts = nil
  mergedOwnedWithAltsKey = nil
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
  local totalSlots = 0
  local bagIds = getPlayerBagIds()
  for bIdx = 1, #bagIds do
    local bag = bagIds[bIdx]
    local slots = getNumSlots(bag)
    totalSlots = totalSlots + slots
    for slot = 1, slots do
      local itemId, stack = getSlotItem(bag, slot)
      if itemId and stack > 0 then
        counts[itemId] = (counts[itemId] or 0) + stack
      end
    end
  end
  bagCounts = counts

  -- Reconcile session in-mail counts ONLY after initial loaded snapshot, outside bank, and during/right after mailbox interaction
  local now = GetTime and GetTime() or 0
  local recentMail = isMailOpen or (mailClosedAt > 0 and (now - mailClosedAt) <= 2.0)
  if bagsInitialized and not isBankOpen and recentMail and ForeverCraftCharDB and type(ForeverCraftCharDB.inMailCounts) == "table" then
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
  if ns.hasEnteredWorld and totalSlots > 0 then
    bagsInitialized = true
  end

  rebuildMergedOwned()
  return mergedOwned
end

function PlayerSync.RefreshBank()
  if not ForeverCraftCharDB or not isBankOpen then
    return
  end
  local bank = {}
  local totalSlots = 0
  local bankBags = getBankBagIds()
  for bIdx = 1, #bankBags do
    local bag = bankBags[bIdx]
    local slots = getNumSlots(bag)
    totalSlots = totalSlots + slots
    for slot = 1, slots do
      local itemId, stack = getSlotItem(bag, slot)
      if itemId and stack > 0 then
        bank[itemId] = (bank[itemId] or 0) + stack
      end
    end
  end
  if totalSlots == 0 then
    return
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
  local rfKey = getRealmFactionKey()
  if mergedOwnedWithAlts and mergedOwnedWithAltsKey == rfKey then
    return mergedOwnedWithAlts
  end
  local out = {}
  for id, cnt in pairs(mergedOwned) do
    out[id] = cnt
  end
  local rfTable = ForeverCraftDB and ForeverCraftDB.altInventory and ForeverCraftDB.altInventory[rfKey]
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
  mergedOwnedWithAlts = out
  mergedOwnedWithAltsKey = rfKey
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
  local hasApi = false
  local maxBag = (type(NUM_BAG_SLOTS) == "number" and NUM_BAG_SLOTS > 0) and NUM_BAG_SLOTS or 4
  for b = 0, maxBag do
    local n, bagType = nil, 0
    if C_Container and C_Container.GetContainerNumFreeSlots then
      local ok, f, bt = pcall(C_Container.GetContainerNumFreeSlots, b)
      if ok then
        n, bagType = plainNumber(f), plainNumber(bt)
      end
    elseif GetContainerNumFreeSlots then
      local ok, f, bt = pcall(GetContainerNumFreeSlots, b)
      if ok then
        n, bagType = plainNumber(f), plainNumber(bt)
      end
    end
    if n ~= nil then
      hasApi = true
      -- Only count general bags (bagType == 0) so profession/ammo bags don't distort gear-slot capacity
      if n > 0 and (bagType == nil or bagType == 0) then
        free = free + n
      end
    end
  end
  if hasApi then
    return free
  end
  return 24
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
        local ok, _, cnt, locked, _, _, _, itemLink, _, _, id, bound = pcall(GetContainerItemInfo, bag, slot)
        if ok then
          link = plainString(itemLink)
          itemId = plainNumber(id) or (link and tonumber(link:match("item:(%d+)")))
          stack = plainNumber(cnt) or 1
          isLocked = locked == true
          isBound = bound == true
          if not isBound and C_Item and C_Item.IsBound and ItemLocation and ItemLocation.CreateFromBagAndSlot then
            local okLoc, loc = pcall(ItemLocation.CreateFromBagAndSlot, ItemLocation, bag, slot)
            if okLoc and loc then
              local okB, bRes = pcall(C_Item.IsBound, loc)
              if okB and bRes == true then
                isBound = true
              end
            end
          end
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
  if type(recipeName) ~= "string" or recipeName == "" then
    return false
  end
  if isForeignTradeSkill() or (InCombatLockdown and InCombatLockdown()) then
    return false
  end
  local qty = math.max(1, math.floor(tonumber(count) or 1))
  -- 1. Modern WoW: Forever 1.60.1+ C_TradeSkillUI
  if C_TradeSkillUI and C_TradeSkillUI.CraftRecipe and isTradeSkillWindowReady() then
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
          local rName = (okInfo and type(info) == "table" and info.learned) and plainString(info.name) or nil
          if rName and rName:lower() == lower then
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
    local okNum, num = pcall(GetNumTradeSkills)
    num = okNum and plainNumber(num) or 0
    local lower = recipeName:lower()
    for i = 1, num do
      local okInfo, name, skillType = pcall(GetTradeSkillInfo, i)
      local cleanName = okInfo and plainString(name) or nil
      if cleanName and skillType ~= "header" and cleanName:lower() == lower then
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
    if recipeId and (store.ids[recipeId] == true or store.manualIds[recipeId] == true) then
      return true
    end
    local cleanName = plainString(recipeName)
    if cleanName and cleanName ~= "" then
      local low = cleanName:lower()
      if store.names[low] == true or store.manualNames[low] == true then
        return true
      end
    end
  end

  if recipeId
    and openProfessionSlug
    and slug == openProfessionSlug
    and not isForeignTradeSkill()
    and isTradeSkillWindowReady()
    and C_TradeSkillUI
    and C_TradeSkillUI.GetRecipeInfo
  then
    local ok, info = pcall(C_TradeSkillUI.GetRecipeInfo, recipeId)
    if ok and type(info) == "table" then
      if info.learned == true then
        return true
      end
      if info.learned == false then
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
  if type(recipeName) ~= "string" or recipeName == "" or isForeignTradeSkill() then
    return false
  end

  -- 1. Modern WoW: Forever 1.60.1+ / Retail C_TradeSkillUI
  if C_TradeSkillUI and C_TradeSkillUI.OpenRecipe and isTradeSkillWindowReady() then
    if recipeId and C_TradeSkillUI.GetRecipeInfo then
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
          local rName = (okInfo and type(info) == "table" and info.learned) and plainString(info.name) or nil
          if rName and rName:lower() == target then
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
  local okNum, num = pcall(GetNumTradeSkills)
  num = okNum and plainNumber(num) or 0
  if num == 0 then
    return false
  end
  local target = recipeName:lower()
  for i = 1, num do
    local okInfo, name, skillType = pcall(GetTradeSkillInfo, i)
    local cleanName = okInfo and plainString(name) or nil
    if cleanName and skillType ~= "header" and cleanName:lower() == target then
      pcall(SelectTradeSkill, i)
      if TradeSkillFrame_SetSelection then
        pcall(TradeSkillFrame_SetSelection, i)
      end
      if TradeSkillFrame_Update then
        pcall(TradeSkillFrame_Update)
      end
      return true
    end
  end
  return false
end

local function onSyncUpdate(self, elapsed)
  syncTimer = syncTimer - (elapsed or 0)
  if syncTimer > 0 then
    return
  end
  updateAttached = false
  self:SetScript("OnUpdate", nil)

  local doBags = pendingBagRefresh
  local doBank = pendingBankRefresh
  local doSkill = pendingSkillRefresh
  local doRecipes = pendingRecipeScan
  pendingBagRefresh = false
  pendingBankRefresh = false
  pendingSkillRefresh = false
  pendingRecipeScan = false

  if doBank and isBankOpen then
    PlayerSync.RefreshBank()
  end
  if doBags then
    PlayerSync.RefreshBags()
  end
  if doSkill then
    local _, skillChanged = PlayerSync.RefreshSkills(not doRecipes)
    if (skillChanged or doRecipes) and ns.OnPlayerSynced then
      ns.OnPlayerSynced("skill")
    elseif (doBags or doBank) and ns.OnPlayerSynced then
      ns.OnPlayerSynced("bags")
    end
  elseif (doBags or doBank) and ns.OnPlayerSynced then
    ns.OnPlayerSynced("bags")
  end
end

local function schedulePendingSync(wantBags, wantBank, wantSkill, wantRecipes, delay)
  if wantBags then pendingBagRefresh = true end
  if wantBank then pendingBankRefresh = true end
  if wantSkill then pendingSkillRefresh = true end
  if wantRecipes then pendingRecipeScan = true end
  syncTimer = delay or 0.15
  if syncFrame and not updateAttached then
    updateAttached = true
    syncFrame:SetScript("OnUpdate", onSyncUpdate)
  end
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
  if not safeRegisterEvent(syncFrame, "BAG_UPDATE_DELAYED") then
    safeRegisterEvent(syncFrame, "BAG_UPDATE")
  end
  safeRegisterEvent(syncFrame, "BANKFRAME_OPENED")
  safeRegisterEvent(syncFrame, "BANKFRAME_CLOSED")
  safeRegisterEvent(syncFrame, "PLAYERBANKSLOTS_CHANGED")
  safeRegisterEvent(syncFrame, "MAIL_SHOW")
  safeRegisterEvent(syncFrame, "MAIL_CLOSED")

  syncFrame:SetScript("OnEvent", function(_, event, arg1, arg2)
    if event == "PLAYER_ENTERING_WORLD" then
      ns.hasEnteredWorld = true
      mergedOwnedWithAlts = nil
      mergedOwnedWithAltsKey = nil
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
    elseif event == "TRADE_SKILL_SHOW" then
      if isForeignTradeSkill() then
        openProfessionSlug = nil
        return
      end
      PlayerSync.RefreshSkills(false)
      if ns.OnPlayerSynced then
        ns.OnPlayerSynced("tradeskill_show")
      end
    elseif event == "TRADE_SKILL_DATA_SOURCE_CHANGED" or event == "TRADE_SKILL_LIST_UPDATE" then
      schedulePendingSync(false, false, true, true, 0.12)
    elseif event == "TRADE_SKILL_UPDATE" or event == "SKILL_LINES_CHANGED" or event == "CHAT_MSG_SKILL" then
      schedulePendingSync(false, false, true, false, 0.12)
    elseif event == "BAG_UPDATE" or event == "BAG_UPDATE_DELAYED" then
      schedulePendingSync(true, isBankOpen, false, false, 0.2)
    elseif event == "BANKFRAME_OPENED" then
      isBankOpen = true
      PlayerSync.RefreshBank()
      if ns.OnPlayerSynced then
        ns.OnPlayerSynced("bags")
      end
    elseif event == "PLAYERBANKSLOTS_CHANGED" then
      if not isBankOpen then
        return
      end
      schedulePendingSync(false, true, false, false, 0.12)
    elseif event == "BANKFRAME_CLOSED" then
      isBankOpen = false
      pendingBankRefresh = false
      if ns.OnPlayerSynced then
        ns.OnPlayerSynced("bags")
      end
    elseif event == "MAIL_SHOW" then
      isMailOpen = true
    elseif event == "MAIL_CLOSED" then
      isMailOpen = false
      mailClosedAt = GetTime and GetTime() or 0
      schedulePendingSync(true, false, false, false, 0.25)
    end
  end)
end
