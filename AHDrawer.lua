-- AHDrawer.lua — Docked Auction House "Click-Buy" drawer (C_AuctionHouse commodities +
-- Auctionator bridge + price-spike guard + Skip & Re-Route + in-mail tracking),
-- dual-action MerchantFrame (1-click Vendor Buy + 12-stack-safe Sell Phase Crafts),
-- BankFrame 1-click Withdraw Mats, and MailFrame 1-click Attach Mats / DE Greens.
local _, ns = ...

local AHDrawer = {}
ns.AHDrawer = AHDrawer

local DRAWER_W = 266
local DRAWER_H = 440
local MAX_SELL_STACKS_PER_CLICK = 12 -- Matches WoW's 12-slot Buyback tab so every click is 100% recoverable
local MAX_MAIL_ATTACHMENTS = 12

local C = {
  bgCanvas  = { 0.078, 0.063, 0.051, 0.98 }, -- #14100d warm dark soot shell
  bgPanel   = { 0.098, 0.075, 0.055, 0.98 }, -- #19130e warm dark bronze slat
  bgPanelAlt = { 0.072, 0.056, 0.043, 0.96 }, -- alternating dark row slat
  bgInset   = { 0.051, 0.039, 0.031, 1.00 }, -- #0d0a08 recessed soot well
  bgHover   = { 0.175, 0.130, 0.088, 1.00 }, -- warm bronze hover
  bgActive  = { 0.235, 0.165, 0.095, 1.00 }, -- warm amber-bronze active
  bgGold    = { 0.431, 0.098, 0.094, 0.96 }, -- #6e1918 matte wine-claret primary
  bgEmerald = { 0.090, 0.255, 0.120, 0.92 }, -- warm uncommon green confirm
  bgWarn    = { 0.310, 0.175, 0.055, 0.85 }, -- amber caution
  border    = { 0.245, 0.195, 0.140, 1.00 }, -- subtle dark bronze
  borderHi  = { 0.416, 0.329, 0.208, 1.00 }, -- #6a5435 antique bronze
  borderAu  = { 0.949, 0.788, 0.361, 0.78 }, -- #f2c95c warm gold
  borderEm  = { 0.243, 0.878, 0.243, 0.75 }, -- #3ee03e uncommon green
  textMain  = { 0.922, 0.890, 0.827 },       -- #ebe3d3 warm parchment
  textSub   = { 0.784, 0.753, 0.706 },       -- #c8c0b4
  textMute  = { 0.643, 0.620, 0.588 },       -- #a49e96 muted warm gray
  gold      = { 0.949, 0.788, 0.361 },       -- #f2c95c
  emerald   = { 0.243, 0.878, 0.243 },       -- #3ee03e
}

local SOLID_BACKDROP = {
  bgFile = "Interface\\Buttons\\WHITE8x8",
  edgeFile = "Interface\\Buttons\\WHITE8x8",
  edgeSize = 1,
  insets = { left = 1, right = 1, top = 1, bottom = 1 },
}

local eventFrame = nil
local drawer = nil
local toggleTab = nil
local merchantBar = nil
local bankBar = nil
local mailBar = nil
local drawerRows = {}
local drawerCollapsed = false
local isAHVisible = false
local isMerchantVisible = false
local isBankVisible = false
local isMailVisible = false
local merchantMatches = {}
local merchantTotalCopper = 0
local merchantSellSlots = {}
local merchantSellTotalCopper = 0
local merchantSellExtraStacks = 0
local merchantBuyLocked = false
local merchantSellLocked = false
local merchantDismissed = false
local bankWithdrawSlots = {}
local bankWithdrawLocked = false
local bankRefreshPending = false
local bankDismissed = false
local mailAltPlan = nil
local mailDeSlots = {}
local mailAttachLocked = false
local mailDismissed = false
local nonCommodityItems = {}
local pendingAutoSearchItemId = nil

-- Click-buy state machine
local buyState = {
  selectedItemId = nil,
  status = "idle", -- "idle" | "searching" | "quoting" | "ready" | "confirming"
  stateStartedAt = 0,
  watchdogSeq = 0,
  searchedItemId = nil,
  liveAvailable = 0,
  liveUnitPrice = 0,
  liveEstTotal = 0,
  pendingItemId = nil,
  pendingName = nil,
  pendingQty = 0,
  estUnitPrice = 0,
  quotedUnitPrice = 0,
  quotedTotalPrice = 0,
  statusMsg = "",
}

local function inCombat()
  return InCombatLockdown and InCombatLockdown() == true or false
end

local function isSecret(v)
  if ns.IsSecret then
    return ns.IsSecret(v)
  end
  if issecretvalue then
    local ok, s = pcall(issecretvalue, v)
    if ok and s then return true end
  end
  if type(v) == "table" and issecrettable then
    local ok, s = pcall(issecrettable, v)
    if ok and s then return true end
  end
  return false
end

local function plainNumber(v)
  if ns.PlainNumber then
    local n = ns.PlainNumber(v)
    if type(n) == "number" and n == n and n < math.huge and n > -math.huge then
      return n
    end
    return nil
  end
  if isSecret(v) then return nil end
  if type(v) == "number" and v == v and v < math.huge and v > -math.huge then
    return v
  end
  return nil
end

local function hasTemplate(name)
  return C_XMLUtil and type(C_XMLUtil.GetTemplateInfo) == "function" and C_XMLUtil.GetTemplateInfo(name) ~= nil
end

local function utf8Truncate(str, maxChars)
  if type(str) ~= "string" or maxChars <= 0 then
    return ""
  end
  local len = #str
  if len <= maxChars then
    return str
  end
  local count = 0
  local i = 1
  while i <= len do
    local b = string.byte(str, i)
    local step = (b >= 240 and 4) or (b >= 224 and 3) or (b >= 192 and 2) or 1
    count = count + 1
    if count > maxChars then
      return str:sub(1, i - 1)
    end
    i = i + step
  end
  return str
end

local function getOwnedMapForShopping()
  if not ns.PlayerSync or not ns.PlayerSync.GetOwnedCounts then
    return nil
  end
  local opts = ForeverCraftCharDB and ForeverCraftCharDB.options
  return ns.PlayerSync.GetOwnedCounts(opts and opts.useAlts == true)
end

local function makeBox(frameType, name, parent, template)
  local tpl = template
  if BackdropTemplateMixin then
    tpl = tpl and (tpl .. ",BackdropTemplate") or "BackdropTemplate"
  end
  return CreateFrame(frameType, name, parent, tpl)
end

local function stylePanel(frame, bg, border)
  if frame and frame.SetBackdrop then
    if frame._backdropApplied ~= SOLID_BACKDROP then
      frame:SetBackdrop(SOLID_BACKDROP)
      frame._backdropApplied = SOLID_BACKDROP
    end
    frame:SetBackdropColor(bg[1], bg[2], bg[3], bg[4] or 1)
    frame:SetBackdropBorderColor(border[1], border[2], border[3], border[4] or 1)
  end
end

local function applyCompactFont(fs, size)
  if fs and fs.SetFont and STANDARD_TEXT_FONT then
    pcall(fs.SetFont, fs, STANDARD_TEXT_FONT, size or 10.5, "")
  end
end

local function makeBtn(parent, w, h, text, onClick, tip)
  local btn = makeBox("Button", nil, parent)
  btn:SetSize(w, h)
  stylePanel(btn, C.bgInset, C.border)
  local fs = btn:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
  applyCompactFont(fs, 10.5)
  fs:SetPoint("LEFT", 4, 0)
  fs:SetPoint("RIGHT", -4, 0)
  fs:SetJustifyH("CENTER")
  fs:SetWordWrap(false)
  fs:SetText(text)
  btn.label = fs
  btn._tooltip = tip
  btn._bg = C.bgInset
  btn._bd = C.border
  function btn:SetStyle(bg, bd, txtColor)
    self._bg = bg
    self._bd = bd
    stylePanel(self, bg, bd)
    if txtColor then
      self.label:SetTextColor(txtColor[1], txtColor[2], txtColor[3])
    end
  end
  btn:SetScript("OnEnter", function(self)
    stylePanel(self, C.bgHover, C.borderHi)
    if self._tooltip and GameTooltip then
      GameTooltip:SetOwner(self, "ANCHOR_TOP")
      GameTooltip:AddLine(self._tooltip, 0.9, 0.92, 0.96, true)
      GameTooltip:Show()
    end
  end)
  btn:SetScript("OnLeave", function(self)
    stylePanel(self, self._bg, self._bd)
    if GameTooltip then
      GameTooltip:Hide()
    end
  end)
  if onClick then
    btn:SetScript("OnClick", onClick)
  end
  return btn
end

local function resetQuote(msg, clearSearch)
  if (buyState.status == "quoting" or buyState.status == "ready")
    and C_AuctionHouse and C_AuctionHouse.CancelCommoditiesPurchase
  then
    pcall(C_AuctionHouse.CancelCommoditiesPurchase)
  end
  buyState.status = "idle"
  buyState.stateStartedAt = 0
  buyState.pendingItemId = nil
  buyState.pendingName = nil
  buyState.pendingQty = 0
  buyState.quotedUnitPrice = 0
  buyState.quotedTotalPrice = 0
  if clearSearch then
    buyState.searchedItemId = nil
    buyState.liveAvailable = 0
    buyState.liveUnitPrice = 0
    buyState.liveEstTotal = 0
  end
  buyState.statusMsg = msg or ""
end

local function isCommodityCandidate(item)
  return item and not item.isPattern and not nonCommodityItems[item.itemId]
end

local function supportsCommodityBuy()
  return type(C_AuctionHouse) == "table"
    and type(C_AuctionHouse.SendSearchQuery) == "function"
    and type(C_AuctionHouse.StartCommoditiesPurchase) == "function"
    and type(C_AuctionHouse.ConfirmCommoditiesPurchase) == "function"
end

local function armBuyWatchdog()
  buyState.watchdogSeq = (buyState.watchdogSeq or 0) + 1
  local seq = buyState.watchdogSeq
  if C_Timer and C_Timer.After then
    C_Timer.After(5.1, function()
      local now = GetTime and GetTime() or 0
      if seq ~= buyState.watchdogSeq then
        return
      end
      if (now - (buyState.stateStartedAt or 0)) < 5.0 then
        return
      end
      if buyState.status == "searching" or buyState.status == "quoting" or buyState.status == "confirming" then
        local wasSearch = (buyState.status == "searching")
        resetQuote("AH request timed out — click again.", wasSearch)
        AHDrawer.Refresh(ns.lastResult)
      end
    end)
  end
end

local function requestCommoditySearch(itemId)
  if not isAHVisible or not itemId or not supportsCommodityBuy() or nonCommodityItems[itemId] then
    return false
  end
  if ns.PriceSource and ns.PriceSource.IsScanning and ns.PriceSource.IsScanning() then
    return false
  end
  if C_AuctionHouse.IsThrottledMessageSystemReady and not C_AuctionHouse.IsThrottledMessageSystemReady() then
    pendingAutoSearchItemId = itemId
    return false
  end
  pendingAutoSearchItemId = nil
  local itemKey = (C_AuctionHouse.MakeItemKey and C_AuctionHouse.MakeItemKey(itemId))
    or { itemID = itemId, itemLevel = 0, itemSuffix = 0, battlePetSpeciesID = 0 }
  local sorts = {}
  if Enum and Enum.AuctionHouseSortOrder then
    sorts[1] = { sortOrder = Enum.AuctionHouseSortOrder.Price, reverseSort = false }
  end
  buyState.status = "searching"
  buyState.stateStartedAt = GetTime and GetTime() or 0
  buyState.searchedItemId = nil
  local ok = pcall(C_AuctionHouse.SendSearchQuery, itemKey, sorts, false)
  if not ok then
    buyState.status = "idle"
    buyState.stateStartedAt = 0
  else
    armBuyWatchdog()
  end
  return ok
