-- AHDrawer.lua — Docked Auction House "Click-Buy" drawer (C_AuctionHouse commodities +
-- Auctionator bridge + price-spike guard + in-mail tracking) and MerchantFrame 1-click vendor buy.
local _, ns = ...

local AHDrawer = {}
ns.AHDrawer = AHDrawer

local DRAWER_W = 266
local DRAWER_H = 440

local C = {
  bgCanvas  = { 0.055, 0.067, 0.090, 0.98 },
  bgPanel   = { 0.067, 0.082, 0.118, 0.98 },
  bgInset   = { 0.047, 0.059, 0.086, 1.00 },
  bgHover   = { 0.098, 0.120, 0.172, 1.00 },
  bgActive  = { 0.133, 0.161, 0.227, 1.00 },
  bgGold    = { 0.250, 0.200, 0.075, 0.55 },
  bgEmerald = { 0.070, 0.235, 0.175, 0.65 },
  bgWarn    = { 0.300, 0.165, 0.055, 0.70 },
  border    = { 0.122, 0.145, 0.200, 1.00 },
  borderHi  = { 0.227, 0.278, 0.388, 1.00 },
  borderAu  = { 0.949, 0.788, 0.361, 0.65 },
  borderEm  = { 0.204, 0.827, 0.600, 0.75 },
  textMain  = { 0.933, 0.945, 0.973 },
  textSub   = { 0.812, 0.835, 0.886 },
  textMute  = { 0.486, 0.518, 0.588 },
  gold      = { 0.949, 0.788, 0.361 },
  emerald   = { 0.204, 0.827, 0.600 },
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
local drawerRows = {}
local drawerCollapsed = false
local isAHVisible = false
local isMerchantVisible = false
local merchantMatches = {}
local merchantTotalCopper = 0
local merchantBuyLocked = false
local merchantDismissed = false
local nonCommodityItems = {}
local pendingAutoSearchItemId = nil

-- Click-buy state machine
local buyState = {
  selectedItemId = nil,
  status = "idle", -- "idle" | "searching" | "quoting" | "ready" | "confirming"
  stateStartedAt = 0,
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

local function makeBox(frameType, name, parent, template)
  local tpl = template
  if BackdropTemplateMixin then
    tpl = tpl and (tpl .. ",BackdropTemplate") or "BackdropTemplate"
  end
  return CreateFrame(frameType, name, parent, tpl)
end

local function stylePanel(frame, bg, border)
  if frame and frame.SetBackdrop then
    frame:SetBackdrop(SOLID_BACKDROP)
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
  end
  return ok
end

local function summarizeCommodityResults(itemId, neededQty)
  if not itemId or not C_AuctionHouse or not C_AuctionHouse.GetNumCommoditySearchResults or not C_AuctionHouse.GetCommoditySearchResultInfo then
    return 0, 0, 0
  end
  local num = C_AuctionHouse.GetNumCommoditySearchResults(itemId) or 0
  local totalAvail = 0
  local filled = 0
  local totalCost = 0
  local firstUnit = 0
  for i = 1, num do
    local info = C_AuctionHouse.GetCommoditySearchResultInfo(itemId, i)
    if info and info.unitPrice and info.unitPrice > 0 and info.quantity and info.quantity > 0 then
      if firstUnit == 0 then
        firstUnit = info.unitPrice
      end
      totalAvail = totalAvail + info.quantity
      if filled < neededQty then
        local take = math.min(neededQty - filled, info.quantity)
        totalCost = totalCost + take * info.unitPrice
        filled = filled + take
      end
    end
  end
  local avgUnit = (filled > 0) and math.floor(totalCost / filled + 0.5) or firstUnit
  return totalAvail, avgUnit, totalCost
end

local function getRemainingAHItems(result)
  local out = {}
  local doneList = {}
  if not result or not result.ahShoppingList then
    return out, doneList, 0, 0
  end
  local totalRemCost = 0
  local inMailTotal = 0
  for i = 1, #result.ahShoppingList do
    local eff = ns.GetEffectiveShoppingItem(result.ahShoppingList[i])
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
  return out, doneList, totalRemCost, inMailTotal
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
    pcall(Auctionator.API.v1.MultiSearch, "ForeverCraft", terms)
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
    nonCommodityItems[target.itemId] = true
    resetQuote("Not a commodity — opened in AH search.", true)
    if ns.PriceSource then
      ns.PriceSource.SearchItemInAH(target.name, target.itemId)
    end
    AHDrawer.Refresh(ns.lastResult)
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
      ns.PriceSource.StartScan(opts and opts.profession or "tailoring", IsShiftKeyDown and IsShiftKeyDown())
    end
  end, "Run live AH scan (Shift-click for fast profession-only scan)")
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

  -- Primary Click-Buy button (+ conditional Skip button on price spikes)
  local actionBtn = makeBtn(drawer, DRAWER_W - 16, 26, "1. Check Price", handlePrimaryBuyClick, "WoW requires 2 clicks per item: Check Price, then Confirm Buy")
  actionBtn:SetPoint("TOPLEFT", 8, -66)
  drawer.actionBtn = actionBtn

  local skipBtn = makeBtn(drawer, 64, 26, "Skip", function()
    local rem = getRemainingAHItems(ns.lastResult)
    local curId = buyState.selectedItemId
    resetQuote("Skipped high-priced listing.", true)
    local nextItem = nil
    for i = 1, #rem do
      if rem[i].itemId == curId and rem[i + 1] then
        nextItem = rem[i + 1]
        break
      end
    end
    if not nextItem then
      for i = 1, #rem do
        if rem[i].itemId ~= curId then
          nextItem = rem[i]
          break
        end
      end
    end
    if nextItem then
      buyState.selectedItemId = nextItem.itemId
      if isCommodityCandidate(nextItem) and supportsCommodityBuy() then
        requestCommoditySearch(nextItem.itemId)
      end
    end
    AHDrawer.Refresh(ns.lastResult)
  end, "Skip this overpriced item and move to the next one")
  skipBtn:SetPoint("TOPRIGHT", -8, -66)
  skipBtn:SetStyle(C.bgPanel, C.borderHi, C.textSub)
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

  -- Scrollable shopping list
  local scroll = CreateFrame("ScrollFrame", "ForeverCraftAHDrawerScroll", drawer, "UIPanelScrollFrameTemplate")
  scroll:SetPoint("TOPLEFT", 4, -112)
  scroll:SetPoint("BOTTOMRIGHT", -24, 28)

  local child = CreateFrame("Frame", nil, scroll)
  child:SetWidth(DRAWER_W - 30)
  child:SetHeight(1)
  scroll:SetScrollChild(child)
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

function AHDrawer.IsActive()
  return isAHVisible or isMerchantVisible
end

function AHDrawer.Refresh(result)
  if isMerchantVisible then
    AHDrawer.RefreshMerchantBar(result)
  end
  if not drawer or not isAHVisible or drawerCollapsed then
    return
  end

  local remaining, doneList, totalRemCost, inMailTotal = getRemainingAHItems(result)
  local FormatCopper = ns.Pricing.FormatCopper
  local FormatPlain = ns.Pricing.FormatCopperPlain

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
      drawer.actionBtn:SetWidth(DRAWER_W - 86)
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
  local y = 0
  local rIdx = 0
  local function renderList(list)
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
        row._baseBg = (rIdx % 2 == 0) and { 0.062, 0.076, 0.108, 0.98 } or C.bgPanel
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
        row.priceTxt:SetText(FormatCopper(e.remainingCost, { muted = false }))
      end

      row:ClearAllPoints()
      row:SetPoint("TOPLEFT", 0, -y)
      row:Show()
      y = y + 27
    end
  end

  renderList(remaining)
  renderList(doneList)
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

local function scanMerchantMatches(result)
  local matches = {}
  if not result or not result.vendorShoppingList or not GetMerchantNumItems then
    return matches, 0
  end
  local neededById = {}
  for i = 1, #result.vendorShoppingList do
    local eff = ns.GetEffectiveShoppingItem(result.vendorShoppingList[i])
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
  if merchantBuyLocked or not BuyMerchantItem or #merchantMatches == 0 then
    return
  end
  if GetMoney and merchantTotalCopper > 0 and GetMoney() < merchantTotalCopper then
    if ns.Print then
      ns.Print("Not enough gold to buy vendor supplies (need " .. ns.Pricing.FormatCopperPlain(merchantTotalCopper) .. ").")
    end
    return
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
    while packsLeft > 0 do
      local batchPacks = math.min(packsLeft, maxPacksPerCall)
      pcall(BuyMerchantItem, m.merchantIndex, batchPacks)
      packsLeft = packsLeft - batchPacks
    end
    boughtNames[#boughtNames + 1] = string.format("%dx %s", m.buyQty, m.name)
  end

  if ns.Print and #boughtNames > 0 then
    ns.Print("Requested vendor supplies: " .. table.concat(boughtNames, ", "))
  end
  if C_Timer and C_Timer.After then
    C_Timer.After(0.5, function()
      merchantBuyLocked = false
    end)
  else
    merchantBuyLocked = false
  end
end

local function ensureMerchantBar()
  if merchantBar or not CreateFrame then
    return merchantBar
  end
  merchantBar = makeBox("Frame", "ForeverCraftMerchantBar", UIParent)
  merchantBar:SetSize(336, 30)
  merchantBar:SetFrameStrata("HIGH")
  merchantBar:SetFrameLevel(20)
  merchantBar:EnableMouse(true)
  stylePanel(merchantBar, C.bgCanvas, C.borderAu)

  local lbl = merchantBar:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
  applyCompactFont(lbl, 10.5)
  lbl:SetPoint("LEFT", 8, 0)
  lbl:SetPoint("RIGHT", -118, 0)
  lbl:SetJustifyH("LEFT")
  lbl:SetWordWrap(false)
  merchantBar.label = lbl

  local closeBtn = makeBtn(merchantBar, 18, 18, "X", function()
    merchantDismissed = true
    merchantBar:Hide()
  end, "Dismiss vendor buy bar for this visit")
  closeBtn:SetPoint("RIGHT", -4, 0)
  merchantBar.closeBtn = closeBtn

  local buyBtn = makeBtn(merchantBar, 88, 22, "Buy Missing", executeMerchantBuy, "Buy exact remaining Forever Craft supplies from this vendor")
  buyBtn:SetPoint("RIGHT", closeBtn, "LEFT", -4, 0)
  buyBtn:SetStyle(C.bgGold, C.borderAu, C.gold)
  merchantBar.buyBtn = buyBtn

  merchantBar:SetScript("OnEnter", function(self)
    if GameTooltip and #merchantMatches > 0 then
      GameTooltip:SetOwner(self, "ANCHOR_TOP")
      GameTooltip:AddLine("Forever Craft Vendor Supplies", 0.95, 0.79, 0.36)
      for i = 1, #merchantMatches do
        local m = merchantMatches[i]
        GameTooltip:AddLine(string.format("%dx %s", m.buyQty, m.name), 0.9, 0.92, 0.96)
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
  merchantBuyLocked = false
  if not isMerchantVisible or merchantDismissed then
    if merchantBar then
      merchantBar:Hide()
    end
    return
  end
  local matches, totalCopper = scanMerchantMatches(result)
  merchantMatches = matches
  merchantTotalCopper = totalCopper
  if #matches == 0 then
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
  else
    bar:SetPoint("CENTER", UIParent, "CENTER", 0, 200)
  end

  local parts = {}
  for i = 1, math.min(2, #matches) do
    parts[#parts + 1] = string.format("%dx %s", matches[i].buyQty, matches[i].name)
  end
  if #matches > 2 then
    parts[#parts + 1] = string.format("+%d more", #matches - 2)
  end
  bar.label:SetText("|cfff2c95cFC:|r " .. table.concat(parts, ", "))
  bar.buyBtn.label:SetText("Buy (" .. ns.Pricing.FormatCopperPlain(totalCopper) .. ")")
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

function AHDrawer.Init()
  if not CreateFrame or eventFrame then
    return
  end
  eventFrame = CreateFrame("Frame")
  ns.SafeRegisterEvent(eventFrame, "AUCTION_HOUSE_SHOW")
  ns.SafeRegisterEvent(eventFrame, "AUCTION_HOUSE_CLOSED")
  ns.SafeRegisterEvent(eventFrame, "AUCTION_HOUSE_THROTTLED_SYSTEM_READY")
  ns.SafeRegisterEvent(eventFrame, "COMMODITY_SEARCH_RESULTS_UPDATED")
  ns.SafeRegisterEvent(eventFrame, "ITEM_SEARCH_RESULTS_UPDATED")
  ns.SafeRegisterEvent(eventFrame, "COMMODITY_PRICE_UPDATED")
  ns.SafeRegisterEvent(eventFrame, "COMMODITY_PRICE_UNAVAILABLE")
  ns.SafeRegisterEvent(eventFrame, "COMMODITY_PURCHASE_SUCCEEDED")
  ns.SafeRegisterEvent(eventFrame, "COMMODITY_PURCHASE_FAILED")
  ns.SafeRegisterEvent(eventFrame, "MERCHANT_SHOW")
  ns.SafeRegisterEvent(eventFrame, "MERCHANT_CLOSED")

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
    elseif event == "ITEM_SEARCH_RESULTS_UPDATED" then
      if not isAHVisible or drawerCollapsed then
        return
      end
      if ns.PriceSource and ns.PriceSource.IsScanning and ns.PriceSource.IsScanning() then
        return
      end
      local itemId = (type(arg1) == "table" and arg1.itemID) or nil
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
      if target and (not arg1 or arg1 == target.itemId) then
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
      if (buyState.status == "quoting" or buyState.status == "ready") and buyState.pendingItemId then
        buyState.quotedUnitPrice = tonumber(arg1) or 0
        buyState.quotedTotalPrice = tonumber(arg2) or (buyState.quotedUnitPrice * buyState.pendingQty)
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
        local n, id = buyState.pendingName, buyState.pendingItemId
        resetQuote("Not enough listed — opened in AH.", true)
        if ns.PriceSource then
          ns.PriceSource.SearchItemInAH(n, id)
        end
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
        AHDrawer.Refresh(ns.lastResult)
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
      if not ns.lastResult and ns.RecomputeAndRender then
        ns.RecomputeAndRender()
      end
      AHDrawer.RefreshMerchantBar(ns.lastResult)
    elseif event == "MERCHANT_CLOSED" then
      isMerchantVisible = false
      merchantDismissed = false
      merchantBuyLocked = false
      merchantMatches = {}
      merchantTotalCopper = 0
      if merchantBar then
        merchantBar:Hide()
      end
    end
  end)
end