end

local function summarizeCommodityResults(itemId, neededQty)
  if not itemId or not C_AuctionHouse or not C_AuctionHouse.GetNumCommoditySearchResults or not C_AuctionHouse.GetCommoditySearchResultInfo then
    return 0, 0, 0
  end
  local okNum, rawNum = pcall(C_AuctionHouse.GetNumCommoditySearchResults, itemId)
  local num = (okNum and plainNumber(rawNum)) or 0
  local totalAvail = 0
  local filled = 0
  local totalCost = 0
  local firstUnit = 0
  for i = 1, num do
    local okInfo, info = pcall(C_AuctionHouse.GetCommoditySearchResultInfo, itemId, i)
    if okInfo and type(info) == "table" and not isSecret(info) then
      local up = plainNumber(info.unitPrice)
      local qty = plainNumber(info.quantity)
      if up and up > 0 and qty and qty > 0 then
        if firstUnit == 0 then
          firstUnit = up
        end
        totalAvail = totalAvail + qty
        if filled < neededQty then
          local take = math.min(neededQty - filled, qty)
          totalCost = totalCost + take * up
          filled = filled + take
        end
      end
    end
  end
  local avgUnit = (filled > 0) and math.floor(totalCost / filled + 0.5) or firstUnit
  return totalAvail, avgUnit, totalCost
end

local function getRemainingAHItems(result)
  local out = {}
  local doneList = {}
  if not result then
    return out, doneList, 0, 0, nil
  end
  local ahList, _, activePhase = nil, nil, nil
  if ns.GetActiveShoppingLists then
    ahList, _, activePhase = ns.GetActiveShoppingLists(result)
  else
    ahList = result.ahShoppingList
  end
  if not ahList then
    return out, doneList, 0, 0, activePhase
  end
  local ownedMap = getOwnedMapForShopping()
  local totalRemCost = 0
  local inMailTotal = 0
  for i = 1, #ahList do
    local eff = ns.GetEffectiveShoppingItem(ahList[i], ownedMap)
    if eff then
      if eff.inMail > 0 then
        inMailTotal = inMailTotal + 1
      end
      if eff.isDone then
        doneList[#doneList + 1] = eff
      else
        out[#out + 1] = eff
        totalRemCost = totalRemCost + eff.remainingCost
      end
    end
  end
  return out, doneList, totalRemCost, inMailTotal, activePhase
end

local function findSelectedItem(remaining)
  if #remaining == 0 then
    buyState.selectedItemId = nil
    return nil
  end
  if buyState.selectedItemId then
    for i = 1, #remaining do
      if remaining[i].itemId == buyState.selectedItemId then
        return remaining[i]
      end
    end
  end
  buyState.selectedItemId = remaining[1].itemId
  return remaining[1]
end

local function anchorDrawerToAH()
  if not drawer then
    return
  end
  local parentFrame = AuctionHouseFrame or AuctionFrame
  drawer:ClearAllPoints()
  local flipLeft = false
  if parentFrame and parentFrame.GetRight and UIParent and UIParent.GetRight then
    local okR, pr = pcall(parentFrame.GetRight, parentFrame)
    local okU, ur = pcall(UIParent.GetRight, UIParent)
    if okR and okU and type(pr) == "number" and type(ur) == "number" and (pr + DRAWER_W + 8) > ur then
      flipLeft = true
    end
  end
  if parentFrame and parentFrame.GetHeight then
    if flipLeft then
      drawer:SetPoint("TOPRIGHT", parentFrame, "TOPLEFT", -4, 0)
    else
      drawer:SetPoint("TOPLEFT", parentFrame, "TOPRIGHT", 4, 0)
    end
    local okH, ph = pcall(parentFrame.GetHeight, parentFrame)
    if okH and type(ph) == "number" and ph >= 320 and ph <= 660 then
      drawer:SetHeight(ph)
    else
      drawer:SetHeight(DRAWER_H)
    end
  else
    drawer:SetPoint("RIGHT", UIParent, "RIGHT", -24, 20)
    drawer:SetHeight(DRAWER_H)
  end

  if toggleTab then
    toggleTab:ClearAllPoints()
    if parentFrame then
      if flipLeft then
        toggleTab:SetPoint("TOPRIGHT", parentFrame, "TOPLEFT", -4, -12)
      else
        toggleTab:SetPoint("TOPLEFT", parentFrame, "TOPRIGHT", 4, -12)
      end
    else
      toggleTab:SetPoint("TOPRIGHT", UIParent, "TOPRIGHT", -24, -120)
    end
  end
end

local function pushToAuctionator()
  if not Auctionator or not Auctionator.API or not Auctionator.API.v1 then
    return
  end
  local remaining = getRemainingAHItems(ns.lastResult)
  if #remaining == 0 then
    buyState.statusMsg = "Nothing left to buy on AH!"
    AHDrawer.Refresh(ns.lastResult)
    return
  end
  local terms = {}
  for i = 1, #remaining do
    terms[#terms + 1] = remaining[i].name
  end
  if type(Auctionator.API.v1.MultiSearchExact) == "function" then
    local ok = pcall(Auctionator.API.v1.MultiSearchExact, "ForeverCraft", terms)
    if ok then
      buyState.statusMsg = string.format("Sent %d items to Auctionator Shopping.", #terms)
      AHDrawer.Refresh(ns.lastResult)
      return
    end
  end
  if type(Auctionator.API.v1.MultiSearch) == "function" then
    local ok = pcall(Auctionator.API.v1.MultiSearch, "ForeverCraft", terms)
    if ok then
      buyState.statusMsg = string.format("Sent %d items to Auctionator Shopping.", #terms)
      AHDrawer.Refresh(ns.lastResult)
    end
  end
end

local function handlePrimaryBuyClick()
  local remaining = getRemainingAHItems(ns.lastResult)
  local target = findSelectedItem(remaining)
  if not target then
    resetQuote("All AH items are checked off!")
    AHDrawer.Refresh(ns.lastResult)
    return
  end

  -- Prevent double-click race while an AH network call is in-flight (with 5s timeout recovery)
  local now = GetTime and GetTime() or 0
  if buyState.status == "searching" or buyState.status == "quoting" or buyState.status == "confirming" then
    if (now - (buyState.stateStartedAt or 0)) < 5.0 then
      return
    end
    resetQuote("Previous AH request timed out — retrying.", true)
  end

  -- Non-commodity items (patterns, Enchanting rods) or legacy AH: open search directly in AH frame
  if not isCommodityCandidate(target) or not supportsCommodityBuy() then
    resetQuote("Opened " .. target.name .. " in AH search.")
    if ns.PriceSource then
      ns.PriceSource.SearchItemInAH(target.name, target.itemId)
    end
    AHDrawer.Refresh(ns.lastResult)
    return
  end

  -- Step 0: Ensure fresh commodity search results exist (or refresh if 0 listed)
  if buyState.searchedItemId ~= target.itemId or buyState.liveAvailable <= 0 then
    buyState.statusMsg = "Loading live listings for " .. target.name .. "..."
    local okSearch = requestCommoditySearch(target.itemId)
    if not okSearch then
      buyState.statusMsg = "AH busy — will load as soon as ready."
    end
    AHDrawer.Refresh(ns.lastResult)
    return
  end

  local buyQty = target.remaining
  if buyState.liveAvailable > 0 and buyState.liveAvailable < buyQty then
    buyQty = buyState.liveAvailable
  end

  -- Step 2: Confirm locked commodity quote (hardware event #2)
  if buyState.status == "ready" and buyState.pendingItemId == target.itemId and buyState.pendingQty == buyQty then
    local money = nil
    if GetMoney then
      local okM, m = pcall(GetMoney)
      if okM then money = plainNumber(m) end
    end
    if money and buyState.quotedTotalPrice > 0 and money < buyState.quotedTotalPrice then
      resetQuote("Not enough gold (" .. ns.Pricing.FormatCopperPlain(buyState.quotedTotalPrice) .. " needed).")
      AHDrawer.Refresh(ns.lastResult)
      return
    end
    buyState.status = "confirming"
    buyState.stateStartedAt = now
    buyState.statusMsg = "Purchasing " .. buyQty .. "x " .. target.name .. "..."
    AHDrawer.Refresh(ns.lastResult)
    local ok = pcall(C_AuctionHouse.ConfirmCommoditiesPurchase, target.itemId, buyQty)
    if not ok then
      resetQuote("Purchase call blocked — opened in AH.", true)
      if ns.PriceSource then
        ns.PriceSource.SearchItemInAH(target.name, target.itemId)
      end
      AHDrawer.Refresh(ns.lastResult)
    else
      armBuyWatchdog()
    end
    return
  end

  -- Cancel any stale locked quote before starting a new quote
  if buyState.status == "ready" and C_AuctionHouse.CancelCommoditiesPurchase then
    pcall(C_AuctionHouse.CancelCommoditiesPurchase)
  end

  -- Step 1: Lock live commodity price (hardware event #1)
  buyState.status = "quoting"
  buyState.stateStartedAt = now
  buyState.pendingItemId = target.itemId
  buyState.pendingName = target.name
  buyState.pendingQty = buyQty
  buyState.estUnitPrice = target.unitPrice or 0
  buyState.quotedUnitPrice = 0
  buyState.quotedTotalPrice = 0
  buyState.statusMsg = "Quoting " .. buyQty .. "x " .. target.name .. "..."
  AHDrawer.Refresh(ns.lastResult)

  local ok = pcall(C_AuctionHouse.StartCommoditiesPurchase, target.itemId, buyQty)
  if not ok then
    resetQuote("Quote unavailable — opened in AH search.", true)
    if ns.PriceSource then
      ns.PriceSource.SearchItemInAH(target.name, target.itemId)
    end
    AHDrawer.Refresh(ns.lastResult)
  else
    armBuyWatchdog()
  end
end

local function ensureDrawer()
  if drawer or not CreateFrame then
    return drawer
  end

  drawer = makeBox("Frame", "ForeverCraftAHDrawer", UIParent)
  drawer:SetSize(DRAWER_W, DRAWER_H)
  drawer:SetFrameStrata("HIGH")
  drawer:SetFrameLevel(20)
  drawer:SetClampedToScreen(true)
  drawer:EnableMouse(true)
  stylePanel(drawer, C.bgCanvas, C.borderHi)

  -- Header
  local hdr = makeBox("Frame", nil, drawer)
  hdr:SetPoint("TOPLEFT", 1, -1)
  hdr:SetPoint("TOPRIGHT", -1, -1)
  hdr:SetHeight(30)
  stylePanel(hdr, C.bgPanel, C.border)

  local title = hdr:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
  applyCompactFont(title, 11)
  title:SetPoint("LEFT", 9, 0)
  title:SetText("|cfff2c95cFC|r |cffeef1f8Buy List|r")
  drawer.title = title

  local closeBtn = makeBtn(hdr, 20, 20, "X", function()
    drawerCollapsed = true
    drawer:Hide()
    if toggleTab and isAHVisible then
      toggleTab:Show()
    end
  end, "Collapse Forever Craft AH drawer")
  closeBtn:SetPoint("RIGHT", -6, 0)

  local scanBtn = makeBtn(hdr, 44, 20, "Scan", function()
    if ns.PriceSource then
      local opts = ForeverCraftCharDB and ForeverCraftCharDB.options
      local mode = (IsShiftKeyDown and IsShiftKeyDown()) and "full" or false
      ns.PriceSource.StartScan(opts and opts.profession or "tailoring", mode)
    end
  end, "Run Smart profession AH scan (Shift-click for Full AH Replicate scan)")
  scanBtn:SetPoint("RIGHT", closeBtn, "LEFT", -4, 0)
  drawer.scanBtn = scanBtn

  local atrBtn = makeBtn(hdr, 52, 20, "Atr List", pushToAuctionator, "Send remaining items to Auctionator Shopping tab")
  atrBtn:SetPoint("RIGHT", scanBtn, "LEFT", -4, 0)
  atrBtn:Hide()
  drawer.atrBtn = atrBtn

  -- Summary strip
  local sub = drawer:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
  applyCompactFont(sub, 10)
  sub:SetPoint("TOPLEFT", 10, -35)
  sub:SetPoint("TOPRIGHT", -10, -35)
  sub:SetJustifyH("LEFT")
  sub:SetTextColor(C.textMute[1], C.textMute[2], C.textMute[3])
  drawer.sub = sub

  -- Selected item header (so Buy button never truncates item names mid-word)
  local selItemTxt = drawer:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
  applyCompactFont(selItemTxt, 10.5)
  selItemTxt:SetPoint("TOPLEFT", 10, -50)
  selItemTxt:SetPoint("TOPRIGHT", -10, -50)
  selItemTxt:SetJustifyH("LEFT")
  selItemTxt:SetWordWrap(false)
  selItemTxt:SetTextColor(C.textMain[1], C.textMain[2], C.textMain[3])
  drawer.selItemTxt = selItemTxt

  -- Primary Click-Buy button (+ conditional Re-Route button on 0-listed or price spikes)
  local actionBtn = makeBtn(drawer, DRAWER_W - 16, 26, "1. Check Price", handlePrimaryBuyClick, "WoW requires 2 clicks per item: Check Price, then Confirm Buy")
  actionBtn:SetPoint("TOPLEFT", 8, -66)
  drawer.actionBtn = actionBtn

  local skipBtn = makeBtn(drawer, 68, 26, "Re-Route", function()
    local rem = getRemainingAHItems(ns.lastResult)
    local target = findSelectedItem(rem)
    if not target then
      return
    end
    resetQuote("Re-routing around " .. target.name .. "...", true)
    buyState.selectedItemId = nil
    if ns.ExcludeItemAndReroute then
      ns.ExcludeItemAndReroute(target.itemId, target.name)
    end
    local nextRem = getRemainingAHItems(ns.lastResult)
    local nextItem = findSelectedItem(nextRem)
    if nextItem and isCommodityCandidate(nextItem) and supportsCommodityBuy() then
      requestCommoditySearch(nextItem.itemId)
    end
    AHDrawer.Refresh(ns.lastResult)
  end, "Exclude this 0-listed or price-spiked material and re-solve to the next-cheapest recipe path")
  skipBtn:SetPoint("TOPRIGHT", -8, -66)
  skipBtn:SetStyle(C.bgWarn, C.borderAu, C.gold)
  skipBtn:Hide()
  drawer.skipBtn = skipBtn

  local statusTxt = drawer:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
  applyCompactFont(statusTxt, 10)
  statusTxt:SetPoint("TOPLEFT", 10, -96)
  statusTxt:SetPoint("TOPRIGHT", -10, -96)
  statusTxt:SetJustifyH("LEFT")
  statusTxt:SetWordWrap(false)
  statusTxt:SetTextColor(C.textMute[1], C.textMute[2], C.textMute[3])
  drawer.statusTxt = statusTxt

  -- Scrollable shopping list (guarded template for WoW: Forever 16001)
  local scroll
  local child
  if hasTemplate("MinimalScrollBar") and ScrollUtil and ScrollUtil.InitScrollFrameWithScrollBar then
    scroll = CreateFrame("ScrollFrame", "ForeverCraftAHDrawerScroll", drawer)
    scroll:SetPoint("TOPLEFT", 4, -112)
    scroll:SetPoint("BOTTOMRIGHT", -20, 28)
    scroll:EnableMouseWheel(true)
    child = CreateFrame("Frame", nil, scroll)
    child:SetWidth(DRAWER_W - 26)
    child:SetHeight(1)
    scroll:SetScrollChild(child)
    local sb = CreateFrame("EventFrame", "ForeverCraftAHDrawerScrollBar", drawer, "MinimalScrollBar")
    sb:SetPoint("TOPRIGHT", drawer, "TOPRIGHT", -4, -114)
    sb:SetPoint("BOTTOMRIGHT", drawer, "BOTTOMRIGHT", -4, 30)
    pcall(ScrollUtil.InitScrollFrameWithScrollBar, scroll, sb)
  else
    local scrollTpl = hasTemplate("UIPanelScrollFrameTemplate") and "UIPanelScrollFrameTemplate" or nil
    scroll = CreateFrame("ScrollFrame", "ForeverCraftAHDrawerScroll", drawer, scrollTpl)
    scroll:SetPoint("TOPLEFT", 4, -112)
    scroll:SetPoint("BOTTOMRIGHT", -24, 28)
    scroll:EnableMouseWheel(true)
    scroll:SetScript("OnMouseWheel", function(self, delta)
      if not self.GetVerticalScroll or not self.SetVerticalScroll then return end
      local cur = self:GetVerticalScroll() or 0
      local maxS = (self.GetVerticalScrollRange and self:GetVerticalScrollRange()) or 0
      self:SetVerticalScroll(math.max(0, math.min(maxS, cur - delta * 27)))
    end)
    child = CreateFrame("Frame", nil, scroll)
    child:SetWidth(DRAWER_W - 30)
    child:SetHeight(1)
    scroll:SetScrollChild(child)
  end
  drawer.scrollChild = child

  -- Footer bar (mail count + clear)
  local foot = makeBox("Frame", nil, drawer)
  foot:SetPoint("BOTTOMLEFT", 1, 1)
  foot:SetPoint("BOTTOMRIGHT", -1, 1)
  foot:SetHeight(24)
  stylePanel(foot, C.bgInset, C.border)

  local footTxt = foot:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
  applyCompactFont(footTxt, 10)
  footTxt:SetPoint("LEFT", 8, 0)
  footTxt:SetPoint("RIGHT", -66, 0)
  footTxt:SetJustifyH("LEFT")
  footTxt:SetTextColor(C.textMute[1], C.textMute[2], C.textMute[3])
  drawer.footTxt = footTxt

  local clearMailBtn = makeBtn(foot, 58, 18, "Clear Mail", function()
    ns.ClearInMailCounts()
  end, "Reset session in-mail tracking counts")
  clearMailBtn:SetPoint("RIGHT", -4, 0)
  drawer.clearMailBtn = clearMailBtn

  -- Collapsed reopen tab
  toggleTab = makeBtn(UIParent, 54, 24, "|cfff2c95cFC|r Buy", function()
    drawerCollapsed = false
    if ForeverCraftCharDB then
      ForeverCraftCharDB.hasOpenedMain = true
    end
    toggleTab:Hide()
    if not ns.lastResult then
      ns.RecomputeAndRender()
    end
    anchorDrawerToAH()
    drawer:Show()
    local rem = getRemainingAHItems(ns.lastResult)
    local first = findSelectedItem(rem)
    if first and isCommodityCandidate(first) and supportsCommodityBuy() then
      requestCommoditySearch(first.itemId)
    end
    AHDrawer.Refresh(ns.lastResult)
  end, "Open Forever Craft AH Buy List")
  toggleTab:SetFrameStrata("HIGH")
  toggleTab:SetFrameLevel(20)
  toggleTab:SetStyle(C.bgPanel, C.borderAu, C.gold)
  toggleTab:Hide()

  drawer:Hide()
  return drawer
end

local function getOrCreateDrawerRow(idx)
  local row = drawerRows[idx]
  if row then
    return row
  end

  row = makeBox("Button", nil, drawer.scrollChild)
  row:SetWidth(DRAWER_W - 30)
  row:SetHeight(26)
  row:RegisterForClicks("LeftButtonUp", "RightButtonUp")
  stylePanel(row, C.bgPanel, C.bgPanel)

  local chk = makeBox("Button", nil, row)
  chk:SetSize(14, 14)
  chk:SetPoint("LEFT", 4, 0)
  stylePanel(chk, C.bgInset, C.borderHi)
  local chkTxt = chk:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
  applyCompactFont(chkTxt, 9.5)
  chkTxt:SetPoint("CENTER", 0, 0)
  chk.label = chkTxt
  chk:SetScript("OnClick", function(self)
    local item = self:GetParent()._eff
    if item then
      ns.ToggleManualCheck(item.itemId)
    end
  end)
  row.chk = chk

  local nameTxt = row:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
  applyCompactFont(nameTxt, 10)
  nameTxt:SetPoint("LEFT", 22, 0)
  nameTxt:SetWidth(150)
  nameTxt:SetJustifyH("LEFT")
  nameTxt:SetWordWrap(false)
  row.nameTxt = nameTxt

  local priceTxt = row:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
  applyCompactFont(priceTxt, 10)
  priceTxt:SetPoint("RIGHT", -4, 0)
  priceTxt:SetWidth(60)
  priceTxt:SetJustifyH("RIGHT")
  priceTxt:SetWordWrap(false)
  row.priceTxt = priceTxt

  row:SetScript("OnEnter", function(self)
    stylePanel(self, C.bgHover, C.borderHi)
    if GameTooltip and self._eff then
      local e = self._eff
      GameTooltip:SetOwner(self, "ANCHOR_LEFT")
      if e.itemId and GameTooltip.SetItemByID then
        GameTooltip:SetItemByID(e.itemId)
      else
        GameTooltip:AddLine(e.name, 1, 1, 1)
      end
      GameTooltip:AddLine(" ")
      GameTooltip:AddLine(string.format("Need: %d  |  Bags/Bank: %d  |  In Mail: %d", e.needed, e.owned, e.inMail), 0.8, 0.85, 0.9)
      GameTooltip:AddLine("Left-click: select to buy / search in AH", 0.95, 0.79, 0.36)
      GameTooltip:AddLine("Right-click: mark item as bought", 0.55, 0.6, 0.7)
      GameTooltip:Show()
    end
  end)

  row:SetScript("OnLeave", function(self)
    stylePanel(self, self._baseBg or C.bgPanel, self._baseBd or C.bgPanel)
    if GameTooltip then
      GameTooltip:Hide()
    end
  end)

  row:SetScript("OnClick", function(self, mouseBtn)
    local e = self._eff
    if not e then
      return
    end
    if mouseBtn == "RightButton" then
      ns.ToggleManualCheck(e.itemId)
      return
    end
    if e.isDone then
      return
    end
    if buyState.selectedItemId ~= e.itemId then
      buyState.selectedItemId = e.itemId
      resetQuote("", true)
      if isCommodityCandidate(e) and supportsCommodityBuy() then
        requestCommoditySearch(e.itemId)
      end
    end
    if not isCommodityCandidate(e) or not supportsCommodityBuy() then
      if ns.PriceSource then
        ns.PriceSource.SearchItemInAH(e.name, e.itemId)
      end
      buyState.statusMsg = "Opened " .. e.name .. " in AH."
    end
    AHDrawer.Refresh(ns.lastResult)
  end)

  drawerRows[idx] = row
  return row
end

local function renderDrawerRowList(list, target, FormatCopper, y, rIdx)
  for i = 1, #list do
    local e = list[i]
    rIdx = rIdx + 1
    local row = getOrCreateDrawerRow(rIdx)
    row._eff = e
    local isSel = (not e.isDone and target and e.itemId == target.itemId)

    if isSel then
      row._baseBg = C.bgActive
      row._baseBd = C.borderAu
    elseif e.isDone then
      row._baseBg = C.bgInset
      row._baseBd = C.bgInset
    else
      row._baseBg = (rIdx % 2 == 0) and C.bgPanelAlt or C.bgPanel
      row._baseBd = row._baseBg
    end
    stylePanel(row, row._baseBg, row._baseBd)

    if e.isDone then
      stylePanel(row.chk, C.bgEmerald, C.borderEm)
      row.chk.label:SetText("|cff34d399*|r")
      local mailTag = e.inMail > 0 and " |cff7dd3fc(mail)|r" or ""
      row.nameTxt:SetText(string.format("|cff7c8496%dx %s|r%s", e.needed, e.name, mailTag))
      row.priceTxt:SetText("|cff34d399OK|r")
    else
      stylePanel(row.chk, C.bgInset, C.borderHi)
      row.chk.label:SetText("")
      local qtyCol = isSel and "|cfff2c95c" or "|cffeef1f8"
      row.nameTxt:SetText(string.format("%s%dx|r |cffcfd5e2%s|r", qtyCol, e.remaining, e.name))
      row.priceTxt:SetText(FormatCopper(e.remainingCost))
    end

    row:ClearAllPoints()
    row:SetPoint("TOPLEFT", 0, -y)
    row:Show()
    y = y + 27
  end
  return y, rIdx
end

function AHDrawer.IsActive()
  return isAHVisible or isMerchantVisible or isBankVisible or isMailVisible
end

function AHDrawer.Open()
  if not isAHVisible then
    return false
  end
  drawerCollapsed = false
  if ForeverCraftCharDB then
    ForeverCraftCharDB.hasOpenedMain = true
  end
  ensureDrawer()
  if toggleTab then
    toggleTab:Hide()
  end
  anchorDrawerToAH()
  if drawer then
    drawer:Show()
  end
  local rem = getRemainingAHItems(ns.lastResult)
  local first = findSelectedItem(rem)
  if first and isCommodityCandidate(first) and supportsCommodityBuy() then
    requestCommoditySearch(first.itemId)
  end
  AHDrawer.Refresh(ns.lastResult)
  return true
end

function AHDrawer.UpdateScanProgress(progress)
  if not drawer or not drawer.scanBtn then
    return
  end
  if progress and progress.scanning then
    local pct = tonumber(progress.pct) or 0
    drawer.scanBtn.label:SetText(string.format("%d%%", pct))
  else
    drawer.scanBtn.label:SetText("Scan")
  end
end

function AHDrawer.Refresh(result)
  if isMerchantVisible then
    AHDrawer.RefreshMerchantBar(result)
  end
  if isBankVisible then
    AHDrawer.RefreshBankBar(result)
  end
  if isMailVisible then
    AHDrawer.RefreshMailBar(result)
  end
  if not drawer or not isAHVisible or drawerCollapsed then
    return
  end

  local remaining, doneList, totalRemCost, inMailTotal, activePhase = getRemainingAHItems(result)
  local FormatCopper = ns.Pricing.FormatCopper
  local FormatPlain = ns.Pricing.FormatCopperPlain
  local totalPhases = result and result.phasePlan and result.phasePlan.phases and #result.phasePlan.phases or 1

  if drawer.title then
    if activePhase and totalPhases > 1 then
      drawer.title:SetText(string.format("|cfff2c95cFC|r |cffeef1f8P%d/%d Buy|r", activePhase.index, totalPhases))
    else
      drawer.title:SetText("|cfff2c95cFC|r |cffeef1f8Buy List|r")
    end
  end

  -- Show Auctionator quick-push if available
  if Auctionator and Auctionator.API and Auctionator.API.v1 and type(Auctionator.API.v1.MultiSearchExact) == "function" then
    drawer.atrBtn:Show()
  else
    drawer.atrBtn:Hide()
  end

  if #remaining == 0 then
    drawer.sub:SetText("|cff34d399All AH items ready!|r")
  else
    drawer.sub:SetText(string.format("%d item%s left  ·  ~%s", #remaining, (#remaining == 1 and "" or "s"), FormatPlain(totalRemCost)))
  end

  -- Update selected item line + primary Click-Buy button
  local target = findSelectedItem(remaining)
  local activeBuyQty = target and target.remaining or 0
  if target and buyState.searchedItemId == target.itemId and buyState.liveAvailable > 0 and buyState.liveAvailable < activeBuyQty then
    activeBuyQty = buyState.liveAvailable
  end

  if drawer.selItemTxt then
    if target then
      drawer.selItemTxt:SetText(string.format("|cfff2c95c%dx|r %s", activeBuyQty, target.name))
    else
      drawer.selItemTxt:SetText("|cff34d399Nothing left to buy on AH|r")
    end
  end

  local showSkip = false
  if not target then
    drawer.actionBtn.label:SetText("All Done!")
    drawer.actionBtn:SetStyle(C.bgEmerald, C.borderEm, C.emerald)
  elseif not isCommodityCandidate(target) or not supportsCommodityBuy() then
    drawer.actionBtn.label:SetText("Search in AH")
    drawer.actionBtn:SetStyle(C.bgActive, C.borderHi, C.textMain)
  elseif buyState.status == "searching" and buyState.searchedItemId == nil then
    drawer.actionBtn.label:SetText("Checking AH...")
    drawer.actionBtn:SetStyle(C.bgActive, C.borderHi, C.textSub)
  elseif buyState.status == "quoting" and buyState.pendingItemId == target.itemId then
    drawer.actionBtn.label:SetText("Checking price for " .. activeBuyQty .. "x...")
    drawer.actionBtn:SetStyle(C.bgActive, C.borderHi, C.textSub)
  elseif buyState.status == "confirming" and buyState.pendingItemId == target.itemId then
    drawer.actionBtn.label:SetText("Buying...")
    drawer.actionBtn:SetStyle(C.bgEmerald, C.borderEm, C.emerald)
  elseif buyState.status == "ready" and buyState.pendingItemId == target.itemId and buyState.pendingQty == activeBuyQty then
    local totalStr = FormatPlain(buyState.quotedTotalPrice)
    local isSpike = (target.unitPrice > 0 and buyState.quotedUnitPrice > target.unitPrice * 1.25)
    if isSpike then
      local pct = math.floor(((buyState.quotedUnitPrice - target.unitPrice) / target.unitPrice) * 100 + 0.5)
      drawer.actionBtn.label:SetText(string.format("Buy (+%d%%: %s)", pct, totalStr))
      drawer.actionBtn:SetStyle(C.bgWarn, C.borderAu, C.gold)
      showSkip = true
    else
      drawer.actionBtn.label:SetText(string.format("2. Confirm Buy (%s)", totalStr))
      drawer.actionBtn:SetStyle(C.bgEmerald, C.borderEm, C.emerald)
    end
  elseif buyState.searchedItemId == target.itemId and buyState.liveAvailable <= 0 then
    drawer.actionBtn.label:SetText("0 Listed - Refresh")
    drawer.actionBtn:SetStyle(C.bgInset, C.border, C.textMute)
    showSkip = true
  elseif buyState.searchedItemId == target.itemId then
    local liveTag = (buyState.liveEstTotal > 0) and (" (~" .. FormatPlain(buyState.liveEstTotal) .. ")") or ""
    drawer.actionBtn.label:SetText("1. Check Price" .. liveTag)
    drawer.actionBtn:SetStyle(C.bgGold, C.borderAu, C.gold)
  else
    drawer.actionBtn.label:SetText("1. Check Price")
    drawer.actionBtn:SetStyle(C.bgGold, C.borderAu, C.gold)
  end

  if drawer.skipBtn then
    if showSkip then
      drawer.actionBtn:SetWidth(DRAWER_W - 90)
      drawer.skipBtn:Show()
    else
      drawer.actionBtn:SetWidth(DRAWER_W - 16)
      drawer.skipBtn:Hide()
    end
  end

  if buyState.statusMsg ~= "" then
    drawer.statusTxt:SetText(buyState.statusMsg)
  elseif target and supportsCommodityBuy() and not target.isPattern then
    drawer.statusTxt:SetText("2 clicks per item: Check Price -> Confirm Buy")
  else
    drawer.statusTxt:SetText("Click an item to search in AH")
  end

  -- Populate rows: remaining first, then completed
  local y, rIdx = 0, 0
  y, rIdx = renderDrawerRowList(remaining, target, FormatCopper, y, rIdx)
  y, rIdx = renderDrawerRowList(doneList, target, FormatCopper, y, rIdx)
  for i = rIdx + 1, #drawerRows do
    drawerRows[i]:Hide()
  end
  drawer.scrollChild:SetHeight(math.max(1, y))

  if inMailTotal > 0 then
    drawer.footTxt:SetText(string.format("|cff7dd3fc%d item%s in mail|r", inMailTotal, inMailTotal == 1 and "" or "s"))
    drawer.clearMailBtn:Show()
  else
    drawer.footTxt:SetText("Right-click item to mark bought")
    drawer.clearMailBtn:Hide()
  end
end

----------------------------------------------------------------------
-- MERCHANT FRAME 1-CLICK VENDOR BUY STRIP
----------------------------------------------------------------------
-- Compat getter for WoW 11.0/12.0 C_MerchantFrame.GetItemInfo (table) and Classic GetMerchantItemInfo (varargs)
local function getMerchantItemDetails(mIdx)
  if C_MerchantFrame and C_MerchantFrame.GetItemInfo then
    local ok, info = pcall(C_MerchantFrame.GetItemInfo, mIdx)
    if ok and type(info) == "table" then
      return info.name, info.price, info.stackCount, info.numAvailable, info.hasExtendedCost == true
    end
  end
  if GetMerchantItemInfo then
    local ok, name, _, price, stackQty, numAvailable, _, _, extendedCost = pcall(GetMerchantItemInfo, mIdx)
    if ok then
      return name, price, stackQty, numAvailable, extendedCost == true
    end
  end
  return nil, nil, nil, nil, false
end

local function isLinkEnchanted(link)
  if type(link) ~= "string" then return false end
  local enchId = tonumber(link:match("item:%d+:(%d*)"))
  return enchId ~= nil and enchId > 0
end

local function verifyLiveContainerSlot(bag, slot, expectedItemId, requireUnbound)
  if C_Container and C_Container.GetContainerItemInfo then
    local ok, info = pcall(C_Container.GetContainerItemInfo, bag, slot)
    if not ok or type(info) ~= "table" or isSecret(info) then
      return false
    end
    local id = plainNumber(info.itemID)
    if not id or id ~= expectedItemId then
      return false
    end
    if info.isLocked == true then
      return false
    end
    if requireUnbound and (info.isBound == true or isLinkEnchanted(info.hyperlink)) then
      return false
    end
    return true
  elseif GetContainerItemInfo then
    local ok, _, _, locked, _, _, _, link, _, _, id = pcall(GetContainerItemInfo, bag, slot)
    if not ok then return false end
    local itemId = plainNumber(id) or (type(link) == "string" and tonumber(link:match("item:(%d+)")))
    if not itemId or itemId ~= expectedItemId or locked == true then
      return false
    end
    if requireUnbound and isLinkEnchanted(link) then
      return false
    end
    return true
  end
  return false
end

local function useContainerSlot(bag, slot)
  if inCombat() then
    return false
  end
  if C_Container and C_Container.UseContainerItem then
    return pcall(C_Container.UseContainerItem, bag, slot)
  elseif UseContainerItem then
    return pcall(UseContainerItem, bag, slot)
  end
  return false
end

local function pickupContainerSlot(bag, slot)
  if inCombat() then
    return false
  end
  if C_Container and C_Container.PickupContainerItem then
    return pcall(C_Container.PickupContainerItem, bag, slot)
  elseif PickupContainerItem then
    return pcall(PickupContainerItem, bag, slot)
  end
  return false
end

local function scanMerchantMatches(result)
  local matches = {}
  if not result or not GetMerchantNumItems then
    return matches, 0
  end
  local vendorList = result.vendorShoppingList
  if ns.GetActiveShoppingLists then
    local _, vList = ns.GetActiveShoppingLists(result)
    vendorList = vList
  end
  if not vendorList then
    return matches, 0
  end
  local ownedMap = getOwnedMapForShopping()
  local neededById = {}
  for i = 1, #vendorList do
    local eff = ns.GetEffectiveShoppingItem(vendorList[i], ownedMap)
    if eff and not eff.isDone and eff.remaining > 0 then
      neededById[eff.itemId] = eff
    end
  end
  if next(neededById) == nil then
    return matches, 0
  end

  local num = GetMerchantNumItems() or 0
  local totalCopper = 0
  for mIdx = 1, num do
    local itemId = GetMerchantItemID and GetMerchantItemID(mIdx) or nil
    if not itemId and GetMerchantItemLink then
      local link = GetMerchantItemLink(mIdx)
      if link then
        itemId = tonumber(link:match("item:(%d+)"))
      end
    end
    if itemId and neededById[itemId] then
      local name, price, stackQty, numAvailable, hasExtendedCost = getMerchantItemDetails(mIdx)
      local eff = neededById[itemId]
      if eff and not hasExtendedCost and (not numAvailable or numAvailable ~= 0) then
        local stack = math.max(1, stackQty or 1)
        local maxStack = math.max(stack, (GetMerchantItemMaxStack and GetMerchantItemMaxStack(mIdx)) or 20)
        local packsNeeded = math.ceil(eff.remaining / stack)
        if numAvailable and numAvailable > 0 then
          packsNeeded = math.min(packsNeeded, numAvailable)
        end
        if packsNeeded > 0 then
          local actualBuyQty = packsNeeded * stack
          local packPrice = (price and price > 0) and price or math.floor(eff.unitPrice * stack + 0.5)
          totalCopper = totalCopper + packsNeeded * packPrice
          matches[#matches + 1] = {
            merchantIndex = mIdx,
            itemId = itemId,
            name = name or eff.name,
            buyQty = actualBuyQty,
            packsNeeded = packsNeeded,
            stackQty = stack,
            maxStack = maxStack,
          }
          neededById[itemId] = nil
        end
      end
    end
  end
  return matches, totalCopper
end

local function executeMerchantBuy()
  if merchantBuyLocked or inCombat() or not AHDrawer.IsMerchantOpen() or not BuyMerchantItem or #merchantMatches == 0 then
    return
  end
  if GetMoney and merchantTotalCopper > 0 then
    local okM, rawM = pcall(GetMoney)
    local money = okM and plainNumber(rawM) or nil
    if money and money < merchantTotalCopper then
      if ns.Print then
        ns.Print("Not enough gold to buy vendor supplies (need " .. ns.Pricing.FormatCopperPlain(merchantTotalCopper) .. ").")
      end
      return
    end
  end

  merchantBuyLocked = true
  local toBuy = merchantMatches
  merchantMatches = {}
  local boughtNames = {}

  for i = 1, #toBuy do
    local m = toBuy[i]
    local packsLeft = m.packsNeeded or 1
    -- BuyMerchantItem(idx, count) takes number of vendor packs (each pack yields m.stackQty items)
    local maxPacksPerCall = math.max(1, math.floor((m.maxStack or 20) / math.max(1, m.stackQty or 1)))
    local itemOk = false
    while packsLeft > 0 do
      local batchPacks = math.min(packsLeft, maxPacksPerCall)
      local okBuy = pcall(BuyMerchantItem, m.merchantIndex, batchPacks)
      if okBuy then
        itemOk = true
      end
      packsLeft = packsLeft - batchPacks
    end
    if itemOk then
      boughtNames[#boughtNames + 1] = string.format("%dx %s", m.buyQty, m.name)
    end
  end

  if ns.Print and #boughtNames > 0 then
    ns.Print("Requested vendor supplies: " .. table.concat(boughtNames, ", "))
  end
  if #boughtNames > 0 and ns.AutoLockRouteOnPurchase then
    ns.AutoLockRouteOnPurchase("auto_purchase")
  end
  if C_Timer and C_Timer.After then
    C_Timer.After(0.5, function()
      merchantBuyLocked = false
      if isMerchantVisible and ns.lastResult then
        AHDrawer.RefreshMerchantBar(ns.lastResult)
      end
    end)
  else
    merchantBuyLocked = false
  end
end

--- Collect whitelist-only crafted items in bags eligible for 1-click vendor sell-back.
--- Never sells locked, soulbound, enchanted, or downstream-consumed items; caps at 12 stacks per click so
--- 100% of sold stacks remain recoverable in WoW's 12-slot Buyback tab.
function AHDrawer.CollectMerchantSellItems(result)
  local slots = {}
  if not result or not ns.PlayerSync or not ns.PlayerSync.FindBagSlotsForItems then
    return slots, 0, 0
  end
  local sellMap = {}
  local activePhase = ns.GetActivePhase and ns.GetActivePhase(result) or nil
  if activePhase then
    if activePhase.sellableOutputs then
      for itemId, info in pairs(activePhase.sellableOutputs) do
        sellMap[itemId] = info
      end
    end
  elseif result.steps then
    local consumedIds = {}
    for i = 1, #result.steps do
      local st = result.steps[i]
      if (st.consumedUnits or 0) > 0 and st.resultItemId then
        consumedIds[st.resultItemId] = true
      end
      if st.materials then
        for j = 1, #st.materials do
          local mid = st.materials[j].itemId
          if mid then consumedIds[mid] = true end
        end
      end
    end
    for i = 1, #result.steps do
      local st = result.steps[i]
      if st.canAutoVendor and st.resultItemId and not consumedIds[st.resultItemId] and (st.resultSellPrice or 0) > 0 then
        local qty = st.surplusUnits or ((st.crafts or 0) * math.max(1, st.outputQuantity or 1))
        local prev = sellMap[st.resultItemId]
        if prev then
          prev.maxQty = (prev.maxQty or 0) + qty
        else
          sellMap[st.resultItemId] = {
            itemId = st.resultItemId,
            name = st.resultName or st.recipeName,
            sellPrice = st.resultSellPrice,
            maxQty = qty,
          }
        end
      end
    end
  end
  if next(sellMap) == nil then
    return slots, 0, 0
  end

  local bagHits = ns.PlayerSync.FindBagSlotsForItems(sellMap)
  local remQuota = {}
  for id, meta in pairs(sellMap) do
    local mq = meta and plainNumber(meta.maxQty) or nil
    if mq and mq > 0 then
      remQuota[id] = mq
    end
  end
  local totalCopper = 0
  local extraStacks = 0
  for i = 1, #bagHits do
    local hit = bagHits[i]
    -- Hard safety gates: never touch locked, soulbound, or enchanted gear, or exceed planned sell quota!
    if not hit.isLocked and not hit.isBound and not hit.hasEnchant then
      local cnt = hit.count or 1
      local quota = remQuota[hit.itemId]
      local withinQuota = (quota == nil) or (quota >= cnt)
      if withinQuota then
        if quota ~= nil then
          remQuota[hit.itemId] = quota - cnt
        end
        if #slots < MAX_SELL_STACKS_PER_CLICK then
          local meta = sellMap[hit.itemId]
          local slotVal = (meta and (meta.sellPrice or meta.vendorEach) or 0) * cnt
          totalCopper = totalCopper + slotVal
          slots[#slots + 1] = {
            bag = hit.bag,
            slot = hit.slot,
            itemId = hit.itemId,
            name = meta and meta.name or ("Item " .. tostring(hit.itemId)),
            count = cnt,
            valueCopper = slotVal,
          }
        else
          extraStacks = extraStacks + 1
        end
      end
    end
  end
  return slots, totalCopper, extraStacks
end

local function executeMerchantSell()
  if merchantSellLocked or inCombat() or not AHDrawer.IsMerchantOpen() or #merchantSellSlots == 0 then
    return
  end
  if MerchantFrame and MerchantFrame.IsShown and not MerchantFrame:IsShown() then
    return
  end
  merchantSellLocked = true
  local batch = merchantSellSlots
  local totalVal = 0
  merchantSellSlots = {}
  merchantSellTotalCopper = 0
  local soldStacks = 0
  for i = 1, #batch do
    local s = batch[i]
    if verifyLiveContainerSlot(s.bag, s.slot, s.itemId, true) and useContainerSlot(s.bag, s.slot) then
      soldStacks = soldStacks + 1
      totalVal = totalVal + (s.valueCopper or 0)
    end
  end
  if ns.Print and soldStacks > 0 then
    local extraNote = merchantSellExtraStacks > 0
      and string.format(" (%d more stacks left — click again)", merchantSellExtraStacks)
      or ""
    ns.Print(string.format(
      "Sold %d crafted stack%s for ~%s (all %d in Buyback tab)%s.",
      soldStacks,
      soldStacks == 1 and "" or "s",
      ns.Pricing.FormatCopperPlain(totalVal),
      soldStacks,
      extraNote
    ))
  end
  if C_Timer and C_Timer.After then
    C_Timer.After(0.45, function()
      merchantSellLocked = false
      if isMerchantVisible and ns.lastResult then
        AHDrawer.RefreshMerchantBar(ns.lastResult)
      end
    end)
  else
    merchantSellLocked = false
  end
end

local function ensureMerchantBar()
  if merchantBar or not CreateFrame then
    return merchantBar
  end
  merchantBar = makeBox("Frame", "ForeverCraftMerchantBar", UIParent)
  merchantBar:SetSize(336, 32)
  merchantBar:SetFrameStrata("HIGH")
  merchantBar:SetFrameLevel(20)
  merchantBar:EnableMouse(true)
  stylePanel(merchantBar, C.bgCanvas, C.borderAu)

  local lbl = merchantBar:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
  applyCompactFont(lbl, 10)
  lbl:SetPoint("LEFT", 8, 0)
  lbl:SetJustifyH("LEFT")
  lbl:SetWordWrap(false)
  merchantBar.label = lbl

  local closeBtn = makeBtn(merchantBar, 18, 18, "X", function()
    merchantDismissed = true
    merchantBar:Hide()
  end, "Dismiss vendor bar for this visit")
  closeBtn:SetPoint("RIGHT", -4, 0)
  merchantBar.closeBtn = closeBtn

  local sellBtn = makeBtn(merchantBar, 114, 22, "Sell Crafts", executeMerchantSell, "Sell crafted vendor-trash outputs (max 12 stacks per click so 100% stay in Buyback; skips bags, bound, enchanted, and kept items)")
  sellBtn:SetPoint("RIGHT", closeBtn, "LEFT", -4, 0)
  sellBtn:SetStyle(C.bgEmerald, C.borderEm, C.emerald)
  sellBtn:Hide()
  merchantBar.sellBtn = sellBtn

  local buyBtn = makeBtn(merchantBar, 92, 22, "Buy Missing", executeMerchantBuy, "Buy exact remaining Forever Craft supplies from this vendor")
  buyBtn:SetPoint("RIGHT", closeBtn, "LEFT", -4, 0)
  buyBtn:SetStyle(C.bgGold, C.borderAu, C.gold)
  buyBtn:Hide()
  merchantBar.buyBtn = buyBtn

  merchantBar:SetScript("OnEnter", function(self)
    if GameTooltip and (#merchantMatches > 0 or #merchantSellSlots > 0) then
      GameTooltip:SetOwner(self, "ANCHOR_TOP")
      if #merchantMatches > 0 then
        GameTooltip:AddLine("Forever Craft: Buy Supplies", 0.95, 0.79, 0.36)
        for i = 1, #merchantMatches do
          local m = merchantMatches[i]
          GameTooltip:AddLine(string.format("  %dx %s", m.buyQty, m.name), 0.9, 0.92, 0.96)
        end
      end
      if #merchantSellSlots > 0 then
        if #merchantMatches > 0 then GameTooltip:AddLine(" ") end
        GameTooltip:AddLine(string.format("Forever Craft: Sell Phase Crafts (%d stacks)", #merchantSellSlots), 0.20, 0.83, 0.60)
        local byName = {}
        local order = {}
        for i = 1, #merchantSellSlots do
          local s = merchantSellSlots[i]
          if not byName[s.name] then
            byName[s.name] = { qty = 0, val = 0 }
            order[#order + 1] = s.name
          end
          byName[s.name].qty = byName[s.name].qty + s.count
          byName[s.name].val = byName[s.name].val + s.valueCopper
        end
        for i = 1, #order do
          local n = order[i]
          GameTooltip:AddLine(string.format("  %dx %s (+%s)", byName[n].qty, n, ns.Pricing.FormatCopperPlain(byName[n].val)), 0.85, 0.95, 0.90)
        end
        if merchantSellExtraStacks > 0 then
          GameTooltip:AddLine(string.format("  (+%d more stacks ready for next click — 12-stack Buyback cap)", merchantSellExtraStacks), 0.75, 0.80, 0.88)
        end
      end
      GameTooltip:Show()
    end
  end)
  merchantBar:SetScript("OnLeave", function()
    if GameTooltip then GameTooltip:Hide() end
  end)

  merchantBar:Hide()
  return merchantBar
end

function AHDrawer.RefreshMerchantBar(result)
  if not isMerchantVisible or merchantDismissed then
    if merchantBar then
      merchantBar:Hide()
    end
    return
  end
  if not merchantBuyLocked then
    local matches, totalCopper = scanMerchantMatches(result)
    merchantMatches = matches
    merchantTotalCopper = totalCopper
  end
  if not merchantSellLocked then
    local sellSlots, sellCopper, extraStacks = AHDrawer.CollectMerchantSellItems(result)
    merchantSellSlots = sellSlots
    merchantSellTotalCopper = sellCopper
    merchantSellExtraStacks = extraStacks
  end
  local matches = merchantMatches
  local totalCopper = merchantTotalCopper
  local sellSlots = merchantSellSlots
  local sellCopper = merchantSellTotalCopper
  local extraStacks = merchantSellExtraStacks

  if #matches == 0 and #sellSlots == 0 then
    if merchantBar then
      merchantBar:Hide()
    end
    return
  end
  local bar = ensureMerchantBar()
  if not bar then
    return
  end
  bar:ClearAllPoints()
  if MerchantFrame then
    bar:SetPoint("BOTTOMLEFT", MerchantFrame, "TOPLEFT", 0, 4)
    local mw = 336
    if MerchantFrame.GetWidth then
      local okW, rawW = pcall(MerchantFrame.GetWidth, MerchantFrame)
      local w = okW and plainNumber(rawW) or nil
      if w and w > 0 then mw = w end
    end
    bar:SetWidth(math.max(336, math.min(440, mw)))
  else
    bar:SetPoint("CENTER", UIParent, "CENTER", 0, 200)
  end

  local leftAnchorBtn = bar.closeBtn
  if #sellSlots > 0 then
    local sellLbl = string.format("Sell %d (+%s)", #sellSlots, ns.Pricing.FormatCopperPlain(sellCopper))
    bar.sellBtn.label:SetText(sellLbl)
    bar.sellBtn:ClearAllPoints()
    bar.sellBtn:SetPoint("RIGHT", leftAnchorBtn, "LEFT", -4, 0)
    bar.sellBtn:Show()
    leftAnchorBtn = bar.sellBtn
  else
    bar.sellBtn:Hide()
  end

  if #matches > 0 then
    bar.buyBtn.label:SetText("Buy (" .. ns.Pricing.FormatCopperPlain(totalCopper) .. ")")
    bar.buyBtn:ClearAllPoints()
    bar.buyBtn:SetPoint("RIGHT", leftAnchorBtn, "LEFT", -4, 0)
    bar.buyBtn:Show()
    leftAnchorBtn = bar.buyBtn
  else
    bar.buyBtn:Hide()
  end

  bar.label:ClearAllPoints()
  bar.label:SetPoint("LEFT", 8, 0)
  bar.label:SetPoint("RIGHT", leftAnchorBtn, "LEFT", -6, 0)

  if #matches > 0 and #sellSlots > 0 then
    bar.label:SetText(string.format("|cfff2c95cFC:|r %d buy · %d sell", #matches, #sellSlots))
  elseif #matches > 0 then
    local parts = {}
    for i = 1, math.min(2, #matches) do
      parts[#parts + 1] = string.format("%dx %s", matches[i].buyQty, matches[i].name)
    end
    if #matches > 2 then parts[#parts + 1] = string.format("+%d", #matches - 2) end
    bar.label:SetText("|cfff2c95cFC:|r " .. table.concat(parts, ", "))
  else
    local extraTag = extraStacks > 0 and string.format(" (+%d)", extraStacks) or ""
    bar.label:SetText(string.format("|cff34d399FC Sell:|r %d stack%s%s", #sellSlots, #sellSlots == 1 and "" or "s", extraTag))
  end
  bar:Show()
end

----------------------------------------------------------------------
-- BANK FRAME 1-CLICK WITHDRAW PHASE MATS BAR
----------------------------------------------------------------------
function AHDrawer.CollectBankWithdrawSlots(result)
  local out = {}
  if not result or not ns.PlayerSync or not ns.PlayerSync.FindBankSlotsForItems then
    return out
  end
  local bagCounts = ns.PlayerSync.GetBagCounts and ns.PlayerSync.GetBagCounts() or {}
  local ahList, vendorList = nil, nil
  if ns.GetActiveShoppingLists then
    ahList, vendorList = ns.GetActiveShoppingLists(result)
  else
    ahList = result.ahShoppingList or {}
    vendorList = result.vendorShoppingList or {}
  end

  local neededInBags = {}
  local namesById = {}
  local function addMissing(list)
    if not list then return end
    for i = 1, #list do
      local it = list[i]
      local inBags = bagCounts[it.itemId] or 0
      local short = math.max(0, (it.quantity or 0) - inBags)
      if short > 0 then
        neededInBags[it.itemId] = (neededInBags[it.itemId] or 0) + short
        namesById[it.itemId] = it.name
      end
    end
  end
  addMissing(ahList)
  addMissing(vendorList)
  if next(neededInBags) == nil then
    return out
  end

  local bankHits = ns.PlayerSync.FindBankSlotsForItems(neededInBags)
  local remainingNeed = {}
  for id, qty in pairs(neededInBags) do remainingNeed[id] = qty end
  local freeSlots = ns.PlayerSync.GetFreeBagSlots and ns.PlayerSync.GetFreeBagSlots()
  if freeSlots == nil then freeSlots = 24 end
  if freeSlots <= 0 then
    return out
  end

  for i = 1, #bankHits do
    local hit = bankHits[i]
    if remainingNeed[hit.itemId] and remainingNeed[hit.itemId] > 0 and #out < freeSlots then
      out[#out + 1] = {
        bag = hit.bag,
        slot = hit.slot,
        itemId = hit.itemId,
        name = namesById[hit.itemId] or ("Item " .. tostring(hit.itemId)),
        count = hit.count,
      }
      remainingNeed[hit.itemId] = remainingNeed[hit.itemId] - hit.count
    end
  end
  return out
end

local function executeBankWithdraw()
  if bankWithdrawLocked or inCombat() or not isBankVisible or #bankWithdrawSlots == 0 then
    return
  end
  if BankFrame and BankFrame.IsShown and not BankFrame:IsShown() then
    return
  end
  bankWithdrawLocked = true
  local batch = bankWithdrawSlots
  bankWithdrawSlots = {}
  local moved = 0
  for i = 1, #batch do
    local s = batch[i]
    if verifyLiveContainerSlot(s.bag, s.slot, s.itemId, false) and useContainerSlot(s.bag, s.slot) then
      moved = moved + 1
    end
  end
  if ns.Print and moved > 0 then
    ns.Print(string.format("Withdrew %d reagent stack%s from Bank.", moved, moved == 1 and "" or "s"))
  end
  if C_Timer and C_Timer.After then
    C_Timer.After(0.45, function()
      bankWithdrawLocked = false
      if isBankVisible and ns.lastResult then
        AHDrawer.RefreshBankBar(ns.lastResult)
      end
    end)
  else
    bankWithdrawLocked = false
  end
end

local function ensureBankBar()
  if bankBar or not CreateFrame then
    return bankBar
  end
  bankBar = makeBox("Frame", "ForeverCraftBankBar", UIParent)
  bankBar:SetSize(360, 32)
  bankBar:SetFrameStrata("HIGH")
  bankBar:SetFrameLevel(20)
  bankBar:EnableMouse(true)
  stylePanel(bankBar, C.bgCanvas, C.borderEm)

  local lbl = bankBar:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
  applyCompactFont(lbl, 10)
  lbl:SetPoint("LEFT", 8, 0)
  lbl:SetPoint("RIGHT", -154, 0)
  lbl:SetJustifyH("LEFT")
  lbl:SetWordWrap(false)
  bankBar.label = lbl

  local closeBtn = makeBtn(bankBar, 18, 18, "X", function()
    bankDismissed = true
    bankBar:Hide()
  end, "Dismiss bank withdraw bar")
  closeBtn:SetPoint("RIGHT", -4, 0)

  local withdrawBtn = makeBtn(bankBar, 124, 22, "Withdraw Mats", executeBankWithdraw, "Withdraw reagents needed for your active Forever Craft phase from your Bank")
  withdrawBtn:SetPoint("RIGHT", closeBtn, "LEFT", -4, 0)
  withdrawBtn:SetStyle(C.bgEmerald, C.borderEm, C.emerald)
  bankBar.withdrawBtn = withdrawBtn

  bankBar:Hide()
  return bankBar
end

function AHDrawer.RefreshBankBar(result)
  if not isBankVisible or bankDismissed then
    if bankBar then bankBar:Hide() end
    return
  end
  local slots = AHDrawer.CollectBankWithdrawSlots(result)
  bankWithdrawSlots = slots
  if #slots == 0 then
    if bankBar then bankBar:Hide() end
    return
  end
  local bar = ensureBankBar()
  if not bar then return end
  bar:ClearAllPoints()
  if BankFrame then
    bar:SetPoint("BOTTOMLEFT", BankFrame, "TOPLEFT", 0, 4)
  else
    bar:SetPoint("CENTER", UIParent, "CENTER", 0, 200)
  end
  bar.label:SetText(string.format("|cff34d399FC Bank:|r %d needed stack%s found", #slots, #slots == 1 and "" or "s"))
  bar.withdrawBtn.label:SetText(string.format("Withdraw (%d)", #slots))
  bar:Show()
end

----------------------------------------------------------------------
-- MAIL FRAME 1-CLICK ATTACH MATS FOR ALT / ATTACH DE GREENS BAR
----------------------------------------------------------------------
function AHDrawer.CollectMailAttachments(result)
  local altPlan = nil
  local deSlots = {}
  if not ns.PlayerSync or not ns.PlayerSync.FindBagSlotsForItems then
    return altPlan, deSlots
  end

  local combinedTargets = {}
  local altCandidates = {}

  -- 1. Gather all items needed by alts on this realm+faction
  local rfKey = ns.PlayerSync.GetRealmFactionKey and ns.PlayerSync.GetRealmFactionKey() or "default"
  local me = ns.PlayerSync.GetCurrentCharacterName and ns.PlayerSync.GetCurrentCharacterName() or "Player"
  local routes = ForeverCraftDB and ForeverCraftDB.altActiveRoutes and ForeverCraftDB.altActiveRoutes[rfKey]
  if type(routes) == "table" then
    for charName, rec in pairs(routes) do
      if charName ~= me and type(rec) == "table" and type(rec.needed) == "table" and next(rec.needed) ~= nil then
        local remNeed = {}
        local hasAny = false
        for id, info in pairs(rec.needed) do
          local qty = type(info) == "table" and (plainNumber(info.qty) or 0) or 0
          if qty > 0 then
            remNeed[id] = qty
            combinedTargets[id] = true
            hasAny = true
          end
        end
        if hasAny then
          altCandidates[#altCandidates + 1] = { name = charName, remNeed = remNeed, slots = {} }
        end
      end
    end
  end

  -- 2. Gather crafted DE-disposition items for THIS character
  local deMap = {}
  if result and result.steps then
    for i = 1, #result.steps do
      local st = result.steps[i]
      if st.resultItemId and (st.resaleSource == "de" or st.dispositionOverride == "de" or st.disposition == "de") then
        deMap[st.resultItemId] = true
        combinedTargets[st.resultItemId] = true
      end
    end
  end

  if next(combinedTargets) == nil then
    return altPlan, deSlots
  end

  -- Single bag scan shared across all alts + DE greens
  local allHits = ns.PlayerSync.FindBagSlotsForItems(combinedTargets)
  for i = 1, #allHits do
    local h = allHits[i]
    if not h.isLocked and not h.isBound then
      for aIdx = 1, #altCandidates do
        local cand = altCandidates[aIdx]
        local need = cand.remNeed[h.itemId]
        if need and need > 0 and #cand.slots < MAX_MAIL_ATTACHMENTS then
          cand.slots[#cand.slots + 1] = h
          cand.remNeed[h.itemId] = need - (h.count or 1)
        end
      end
      if deMap[h.itemId] and not h.hasEnchant and #deSlots < MAX_MAIL_ATTACHMENTS then
        deSlots[#deSlots + 1] = h
      end
    end
  end

  local bestAlt, bestSlots = nil, nil
  for aIdx = 1, #altCandidates do
    local cand = altCandidates[aIdx]
    if #cand.slots > 0 and (not bestSlots or #cand.slots > #bestSlots) then
      bestAlt = cand.name
      bestSlots = cand.slots
    end
  end
  if bestAlt and bestSlots then
    altPlan = { recipient = bestAlt, slots = bestSlots }
  end

  return altPlan, deSlots
end

local function countFreeSendMailSlots()
  if not GetSendMailItem then
    return MAX_MAIL_ATTACHMENTS
  end
  local free = 0
  for idx = 1, MAX_MAIL_ATTACHMENTS do
    local ok, name = pcall(GetSendMailItem, idx)
    if ok and not name then
      free = free + 1
    end
  end
  return free
end

local function attachSlotsToSendMail(recipient, subject, slots)
  if mailAttachLocked or inCombat() or not isMailVisible or not slots or #slots == 0 then
    return
  end
  if MailFrame and MailFrame.IsShown and not MailFrame:IsShown() then
    return
  end
  if MailFrameTab_OnClick and MailFrameTab2 then
    pcall(MailFrameTab_OnClick, MailFrameTab2, 2)
  elseif MailFrameTab2 and MailFrameTab2.Click then
    pcall(MailFrameTab2.Click, MailFrameTab2)
  end
  -- Hard safety gate: never touch bag items if Send Mail tab isn't open (prevents equipping/consuming items!)
  if SendMailFrame and SendMailFrame.IsShown and not SendMailFrame:IsShown() then
    if ns.Print then
      ns.Print("Open the Send Mail tab first before attaching items.")
    end
    return
  end
  if recipient and SendMailNameEditBox and SendMailNameEditBox.SetText then
    pcall(SendMailNameEditBox.SetText, SendMailNameEditBox, recipient)
  end
  if subject and SendMailSubjectEditBox and SendMailSubjectEditBox.SetText then
    local cur = SendMailSubjectEditBox.GetText and SendMailSubjectEditBox:GetText() or ""
    if cur == "" then
      pcall(SendMailSubjectEditBox.SetText, SendMailSubjectEditBox, subject)
    end
  end
  local freeSlots = countFreeSendMailSlots()
  if freeSlots <= 0 then
    if ns.Print then
      ns.Print("Send Mail attachment slots are already full (12/12).")
    end
    return
  end
  mailAttachLocked = true
  local useSafePickup = ((C_Container and C_Container.PickupContainerItem) or PickupContainerItem) and ClickSendMailItemButton
  local attached = 0
  local limit = math.min(freeSlots, #slots)
  for i = 1, limit do
    local s = slots[i]
    if verifyLiveContainerSlot(s.bag, s.slot, s.itemId, true) then
      if useSafePickup then
        if pickupContainerSlot(s.bag, s.slot) then
          local okClick = pcall(ClickSendMailItemButton)
          if okClick then
            attached = attached + 1
          elseif ClearCursor then
            pcall(ClearCursor)
          end
        end
      elseif useContainerSlot(s.bag, s.slot) then
        attached = attached + 1
      end
    end
  end
  if ns.Print and attached > 0 then
    ns.Print(string.format("Attached %d stack%s to mail%s.", attached, attached == 1 and "" or "s", recipient and (" for " .. recipient) or ""))
  end
  if C_Timer and C_Timer.After then
    C_Timer.After(0.45, function()
      mailAttachLocked = false
      if isMailVisible and ns.lastResult then
        AHDrawer.RefreshMailBar(ns.lastResult)
      end
    end)
  else
    mailAttachLocked = false
  end
end

local function ensureMailBar()
  if mailBar or not CreateFrame then
    return mailBar
  end
  mailBar = makeBox("Frame", "ForeverCraftMailBar", UIParent)
  mailBar:SetSize(340, 32)
  mailBar:SetFrameStrata("HIGH")
  mailBar:SetFrameLevel(20)
  mailBar:EnableMouse(true)
  stylePanel(mailBar, C.bgCanvas, C.borderHi)

  local lbl = mailBar:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
  applyCompactFont(lbl, 10)
  lbl:SetPoint("LEFT", 8, 0)
  lbl:SetJustifyH("LEFT")
  lbl:SetWordWrap(false)
  mailBar.label = lbl

  local closeBtn = makeBtn(mailBar, 18, 18, "X", function()
    mailDismissed = true
    mailBar:Hide()
  end, "Dismiss mail helper bar")
  closeBtn:SetPoint("RIGHT", -4, 0)
  mailBar.closeBtn = closeBtn

  local deBtn = makeBtn(mailBar, 114, 22, "Attach DE", function()
    attachSlotsToSendMail(nil, "Forever Craft DE Greens", mailDeSlots)
  end, "Attach up to 12 crafted DE items to Send Mail")
  deBtn:SetPoint("RIGHT", closeBtn, "LEFT", -4, 0)
  deBtn:SetStyle(C.bgActive, C.borderHi, C.textMain)
  deBtn:Hide()
  mailBar.deBtn = deBtn

  local altBtn = makeBtn(mailBar, 132, 22, "Attach Mats", function()
    if mailAltPlan then
      attachSlotsToSendMail(mailAltPlan.recipient, "Forever Craft Mats", mailAltPlan.slots)
    end
  end, "Switch to Send Mail, fill your crafter alt's name, and attach up to 12 needed reagent stacks")
  altBtn:SetPoint("RIGHT", closeBtn, "LEFT", -4, 0)
  altBtn:SetStyle(C.bgGold, C.borderAu, C.gold)
  altBtn:Hide()
  mailBar.altBtn = altBtn

  mailBar:Hide()
  return mailBar
end

function AHDrawer.RefreshMailBar(result)
  if not isMailVisible or mailDismissed then
    if mailBar then mailBar:Hide() end
    return
  end
  local altPlan, deSlots = AHDrawer.CollectMailAttachments(result)
  mailAltPlan = altPlan
  mailDeSlots = deSlots
  if not altPlan and #deSlots == 0 then
    if mailBar then mailBar:Hide() end
    return
  end
  local bar = ensureMailBar()
  if not bar then return end
  bar:ClearAllPoints()
  if MailFrame then
    bar:SetPoint("BOTTOMLEFT", MailFrame, "TOPLEFT", 0, 4)
  else
    bar:SetPoint("CENTER", UIParent, "CENTER", 0, 200)
  end

  local leftAnchor = bar.closeBtn
  if #deSlots > 0 then
    bar.deBtn.label:SetText(string.format("Attach DE (%d)", #deSlots))
    bar.deBtn:ClearAllPoints()
    bar.deBtn:SetPoint("RIGHT", leftAnchor, "LEFT", -4, 0)
    bar.deBtn:Show()
    leftAnchor = bar.deBtn
  else
    bar.deBtn:Hide()
  end

  if altPlan then
    bar.altBtn.label:SetText(string.format("For %s (%d)", utf8Truncate(altPlan.recipient, 9), #altPlan.slots))
    bar.altBtn:ClearAllPoints()
    bar.altBtn:SetPoint("RIGHT", leftAnchor, "LEFT", -4, 0)
    bar.altBtn:Show()
    leftAnchor = bar.altBtn
  else
    bar.altBtn:Hide()
  end

  bar.label:ClearAllPoints()
  bar.label:SetPoint("LEFT", 8, 0)
  bar.label:SetPoint("RIGHT", leftAnchor, "LEFT", -6, 0)
  bar.label:SetText("|cfff2c95cFC Mail:|r Ready")
  bar:Show()
end

----------------------------------------------------------------------
-- LIFECYCLE & EVENTS
----------------------------------------------------------------------
local function shouldAutoOpenDrawer()
  if drawerCollapsed then
    return false
  end
  if ForeverCraftCharDB and ForeverCraftCharDB.hasOpenedMain then
    return true
  end
  local opts = ForeverCraftCharDB and ForeverCraftCharDB.options
  if opts and opts.profession and ns.PlayerSync and ns.PlayerSync.GetProfessionSkill then
    local liveSkill = ns.PlayerSync.GetProfessionSkill(opts.profession)
    if liveSkill ~= nil and liveSkill < (opts.toSkill or 300) then
      return true
    end
  end
  return false
end

function AHDrawer.IsMerchantOpen()
  return isMerchantVisible == true or (MerchantFrame and MerchantFrame.IsShown and MerchantFrame:IsShown()) or false
end

function AHDrawer.BuyMerchantSupplies()
  if not AHDrawer.IsMerchantOpen() then
    return false
  end
  if #merchantMatches == 0 and ns.lastResult then
    merchantMatches, merchantTotalCopper = scanMerchantMatches(ns.lastResult)
  end
  if #merchantMatches == 0 then
    if ns.Print then
      ns.Print("This vendor doesn't sell any remaining supplies on your Shopping list.")
    end
    return false
  end
  executeMerchantBuy()
  return true
end

function AHDrawer.Init()
  if not CreateFrame or eventFrame then
    return
  end
  eventFrame = CreateFrame("Frame")
  ns.SafeRegisterEvent(eventFrame, "AUCTION_HOUSE_SHOW")
  ns.SafeRegisterEvent(eventFrame, "AUCTION_HOUSE_CLOSED")
  ns.SafeRegisterEvent(eventFrame, "AUCTION_HOUSE_THROTTLED_SYSTEM_READY")
  ns.SafeRegisterEvent(eventFrame, "AUCTION_HOUSE_THROTTLED_MESSAGE_DROPPED")
  ns.SafeRegisterEvent(eventFrame, "COMMODITY_SEARCH_RESULTS_UPDATED")
  ns.SafeRegisterEvent(eventFrame, "ITEM_SEARCH_RESULTS_UPDATED")
  ns.SafeRegisterEvent(eventFrame, "COMMODITY_PRICE_UPDATED")
  ns.SafeRegisterEvent(eventFrame, "COMMODITY_PRICE_UNAVAILABLE")
  ns.SafeRegisterEvent(eventFrame, "COMMODITY_PURCHASE_SUCCEEDED")
  ns.SafeRegisterEvent(eventFrame, "COMMODITY_PURCHASE_FAILED")
  ns.SafeRegisterEvent(eventFrame, "MERCHANT_SHOW")
  ns.SafeRegisterEvent(eventFrame, "MERCHANT_CLOSED")
  ns.SafeRegisterEvent(eventFrame, "BANKFRAME_OPENED")
  ns.SafeRegisterEvent(eventFrame, "BANKFRAME_CLOSED")
  ns.SafeRegisterEvent(eventFrame, "PLAYERBANKSLOTS_CHANGED")
  ns.SafeRegisterEvent(eventFrame, "MAIL_SHOW")
  ns.SafeRegisterEvent(eventFrame, "MAIL_CLOSED")

  eventFrame:SetScript("OnEvent", function(_, event, arg1, arg2)
    if event == "AUCTION_HOUSE_SHOW" then
      isAHVisible = true
      pendingAutoSearchItemId = nil
      resetQuote("", true)
      ensureDrawer()
      if not ns.lastResult and ns.RecomputeAndRender then
        ns.RecomputeAndRender()
      end
      anchorDrawerToAH()
      if C_Timer and C_Timer.After then
        C_Timer.After(0, anchorDrawerToAH)
      end
      if not shouldAutoOpenDrawer() then
        if drawer then drawer:Hide() end
        if toggleTab then toggleTab:Show() end
      else
        if toggleTab then toggleTab:Hide() end
        if drawer then drawer:Show() end
        local rem = getRemainingAHItems(ns.lastResult)
        local first = findSelectedItem(rem)
        if first and isCommodityCandidate(first) and supportsCommodityBuy() then
          requestCommoditySearch(first.itemId)
        end
        AHDrawer.Refresh(ns.lastResult)
      end
    elseif event == "AUCTION_HOUSE_CLOSED" then
      isAHVisible = false
      pendingAutoSearchItemId = nil
      nonCommodityItems = {}
      resetQuote("", true)
      if drawer then drawer:Hide() end
      if toggleTab then toggleTab:Hide() end
    elseif event == "AUCTION_HOUSE_THROTTLED_SYSTEM_READY" then
      if isAHVisible and not drawerCollapsed and pendingAutoSearchItemId and buyState.status == "idle" then
        local id = pendingAutoSearchItemId
        pendingAutoSearchItemId = nil
        requestCommoditySearch(id)
        AHDrawer.Refresh(ns.lastResult)
      end
    elseif event == "AUCTION_HOUSE_THROTTLED_MESSAGE_DROPPED" then
      if not isAHVisible or drawerCollapsed then
        return
      end
      if ns.PriceSource and ns.PriceSource.IsScanning and ns.PriceSource.IsScanning() then
        return
      end
      if buyState.status == "searching" then
        buyState.status = "idle"
        buyState.stateStartedAt = 0
        pendingAutoSearchItemId = buyState.selectedItemId
        buyState.statusMsg = "AH busy — retrying search..."
        AHDrawer.Refresh(ns.lastResult)
      elseif buyState.status == "quoting" or buyState.status == "confirming" then
        resetQuote("AH busy — click again.")
        AHDrawer.Refresh(ns.lastResult)
      end
    elseif event == "ITEM_SEARCH_RESULTS_UPDATED" then
      if not isAHVisible or drawerCollapsed then
        return
      end
      if ns.PriceSource and ns.PriceSource.IsScanning and ns.PriceSource.IsScanning() then
        return
      end
      local itemId = (type(arg1) == "table" and not isSecret(arg1) and plainNumber(arg1.itemID)) or nil
      local rem = getRemainingAHItems(ns.lastResult)
      local target = findSelectedItem(rem)
      if itemId and target and itemId == target.itemId then
        nonCommodityItems[itemId] = true
        resetQuote("Non-commodity item — click Search to open in AH.", true)
        AHDrawer.Refresh(ns.lastResult)
      end
    elseif event == "COMMODITY_SEARCH_RESULTS_UPDATED" then
      if not isAHVisible or drawerCollapsed then
        return
      end
      if ns.PriceSource and ns.PriceSource.IsScanning and ns.PriceSource.IsScanning() then
        return
      end
      local rem = getRemainingAHItems(ns.lastResult)
      local target = findSelectedItem(rem)
      local evId = plainNumber(arg1)
      if target and (not evId or evId == target.itemId) then
        if buyState.status == "quoting" or buyState.status == "ready" or buyState.status == "confirming" then
          return
        end
        local avail, avgUnit, estTotal = summarizeCommodityResults(target.itemId, target.remaining)
        buyState.searchedItemId = target.itemId
        buyState.liveAvailable = avail
        buyState.liveUnitPrice = avgUnit
        buyState.liveEstTotal = estTotal
        if buyState.status == "searching" then
          buyState.status = "idle"
          buyState.stateStartedAt = 0
        end
        if avail == 0 then
          buyState.statusMsg = "0 listed on AH right now."
        elseif avail < target.remaining then
          buyState.statusMsg = string.format("Only %d/%d listed - click Check Price to buy %d.", avail, target.remaining, avail)
        else
          buyState.statusMsg = string.format("Live: %s/ea (%d listed) - click Check Price.", ns.Pricing.FormatCopperPlain(avgUnit), avail)
        end
        AHDrawer.Refresh(ns.lastResult)
      end
    elseif event == "COMMODITY_PRICE_UPDATED" then
      if buyState.status == "quoting" and buyState.pendingItemId then
        local unitP = plainNumber(arg1) or 0
        local totP = plainNumber(arg2) or (unitP * buyState.pendingQty)
        buyState.quotedUnitPrice = unitP
        buyState.quotedTotalPrice = totP
        buyState.status = "ready"
        buyState.stateStartedAt = GetTime and GetTime() or 0
        buyState.statusMsg = string.format(
          "Price locked %s/ea - click Confirm Buy!",
          ns.Pricing.FormatCopperPlain(buyState.quotedUnitPrice)
        )
        AHDrawer.Refresh(ns.lastResult)
      end
    elseif event == "COMMODITY_PRICE_UNAVAILABLE" then
      if (buyState.status == "quoting" or buyState.status == "ready") and buyState.pendingName then
        resetQuote("Not enough listed — click Search or Re-Route.", true)
        AHDrawer.Refresh(ns.lastResult)
      end
    elseif event == "COMMODITY_PURCHASE_SUCCEEDED" then
      if buyState.status == "confirming" and buyState.pendingItemId and buyState.pendingQty > 0 then
        local boughtId = buyState.pendingItemId
        local boughtQty = buyState.pendingQty
        local boughtName = buyState.pendingName or "item"
        resetQuote(string.format("Bought %dx %s (in mail)!", boughtQty, boughtName), true)
        if PlaySound and SOUNDKIT and SOUNDKIT.IG_MAINMENU_OPTION_CHECKBOX_ON then
          pcall(PlaySound, SOUNDKIT.IG_MAINMENU_OPTION_CHECKBOX_ON)
        end
        ns.RecordInMailPurchase(boughtId, boughtQty)
        -- Advance past the just-bought item (even on partial-stock buys) & defer next search until AH throttle clears
        local rem = getRemainingAHItems(ns.lastResult)
        local nextTarget = nil
        for i = 1, #rem do
          if rem[i].itemId ~= boughtId then
            nextTarget = rem[i]
            break
          end
        end
        if not nextTarget then
          nextTarget = rem[1]
        end
        local prevSel = buyState.selectedItemId
        buyState.selectedItemId = nextTarget and nextTarget.itemId or nil
        if nextTarget and isCommodityCandidate(nextTarget) and supportsCommodityBuy() then
          pendingAutoSearchItemId = nextTarget.itemId
          if C_Timer and C_Timer.After then
            local scheduledId = nextTarget.itemId
            C_Timer.After(0.35, function()
              if isAHVisible and not drawerCollapsed and pendingAutoSearchItemId == scheduledId and buyState.status == "idle" then
                requestCommoditySearch(scheduledId)
                AHDrawer.Refresh(ns.lastResult)
              end
            end)
          end
        end
        if buyState.selectedItemId ~= prevSel then
          AHDrawer.Refresh(ns.lastResult)
        end
      end
    elseif event == "COMMODITY_PURCHASE_FAILED" then
      if buyState.status == "confirming" or buyState.status == "ready" then
        resetQuote("Purchase failed (price moved) — click Quote again.", true)
        AHDrawer.Refresh(ns.lastResult)
      end
    elseif event == "MERCHANT_SHOW" then
      isMerchantVisible = true
      merchantDismissed = false
      merchantBuyLocked = false
      merchantSellLocked = false
      if not ns.lastResult and ns.RecomputeAndRender then
        ns.RecomputeAndRender()
      elseif ns.RefreshAllViews then
        ns.RefreshAllViews()
      else
        AHDrawer.RefreshMerchantBar(ns.lastResult)
      end
    elseif event == "MERCHANT_CLOSED" then
      isMerchantVisible = false
      merchantDismissed = false
      merchantBuyLocked = false
      merchantSellLocked = false
      merchantMatches = {}
      merchantTotalCopper = 0
      merchantSellSlots = {}
      merchantSellTotalCopper = 0
      merchantSellExtraStacks = 0
      if merchantBar then
        merchantBar:Hide()
      end
      if ns.RefreshAllViews then
        ns.RefreshAllViews()
      end
    elseif event == "BANKFRAME_OPENED" then
      isBankVisible = true
      bankDismissed = false
      bankWithdrawLocked = false
      bankRefreshPending = false
      if not ns.lastResult and ns.RecomputeAndRender then
        ns.RecomputeAndRender()
      else
        AHDrawer.RefreshBankBar(ns.lastResult)
      end
    elseif event == "PLAYERBANKSLOTS_CHANGED" then
      if not isBankVisible then
        return
      end
      if not bankRefreshPending then
        bankRefreshPending = true
        if C_Timer and C_Timer.After then
          C_Timer.After(0.15, function()
            bankRefreshPending = false
            if isBankVisible and ns.lastResult then
              AHDrawer.RefreshBankBar(ns.lastResult)
            end
          end)
        else
          bankRefreshPending = false
          AHDrawer.RefreshBankBar(ns.lastResult)
        end
      end
    elseif event == "BANKFRAME_CLOSED" then
      isBankVisible = false
      bankDismissed = false
      bankWithdrawLocked = false
      bankRefreshPending = false
      bankWithdrawSlots = {}
      if bankBar then
        bankBar:Hide()
      end
    elseif event == "MAIL_SHOW" then
      isMailVisible = true
      mailDismissed = false
      mailAttachLocked = false
      if not ns.lastResult and ns.RecomputeAndRender then
        ns.RecomputeAndRender()
      else
        AHDrawer.RefreshMailBar(ns.lastResult)
      end
    elseif event == "MAIL_CLOSED" then
      isMailVisible = false
      mailDismissed = false
      mailAttachLocked = false
      mailAltPlan = nil
      mailDeSlots = {}
      if mailBar then
        mailBar:Hide()
      end
    end
  end)
end
