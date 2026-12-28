-- UI.lua — ForeverCraft v2 Native WoW: Forever UI
-- 4 native right-side vertical icon tabs: Plan & Setup, Route & Alternatives, Shopping, Guide / Craft Now.
-- Guarded WoW: Forever 1.60.1 (12.0) + Classic 1.15.x templates with zero frame leaks.
local _, ns = ...

local UI = {}
ns.UI = UI

local FRAME_W = 512
local FRAME_H = 520
local WELL_CONTENT_W = 446
local FOOTER_H = 42

local VALID_TABS = {
  setup = true,
  route = true,
  shopping = true,
  guide = true,
}

-- Calibrated WoW: Forever warm dark soot / antique bronze / matte wine-claret palette
local C = {
  transparent     = { 0, 0, 0, 0 },
  bgShell         = { 0.078, 0.063, 0.051, 0.98 }, -- #14100d
  bgTitle         = { 0.110, 0.059, 0.031, 0.98 }, -- #1c0f08
  bgWell          = { 0.035, 0.027, 0.020, 0.94 }, -- #090705
  bgFooter        = { 0.063, 0.047, 0.035, 0.96 }, -- #100c09
  bgSection       = { 0.067, 0.051, 0.039, 0.84 }, -- #110d0a
  bgFolded        = { 0.086, 0.067, 0.047, 0.58 },
  bgSlat          = { 0.106, 0.080, 0.058, 0.90 }, -- #1b140f
  bgSlatAlt       = { 0.082, 0.063, 0.047, 0.88 },
  bgActive        = { 0.245, 0.172, 0.098, 0.82 },
  bgTrainer       = { 0.188, 0.137, 0.070, 0.88 },
  bgLearn         = { 0.125, 0.098, 0.067, 0.86 },
  bgTrench        = { 0.031, 0.024, 0.020, 0.96 }, -- #080605
  bgHover         = { 0.180, 0.133, 0.086, 0.80 },
  bgRowHover      = { 0.220, 0.165, 0.105, 0.42 },
  bgBanner        = { 0.195, 0.135, 0.065, 0.92 },
  bgClaret        = { 0.431, 0.098, 0.094, 0.98 }, -- #6e1918
  bgClaretHi      = { 0.565, 0.125, 0.133, 0.98 }, -- #902022
  bgSecBtn        = { 0.155, 0.145, 0.138, 0.96 },
  bgSecHi         = { 0.235, 0.212, 0.190, 0.96 },
  bgDisBtn        = { 0.115, 0.112, 0.108, 0.92 },
  bgInput         = { 0.028, 0.024, 0.024, 0.98 },
  bgInputHover    = { 0.080, 0.070, 0.060, 0.96 },
  bgMenu          = { 0.030, 0.026, 0.024, 0.97 },
  bgMenuHover     = { 0.420, 0.320, 0.120, 0.45 },
  bgTabWell       = { 0.045, 0.035, 0.025, 0.98 },
  bgHdr           = { 0.105, 0.080, 0.055, 0.90 },
  bgRowStripe     = { 0.105, 0.080, 0.056, 0.55 },
  bgStyleStripe   = { 0.095, 0.072, 0.052, 0.55 },
  bgAltRow        = { 0.095, 0.072, 0.052, 0.72 },
  bgRankStripe    = { 0.115, 0.088, 0.056, 0.60 },
  bgGuideIdle     = { 0.082, 0.063, 0.047, 0.72 },
  bgRadioDot      = { 0.960, 0.760, 0.160, 1.00 },
  borderBronze    = { 0.416, 0.329, 0.208, 1.00 }, -- #6a5435
  borderSubtle    = { 0.255, 0.204, 0.145, 0.85 },
  borderDim       = { 0.180, 0.145, 0.105, 0.72 },
  borderGold      = { 0.949, 0.788, 0.361, 0.85 }, -- #f2c95c
  borderTabAct    = { 0.965, 0.863, 0.345, 1.00 }, -- #f6dc58
  borderClaret    = { 0.560, 0.480, 0.500, 0.92 },
  borderInput     = { 0.455, 0.430, 0.405, 0.95 },
  borderGreen     = { 0.243, 0.878, 0.243, 0.80 },
  borderActiveMat = { 0.850, 0.700, 0.300, 0.58 },
  borderActiveSlat= { 0.800, 0.635, 0.290, 0.55 },
  borderTrainerHi = { 0.830, 0.680, 0.300, 0.50 },
  borderGuideHi   = { 0.910, 0.760, 0.220, 0.62 },
  borderGuideCraft= { 0.800, 0.635, 0.290, 0.52 },
  borderTrench    = { 0.160, 0.130, 0.095, 1.00 },
  borderFooter    = { 0.240, 0.190, 0.140, 0.85 },
  textGold        = { 0.949, 0.788, 0.361 },       -- #f2c95c
  textMain        = { 0.922, 0.890, 0.827 },       -- #ebe3d3
  textSub         = { 0.784, 0.753, 0.706 },       -- #c8c0b4
  textMute        = { 0.643, 0.620, 0.588 },       -- #a49e96
  textDim         = { 0.480, 0.458, 0.428 },
  textGreen       = { 0.243, 0.878, 0.243 },       -- #3ee03e
  textViolet      = { 0.773, 0.608, 1.000 },       -- #c59bff
  textAmber       = { 0.890, 0.651, 0.337 },
  textRed         = { 1.000, 0.340, 0.300 },
  textGoldVend    = { 0.847, 0.729, 0.306 },
  textTrainWait   = { 0.769, 0.706, 0.588 },
  textWarn        = { 0.847, 0.659, 0.408 },
  textLinkMute    = { 0.612, 0.561, 0.490 },
  textMarginal    = { 0.784, 0.706, 0.549 },
  textBuyTag      = { 0.847, 0.718, 0.294 },
  optCreditTrue   = { creditTone = true },
  optCreditFalse  = { creditTone = false },
}

local PROF_ICONS = {
  tailoring      = "Interface\\Icons\\Trade_Tailoring",
  leatherworking = "Interface\\Icons\\Trade_LeatherWorking",
  alchemy        = "Interface\\Icons\\Trade_Alchemy",
  blacksmithing  = "Interface\\Icons\\Trade_BlackSmithing",
  engineering    = "Interface\\Icons\\Trade_Engineering",
  enchanting     = "Interface\\Icons\\Trade_Engraving",
  cooking        = "Interface\\Icons\\INV_Misc_Food_15",
  ["first-aid"]  = "Interface\\Icons\\Spell_Holy_SealOfSacrifice",
}

local SIDE_TABS = {
  { id = "setup",    icon = "Interface\\Icons\\INV_Misc_Gear_01", title = "Plan & Setup",          sub = "Profession, skill goal, preferences & style" },
  { id = "route",    icon = "Interface\\Icons\\INV_Misc_Note_01", title = "Training Plan",         sub = "Preview your plan and swap any recipe" },
  { id = "shopping", icon = "Interface\\Icons\\INV_Misc_Coin_02", title = "Shopping",              sub = "Auction House & Vendor/Trainer list" },
  { id = "guide",    icon = nil,                                  title = "Guide / Craft Now",     sub = "Follow-along crafting guide" },
}

local FALLBACK_STYLE_ROWS = {
  { id = "cheapest", label = "Cheapest", goldSpeed = 0, afkWeight = 0, maxRecipes = nil },
}

local SOLID_BACKDROP = {
  bgFile = "Interface\\Buttons\\WHITE8x8",
  edgeFile = "Interface\\Buttons\\WHITE8x8",
  edgeSize = 1,
  insets = { left = 1, right = 1, top = 1, bottom = 1 },
}

local DIALOG_BACKDROP = {
  bgFile = "Interface\\DialogFrame\\UI-DialogBox-Background-Dark",
  edgeFile = "Interface\\Tooltips\\UI-Tooltip-Border",
  tile = true,
  tileSize = 32,
  edgeSize = 14,
  insets = { left = 3, right = 3, top = 3, bottom = 3 },
}

-- Shared UI state (single table keeps local count low for Lua 5.1)
local state = {
  activeTab = "setup",
  lastRenderedTab = nil,
  setupStage = 1,
  setupUnlocked = false,
  profChosen = false,
  matsDecided = false,
  matsExpanded = false,
  profMenuOpen = false,
  lastScanMode = nil,
  wasScanning = false,
  lastScanCancelled = false,
  prevDeChecked = false,
  openAltKey = nil,
  peekGuideKey = nil,
  manualTrainedTiers = {},
  pendingVisibility = nil,
  pendingCombatRender = false,
  pendingCombatModal = nil,
  pendingCombatReset = false,
}

local widgets = {
  mainFrame = nil,
  wellFrame = nil,
  scrollFrame = nil,
  scrollChild = nil,
  scrollBar = nil,
  layers = nil,
  footerFrame = nil,
  footerLeft = nil,
  footerBtn = nil,
  guardBanner = nil,
  emptyPanel = nil,
  modalFrame = nil,
  profMenu = nil,
  sideTabs = {},
  fromBox = nil,
  toBox = nil,
  scanBar = nil,
  scanBarFill = nil,
  scanBarLabel = nil,
  scanBarContainer = nil,
  portraitFallbackTex = nil,
  combatFrame = nil,
}

local pools = {}
-- Static widget event dispatchers (1 table = 1 upvalue, eliminates per-row closure allocations)
local H = {}

----------------------------------------------------------------------
-- GUARDED WOW TEMPLATE / COMBAT / SCROLL / API HELPERS
----------------------------------------------------------------------
local function inCombat()
  return InCombatLockdown and InCombatLockdown() == true or false
end

local function ensureCombatFrame()
  if widgets.combatFrame or not CreateFrame then
    return
  end
  local cf = CreateFrame("Frame")
  if ns.SafeRegisterEvent then
    ns.SafeRegisterEvent(cf, "PLAYER_REGEN_ENABLED")
  elseif cf.RegisterEvent then
    pcall(cf.RegisterEvent, cf, "PLAYER_REGEN_ENABLED")
  end
  cf:SetScript("OnEvent", function()
    if UI.FlushCombatRefresh then
      UI.FlushCombatRefresh()
    end
  end)
  widgets.combatFrame = cf
end

local function hasTemplate(name)
  return C_XMLUtil and type(C_XMLUtil.GetTemplateInfo) == "function" and C_XMLUtil.GetTemplateInfo(name) ~= nil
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
    if frame._bdApplied ~= SOLID_BACKDROP then
      frame:SetBackdrop(SOLID_BACKDROP)
      frame._bdApplied = SOLID_BACKDROP
    end
    frame:SetBackdropColor(bg[1], bg[2], bg[3], bg[4] or 1)
    frame:SetBackdropBorderColor(border[1], border[2], border[3], border[4] or 1)
  end
end

local function setFontSize(fs, size)
  local target = size or 11
  if fs and fs._fontSize ~= target and fs.SetFont and STANDARD_TEXT_FONT then
    local ok = pcall(fs.SetFont, fs, STANDARD_TEXT_FONT, target, "")
    if ok then
      fs._fontSize = target
    end
  end
end

local function hideTooltipOwned(owner)
  if GameTooltip then
    if not GameTooltip.IsOwned or GameTooltip:IsOwned(owner) then
      GameTooltip:Hide()
    end
  end
end

local function clearAllEditFocus()
  if widgets.fromBox and widgets.fromBox.ClearFocus then
    widgets.fromBox:ClearFocus()
  end
  if widgets.toBox and widgets.toBox.ClearFocus then
    widgets.toBox:ClearFocus()
  end
  if widgets.modalFrame and widgets.modalFrame.editBox and widgets.modalFrame.editBox.ClearFocus then
    widgets.modalFrame.editBox:ClearFocus()
  end
end

local function getOpts()
  return ForeverCraftCharDB and ForeverCraftCharDB.options
end

local function triggerSolve()
  if ns.RecomputeAndRender then
    ns.RecomputeAndRender()
  end
end

local function rerenderNow()
  if ns.UI and ns.UI.Render then
    ns.UI.Render(ns.lastResult)
  end
end

local function guardedChange(label, fn)
  if ns.RequestOptionChange then
    ns.RequestOptionChange(label, fn)
  else
    fn()
    triggerSolve()
  end
end

local function getProfMeta(slug)
  return slug and ns.PROFESSION_MAP and ns.PROFESSION_MAP[slug] or nil
end

local function getProfName(slug)
  local m = getProfMeta(slug)
  return (m and m.name) or slug or "Profession"
end

local function getProfIcon(slug)
  return (slug and PROF_ICONS[slug]) or "Interface\\Icons\\INV_Misc_Book_09"
end

local function findRecipeTuple(profSlug, recipeId)
  local list = profSlug and ns.RecipesByProfession and ns.RecipesByProfession[profSlug]
  if not list or not recipeId then
    return nil
  end
  for i = 1, #list do
    if list[i][1] == recipeId then
      return list[i]
    end
  end
  return nil
end

local function getItemIconSafe(itemId, fallback)
  if itemId then
    if GetItemIcon then
      local ok, tex = pcall(GetItemIcon, itemId)
      if ok and tex then
        return tex
      end
    end
    if C_Item and C_Item.GetItemIconByID then
      local ok, tex = pcall(C_Item.GetItemIconByID, itemId)
      if ok and tex then
        return tex
      end
    end
  end
  if fallback == false then
    return nil
  end
  return fallback or "Interface\\Icons\\INV_Misc_Note_01"
end

local function getRecipeIcon(profSlug, recipeId, resultItemId)
  local itemId = resultItemId
  if not itemId and recipeId then
    local tup = findRecipeTuple(profSlug, recipeId)
    if tup and tup[8] then
      itemId = tup[8][1]
    end
  end
  if itemId then
    local tex = getItemIconSafe(itemId, false)
    if tex then
      return tex
    end
  end
  if recipeId then
    if GetSpellTexture then
      local ok, tex = pcall(GetSpellTexture, recipeId)
      if ok and tex then
        return tex
      end
    end
    if C_Spell and C_Spell.GetSpellTexture then
      local ok, tex = pcall(C_Spell.GetSpellTexture, recipeId)
      if ok and tex then
        return tex
      end
    end
  end
  return getProfIcon(profSlug)
end

local function getRecipeQuality(profSlug, recipeId)
  local tup = findRecipeTuple(profSlug, recipeId)
  if tup and tup[8] and tup[8][4] then
    return tup[8][4]
  end
  return 1
end

local function qualityHex(qual)
  if qual == 2 then
    return "|cff3ee03e"
  elseif qual == 3 then
    return "|cff4ca6ff"
  end
  return "|cffebe3d3"
end

local function setPortraitIcon(texPath)
  local f = widgets.mainFrame
  if not f or not texPath then
    return
  end
  if f.SetPortraitToAsset then
    pcall(f.SetPortraitToAsset, f, texPath)
  end
  local pTex = (type(f.PortraitContainer) == "table" and type(f.PortraitContainer.portrait) == "table" and f.PortraitContainer.portrait)
    or (type(f.portrait) == "table" and f.portrait)
    or widgets.portraitFallbackTex
  if pTex then
    if SetPortraitToTexture then
      pcall(SetPortraitToTexture, pTex, texPath)
    elseif pTex.SetTexture then
      pcall(pTex.SetTexture, pTex, texPath)
    end
  end
end

local function formatProtectedList(items)
  if not items or #items == 0 then
    return ""
  end
  local parts = {}
  local lim = math.min(3, #items)
  for i = 1, lim do
    parts[#parts + 1] = string.format("%dx %s", items[i].qty or 1, items[i].name or "item")
  end
  if #items > lim then
    parts[#parts + 1] = string.format("+%d more", #items - lim)
  end
  return table.concat(parts, ", ")
end

local function fmtShortDur(ms)
  return ns.Pricing and ns.Pricing.FormatDuration(ms or 0) or "0s"
end

local function fmtPlain(copper)
  return ns.Pricing and ns.Pricing.FormatCopperPlain(copper or 0) or "0c"
end

local function fmtCoins(copper, opts)
  return ns.Pricing and ns.Pricing.FormatCopper(copper or 0, opts) or "0c"
end

local function setTooltip(owner, title, lines, anchor)
  if not GameTooltip or not owner then
    return
  end
  GameTooltip:SetOwner(owner, anchor or "ANCHOR_RIGHT")
  if title then
    GameTooltip:AddLine(title, C.textGold[1], C.textGold[2], C.textGold[3], true)
  end
  if type(lines) == "table" then
    for i = 1, #lines do
      local l = lines[i]
      if type(l) == "table" then
        GameTooltip:AddLine(l[1], l[2] or 0.82, l[3] or 0.79, l[4] or 0.74, true)
      elseif type(l) == "string" then
        GameTooltip:AddLine(l, 0.82, 0.79, 0.74, true)
      end
    end
  elseif type(lines) == "string" then
    GameTooltip:AddLine(lines, 0.82, 0.79, 0.74, true)
  end
  GameTooltip:Show()
end

----------------------------------------------------------------------
-- STYLIZED NATIVE BUTTON FACTORY (Primary Claret / Secondary Bronze / Disabled)
----------------------------------------------------------------------
local function applyBtnVariant(btn, variant)
  btn._variant = variant or "secondary"
  if btn._variant == "primary" then
    stylePanel(btn, C.bgClaret, C.borderClaret)
    btn.label:SetTextColor(C.textGold[1], C.textGold[2], C.textGold[3])
    if btn.topSheen then btn.topSheen:SetColorTexture(1, 0.75, 0.72, 0.14); btn.topSheen:Show() end
    btn:Enable()
  elseif btn._variant == "active" then
    stylePanel(btn, C.bgClaret, C.borderGold)
    btn.label:SetTextColor(1.0, 0.88, 0.40)
    if btn.topSheen then btn.topSheen:SetColorTexture(1, 0.85, 0.45, 0.16); btn.topSheen:Show() end
    btn:Enable()
  elseif btn._variant == "disabled" then
    stylePanel(btn, C.bgDisBtn, C.borderDim)
    btn.label:SetTextColor(0.49, 0.48, 0.47)
    if btn.topSheen then btn.topSheen:Hide() end
    btn:Disable()
  elseif btn._variant == "link" then
    stylePanel(btn, C.transparent, C.transparent)
    local col = btn._linkColor or C.textMute
    btn.label:SetTextColor(col[1], col[2], col[3])
    if btn.topSheen then btn.topSheen:Hide() end
    btn:Enable()
  else
    stylePanel(btn, C.bgSecBtn, C.borderBronze)
    btn.label:SetTextColor(0.875, 0.698, 0.220)
    if btn.topSheen then btn.topSheen:SetColorTexture(1, 0.90, 0.72, 0.08); btn.topSheen:Show() end
    btn:Enable()
  end
end

local function createStyledButton(parent, width, height, text, variant, onClick, tipTitle, tipBody)
  local btn = makeBox("Button", nil, parent)
  btn:SetSize(width or 90, height or 24)
  btn:RegisterForClicks("LeftButtonUp")

  local sheen = btn:CreateTexture(nil, "ARTWORK")
  sheen:SetHeight(1)
  sheen:SetPoint("TOPLEFT", 2, -2)
  sheen:SetPoint("TOPRIGHT", -2, -2)
  btn.topSheen = sheen

  local icon = btn:CreateTexture(nil, "OVERLAY")
  icon:SetSize(12, 12)
  icon:SetPoint("LEFT", 7, 0)
  icon:Hide()
  btn.icon = icon

  local fs = btn:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
  setFontSize(fs, (height and height <= 21) and 10.5 or 11.5)
  fs:SetPoint("LEFT", 6, 0)
  fs:SetPoint("RIGHT", -6, 0)
  fs:SetJustifyH("CENTER")
  fs:SetWordWrap(false)
  fs:SetText(text or "")
  btn.label = fs

  btn._tipTitle = tipTitle
  btn._tipBody = tipBody
  btn._onClick = onClick
  btn._linkColor = nil

  function btn:SetVariant(v)
    applyBtnVariant(self, v)
  end

  function btn:SetIcon(texPath, r, g, b)
    if texPath then
      self.icon:SetTexture(texPath)
      self.icon:SetTexCoord(0.08, 0.92, 0.08, 0.92)
      self.icon:SetVertexColor(r or 1, g or 1, b or 1, 1)
      self.icon:Show()
      self.label:ClearAllPoints()
      self.label:SetPoint("LEFT", self.icon, "RIGHT", 4, 0)
      self.label:SetPoint("RIGHT", -6, 0)
    else
      if self.icon:IsShown() then
        self.icon:Hide()
      end
      self.label:ClearAllPoints()
      self.label:SetPoint("LEFT", 6, 0)
      self.label:SetPoint("RIGHT", -6, 0)
    end
  end

  function btn:FitWidth(minW, pad)
    local rawTxt = self.label:GetText() or ""
    local plainTxt = rawTxt:gsub("|c%x%x%x%x%x%x%x%x", ""):gsub("|r", "")
    local rawW = (self.label.GetUnboundedStringWidth and self.label:GetUnboundedStringWidth())
      or (self.label.GetStringWidth and self.label:GetStringWidth())
      or 0
    local estW = #plainTxt * 6.4
    local sw = (type(rawW) == "number" and rawW > 4) and math.max(rawW, estW * 0.85) or estW
    local iconExtra = (self.icon and self.icon:IsShown()) and 16 or 0
    local w = math.max(minW or 48, math.ceil(sw) + (pad or 20) + iconExtra)
    self:SetWidth(w)
    return w
  end

  btn:SetScript("OnEnter", function(self)
    if self._variant == "primary" or self._variant == "active" then
      stylePanel(self, C.bgClaretHi, C.borderGold)
      self.label:SetTextColor(1.0, 0.90, 0.47)
    elseif self._variant == "secondary" then
      stylePanel(self, C.bgSecHi, C.borderGold)
      self.label:SetTextColor(0.965, 0.812, 0.337)
    elseif self._variant == "link" then
      self.label:SetTextColor(C.textGold[1], C.textGold[2], C.textGold[3])
    end
    if self._tipTitle or self._tipBody then
      setTooltip(self, self._tipTitle, self._tipBody, "ANCHOR_TOP")
    end
  end)

  btn:SetScript("OnLeave", function(self)
    applyBtnVariant(self, self._variant)
    hideTooltipOwned(self)
  end)

  btn:SetScript("OnClick", function(self, mouseBtn)
    if self._variant == "disabled" then
      return
    end
    if self._onClick then
      self._onClick(self, mouseBtn)
    end
  end)

  applyBtnVariant(btn, variant or "secondary")
  return btn
end

----------------------------------------------------------------------
-- POOLED DYNAMIC WIDGET ALLOCATORS (ZERO FRAME LEAKS ON RE-RENDER)
----------------------------------------------------------------------
local function resetAllPools()
  for _, p in pairs(pools) do
    p.used = 0
  end
end

local function hideUnusedPools()
  for _, p in pairs(pools) do
    local items = p.items
    if items then
      for i = (p.used or 0) + 1, #items do
        local item = items[i]
        if item and (not item.IsShown or item:IsShown()) then
          item:Hide()
        end
      end
    end
  end
end

local function acquireFromPool(poolName, factory)
  local p = pools[poolName]
  if not p then
    p = { items = {}, used = 0 }
    pools[poolName] = p
  end
  p.used = p.used + 1
  local item = p.items[p.used]
  if not item then
    item = factory()
    p.items[p.used] = item
  end
  item:ClearAllPoints()
  if not item.IsShown or not item:IsShown() then
    item:Show()
  end
  return item
end

local function getLayer(depth)
  if widgets.layers and widgets.layers[depth] then
    return widgets.layers[depth]
  end
  return widgets.scrollChild
end

local function acquireBoxFrame(depth)
  local d = depth or 1
  local poolKey = "boxes_" .. tostring(d)
  local f = acquireFromPool(poolKey, function()
    local box = makeBox("Frame", nil, getLayer(d))
    box:EnableMouse(false)
    return box
  end)
  f:SetAlpha(1)
  return f
end

local function acquireDivider()
  return acquireFromPool("dividers", function()
    local t = getLayer(5):CreateTexture(nil, "ARTWORK")
    t:SetHeight(1)
    return t
  end)
end

local function acquireText(size)
  local fs = acquireFromPool("texts", function()
    local t = getLayer(5):CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    return t
  end)
  fs:SetJustifyH("LEFT")
  if fs.SetJustifyV then fs:SetJustifyV("TOP") end
  fs:SetWordWrap(true)
  if fs.SetMaxLines then fs:SetMaxLines(0) end
  fs:SetWidth(0)
  if fs.SetHeight then fs:SetHeight(0) end
  fs:SetTextColor(C.textMain[1], C.textMain[2], C.textMain[3])
  setFontSize(fs, size or 11.5)
  return fs
end

local function acquireButton()
  local btn = acquireFromPool("buttons", function()
    return createStyledButton(getLayer(6), 80, 24, "", "secondary", nil)
  end)
  btn:SetIcon(nil)
  btn:SetAlpha(1)
  setFontSize(btn.label, 11)
  btn._linkColor = nil
  btn._tipTitle = nil
  btn._tipBody = nil
  btn._onClick = nil
  btn._arg1 = nil
  btn._arg2 = nil
  btn._arg3 = nil
  return btn
end

local function setIconHandlers(ic, onEnter, onClick)
  ic._onEnter = onEnter
  ic._onClick = onClick
  ic:EnableMouse(onEnter ~= nil or onClick ~= nil)
end

local function acquireIconBox()
  local b = acquireFromPool("icons", function()
    local f = makeBox("Button", nil, getLayer(6))
    f:SetSize(28, 28)
    f:EnableMouse(false)
    stylePanel(f, C.bgWell, C.borderBronze)
    local tex = f:CreateTexture(nil, "ARTWORK")
    tex:SetPoint("TOPLEFT", 2, -2)
    tex:SetPoint("BOTTOMRIGHT", -2, 2)
    tex:SetTexCoord(0.08, 0.92, 0.08, 0.92)
    f.tex = tex
    f:SetScript("OnEnter", function(self)
      if self._onEnter then self._onEnter(self) end
    end)
    f:SetScript("OnLeave", function(self)
      hideTooltipOwned(self)
    end)
    f:SetScript("OnClick", function(self, mb)
      if self._onClick then self._onClick(self, mb) end
    end)
    return f
  end)
  b.tex:SetVertexColor(1, 1, 1, 1)
  b._arg1 = nil
  b._arg2 = nil
  b._arg3 = nil
  setIconHandlers(b, nil, nil)
  return b
end

local function acquireClickableRow()
  local r = acquireFromPool("rows", function()
    local row = makeBox("Button", nil, getLayer(3))
    row:RegisterForClicks("LeftButtonUp", "RightButtonUp")
    local bar = row:CreateTexture(nil, "OVERLAY")
    bar:SetWidth(2)
    bar:SetPoint("TOPLEFT", 1, -1)
    bar:SetPoint("BOTTOMLEFT", 1, 1)
    bar:Hide()
    row.leftAccent = bar

    row:SetScript("OnEnter", function(self)
      if self._hoverBg then
        stylePanel(self, self._hoverBg, self._hoverBd or self._baseBd or C.borderBronze)
      end
      if self._onEnter then
        self._onEnter(self)
      end
    end)
    row:SetScript("OnLeave", function(self)
      if self._baseBg then
        stylePanel(self, self._baseBg, self._baseBd or C.borderSubtle)
      end
      hideTooltipOwned(self)
    end)
    row:SetScript("OnClick", function(self, mb)
      if self._onClick then self._onClick(self, mb) end
    end)
    return row
  end)
  r:SetAlpha(1)
  r.leftAccent:Hide()
  r._baseBg = nil
  r._baseBd = nil
  r._hoverBg = nil
  r._hoverBd = nil
  r._onEnter = nil
  r._onClick = nil
  r._arg1 = nil
  r._arg2 = nil
  r._arg3 = nil
  r._arg4 = nil
  return r
end

local function acquireCheckRow()
  local row = acquireFromPool("checks", function()
    local r = makeBox("Button", nil, getLayer(3))
    r:SetHeight(24)
    r:RegisterForClicks("LeftButtonUp")
    stylePanel(r, C.transparent, C.transparent)

    local box = makeBox("Frame", nil, r)
    box:SetSize(16, 16)
    box:SetPoint("LEFT", 4, 0)
    stylePanel(box, C.bgInput, C.borderInput)
    r.box = box

    local chkTex = box:CreateTexture(nil, "OVERLAY")
    chkTex:SetSize(18, 18)
    chkTex:SetPoint("CENTER", 0, 1)
    chkTex:SetTexture("Interface\\Buttons\\UI-CheckBox-Check")
    chkTex:SetVertexColor(0.95, 0.79, 0.30, 1)
    chkTex:Hide()
    r.chkTex = chkTex

    local lbl = r:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    setFontSize(lbl, 11.5)
    lbl:SetPoint("LEFT", box, "RIGHT", 8, 0)
    lbl:SetJustifyH("LEFT")
    lbl:SetWordWrap(false)
    r.label = lbl

    local right = r:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    setFontSize(right, 10.5)
    right:SetPoint("RIGHT", -6, 0)
    right:SetJustifyH("RIGHT")
    right:SetWordWrap(false)
    r.right = right
    lbl:SetPoint("RIGHT", right, "LEFT", -6, 0)

    r:SetScript("OnEnter", function(self)
      stylePanel(self, C.bgRowHover, C.transparent)
      if self._tipTitle or self._tipBody then
        setTooltip(self, self._tipTitle, self._tipBody, "ANCHOR_RIGHT")
      end
    end)
    r:SetScript("OnLeave", function(self)
      stylePanel(self, C.transparent, C.transparent)
      hideTooltipOwned(self)
    end)
    r:SetScript("OnClick", function(self)
      if self._onToggle then self._onToggle(self) end
    end)
    return r
  end)
  stylePanel(row, C.transparent, C.transparent)
  row.chkTex:Hide()
  row._tipTitle = nil
  row._tipBody = nil
  row._onToggle = nil
  row._arg1 = nil
  return row
end

local function acquireStyleRow()
  local row = acquireFromPool("styleRows", function()
    local r = makeBox("Button", nil, getLayer(3))
    r:SetHeight(28)
    r:RegisterForClicks("LeftButtonUp")

    local bar = r:CreateTexture(nil, "OVERLAY")
    bar:SetWidth(2)
    bar:SetPoint("TOPLEFT", 1, -1)
    bar:SetPoint("BOTTOMLEFT", 1, 1)
    bar:SetColorTexture(C.textGold[1], C.textGold[2], C.textGold[3], 1)
    bar:Hide()
    r.accent = bar

    local radio = makeBox("Frame", nil, r)
    radio:SetSize(13, 13)
    radio:SetPoint("LEFT", 10, 0)
    stylePanel(radio, C.bgInput, C.borderInput)
    local dot = radio:CreateTexture(nil, "OVERLAY")
    dot:SetSize(7, 7)
    dot:SetPoint("CENTER", 0, 0)
    dot:SetColorTexture(C.textGold[1], C.textGold[2], C.textGold[3], 1)
    dot:Hide()
    r.radio = radio
    r.radioDot = dot

    local nameFs = r:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    setFontSize(nameFs, 11.5)
    nameFs:SetPoint("LEFT", radio, "RIGHT", 8, 0)
    nameFs:SetWidth(120)
    nameFs:SetJustifyH("LEFT")
    nameFs:SetWordWrap(false)
    r.nameFs = nameFs

    local recFs = r:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    setFontSize(recFs, 11)
    recFs:SetPoint("RIGHT", -196, 0)
    recFs:SetWidth(46)
    recFs:SetJustifyH("RIGHT")
    r.recFs = recFs

    local crFs = r:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    setFontSize(crFs, 11)
    crFs:SetPoint("RIGHT", -144, 0)
    crFs:SetWidth(48)
    crFs:SetJustifyH("RIGHT")
    r.crFs = crFs

    local timeFs = r:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    setFontSize(timeFs, 11)
    timeFs:SetPoint("RIGHT", -88, 0)
    timeFs:SetWidth(52)
    timeFs:SetJustifyH("RIGHT")
    r.timeFs = timeFs

    local costFs = r:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    setFontSize(costFs, 11)
    costFs:SetPoint("RIGHT", -10, 0)
    costFs:SetWidth(76)
    costFs:SetJustifyH("RIGHT")
    r.costFs = costFs

    r:SetScript("OnEnter", function(self)
      if not self._selected then
        stylePanel(self, C.bgHover, C.transparent)
      end
      if self._tipTitle or self._tipBody then
        setTooltip(self, self._tipTitle, self._tipBody, "ANCHOR_RIGHT")
      end
    end)
    r:SetScript("OnLeave", function(self)
      if self._baseBg then
        stylePanel(self, self._baseBg, C.transparent)
      end
      hideTooltipOwned(self)
    end)
    r:SetScript("OnClick", function(self)
      if self._onSelect then self._onSelect(self) end
    end)
    return r
  end)
  row._selected = false
  row._baseBg = nil
  row._tipTitle = nil
  row._tipBody = nil
  row._onSelect = nil
  row._arg1 = nil
  row._arg2 = nil
  row.accent:Hide()
  row.radioDot:Hide()
  return row
end

----------------------------------------------------------------------
-- HELPER LOGIC: STYLE MATCHING, TIMELINE ENRICHMENT, ALT COPY
----------------------------------------------------------------------
local function resetStyleToCheapest(opts)
  if not opts then
    return
  end
  opts.styleId = "cheapest"
  opts.goldSpeed = 0
  opts.afkWeight = 0
  opts.maxRecipes = nil
  opts.timeValueGoldPerHour = 0
end

local function detectActiveStyle(opts, styleOpts)
  if not opts then
    return "cheapest"
  end
  local gs = opts.goldSpeed or 0
  local afk = opts.afkWeight or 0
  local mr = opts.maxRecipes
  if type(styleOpts) == "table" and #styleOpts > 0 then
    for i = 1, #styleOpts do
      local o = styleOpts[i]
      if (o.goldSpeed or 0) == gs and (o.afkWeight or 0) == afk and o.maxRecipes == mr then
        return o.id
      end
    end
    if opts.styleId then
      for i = 1, #styleOpts do
        if styleOpts[i].id == opts.styleId then
          return styleOpts[i].id
        end
      end
    end
    return styleOpts[1].id or "cheapest"
  end
  return "cheapest"
end

local function formatPreferencesSummary(opts)
  local includeVend = opts.includeVendorSellBack ~= false
  local includeDe = opts.includeDisenchant == true
  local parts = {}
  if includeVend and includeDe then
    parts[#parts + 1] = "Vendor + DE"
  elseif includeDe then
    parts[#parts + 1] = "DE only"
  elseif includeVend then
    parts[#parts + 1] = "Vendor"
  else
    parts[#parts + 1] = "No sell-back"
  end
  if opts.trainerOnly ~= false then
    parts[#parts + 1] = "Trainer only"
  else
    parts[#parts + 1] = "All recipes"
  end
  if (opts.extraMatBufferPct or 0) > 0 then
    parts[#parts + 1] = "+5% buffer"
  end
  if (opts.greenTolerance or "full") == "none" then
    parts[#parts + 1] = "No greens"
  end
  return table.concat(parts, " · ")
end

local function describeStyleDelta(opt, cheapOpt)
  if not opt or opt.id == "cheapest" or not cheapOpt then
    return "Lowest total gold cost for your preferences."
  end
  local parts = {}
  local dc = (opt.netCost or 0) - (cheapOpt.netCost or 0)
  if dc > 0 then
    parts[#parts + 1] = "+" .. fmtPlain(dc)
  end
  local dr = (cheapOpt.recipeCount or 0) - (opt.recipeCount or 0)
  if dr > 0 then
    parts[#parts + 1] = string.format("%d fewer recipe%s", dr, dr == 1 and "" or "s")
  elseif dr < 0 then
    parts[#parts + 1] = string.format("+%d recipe%s", -dr, -dr == 1 and "" or "s")
  end
  local dtMs = (cheapOpt.craftTimeMs or 0) - (opt.craftTimeMs or 0)
  if dtMs >= 60000 then
    parts[#parts + 1] = fmtShortDur(dtMs) .. " faster"
  elseif dtMs <= -60000 then
    parts[#parts + 1] = fmtShortDur(-dtMs) .. " slower"
  end
  if #parts == 0 then
    return "Balanced alternative vs Cheapest."
  end
  return "vs Cheapest: " .. table.concat(parts, " · ")
end

local function trainStatus(reqSkill, liveSkill, isDone)
  if isDone then
    return "Trained", C.textGreen
  end
  local cur = liveSkill or 1
  local diff = (reqSkill or 1) - cur
  if diff <= 0 then
    return "Can train now", C.textGreen
  end
  return string.format("%d more %s", diff, diff == 1 and "level" or "levels"), C.textTrainWait
end

local function describeAlternative(step, alt, profSlug)
  local parts = {}
  local dc = alt.deltaCost or 0
  local dt = alt.deltaTimeMs or 0
  local dr = alt.deltaRecipes or 0
  local dCrafts = (step.crafts or 0) - (alt.crafts or 0)

  if dc <= -100 then
    parts[#parts + 1] = fmtPlain(-dc) .. " cheaper"
  end
  if dt <= -15000 then
    parts[#parts + 1] = fmtShortDur(-dt) .. " faster"
  end
  if dr < 0 then
    local n = math.abs(dr)
    parts[#parts + 1] = string.format("skips %d recipe switch%s", n, n == 1 and "" or "es")
  elseif dCrafts >= 4 then
    parts[#parts + 1] = string.format("%d fewer crafts", dCrafts)
  end

  if dc >= 100 then
    parts[#parts + 1] = fmtPlain(dc) .. " more"
  end
  if dt >= 15000 then
    parts[#parts + 1] = fmtShortDur(dt) .. " slower"
  end
  if alt.isPattern then
    local tup = findRecipeTuple(profSlug, alt.recipeId)
    local src = tup and tup[9]
    parts[#parts + 1] = (src == "vendor_pattern") and "Vendor pattern" or "AH pattern"
  end

  if #parts == 0 then
    return string.format("%dx · %s", alt.crafts or 1, fmtShortDur(alt.craftTimeMs or 0))
  end
  return table.concat(parts, " · ")
end

local function shouldShowLearnRow(step, profSlug, liveSkill, fromSkill)
  if not step or step.isMilestone then
    return false
  end
  local known = ns.PlayerSync and ns.PlayerSync.IsRecipeKnown(step.recipeId, step.recipeName, profSlug)
  if known == true then
    return false
  end
  if step.sourceType and step.sourceType ~= "trainer" then
    return true
  end
  if known == false then
    return true
  end
  -- If TradeSkill hasn't been scanned yet (known == nil), only show future recipes above current skill
  local refSkill = liveSkill or fromSkill or 1
  return (step.recipeMinSkill or 1) > refSkill
end

--- Build unified chronological list of Rank-Up, Learn/Buy Recipe, and Craft items.
local function buildUnifiedTimeline(result, liveSkill, liveMaxSkill)
  local opts = result.options
  local baseTimeline = ns.BuildActionTimeline and ns.BuildActionTimeline(result, liveSkill, liveMaxSkill) or {}
  if #baseTimeline == 0 and result.steps then
    for i = 1, #result.steps do
      local st = result.steps[i]
      baseTimeline[i] = {
        kind = "craft",
        step = st,
        isDone = (liveSkill ~= nil and liveSkill >= st.toSkill),
        isCurrent = false,
      }
    end
  end

  local out = {}
  local seenLearn = {}
  local craftNum = 0
  local faction = opts.faction or (ns.PlayerSync and ns.PlayerSync.GetPlayerFaction()) or "alliance"

  for i = 1, #baseTimeline do
    local act = baseTimeline[i]
    if act.kind == "trainer" then
      local tierKey = opts.profession .. ":" .. tostring(act.tier)
      local isDone = act.isDone or (state.manualTrainedTiers[tierKey] == true)
      out[#out + 1] = {
        kind = "trainer",
        key = "rank_" .. tostring(act.tier),
        tierKey = tierKey,
        action = act,
        trainer = act.trainer,
        done = isDone,
      }
    elseif act.kind == "craft" and act.step then
      local st = act.step
      craftNum = craftNum + 1
      if not seenLearn[st.recipeId] then
        seenLearn[st.recipeId] = true
        local known = ns.PlayerSync and ns.PlayerSync.IsRecipeKnown(st.recipeId, st.recipeName, opts.profession)
        local showLearn = shouldShowLearnRow(st, opts.profession, liveSkill, opts.fromSkill)
        local isDone = (known == true) or (liveSkill ~= nil and liveSkill >= st.toSkill)
        if showLearn or (known == true and act.isDone) then
          local tr = ns.Waypoints and ns.Waypoints.GetTrainerForSkill(opts.profession, faction, st.recipeMinSkill) or nil
          out[#out + 1] = {
            kind = "learn",
            key = "learn_" .. tostring(st.recipeId),
            step = st,
            trainer = (st.sourceType == "trainer") and tr or nil,
            isBuy = (st.sourceType ~= "trainer"),
            done = isDone,
          }
        end
      end
      out[#out + 1] = {
        kind = "craft",
        key = "step_" .. tostring(st.fromSkill) .. "_" .. tostring(st.recipeId),
        step = st,
        num = craftNum,
        done = act.isDone == true,
      }
    end
  end

  return out, craftNum
end

local function isSetupUnlocked()
  return (ns.DataPackLoaded == true and ns.lastResult ~= nil)
    and (state.setupUnlocked == true or (ForeverCraftCharDB ~= nil and ForeverCraftCharDB.v2SetupDone == true))
end

local function unlockSetupTabs()
  state.setupUnlocked = true
  if ForeverCraftCharDB then
    ForeverCraftCharDB.v2SetupDone = true
  end
end

local function pinTrainerAndTrack(trainer, faction)
  if not trainer then
    return
  end
  if ns.Waypoints and ns.Waypoints.PinTrainer then
    ns.Waypoints.PinTrainer(trainer, faction, IsShiftKeyDown and IsShiftKeyDown())
  end
end

----------------------------------------------------------------------
-- PROFESSION DROPDOWN POPUP MENU (Native Blizzard MenuStyle1 Feel)
----------------------------------------------------------------------
local function closeProfMenu()
  state.profMenuOpen = false
  if widgets.profMenu then
    widgets.profMenu:Hide()
  end
end

local function selectProfession(slug)
  closeProfMenu()
  local opts = getOpts()
  if not opts or not slug then
    return
  end
  local liveSkill = ns.PlayerSync and ns.PlayerSync.GetProfessionSkill(slug)
  opts.profession = slug
  if liveSkill and liveSkill < 300 then
    opts.fromSkill = math.max(1, math.min(299, liveSkill))
    opts.toSkill = 300
    opts.autoSkill = true
  else
    opts.fromSkill = 1
    opts.toSkill = 300
    opts.autoSkill = false
  end
  state.profChosen = true
  state.matsDecided = false
  state.matsExpanded = false
  state.openAltKey = nil
  state.peekGuideKey = nil
  local hasMats = ns.PlayerSync and ns.PlayerSync.HasRelevantMatsForProfession(slug, opts.useAlts == true) or false
  opts.useBags = hasMats
  if not hasMats then
    opts.bagAware = false
  end
  resetStyleToCheapest(opts)
  state.setupStage = hasMats and 2 or 3
  triggerSolve()
end

local function openProfMenu(anchorBtn)
  if not widgets.mainFrame then
    return
  end
  if not widgets.profMenu then
    local menu = makeBox("Frame", "ForeverCraftProfMenu", widgets.mainFrame)
    menu:SetFrameStrata("DIALOG")
    menu:SetFrameLevel(80)
    menu:EnableMouse(true)
    menu:SetClampedToScreen(true)
    stylePanel(menu, C.bgMenu, C.borderBronze)
    menu:SetScript("OnHide", function()
      state.profMenuOpen = false
    end)
    if UISpecialFrames then
      table.insert(UISpecialFrames, "ForeverCraftProfMenu")
    end
    menu.rows = {}
    menu.div = menu:CreateTexture(nil, "ARTWORK")
    menu.div:SetHeight(1)
    menu.div:SetColorTexture(0.52, 0.49, 0.45, 0.45)
    menu.div:Hide()
    widgets.profMenu = menu
  end

  local menu = widgets.profMenu
  local opts = getOpts() or {}
  local learnedMap = ns.PlayerSync and ns.PlayerSync.GetLearnedProfessions() or {}
  local learnedList = {}
  local otherList = {}
  for i = 1, #(ns.PROFESSIONS or {}) do
    local p = ns.PROFESSIONS[i]
    if learnedMap[p.slug] then
      learnedList[#learnedList + 1] = { prof = p, skill = learnedMap[p.slug].skill }
    else
      otherList[#otherList + 1] = { prof = p, skill = nil }
    end
  end

  local rowIdx = 0
  local y = 7
  local menuW = (anchorBtn and anchorBtn.GetWidth and anchorBtn:GetWidth()) or 416
  if menuW < 260 then menuW = 416 end

  local function addItem(entry)
    rowIdx = rowIdx + 1
    local item = menu.rows[rowIdx]
    if not item then
      item = makeBox("Button", nil, menu)
      item:SetHeight(24)
      item:RegisterForClicks("LeftButtonUp")
      stylePanel(item, C.transparent, C.transparent)

      local radio = makeBox("Frame", nil, item)
      radio:SetSize(13, 13)
      radio:SetPoint("LEFT", 8, 0)
      stylePanel(radio, C.bgInput, C.borderInput)
      local dot = radio:CreateTexture(nil, "OVERLAY")
      dot:SetSize(7, 7)
      dot:SetPoint("CENTER", 0, 0)
      dot:SetColorTexture(C.textGold[1], C.textGold[2], C.textGold[3], 1)
      item.radioDot = dot

      local lbl = item:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
      setFontSize(lbl, 12)
      lbl:SetPoint("LEFT", radio, "RIGHT", 9, 0)
      lbl:SetJustifyH("LEFT")
      item.label = lbl

      local sk = item:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
      setFontSize(sk, 11)
      sk:SetPoint("RIGHT", -10, 0)
      sk:SetJustifyH("RIGHT")
      sk:SetTextColor(C.textGoldVend[1], C.textGoldVend[2], C.textGoldVend[3])
      item.skillFs = sk

      item:SetScript("OnEnter", function(self)
        stylePanel(self, C.bgMenuHover, C.transparent)
      end)
      item:SetScript("OnLeave", function(self)
        stylePanel(self, C.transparent, C.transparent)
      end)
      item:SetScript("OnClick", function(self)
        if self._slug then
          selectProfession(self._slug)
        end
      end)
      menu.rows[rowIdx] = item
    end
    item._slug = entry.prof.slug
    local isSel = state.profChosen and (opts.profession == entry.prof.slug)
    if isSel then item.radioDot:Show() else item.radioDot:Hide() end
    item.label:SetText(entry.prof.name)
    item.label:SetTextColor(C.textMain[1], C.textMain[2], C.textMain[3])
    item.skillFs:SetText(entry.skill and string.format("(%d)", entry.skill) or "")
    item:SetWidth(menuW - 12)
    item:ClearAllPoints()
    item:SetPoint("TOPLEFT", 6, -y)
    item:Show()
    y = y + 25
  end

  for i = 1, #learnedList do addItem(learnedList[i]) end
  if #learnedList > 0 and #otherList > 0 then
    y = y + 3
    menu.div:ClearAllPoints()
    menu.div:SetPoint("TOPLEFT", 10, -y)
    menu.div:SetPoint("TOPRIGHT", -10, -y)
    menu.div:Show()
    y = y + 5
  else
    menu.div:Hide()
  end
  for i = 1, #otherList do addItem(otherList[i]) end
  for i = rowIdx + 1, #menu.rows do menu.rows[i]:Hide() end

  menu:SetSize(menuW, y + 6)
  menu:ClearAllPoints()
  menu:SetPoint("TOPLEFT", anchorBtn, "BOTTOMLEFT", 0, -4)
  menu:Show()
  state.profMenuOpen = true
end

----------------------------------------------------------------------
-- GUARDED VERTICAL SCROLL FACTORY (16001 MinimalScrollBar / Classic / Raw)
----------------------------------------------------------------------
local function createVerticalScroll(parent, namePrefix, contentW, customChild, onWheelCb)
  local scroll, sb
  local child = customChild
  local useMinimal = hasTemplate("MinimalScrollBar") and ScrollUtil and ScrollUtil.InitScrollFrameWithScrollBar
  if useMinimal then
    scroll = CreateFrame("ScrollFrame", namePrefix, parent)
    scroll:EnableMouseWheel(true)
    sb = CreateFrame("EventFrame", namePrefix and (namePrefix .. "Bar") or nil, parent, "MinimalScrollBar")
  elseif hasTemplate("UIPanelScrollFrameTemplate") then
    scroll = CreateFrame("ScrollFrame", namePrefix, parent, "UIPanelScrollFrameTemplate")
    scroll:EnableMouseWheel(true)
  else
    scroll = CreateFrame("ScrollFrame", namePrefix, parent)
    scroll:EnableMouseWheel(true)
  end

  if not child then
    child = CreateFrame("Frame", nil, scroll)
    child:SetWidth(contentW or WELL_CONTENT_W)
    child:SetHeight(1)
  elseif child.SetParent then
    child:SetParent(scroll)
  end

  -- Always attach ScrollChild BEFORE ScrollUtil.InitScrollFrameWithScrollBar!
  scroll:SetScrollChild(child)

  if useMinimal then
    pcall(ScrollUtil.InitScrollFrameWithScrollBar, scroll, sb)
    if onWheelCb and scroll.HookScript then
      pcall(scroll.HookScript, scroll, "OnMouseWheel", onWheelCb)
    end
  else
    scroll:SetScript("OnMouseWheel", function(self, delta)
      if onWheelCb then onWheelCb(self, delta) end
      if not self.GetVerticalScroll or not self.SetVerticalScroll then return end
      local cur = self:GetVerticalScroll() or 0
      local maxS = (self.GetVerticalScrollRange and self:GetVerticalScrollRange()) or 0
      local nxt = math.max(0, math.min(maxS, cur - delta * 36))
      self:SetVerticalScroll(nxt)
      if type(self.ScrollBar) == "table" and self.ScrollBar.SetValue then
        pcall(self.ScrollBar.SetValue, self.ScrollBar, nxt)
      end
    end)
  end

  return scroll, child, sb
end

----------------------------------------------------------------------
-- STATIC WIDGET EVENT DISPATCHERS (ZERO PER-ROW CLOSURE ALLOCATIONS)
----------------------------------------------------------------------
H.confirmPending = function() if ns.ConfirmPendingChange then ns.ConfirmPendingChange() end end
H.cancelPending = function() if ns.CancelPendingChange then ns.CancelPendingChange() end end
H.undoRoute = function() if ns.UndoLastRouteChange then ns.UndoLastRouteChange() end end
H.dismissOrphan = function() if ns.DismissOrphanWarning then ns.DismissOrphanWarning() end end
H.unlockRoute = function() if ns.RequestUnlockRoute then ns.RequestUnlockRoute() end end
H.dismissLockedScan = function() ns.lockedScanNotice = nil; rerenderNow() end
H.goRoute = function() unlockSetupTabs(); UI.SetTab("route") end
H.goShopping = function() UI.SetTab("shopping") end
H.goGuide = function() UI.SetTab("guide") end
H.toggleMini = function()
  if ns.CraftCompanion and ns.CraftCompanion.ToggleMini then
    ns.CraftCompanion.ToggleMini()
    rerenderNow()
  end
end
H.openAHDrawer = function()
  if ns.AHDrawer and ns.AHDrawer.Open then ns.AHDrawer.Open() end
end
H.clearManualChecks = function()
  if ns.ClearManualChecks then ns.ClearManualChecks() end
end
H.buySupplies = function()
  if ns.AHDrawer and ns.AHDrawer.BuyMerchantSupplies then
    ns.AHDrawer.BuyMerchantSupplies()
  end
end
H.buyUnderway = function()
  if ns.SetCashflowBudget then ns.SetCashflowBudget(-1) end
end
H.buyAllNow = function()
  if ns.SetCashflowBudget then ns.SetCashflowBudget(0) end
end
H.toggleLock = function(self)
  if self._arg1 then
    if ns.RequestUnlockRoute then ns.RequestUnlockRoute() end
  else
    if ns.LockCurrentRoute then ns.LockCurrentRoute("manual") end
  end
end
H.resetSwaps = function(self)
  if ns.ClearPinnedSegments then ns.ClearPinnedSegments(self._arg1) end
end
H.foldedStage = function(self)
  closeProfMenu()
  state.setupStage = self._arg1
  rerenderNow()
end
H.toggleProfMenu = function(self)
  if state.profMenuOpen then
    closeProfMenu()
  else
    openProfMenu(self)
  end
end
H.stage1Continue = function(self)
  closeProfMenu()
  state.setupStage = self._arg1 and 2 or 3
  rerenderNow()
end
H.toggleMatsExpanded = function()
  state.matsExpanded = not state.matsExpanded
  rerenderNow()
end
H.stage2Continue = function()
  state.matsDecided = true
  state.setupStage = 3
  rerenderNow()
end
H.selectMatMode = function(self)
  local optDef = self._arg1
  local opts = getOpts()
  if not optDef or not opts then return end
  state.matsDecided = true
  if opts.useBags ~= optDef.useBags or (opts.bagAware == true) ~= optDef.bagAware then
    guardedChange(optDef.label, function()
      opts.useBags = optDef.useBags
      opts.bagAware = optDef.bagAware
    end)
  else
    rerenderNow()
  end
end
H.cancelScan = function()
  state.lastScanCancelled = true
  if ns.PriceSource and ns.PriceSource.CancelScan then
    ns.PriceSource.CancelScan()
  end
  if not (ns.PriceSource and ns.PriceSource.IsScanning and ns.PriceSource.IsScanning()) then
    state.wasScanning = false
    state.lastScanCancelled = false
    state.lastScanMode = nil
    rerenderNow()
  end
end
H.stage4Continue = function()
  state.lastScanMode = "existing"
  state.lastScanCancelled = false
  unlockSetupTabs()
  state.setupStage = 5
  rerenderNow()
end
H.scanOne = function()
  local opts = getOpts() or {}
  state.lastScanMode = "one"
  state.lastScanCancelled = false
  state.wasScanning = true
  if ns.PriceSource and ns.PriceSource.StartSmartScan then
    ns.PriceSource.StartSmartScan(opts)
  end
  if ns.PriceSource and ns.PriceSource.IsScanning and ns.PriceSource.IsScanning() then
    rerenderNow()
  else
    state.wasScanning = false
  end
end
H.scanAll = function(self)
  state.lastScanMode = "all"
  state.lastScanCancelled = false
  state.wasScanning = true
  if ns.PriceSource and ns.PriceSource.StartFullReplicateScan then
    ns.PriceSource.StartFullReplicateScan(self._arg1)
  end
  if ns.PriceSource and ns.PriceSource.IsScanning and ns.PriceSource.IsScanning() then
    rerenderNow()
  else
    state.wasScanning = false
  end
end
H.stage5Continue = function()
  unlockSetupTabs()
  state.setupStage = 6
  rerenderNow()
end
H.selectStyle = function(self)
  local sd, profSlug = self._arg1, self._arg2
  local opts = getOpts()
  if not sd or not opts then return end
  guardedChange(sd.label .. " style", function()
    opts.styleId = sd.id
    opts.goldSpeed = sd.goldSpeed or 0
    opts.afkWeight = sd.afkWeight or 0
    opts.maxRecipes = sd.maxRecipes
    opts.timeValueGoldPerHour = 0
    if ForeverCraftCharDB and ForeverCraftCharDB.pinnedSegments then
      ForeverCraftCharDB.pinnedSegments[profSlug] = nil
    end
  end)
end
H.pinTrainer = function(self)
  pinTrainerAndTrack(self._arg1, self._arg2)
end
H.enterTrainerIcon = function(self)
  local act, tr = self._arg1, self._arg2
  if not act or not tr then return end
  local lines = { tr.name .. " — " .. (tr.zone or "") .. (tr.coords and (" (" .. tr.coords .. ")") or "") }
  if act.plan and act.plan.routeText then
    lines[#lines + 1] = { act.plan.routeText, 0.65, 0.85, 0.98 }
  elseif act.plan and act.plan.isSameZone then
    lines[#lines + 1] = { "You are already in this city.", 0.35, 0.88, 0.45 }
  end
  if tr.travelTip then
    lines[#lines + 1] = { tr.travelTip, 0.35, 0.88, 0.45 }
  end
  setTooltip(self, "Train " .. act.tierLabel .. " " .. act.profName, lines)
end
H.enterCraftIcon = function(self)
  local st = self._arg1
  if not st then return end
  local lines = {
    string.format("Skill %d-%d · %dx · %s", st.fromSkill, st.toSkill, st.crafts or 1, fmtShortDur(st.craftTimeMs)),
  }
  for mi = 1, #(st.materials or {}) do
    local m = st.materials[mi]
    lines[#lines + 1] = string.format("  %dx %s", m.totalCount or ((st.crafts or 1) * (m.countPerCraft or 1)), m.name or "Material")
  end
  if st.resaleCredit and st.resaleCredit > 0 then
    local tag = (st.resaleSource == "de") and "Disenchant" or ((st.resaleSource == "ah") and "AH Resale" or "Vendor sell-back")
    lines[#lines + 1] = { tag .. ": -" .. fmtPlain(st.resaleCredit), 0.24, 0.88, 0.24 }
  end
  setTooltip(self, st.recipeName, lines)
end
H.selectRecipe = function(self)
  local st = self._arg1
  if st and ns.PlayerSync then
    ns.PlayerSync.SelectTradeSkillByName(st.recipeName, st.recipeId)
  end
end
H.toggleAlt = function(self)
  local key = self._arg1
  state.openAltKey = (state.openAltKey == key) and nil or key
  rerenderNow()
end
H.setDisp = function(self)
  if ns.SetItemDisposition then
    ns.SetItemDisposition(self._arg1, self._arg2, self._arg3)
  end
end
H.enterAltIcon = function(self)
  local alt = self._arg1
  if not alt then return end
  setTooltip(self, alt.recipeName, string.format("Skill %d-%d · %dx · %s · Est. %s", alt.fromSkill, alt.toSkill, alt.crafts or 1, fmtShortDur(alt.craftTimeMs), fmtPlain(alt.netCost)))
end
H.pinAlt = function(self)
  state.openAltKey = nil
  if ns.PinStepAlternative then
    ns.PinStepAlternative(self._arg1)
  end
end
H.selectPhase = function(self)
  if ns.SetActivePhase then ns.SetActivePhase(self._arg1) end
end
H.toggleManualCheck = function(self)
  if ns.ToggleManualCheck then ns.ToggleManualCheck(self._arg1) end
end
H.enterShopRow = function(self)
  local it, eff, isAH, atAH = self._arg1, self._arg2, self._arg3, self._arg4
  if not it or not eff then return end
  local lines = {
    string.format("%s · %s each", isAH and "Auction House" or "Vendor", fmtPlain(it.unitPrice)),
    string.format("Owned: %d  |  In Mail: %d  |  Need: %d", eff.owned, eff.inMail, eff.needed),
  }
  if ns.PlayerSync and ns.PlayerSync.GetAltBreakdown then
    local alts = ns.PlayerSync.GetAltBreakdown(it.itemId)
    if alts and #alts > 0 then
      local aParts = {}
      for ai = 1, math.min(4, #alts) do
        aParts[#aParts + 1] = string.format("%s (%d)", alts[ai].name, alts[ai].count)
      end
      lines[#lines + 1] = { "On alts: " .. table.concat(aParts, ", "), 0.55, 0.85, 0.98 }
    end
  end
  if isAH then
    lines[#lines + 1] = { atAH and "Left-click: search in Auction House" or "Open Auction House to search", 0.95, 0.79, 0.36 }
  end
  lines[#lines + 1] = { "Right-click or Shift-click: toggle bought", 0.65, 0.63, 0.60 }
  setTooltip(self, it.name, lines, "ANCHOR_RIGHT")
end
H.clickShopRow = function(self, mouseBtn)
  local it, isAH, atAH = self._arg1, self._arg3, self._arg4
  if not it then return end
  if mouseBtn == "RightButton" or (IsShiftKeyDown and IsShiftKeyDown()) then
    if ns.ToggleManualCheck then ns.ToggleManualCheck(it.itemId) end
    return
  end
  if isAH and atAH and ns.PriceSource and ns.PriceSource.SearchItemInAH then
    ns.PriceSource.SearchItemInAH(it.name, it.itemId)
  end
end
H.toggleRecipeChip = function(self)
  local profSlug, st, known = self._arg1, self._arg2, self._arg3
  if st and ns.PlayerSync and ns.PlayerSync.MarkRecipeKnown then
    ns.PlayerSync.MarkRecipeKnown(profSlug, st.recipeId, st.recipeName, not known)
    rerenderNow()
  end
end
H.restartProf = function()
  state.setupStage = 1
  state.profChosen = false
  UI.SetTab("setup")
end
H.peekGuide = function(self)
  local key = self._arg1
  state.peekGuideKey = (state.peekGuideKey == key) and nil or key
  rerenderNow()
end
H.trainDone = function(self)
  state.manualTrainedTiers[self._arg1] = true
  state.peekGuideKey = nil
  if ns.SyncCharacterToWizard then
    ns.SyncCharacterToWizard(true, false)
  else
    rerenderNow()
  end
end
H.learnedRecipe = function(self)
  local profSlug, st = self._arg1, self._arg2
  if st and ns.PlayerSync and ns.PlayerSync.MarkRecipeKnown then
    ns.PlayerSync.MarkRecipeKnown(profSlug, st.recipeId, st.recipeName, true)
  end
  state.peekGuideKey = nil
  rerenderNow()
end
H.craftAll = function(self)
  local st, doQty, profName = self._arg1, self._arg2, self._arg3
  if st and ns.PlayerSync and ns.PlayerSync.CraftRecipe then
    local ok = ns.PlayerSync.CraftRecipe(st.recipeName, st.recipeId, doQty)
    if not ok and ns.Print then
      ns.Print("Open your " .. (profName or "profession") .. " window first, then click Craft All.")
    end
  end
end

----------------------------------------------------------------------
-- PERSISTENT SKILL EDITBOXES & SCAN PROGRESS BAR
----------------------------------------------------------------------
local function ensureSkillEditBoxes()
  if widgets.fromBox then
    return
  end
  local function makeNumBox(isFrom)
    local eb = makeBox("EditBox", nil, getLayer(6))
    eb:SetSize(60, 26)
    eb:SetFontObject(GameFontHighlightSmall)
    eb:SetJustifyH("CENTER")
    eb:SetAutoFocus(false)
    eb:SetNumeric(true)
    eb:SetMaxLetters(3)
    stylePanel(eb, C.bgInput, C.borderInput)
    eb:SetScript("OnEditFocusGained", function(self)
      stylePanel(self, C.bgInput, C.borderGold)
      if self.HighlightText then
        self:HighlightText()
      end
    end)
    eb:SetScript("OnEditFocusLost", function(self)
      stylePanel(self, C.bgInput, C.borderInput)
    end)
    eb:SetScript("OnEscapePressed", function(self)
      self:ClearFocus()
    end)
    eb:SetScript("OnTabPressed", function(self)
      local other = isFrom and widgets.toBox or widgets.fromBox
      if other and other:IsShown() and other.SetFocus then
        other:SetFocus()
      else
        self:ClearFocus()
      end
    end)
    eb:SetScript("OnEnterPressed", function(self)
      self:ClearFocus()
      if widgets._onConfirmSkillGoal then
        widgets._onConfirmSkillGoal()
      end
    end)
    eb:Hide()
    return eb
  end
  widgets.fromBox = makeNumBox(true)
  widgets.toBox = makeNumBox(false)
end

local function ensureScanBar()
  if widgets.scanBarContainer then
    return
  end
  local box = CreateFrame("Frame", nil, getLayer(6))
  box:SetHeight(38)
  box:Hide()

  local lbl = box:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
  setFontSize(lbl, 11.5)
  lbl:SetPoint("TOPLEFT", 0, 0)
  lbl:SetPoint("TOPRIGHT", 0, 0)
  lbl:SetJustifyH("LEFT")
  lbl:SetTextColor(C.textGold[1], C.textGold[2], C.textGold[3])
  widgets.scanBarLabel = lbl

  local bar = makeBox("Frame", nil, box)
  bar:SetPoint("TOPLEFT", 0, -18)
  bar:SetPoint("TOPRIGHT", 0, -18)
  bar:SetHeight(14)
  stylePanel(bar, C.bgWell, C.borderBronze)

  local fill = bar:CreateTexture(nil, "ARTWORK")
  fill:SetPoint("TOPLEFT", 2, -2)
  fill:SetPoint("BOTTOMLEFT", 2, 2)
  fill:SetWidth(2)
  fill:SetTexture("Interface\\TargetingFrame\\UI-StatusBar")
  fill:SetVertexColor(0.85, 0.67, 0.24, 0.95)
  widgets.scanBar = bar
  widgets.scanBarFill = fill
  widgets.scanBarContainer = box
end

----------------------------------------------------------------------
-- PINNED TOP GUARD BANNER (Always visible above scroll — dynamically sized!)
----------------------------------------------------------------------
local function updateGuardBanner()
  local g = widgets.guardBanner
  if not g then
    return 0
  end

  local msg, primLbl, primFn, secLbl, secFn = nil, nil, nil, nil, nil
  if ns.pendingChange then
    local p = ns.pendingChange
    local mats = formatProtectedList(p.protectedMats)
    if p.isUnlockOnly then
      msg = "|cfff2c95cRoute locked:|r You already bought " .. mats .. ". Unlock anyway?"
      primLbl = "Unlock"
    elseif mats ~= "" then
      msg = string.format("|cfff2c95cRoute locked:|r You already bought %s. Unlock to switch to %s?", mats, p.label or "this option")
      primLbl = "Unlock & Switch"
    else
      msg = string.format("|cfff2c95cRoute locked:|r Unlock to switch to %s?", p.label or "this option")
      primLbl = "Unlock & Switch"
    end
    primFn = H.confirmPending
    secLbl = "Keep Locked"
    secFn = H.cancelPending
  elseif ns.orphanWarning then
    local wInfo = ns.orphanWarning
    local mats = formatProtectedList(wInfo.items)
    msg = string.format("|cfff2c95cHeads up:|r This change no longer uses %s you bought or checked off.", mats)
    primLbl = "Undo"
    primFn = H.undoRoute
    secLbl = "Keep New"
    secFn = H.dismissOrphan
  elseif ns.lockedScanNotice then
    msg = "|cfff2c95cPrices updated:|r Your route stayed locked so bought mats aren't changed."
    primLbl = "Unlock"
    primFn = H.unlockRoute
    secLbl = "Dismiss"
    secFn = H.dismissLockedScan
  end

  if not msg then
    if g:IsShown() then g:Hide() end
    return 0
  end

  local rightX = -8
  if secLbl then
    g.secBtn.label:SetText(secLbl)
    g.secBtn:SetVariant("secondary")
    local sw = g.secBtn:FitWidth(62, 16)
    g.secBtn._onClick = secFn
    g.secBtn:ClearAllPoints()
    g.secBtn:SetPoint("RIGHT", g, "RIGHT", rightX, 0)
    g.secBtn:Show()
    rightX = rightX - sw - 6
  else
    g.secBtn:Hide()
  end

  if primLbl then
    g.primBtn.label:SetText(primLbl)
    g.primBtn:SetVariant("primary")
    local pw = g.primBtn:FitWidth(68, 16)
    g.primBtn._onClick = primFn
    g.primBtn:ClearAllPoints()
    g.primBtn:SetPoint("RIGHT", g, "RIGHT", rightX, 0)
    g.primBtn:Show()
    rightX = rightX - pw - 8
  else
    g.primBtn:Hide()
  end

  local bannerW = (g.GetWidth and g:GetWidth() or 0)
  if bannerW < 200 then bannerW = WELL_CONTENT_W + 34 end
  local msgW = math.max(150, bannerW + rightX - 18)
  g.msg:SetWidth(msgW)
  g.msg:SetText(msg)

  local plainMsg = msg:gsub("|c%x%x%x%x%x%x%x%x", ""):gsub("|r", "")
  local estLines = math.max(1, math.ceil((#plainMsg * 6.0) / msgW))
  local measuredH = (g.msg.GetStringHeight and g.msg:GetStringHeight()) or 0
  local textH = math.max(measuredH, estLines * 14)
  local banH = math.max(48, math.ceil(textH) + 16)
  g:SetHeight(banH)
  g:Show()
  return banH + 6
end

----------------------------------------------------------------------
-- TAB 1: PLAN & SETUP (1-by-1 Progressive Flow)
----------------------------------------------------------------------
local function renderSetupTab(result)
  local opts = getOpts() or {}
  local w = WELL_CONTENT_W
  local y = 2
  local profSlug = opts.profession or "tailoring"
  local profName = getProfName(profSlug)
  local liveSkill = ns.PlayerSync and ns.PlayerSync.GetProfessionSkill(profSlug)
  local foundMats = (ns.PlayerSync and ns.PlayerSync.GetRelevantMatsForProfession)
    and ns.PlayerSync.GetRelevantMatsForProfession(profSlug, opts.useAlts == true)
    or {}
  local hasMats = (#foundMats > 0)
  local hasAllMats = hasMats and result and ns.PlayerSync and ns.PlayerSync.HasAllMatsForResult(result, opts.useAlts == true) or false

  -- Strictly skip stage 2 if player has zero relevant materials!
  if state.setupStage == 2 and not hasMats then
    state.setupStage = 3
  end
  local st = state.setupStage

  local function drawFolded(label, value, actionText, targetStage)
    local row = acquireClickableRow()
    row:SetSize(w, 34)
    row:SetPoint("TOPLEFT", 0, -y)
    row._baseBg = C.bgFolded
    row._baseBd = C.borderDim
    row._hoverBg = C.bgHover
    row._hoverBd = C.borderBronze
    stylePanel(row, row._baseBg, row._baseBd)

    local rt = acquireText(11)
    rt:SetJustifyH("RIGHT")
    rt:SetPoint("RIGHT", row, "RIGHT", -12, 0)
    rt:SetWidth(64)
    rt:SetTextColor(C.textLinkMute[1], C.textLinkMute[2], C.textLinkMute[3])
    rt:SetText(actionText or "Change")

    local lt = acquireText(11.5)
    lt:SetPoint("LEFT", row, "LEFT", 12, 0)
    lt:SetPoint("RIGHT", rt, "LEFT", -8, 0)
    lt:SetWidth(w - 92)
    lt:SetWordWrap(false)
    lt:SetText("|cff7f7a72" .. label .. ":|r  |cffb5afa6" .. value .. "|r")

    row._arg1 = targetStage
    row._onClick = H.foldedStage
    y = y + 42
  end

  local function drawWait(label)
    local div = acquireDivider()
    div:SetPoint("TOPLEFT", 4, -y)
    div:SetWidth(w - 8)
    div:SetColorTexture(0.51, 0.46, 0.40, 0.18)

    local t = acquireText(11.5)
    t:SetPoint("TOPLEFT", 12, -(y + 10))
    t:SetWidth(w - 24)
    t:SetTextColor(C.textDim[1], C.textDim[2], C.textDim[3])
    t:SetText(label)
    y = y + 34
  end

  -- STAGE 1: Choose your profession
  if st == 1 then
    local secH = state.profChosen and 112 or 80
    local sec = acquireBoxFrame()
    sec:SetSize(w, secH)
    sec:SetPoint("TOPLEFT", 0, -y)
    stylePanel(sec, C.bgSection, C.borderBronze)

    local title = acquireText(13)
    title:SetTextColor(C.textGold[1], C.textGold[2], C.textGold[3])
    title:SetPoint("TOPLEFT", sec, "TOPLEFT", 14, -12)
    title:SetText("Step 1: Choose your profession")

    -- Blizzard dropdown button (ZERO "Profession:" label above it!)
    local dd = acquireClickableRow()
    dd:SetSize(w - 28, 28)
    dd:SetPoint("TOPLEFT", sec, "TOPLEFT", 14, -38)
    dd._baseBg = C.bgInput
    dd._baseBd = C.borderBronze
    dd._hoverBg = C.bgInputHover
    dd._hoverBd = C.borderGold
    stylePanel(dd, dd._baseBg, dd._baseBd)

    local ddTxt = acquireText(12)
    ddTxt:SetPoint("LEFT", dd, "LEFT", 10, 0)
    ddTxt:SetWidth(w - 72)
    ddTxt:SetWordWrap(false)
    if state.profChosen then
      ddTxt:SetTextColor(C.textMain[1], C.textMain[2], C.textMain[3])
      ddTxt:SetText(profName)
    else
      ddTxt:SetTextColor(C.textMute[1], C.textMute[2], C.textMute[3])
      ddTxt:SetText("Select a profession")
    end

    local cap = acquireBoxFrame(4)
    cap:SetSize(20, 20)
    cap:SetPoint("RIGHT", dd, "RIGHT", -4, 0)
    stylePanel(cap, C.bgSecBtn, C.borderInput)

    local arrow = acquireText(10)
    arrow:SetJustifyH("CENTER")
    arrow:SetPoint("CENTER", cap, "CENTER", 0, 0)
    arrow:SetTextColor(C.textGold[1], C.textGold[2], C.textGold[3])
    arrow:SetText("v")

    dd._onClick = H.toggleProfMenu

    if state.profChosen then
      local contBtn = acquireButton()
      contBtn:SetHeight(24)
      contBtn.label:SetText("Continue")
      contBtn:SetVariant("primary")
      contBtn:FitWidth(84, 24)
      contBtn:SetPoint("BOTTOMRIGHT", sec, "BOTTOMRIGHT", -14, 12)
      contBtn._arg1 = hasMats
      contBtn._onClick = H.stage1Continue
    end

    y = y + secH + 10
  else
    drawFolded("Profession", profName, "Change", 1)
  end

  -- STAGE 2: Materials Found (STRICTLY CONDITIONAL — completely hidden if 0 relevant mats!)
  if hasMats then
    if st == 2 then
      local sec = acquireBoxFrame()
      sec:SetPoint("TOPLEFT", 0, -y)
      stylePanel(sec, C.bgSection, C.borderBronze)

      local sy = 12
      local title = acquireText(13)
      title:SetTextColor(C.textGold[1], C.textGold[2], C.textGold[3])
      title:SetPoint("TOPLEFT", sec, "TOPLEFT", 14, -sy)
      title:SetText("Materials Found")
      sy = sy + 20

      local subTxt = hasAllMats
        and string.format("You already have all materials for %s in your bags & bank:", profName)
        or string.format("Found %d %s material%s in your bags & bank:", #foundMats, profName, #foundMats == 1 and "" or "s")
      local sub = acquireText(11)
      sub:SetTextColor(C.textSub[1], C.textSub[2], C.textSub[3])
      sub:SetPoint("TOPLEFT", sec, "TOPLEFT", 14, -sy)
      sub:SetWidth(w - 28)
      sub:SetWordWrap(true)
      sub:SetText(subTxt)
      local subLines = math.max(1, math.ceil((#subTxt * 6.2) / (w - 28)))
      sy = sy + subLines * 15 + 6

      -- Compact list of detected materials with item icons + names + counts
      local maxInline = 6
      local showCount = state.matsExpanded and #foundMats or math.min(#foundMats, maxInline)
      local matRowH = 22
      local listH = showCount * matRowH + 4
      local trenchW = w - 28
      local trench = acquireBoxFrame(2)
      trench:SetSize(trenchW, listH)
      trench:SetPoint("TOPLEFT", sec, "TOPLEFT", 14, -sy)
      stylePanel(trench, C.bgTrench, C.borderDim)

      local nameMaxW = trenchW - 31 - 66 - 8
      for mi = 1, showCount do
        local m = foundMats[mi]
        local ry = (mi - 1) * matRowH + 2
        local ic = acquireIconBox()
        ic:SetSize(18, 18)
        ic:SetPoint("TOPLEFT", trench, "TOPLEFT", 6, -(ry + 2))
        stylePanel(ic, C.bgWell, C.borderSubtle)
        ic.tex:SetTexture(getItemIconSafe(m.itemId))

        local mCnt = acquireText(11)
        mCnt:SetJustifyH("RIGHT")
        mCnt:SetPoint("TOPRIGHT", trench, "TOPRIGHT", -8, -(ry + 5))
        mCnt:SetWidth(58)
        mCnt:SetWordWrap(false)
        mCnt:SetTextColor(C.textGold[1], C.textGold[2], C.textGold[3])
        mCnt:SetText("x" .. tostring(m.count or 0))

        local mName = acquireText(11)
        mName:SetPoint("LEFT", ic, "RIGHT", 7, 0)
        mName:SetPoint("RIGHT", mCnt, "LEFT", -8, 0)
        mName:SetWidth(nameMaxW)
        mName:SetWordWrap(false)
        mName:SetTextColor(C.textMain[1], C.textMain[2], C.textMain[3])
        mName:SetText(m.name or ("Item " .. tostring(m.itemId)))
      end
      sy = sy + listH + 4

      if #foundMats > maxInline then
        local expBtn = acquireButton()
        expBtn:SetHeight(18)
        expBtn.label:SetText(state.matsExpanded and "Show fewer" or string.format("Show all %d items", #foundMats))
        setFontSize(expBtn.label, 10.5)
        expBtn:SetVariant("link")
        expBtn:FitWidth(96, 8)
        expBtn:SetPoint("TOPLEFT", sec, "TOPLEFT", 14, -sy)
        expBtn._onClick = H.toggleMatsExpanded
        sy = sy + 20
      else
        sy = sy + 4
      end

      -- 3 Clear Material Strategy Options (radio-selectable rows)
      local matModes = {
        {
          id = "use",
          label = "Use what I have",
          desc = "Optimal market route, minus owned mats",
          useBags = true,
          bagAware = false,
          active = (opts.useBags ~= false) and (opts.bagAware ~= true),
        },
        {
          id = "stitch",
          label = "Stitch around what I have (cheapest)",
          desc = "Weaves recipes around leftovers to cut spend",
          useBags = true,
          bagAware = true,
          active = (opts.useBags ~= false) and (opts.bagAware == true),
        },
        {
          id = "ignore",
          label = "Ignore bags (full buy list)",
          desc = "Ignores owned items for a clean shopping list",
          useBags = false,
          bagAware = false,
          active = (opts.useBags == false),
        },
      }

      for oi = 1, #matModes do
        local optDef = matModes[oi]
        local row = acquireClickableRow()
        row:SetSize(w - 28, 38)
        row:SetPoint("TOPLEFT", sec, "TOPLEFT", 14, -sy)
        row._baseBg = optDef.active and C.bgActive or C.bgSlatAlt
        row._baseBd = optDef.active and C.borderActiveMat or C.borderDim
        row._hoverBg = optDef.active and C.bgActive or C.bgHover
        row._hoverBd = optDef.active and C.borderGold or C.borderBronze
        stylePanel(row, row._baseBg, row._baseBd)
        if optDef.active then
          row.leftAccent:SetColorTexture(0.91, 0.76, 0.22, 1)
          row.leftAccent:Show()
        end

        local radio = acquireBoxFrame(4)
        radio:SetSize(12, 12)
        radio:SetPoint("LEFT", row, "LEFT", 10, 0)
        stylePanel(radio, C.bgInput, optDef.active and C.borderGold or C.borderInput)
        if optDef.active then
          local dot = acquireBoxFrame(5)
          dot:SetSize(6, 6)
          dot:SetPoint("CENTER", radio, "CENTER", 0, 0)
          stylePanel(dot, C.bgRadioDot, C.bgRadioDot)
        end

        local oTitle = acquireText(11.5)
        oTitle:SetPoint("TOPLEFT", row, "TOPLEFT", 30, -5)
        oTitle:SetWidth(w - 68)
        oTitle:SetWordWrap(false)
        oTitle:SetTextColor(
          optDef.active and C.textGold[1] or C.textMain[1],
          optDef.active and C.textGold[2] or C.textMain[2],
          optDef.active and C.textGold[3] or C.textMain[3]
        )
        oTitle:SetText(optDef.label)

        local oDesc = acquireText(10)
        oDesc:SetPoint("TOPLEFT", row, "TOPLEFT", 30, -21)
        oDesc:SetWidth(w - 68)
        oDesc:SetWordWrap(false)
        oDesc:SetTextColor(C.textMute[1], C.textMute[2], C.textMute[3])
        oDesc:SetText(optDef.desc)

        row._arg1 = optDef
        row._onClick = H.selectMatMode
        sy = sy + 43
      end

      sy = sy + 4
      local contBtn = acquireButton()
      contBtn:SetHeight(25)
      contBtn.label:SetText("Continue")
      contBtn:SetVariant("primary")
      contBtn:FitWidth(94, 24)
      contBtn:SetPoint("TOPRIGHT", sec, "TOPRIGHT", -14, -sy)
      contBtn._onClick = H.stage2Continue
      sy = sy + 37

      sec:SetSize(w, sy)
      y = y + sy + 10
    elseif st > 2 then
      local matsModeLbl = "Ignore bags"
      if opts.useBags ~= false and opts.bagAware == true then
        matsModeLbl = "Stitch around owned"
      elseif opts.useBags ~= false then
        matsModeLbl = "Use owned"
      end
      drawFolded("Materials", matsModeLbl, "Change", 2)
    end
  end

  -- STAGE 3: Skill Goal
  ensureSkillEditBoxes()
  if st < 3 then
    widgets.fromBox:ClearFocus()
    widgets.fromBox:Hide()
    widgets.toBox:ClearFocus()
    widgets.toBox:Hide()
    drawWait("Skill Goal")
  elseif st == 3 then
    local sec = acquireBoxFrame()
    sec:SetSize(w, 82)
    sec:SetPoint("TOPLEFT", 0, -y)
    stylePanel(sec, C.bgSection, C.borderBronze)

    local title = acquireText(13)
    title:SetTextColor(C.textGold[1], C.textGold[2], C.textGold[3])
    title:SetPoint("TOPLEFT", sec, "TOPLEFT", 14, -12)
    title:SetText("Skill Goal")

    local fromLbl = acquireText(12)
    fromLbl:SetTextColor(C.textSub[1], C.textSub[2], C.textSub[3])
    fromLbl:SetPoint("TOPLEFT", sec, "TOPLEFT", 14, -46)
    fromLbl:SetText("From")

    widgets.fromBox:ClearAllPoints()
    widgets.fromBox:SetPoint("LEFT", fromLbl, "RIGHT", 10, 0)
    if not widgets.fromBox:HasFocus() then
      widgets.fromBox:SetText(tostring(opts.fromSkill or liveSkill or 1))
    end
    if not widgets.fromBox:IsShown() then
      widgets.fromBox:Show()
    end

    local toLbl = acquireText(12)
    toLbl:SetTextColor(C.textSub[1], C.textSub[2], C.textSub[3])
    toLbl:SetPoint("LEFT", widgets.fromBox, "RIGHT", 10, 0)
    toLbl:SetText("to")

    widgets.toBox:ClearAllPoints()
    widgets.toBox:SetPoint("LEFT", toLbl, "RIGHT", 10, 0)
    if not widgets.toBox:HasFocus() then
      widgets.toBox:SetText(tostring(opts.toSkill or 300))
    end
    if not widgets.toBox:IsShown() then
      widgets.toBox:Show()
    end

    local function confirmGoal()
      local fVal = tonumber(widgets.fromBox:GetText()) or opts.fromSkill or 1
      local tVal = tonumber(widgets.toBox:GetText()) or opts.toSkill or 300
      fVal = math.max(1, math.min(299, math.floor(fVal)))
      tVal = math.max(fVal + 1, math.min(300, math.floor(tVal)))
      widgets.fromBox:ClearFocus()
      widgets.toBox:ClearFocus()
      state.setupStage = 4
      if fVal ~= opts.fromSkill or tVal ~= opts.toSkill then
        guardedChange(string.format("Skill goal %d to %d", fVal, tVal), function()
          opts.fromSkill = fVal
          opts.toSkill = tVal
          opts.autoSkill = (liveSkill ~= nil and fVal == liveSkill)
          resetStyleToCheapest(opts)
        end)
      else
        rerenderNow()
      end
    end
    widgets._onConfirmSkillGoal = confirmGoal

    local confBtn = acquireButton()
    confBtn:SetHeight(25)
    confBtn.label:SetText("Confirm")
    confBtn:SetVariant("primary")
    confBtn:FitWidth(84, 24)
    confBtn:SetPoint("RIGHT", sec, "RIGHT", -14, -12)
    confBtn._onClick = confirmGoal

    y = y + 92
  else
    widgets.fromBox:ClearFocus()
    widgets.fromBox:Hide()
    widgets.toBox:ClearFocus()
    widgets.toBox:Hide()
    drawFolded("Skill Goal", string.format("%d to %d", opts.fromSkill or 1, opts.toSkill or 300), "Change", 3)
  end

  -- STAGE 4: Scan Auction House
  ensureScanBar()
  local isScanning = ns.PriceSource and ns.PriceSource.IsScanning and ns.PriceSource.IsScanning() or false
  local atAH = ns.PriceSource and ns.PriceSource.IsAuctionHouseOpen and ns.PriceSource.IsAuctionHouseOpen() or false

  if st < 4 then
    widgets.scanBarContainer:Hide()
    drawWait("Scan Auction House")
  elseif st == 4 then
    local secH = isScanning and 112 or 110
    local sec = acquireBoxFrame()
    sec:SetSize(w, secH)
    sec:SetPoint("TOPLEFT", 0, -y)
    stylePanel(sec, C.bgSection, C.borderBronze)

    local title = acquireText(13)
    title:SetTextColor(C.textGold[1], C.textGold[2], C.textGold[3])
    title:SetPoint("TOPLEFT", sec, "TOPLEFT", 14, -12)
    title:SetText("Scan Auction House")

    if isScanning then
      widgets.scanBarContainer:ClearAllPoints()
      widgets.scanBarContainer:SetPoint("TOPLEFT", sec, "TOPLEFT", 14, -36)
      widgets.scanBarContainer:SetWidth(w - 28)
      widgets.scanBarContainer:Show()
      UI.UpdateScanProgress(ns.PriceSource and ns.PriceSource.GetScanProgress and ns.PriceSource.GetScanProgress() or ns.lastScanProgress)

      local cancelBtn = acquireButton()
      cancelBtn:SetHeight(22)
      cancelBtn.label:SetText("Cancel")
      cancelBtn:SetVariant("secondary")
      cancelBtn:FitWidth(68, 18)
      cancelBtn:SetPoint("BOTTOMRIGHT", sec, "BOTTOMRIGHT", -14, 10)
      cancelBtn._onClick = H.cancelScan
    else
      widgets.scanBarContainer:Hide()
      local allReady = hasAllMats and opts.useBags == true
      local sub = acquireText(11.5)
      sub:SetTextColor(C.textSub[1], C.textSub[2], C.textSub[3])
      sub:SetPoint("TOPLEFT", sec, "TOPLEFT", 14, -36)
      sub:SetWidth(w - 28)
      if allReady then
        sub:SetText("You already have all materials — scan for up-to-date sell & disenchant prices, or continue.")
      elseif atAH then
        sub:SetText("Scan Auction House so we can get up-to-date prices.")
      else
        sub:SetText("Open the Auction House to scan live prices, or continue with bundled realm prices.")
      end

      if allReady then
        local contBtn = acquireButton()
        contBtn:SetHeight(26)
        contBtn.label:SetText("Continue")
        contBtn:SetVariant("primary")
        contBtn:FitWidth(94, 24)
        contBtn:SetPoint("BOTTOMRIGHT", sec, "BOTTOMRIGHT", -14, 12)
        contBtn._onClick = H.stage4Continue

        if atAH then
          local scanOneBtn = acquireButton()
          scanOneBtn:SetHeight(26)
          scanOneBtn.label:SetText("Scan for " .. profName .. " only")
          scanOneBtn:SetVariant("secondary")
          scanOneBtn:FitWidth(148, 22)
          scanOneBtn:SetPoint("RIGHT", contBtn, "LEFT", -8, 0)
          scanOneBtn._onClick = H.scanOne
        end
      elseif atAH then
        local scanOneBtn = acquireButton()
        scanOneBtn:SetHeight(26)
        scanOneBtn.label:SetText("Scan for " .. profName .. " only")
        scanOneBtn:SetVariant("primary")
        scanOneBtn:FitWidth(154, 24)
        scanOneBtn:SetPoint("BOTTOMRIGHT", sec, "BOTTOMRIGHT", -14, 12)
        scanOneBtn._onClick = H.scanOne

        local scanAllBtn = acquireButton()
        scanAllBtn:SetHeight(26)
        scanAllBtn.label:SetText("Scan All Professions")
        scanAllBtn:SetVariant("secondary")
        scanAllBtn:FitWidth(142, 22)
        scanAllBtn:SetPoint("RIGHT", scanOneBtn, "LEFT", -8, 0)
        scanAllBtn._arg1 = profSlug
        scanAllBtn._onClick = H.scanAll
      else
        local contBtn = acquireButton()
        contBtn:SetHeight(26)
        contBtn.label:SetText("Continue")
        contBtn:SetVariant("primary")
        contBtn:FitWidth(96, 24)
        contBtn:SetPoint("BOTTOMRIGHT", sec, "BOTTOMRIGHT", -14, 12)
        contBtn._onClick = H.stage4Continue
      end
    end

    y = y + secH + 10
  else
    widgets.scanBarContainer:Hide()
    local scanLbl
    if state.lastScanMode == "all" then
      scanLbl = "All professions scanned"
    elseif state.lastScanMode == "one" then
      scanLbl = profName .. " scanned"
    elseif ns.PriceSource and ns.PriceSource.GetStatusSummary then
      local sTxt = ns.PriceSource.GetStatusSummary()
      scanLbl = sTxt or "Using realm prices"
    else
      scanLbl = "Using realm prices"
    end
    drawFolded("Auction House", scanLbl, "Rescan", 4)
  end

  -- STAGE 5: Preferences (Indented Dungeon Finder checkboxes)
  if st < 5 then
    drawWait("Preferences")
  elseif st == 5 then
    local includeVend = opts.includeVendorSellBack ~= false
    local includeDe = opts.includeDisenchant == true
    local recoverOn = includeVend or includeDe
    local unluckyOn = opts.deRisk == "unlucky"
    local trainerOnly = opts.trainerOnly ~= false
    local bufferOn = (opts.extraMatBufferPct or 0) > 0
    local allowGreen = (opts.greenTolerance or "full") ~= "none"

    local t = result and result.totals or {}
    local totalRec = (t.vendorSellBack or 0) + (t.deRecoveryValue or 0) + (t.ahResaleValue or 0)

    local sec = acquireBoxFrame()
    sec:SetPoint("TOPLEFT", 0, -y)
    stylePanel(sec, C.bgSection, C.borderBronze)

    local sy = 12
    local title = acquireText(13)
    title:SetTextColor(C.textGold[1], C.textGold[2], C.textGold[3])
    title:SetPoint("TOPLEFT", sec, "TOPLEFT", 14, -sy)
    title:SetText("Preferences")
    sy = sy + 24

    local function addCheck(indent, checked, label, rightText, rightColor, tipTitle, tipBody, onToggle, small)
      local cr = acquireCheckRow()
      cr:SetWidth(w - 28 - indent)
      cr:SetPoint("TOPLEFT", sec, "TOPLEFT", 14 + indent, -sy)
      if checked then
        stylePanel(cr.box, C.bgInput, C.borderGold)
        cr.chkTex:Show()
      else
        stylePanel(cr.box, C.bgInput, C.borderInput)
        cr.chkTex:Hide()
      end
      setFontSize(cr.label, small and 11 or 11.5)
      if small and checked then
        cr.label:SetTextColor(C.textGold[1], C.textGold[2], C.textGold[3])
      elseif checked then
        cr.label:SetTextColor(C.textMain[1], C.textMain[2], C.textMain[3])
      else
        cr.label:SetTextColor(C.textSub[1], C.textSub[2], C.textSub[3])
      end
      cr.label:SetText(label)
      cr.right:SetText(rightText or "")
      if rightColor then
        cr.right:SetTextColor(rightColor[1], rightColor[2], rightColor[3])
      else
        cr.right:SetTextColor(C.textMute[1], C.textMute[2], C.textMute[3])
      end
      cr._tipTitle = tipTitle
      cr._tipBody = tipBody
      cr._onToggle = onToggle
      sy = sy + 25
    end

    -- 1. Recover value from crafted items (master toggle + indented sub-checkboxes)
    addCheck(
      0,
      recoverOn,
      "Recover value from crafted items",
      recoverOn and ("-" .. fmtPlain(totalRec)) or "Off",
      recoverOn and C.textGreen or C.textDim,
      "Recover value from crafted items",
      "Subtract gold earned back from vendoring or disenchanting surplus crafted items.",
      function()
        guardedChange("Recover value from crafted items", function()
          if recoverOn then
            state.prevDeChecked = opts.includeDisenchant == true
            opts.includeVendorSellBack = false
            opts.includeDisenchant = false
          else
            opts.includeVendorSellBack = true
            opts.includeDisenchant = state.prevDeChecked == true
          end
          resetStyleToCheapest(opts)
        end)
      end
    )

    if recoverOn then
      addCheck(
        22,
        includeVend,
        "Sell to vendor",
        nil,
        nil,
        "Sell to vendor",
        "Count vendor sell-back value for surplus crafted items.",
        function()
          guardedChange("Sell to vendor", function()
            opts.includeVendorSellBack = not includeVend
            resetStyleToCheapest(opts)
          end)
        end
      )

      addCheck(
        22,
        includeDe,
        "Disenchant when more valuable",
        nil,
        nil,
        "Disenchant when more valuable",
        "Uses Disenchant on green+ items when expected dust/essence value clearly beats Vendor price. Close calls let you pick per item on the Route tab.",
        function()
          guardedChange("Disenchant crafted items", function()
            opts.includeDisenchant = not includeDe
            resetStyleToCheapest(opts)
          end)
        end
      )

      if includeDe then
        addCheck(
          44,
          unluckyOn,
          "I'm unlucky",
          "-10% avg",
          C.textMute,
          "I'm unlucky",
          "Takes a 10% bad-RNG safety margin off average disenchant value.",
          function()
            guardedChange("DE unlucky safety margin", function()
              opts.deRisk = unluckyOn and "expected" or "unlucky"
              resetStyleToCheapest(opts)
            end)
          end,
          true
        )
      end
    end

    -- 2. Trainer recipes only
    addCheck(
      0,
      trainerOnly,
      "Trainer recipes only",
      trainerOnly and "No travel" or "Includes drops & vendors",
      C.textMute,
      "Trainer recipes only",
      "Stay at your city profession trainer — skips AH drop patterns and traveling to remote vendors like Winterspring. Cooldowns & BoP crafts are always excluded.",
      function()
        guardedChange("Trainer recipes only", function()
          opts.trainerOnly = not trainerOnly
          resetStyleToCheapest(opts)
        end)
      end
    )

    -- 3. Buy extra materials (+5%)
    addCheck(
      0,
      bufferOn,
      "Buy extra materials (+5%)",
      bufferOn and "Safety buffer" or "Exact avg",
      C.textMute,
      "Buy extra materials (+5%)",
      "Buys 5% extra materials and crafts (e.g. 630 hides instead of 600) so an unlucky skill-up streak never sends you back to the Auction House.",
      function()
        guardedChange("Extra material buffer", function()
          opts.extraMatBufferPct = bufferOn and 0 or 5
          resetStyleToCheapest(opts)
        end)
      end
    )

    -- 4. Allow green recipes
    addCheck(
      0,
      allowGreen,
      "Allow green recipes",
      allowGreen and "Cheaper, more crafts" or "Avoid green",
      C.textMute,
      "Allow green recipes",
      "Lets cheaper routes craft lower-chance green recipes to save gold. Leave unchecked to stick to faster orange & yellow skill-ups.",
      function()
        guardedChange("Allow green recipes", function()
          opts.greenTolerance = allowGreen and "none" or "full"
          resetStyleToCheapest(opts)
        end)
      end
    )

    sy = sy + 8
    local contBtn = acquireButton()
    contBtn:SetHeight(25)
    contBtn.label:SetText("Continue")
    contBtn:SetVariant("primary")
    contBtn:FitWidth(94, 24)
    contBtn:SetPoint("TOPRIGHT", sec, "TOPRIGHT", -14, -sy)
    contBtn._onClick = H.stage5Continue

    sy = sy + 37
    sec:SetSize(w, sy)
    y = y + sy + 10
  else
    drawFolded("Preferences", formatPreferencesSummary(opts), "Change", 5)
  end

  -- STAGE 6: Style (Guarded 1..4 Gold-Sorted Style Comparison Table)
  if st < 6 then
    drawWait("Style")
  else
    local t = result and result.totals or {}
    local styleOpts = (result and result.routeBounds and result.routeBounds.styleOptions and #result.routeBounds.styleOptions > 0)
      and result.routeBounds.styleOptions
      or FALLBACK_STYLE_ROWS
    local activeStyle = detectActiveStyle(opts, styleOpts)
    local cheapOpt = styleOpts[1]
    for i = 1, #styleOpts do
      if styleOpts[i].id == "cheapest" then
        cheapOpt = styleOpts[i]
        break
      end
    end

    local sec = acquireBoxFrame()
    sec:SetPoint("TOPLEFT", 0, -y)
    stylePanel(sec, C.bgSection, C.borderBronze)

    local sy = 12
    local title = acquireText(13)
    title:SetTextColor(C.textGold[1], C.textGold[2], C.textGold[3])
    title:SetPoint("TOPLEFT", sec, "TOPLEFT", 14, -sy)
    title:SetText("Style")
    sy = sy + 24

    local tblW = w - 28
    local tblH = 22 + #styleOpts * 28
    local tbl = acquireBoxFrame(2)
    tbl:SetSize(tblW, tblH)
    tbl:SetPoint("TOPLEFT", sec, "TOPLEFT", 14, -sy)
    stylePanel(tbl, C.bgWell, C.borderSubtle)

    local hdr = acquireBoxFrame(3)
    hdr:SetSize(tblW - 2, 22)
    hdr:SetPoint("TOPLEFT", tbl, "TOPLEFT", 1, -1)
    stylePanel(hdr, C.bgHdr, C.transparent)

    local hDefs = {
      { text = "Style",   align = "LEFT",  x = 10,   w = 120 },
      { text = "Recipes", align = "RIGHT", x = -196, w = 48 },
      { text = "Crafts",  align = "RIGHT", x = -144, w = 48 },
      { text = "Time",    align = "RIGHT", x = -88,  w = 52 },
      { text = "Cost",    align = "RIGHT", x = -10,  w = 76 },
    }
    for i = 1, #hDefs do
      local hd = hDefs[i]
      local fs = acquireText(10)
      fs:SetTextColor(C.textMute[1], C.textMute[2], C.textMute[3])
      fs:SetJustifyH(hd.align)
      fs:SetWidth(hd.w)
      if hd.align == "LEFT" then
        fs:SetPoint("LEFT", hdr, "LEFT", hd.x, 0)
      else
        fs:SetPoint("RIGHT", hdr, "RIGHT", hd.x, 0)
      end
      fs:SetText(hd.text)
    end

    for i = 1, #styleOpts do
      local sd = styleOpts[i]
      local isSel = (activeStyle == sd.id)
      local sr = acquireStyleRow()
      sr:SetWidth(tblW - 2)
      sr:SetPoint("TOPLEFT", tbl, "TOPLEFT", 1, -(22 + (i - 1) * 28))
      sr._selected = isSel
      sr._baseBg = isSel and C.bgActive or ((i % 2 == 1) and C.bgStyleStripe or C.bgWell)
      stylePanel(sr, sr._baseBg, C.transparent)
      sr._tipTitle = sd.label
      sr._tipBody = describeStyleDelta(sd, cheapOpt)

      if isSel then
        sr.accent:Show()
        sr.radioDot:Show()
        stylePanel(sr.radio, C.bgInput, C.borderGold)
        sr.nameFs:SetTextColor(C.textGold[1], C.textGold[2], C.textGold[3])
      else
        sr.accent:Hide()
        sr.radioDot:Hide()
        stylePanel(sr.radio, C.bgInput, C.borderInput)
        sr.nameFs:SetTextColor(C.textMain[1], C.textMain[2], C.textMain[3])
      end
      sr.nameFs:SetText(sd.label)

      local recCnt = isSel and (result and #result.steps or sd.recipeCount) or (sd.recipeCount or 0)
      local crCnt = isSel and (t.totalCrafts or sd.totalCrafts) or (sd.totalCrafts or 0)
      local timeMs = isSel and (t.estimatedCraftTimeMs or sd.craftTimeMs) or (sd.craftTimeMs or 0)
      local netC
      if isSel then
        if opts.useBags and t.outOfPocketNet ~= nil then
          netC = t.outOfPocketNet
        else
          netC = (t.netCost ~= nil) and t.netCost or (sd.netCost or 0)
        end
      else
        netC = sd.netCost or 0
      end

      sr.recFs:SetText(tostring(recCnt))
      sr.recFs:SetTextColor(C.textSub[1], C.textSub[2], C.textSub[3])
      sr.crFs:SetText(tostring(crCnt))
      sr.crFs:SetTextColor(C.textSub[1], C.textSub[2], C.textSub[3])
      sr.timeFs:SetText(fmtShortDur(timeMs))
      sr.timeFs:SetTextColor(C.textSub[1], C.textSub[2], C.textSub[3])
      sr.costFs:SetText(fmtCoins(netC, netC < 0 and C.optCreditTrue or C.optCreditFalse))

      sr._arg1 = sd
      sr._arg2 = profSlug
      sr._onSelect = H.selectStyle
    end

    sy = sy + tblH + 12

    local viewAltBtn = acquireButton()
    viewAltBtn:SetHeight(26)
    viewAltBtn.label:SetText("See Plan")
    viewAltBtn:SetVariant("primary")
    viewAltBtn:FitWidth(104, 24)
    viewAltBtn:SetPoint("TOPRIGHT", sec, "TOPRIGHT", -14, -sy)
    viewAltBtn._onClick = H.goRoute

    sy = sy + 38
    sec:SetSize(w, sy)
    y = y + sy + 10
  end

  return y, false
end

----------------------------------------------------------------------
-- TAB 2: ROUTE & ALTERNATIVES (Flattened — NO Style Bar, NO Outer Card!)
----------------------------------------------------------------------
local function renderRouteTab(result)
  local opts = result.options
  local w = WELL_CONTENT_W
  local y = 2
  local profSlug = opts.profession or "tailoring"
  local faction = opts.faction or (ns.PlayerSync and ns.PlayerSync.GetPlayerFaction()) or "alliance"
  local liveSkill, liveMaxSkill = nil, nil
  if ns.PlayerSync then
    liveSkill, liveMaxSkill = ns.PlayerSync.GetProfessionSkill(profSlug)
  end

  -- Top row: Training Plan + human subtext explaining the swap button
  local hdrTxt = acquireText(13)
  hdrTxt:SetTextColor(C.textGold[1], C.textGold[2], C.textGold[3])
  hdrTxt:SetPoint("TOPLEFT", 2, -y)
  hdrTxt:SetText("Training Plan")

  local pinnedSegs = ns.GetPinnedSegments and ns.GetPinnedSegments(profSlug) or {}
  if #pinnedSegs > 0 then
    local rstBtn = acquireButton()
    rstBtn:SetHeight(20)
    rstBtn.label:SetText("Reset swaps")
    rstBtn:SetVariant("secondary")
    rstBtn:FitWidth(84, 16)
    rstBtn:SetPoint("TOPRIGHT", widgets.scrollChild, "TOPLEFT", w, -y + 2)
    rstBtn._tipTitle = "Reset Swaps"
    rstBtn._tipBody = "Restore all manually swapped steps back to the default plan."
    rstBtn._arg1 = profSlug
    rstBtn._onClick = H.resetSwaps
  end

  local subHint = acquireText(10.5)
  subHint:SetTextColor(C.textMute[1], C.textMute[2], C.textMute[3])
  subHint:SetPoint("TOPLEFT", 2, -(y + 19))
  subHint:SetWidth(w - 4)
  subHint:SetWordWrap(true)
  subHint:SetText("Use the swap button on any step if you'd rather craft a different recipe.")
  y = y + 38

  local timeline = buildUnifiedTimeline(result, liveSkill, liveMaxSkill)
  -- Strictly ONE highlighted element per view: open alt drawer if open, else the single current actionable row.
  local firstActionKey = nil
  for ti = 1, #timeline do
    if not timeline[ti].done then
      firstActionKey = timeline[ti].key
      break
    end
  end
  local activeHighlightKey = state.openAltKey or firstActionKey
  local includeDe = opts.includeDisenchant == true
  local includeVend = opts.includeVendorSellBack ~= false

  for i = 1, #timeline do
    local item = timeline[i]

    if item.kind == "trainer" then
      local act = item.action
      local tr = item.trainer
      local isHighlighted = (activeHighlightKey == item.key)
      local statTxt, statCol = trainStatus(tr.unlockSkill or act.atSkill, liveSkill or opts.fromSkill, item.done)

      local slat = acquireBoxFrame()
      slat:SetSize(w, 48)
      slat:SetPoint("TOPLEFT", 0, -y)
      if isHighlighted then
        stylePanel(slat, C.bgTrainer, C.borderTrainerHi)
      else
        stylePanel(slat, C.bgSlat, C.borderSubtle)
      end

      local ic = acquireIconBox()
      ic:SetSize(28, 28)
      ic:SetPoint("LEFT", slat, "LEFT", 9, 0)
      stylePanel(ic, C.bgWell, isHighlighted and C.borderGold or C.borderBronze)
      ic.tex:SetTexture("Interface\\Icons\\INV_Misc_Book_09")
      ic._arg1 = act
      ic._arg2 = tr
      setIconHandlers(ic, H.enterTrainerIcon, nil)

      local mapBtn = acquireButton()
      mapBtn:SetHeight(21)
      mapBtn:SetIcon("Interface\\Icons\\INV_Misc_Map_01", 0.95, 0.82, 0.42)
      mapBtn.label:SetText("Show on Map")
      mapBtn:SetVariant("secondary")
      local mw = mapBtn:FitWidth(86, 16)
      mapBtn:SetPoint("RIGHT", slat, "RIGHT", -9, 0)
      mapBtn._tipTitle = tr.name
      mapBtn._tipBody = (act.plan and act.plan.routeText) or ((tr.zone or "") .. (tr.coords and (" (" .. tr.coords .. ")") or ""))
      mapBtn._arg1 = tr
      mapBtn._arg2 = faction
      mapBtn._onClick = H.pinTrainer

      local textW = w - 52 - mw - 14
      local l1 = acquireText(12)
      l1:SetPoint("TOPLEFT", slat, "TOPLEFT", 46, -9)
      l1:SetWidth(textW)
      l1:SetWordWrap(false)
      local titleHex = isHighlighted and "|cfff3c83a" or (item.done and "|cff9e988e" or "|cffebe3d3")
      local sHex = string.format("|cff%02x%02x%02x", math.floor(statCol[1] * 255), math.floor(statCol[2] * 255), math.floor(statCol[3] * 255))
      l1:SetText(string.format("%sTrain %s %s|r %s· %s|r", titleHex, act.tierLabel, act.profName, sHex, statTxt))

      local l2 = acquireText(10.5)
      l2:SetPoint("TOPLEFT", slat, "TOPLEFT", 46, -26)
      l2:SetWidth(textW)
      l2:SetWordWrap(false)
      l2:SetTextColor(C.textMute[1], C.textMute[2], C.textMute[3])
      local cStr = (tr.coords and tr.coords ~= "") and (" (" .. tr.coords .. ")") or ""
      l2:SetText(string.format("%s · %s%s", tr.name or "Trainer", tr.zone or "", cStr))

      y = y + 54

    elseif item.kind == "learn" then
      local st = item.step
      local tr = item.trainer
      local isHighlighted = (activeHighlightKey == item.key)
      local statTxt, statCol
      if item.isBuy then
        statTxt = (st.sourceType == "vendor_pattern") and "Vendor pattern" or "Buy on AH"
        statCol = C.textBuyTag
      else
        statTxt, statCol = trainStatus(st.recipeMinSkill or st.fromSkill, liveSkill or opts.fromSkill, item.done)
      end

      local slat = acquireBoxFrame()
      slat:SetSize(w, 42)
      slat:SetPoint("TOPLEFT", 0, -y)
      if isHighlighted then
        stylePanel(slat, C.bgTrainer, C.borderTrainerHi)
      else
        stylePanel(slat, C.bgSlat, C.borderSubtle)
      end

      local ic = acquireIconBox()
      ic:SetSize(24, 24)
      ic:SetPoint("LEFT", slat, "LEFT", 10, 0)
      stylePanel(ic, C.bgWell, isHighlighted and C.borderGold or C.borderBronze)
      ic.tex:SetTexture("Interface\\Icons\\INV_Misc_Note_01")

      local rightSpace = 10
      if tr and tr.coords and tr.coords ~= "" then
        local mapBtn = acquireButton()
        mapBtn:SetHeight(20)
        mapBtn:SetIcon("Interface\\Icons\\INV_Misc_Map_01", 0.95, 0.82, 0.42)
        mapBtn.label:SetText("Show on Map")
        mapBtn:SetVariant("secondary")
        local mw = mapBtn:FitWidth(86, 16)
        mapBtn:SetPoint("RIGHT", slat, "RIGHT", -9, 0)
        mapBtn._tipTitle = tr.name
        mapBtn._tipBody = (tr.zone or "") .. " (" .. tr.coords .. ")"
        mapBtn._arg1 = tr
        mapBtn._arg2 = faction
        mapBtn._onClick = H.pinTrainer
        rightSpace = mw + 16
      end

      local textW = w - 46 - rightSpace
      local l1 = acquireText(11.5)
      l1:SetPoint("TOPLEFT", slat, "TOPLEFT", 42, -7)
      l1:SetWidth(textW)
      l1:SetWordWrap(false)
      local titleHex = isHighlighted and "|cfff3c83a" or "|cffdfd7c8"
      local sHex = string.format("|cff%02x%02x%02x", math.floor(statCol[1] * 255), math.floor(statCol[2] * 255), math.floor(statCol[3] * 255))
      l1:SetText(string.format("%s%s %s|r %s· %s|r", titleHex, item.isBuy and "Buy" or "Learn", st.recipeName, sHex, statTxt))

      local l2 = acquireText(10)
      l2:SetPoint("TOPLEFT", slat, "TOPLEFT", 42, -23)
      l2:SetWidth(textW)
      l2:SetWordWrap(false)
      l2:SetTextColor(C.textMute[1], C.textMute[2], C.textMute[3])
      if tr then
        l2:SetText(string.format("%s · %s%s", tr.name, tr.zone or "", tr.coords and (" (" .. tr.coords .. ")") or ""))
      else
        local patNote = (st.sourceType == "vendor_pattern") and "Vendor pattern" or "Auction House pattern"
        for ni = 1, #(st.notes or {}) do
          local n = st.notes[ni]
          if n:find("pattern", 1, true) then patNote = n; break end
        end
        l2:SetText(patNote)
      end

      y = y + 48

    elseif item.kind == "craft" then
      local st = item.step
      local qual = getRecipeQuality(profSlug, st.recipeId)
      local alts = st.alternatives
      local hasAlts = (type(alts) == "table" and #alts >= 1)
      local altOpen = hasAlts and (state.openAltKey == item.key)
      local isHighlighted = (activeHighlightKey == item.key)

      local surplus = st.surplusUnits or 0
      local vendorUnit = st.resultSellPrice or 0
      local deInfo = st.disenchant
      local deUnit = (deInfo and surplus > 0) and math.floor((deInfo.riskAdjustedTotal or 0) / surplus + 0.5) or 0
      local isMarginal = (deInfo and deInfo.isMarginal == true and includeDe and includeVend and st.resultItemId ~= nil)

      local slatH = 48
      if isMarginal then
        slatH = slatH + 30
      end
      if altOpen then
        slatH = slatH + 14 + #alts * 42
      end

      local slat = acquireBoxFrame()
      slat:SetSize(w, slatH)
      slat:SetPoint("TOPLEFT", 0, -y)
      stylePanel(slat, isHighlighted and C.bgActive or C.bgSlat, isHighlighted and C.borderActiveSlat or C.borderSubtle)

      -- Left icon
      local ic = acquireIconBox()
      ic:SetSize(28, 28)
      ic:SetPoint("TOPLEFT", slat, "TOPLEFT", 9, -10)
      stylePanel(ic, C.bgWell, (qual == 2) and C.borderGreen or C.borderBronze)
      ic.tex:SetTexture(getRecipeIcon(profSlug, st.recipeId, st.resultItemId))
      ic._arg1 = st
      setIconHandlers(ic, H.enterCraftIcon, H.selectRecipe)

      -- Right: Net Cost + Swap Button
      local costFs = acquireText(11.5)
      costFs:SetJustifyH("RIGHT")
      costFs:SetWidth(72)
      costFs:SetWordWrap(false)
      costFs:SetPoint("TOPRIGHT", slat, "TOPRIGHT", -10, -16)
      if st.resaleSource == "intermediate" and (st.netCost or 0) == 0 then
        costFs:SetText("|cff3ee03eFree|r")
      else
        local nc = st.netCost or 0
        costFs:SetText(fmtCoins(nc, nc < 0 and C.optCreditTrue or C.optCreditFalse))
      end

      local rightUsed = 86
      if hasAlts then
        local swBtn = acquireButton()
        swBtn:SetHeight(21)
        swBtn:SetIcon("Interface\\Buttons\\UI-RefreshButton", 0.95, 0.79, 0.36)
        swBtn.label:SetText(tostring(#alts))
        swBtn:SetVariant(altOpen and "active" or "secondary")
        local swW = swBtn:FitWidth(42, 12)
        swBtn:SetPoint("TOPRIGHT", slat, "TOPRIGHT", -86, -13)
        swBtn._tipTitle = string.format("Alternatives (%d-%d)", st.fromSkill, st.toSkill)
        swBtn._tipBody = string.format("Compare %d alternative %s for this bracket.", #alts, #alts == 1 and "recipe" or "recipes")
        swBtn._arg1 = item.key
        swBtn._onClick = H.toggleAlt
        rightUsed = 92 + swW
      end

      local textW = w - 46 - rightUsed
      local l1 = acquireText(12)
      l1:SetPoint("TOPLEFT", slat, "TOPLEFT", 46, -9)
      l1:SetWidth(textW)
      l1:SetWordWrap(false)
      l1:SetText(string.format("%s%d. %s|r", qualityHex(qual), item.num, st.recipeName))

      -- Subtitle + per-item recovery cue (clamped so rcvBtn never overlaps swBtn/costFs)
      local baseSub = string.format("%d-%d · %dx · %s", st.fromSkill, st.toSkill, st.crafts or 1, fmtShortDur(st.craftTimeMs))
      local canFlipRec = (not isMarginal) and includeDe and includeVend and (vendorUnit > 0) and (deUnit > 0) and st.resultItemId ~= nil

      local l2 = acquireText(10.5)
      l2:SetPoint("TOPLEFT", slat, "TOPLEFT", 46, -26)
      l2:SetTextColor(C.textMute[1], C.textMute[2], C.textMute[3])
      l2:SetWordWrap(false)

      if canFlipRec then
        local rcvBtn = acquireButton()
        rcvBtn:SetHeight(16)
        local isDeMode = (st.resaleSource == "de")
        local rcvLabel = isDeMode and ("DE " .. fmtPlain(deUnit)) or ("Vendor " .. fmtPlain(vendorUnit))
        rcvBtn.label:SetText(rcvLabel)
        setFontSize(rcvBtn.label, 10.5)
        rcvBtn._linkColor = isDeMode and C.textViolet or C.textGoldVend
        rcvBtn:SetVariant("link")
        local rcvW = rcvBtn:FitWidth(46, 6)

        local l2Text = baseSub .. " ·"
        local maxL2W = math.max(60, textW - rcvW - 6)
        l2:SetText(l2Text)
        local rawL2W = (l2.GetUnboundedStringWidth and l2:GetUnboundedStringWidth())
          or (l2.GetStringWidth and l2:GetStringWidth())
          or (#l2Text * 5.8)
        local l2W = math.min(maxL2W, math.ceil(rawL2W) + 2)
        l2:SetWidth(l2W)

        rcvBtn:SetPoint("LEFT", l2, "RIGHT", 3, 0)
        rcvBtn._tipTitle = "Crafted Item Value (" .. st.recipeName .. ")"
        rcvBtn._tipBody = string.format("Disenchant: %s ea · Vendor: %s ea\nClick to switch between Disenchant and Vendor for this item.", fmtPlain(deUnit), fmtPlain(vendorUnit))
        rcvBtn._arg1 = st.resultItemId
        rcvBtn._arg2 = isDeMode and "vendor" or "de"
        rcvBtn._arg3 = st.recipeName
        rcvBtn._onClick = H.setDisp
      else
        local suffix = ""
        if not isMarginal then
          if st.resaleSource == "de" and deUnit > 0 then
            suffix = " · |cffc59bffDE " .. fmtPlain(deUnit) .. "|r"
          elseif st.resaleSource == "vendor" and vendorUnit > 0 then
            suffix = " · Vendor " .. fmtPlain(vendorUnit)
          elseif st.resaleSource == "ah" and (st.resaleCredit or 0) > 0 then
            suffix = " · AH " .. fmtPlain(st.resaleCredit)
          elseif st.resaleSource == "intermediate" then
            suffix = " · Reused"
          end
        end
        l2:SetWidth(textW)
        l2:SetText(baseSub .. suffix)
      end

      local innerY = 48

      -- Marginal close-call inline picker (Vendor vs Disenchant) — anchored right-to-left with zero overlap!
      if isMarginal then
        local mDiv = acquireDivider()
        mDiv:SetPoint("TOPLEFT", slat, "TOPLEFT", 10, -innerY)
        mDiv:SetWidth(w - 20)
        mDiv:SetColorTexture(0.51, 0.45, 0.36, 0.25)

        local dePick = acquireButton()
        dePick:SetHeight(20)
        dePick.label:SetText("DE · " .. fmtPlain(deUnit))
        dePick:SetVariant((st.resaleSource == "de") and "active" or "secondary")
        local deW = dePick:FitWidth(72, 14)
        dePick:SetPoint("TOPRIGHT", slat, "TOPRIGHT", -10, -(innerY + 5))
        dePick._arg1 = st.resultItemId
        dePick._arg2 = "de"
        dePick._arg3 = st.recipeName
        dePick._onClick = H.setDisp

        local vendPick = acquireButton()
        vendPick:SetHeight(20)
        vendPick.label:SetText("Vendor · " .. fmtPlain(vendorUnit))
        vendPick:SetVariant((st.resaleSource ~= "de") and "active" or "secondary")
        local vW = vendPick:FitWidth(78, 14)
        vendPick:SetPoint("RIGHT", dePick, "LEFT", -6, 0)
        vendPick._arg1 = st.resultItemId
        vendPick._arg2 = "vendor"
        vendPick._arg3 = st.recipeName
        vendPick._onClick = H.setDisp

        local mLblW = math.max(60, w - 20 - deW - vW - 14)
        local mLbl = acquireText(10.5)
        mLbl:SetTextColor(C.textMarginal[1], C.textMarginal[2], C.textMarginal[3])
        mLbl:SetPoint("TOPLEFT", slat, "TOPLEFT", 10, -(innerY + 8))
        mLbl:SetPoint("RIGHT", vendPick, "LEFT", -8, 0)
        mLbl:SetWidth(mLblW)
        mLbl:SetWordWrap(false)
        mLbl:SetText("Close call — pick:")

        innerY = innerY + 30
      end

      -- Unfolded Alternatives Trench (Calm muted tradeoff text ONLY — ZERO rainbow delta pills!)
      if altOpen then
        local trenchH = 8 + #alts * 42
        local trench = acquireBoxFrame(2)
        trench:SetSize(w - 16, trenchH)
        trench:SetPoint("TOPLEFT", slat, "TOPLEFT", 8, -(innerY + 2))
        stylePanel(trench, C.bgTrench, C.borderTrench)

        for aIdx = 1, #alts do
          local alt = alts[aIdx]
          local aRow = acquireBoxFrame(3)
          aRow:SetSize(w - 28, 38)
          aRow:SetPoint("TOPLEFT", trench, "TOPLEFT", 6, -(4 + (aIdx - 1) * 42))
          stylePanel(aRow, C.bgAltRow, C.transparent)

          local aQual = getRecipeQuality(profSlug, alt.recipeId)
          local aIc = acquireIconBox()
          aIc:SetSize(24, 24)
          aIc:SetPoint("LEFT", aRow, "LEFT", 6, 0)
          stylePanel(aIc, C.bgWell, (aQual == 2) and C.borderGreen or C.borderBronze)
          aIc.tex:SetTexture(getRecipeIcon(profSlug, alt.recipeId, nil))
          aIc._arg1 = alt
          setIconHandlers(aIc, H.enterAltIcon, nil)

          local useBtn = acquireButton()
          useBtn:SetHeight(20)
          useBtn.label:SetText("Use")
          useBtn:SetVariant("primary")
          useBtn:SetWidth(46)
          useBtn:SetPoint("RIGHT", aRow, "RIGHT", -6, 0)
          useBtn._tipTitle = "Swap to " .. alt.recipeName
          useBtn._tipBody = string.format("Pin %s for skill %d-%d.", alt.recipeName, alt.fromSkill, alt.toSkill)
          useBtn._arg1 = alt
          useBtn._onClick = H.pinAlt

          local aTextW = w - 28 - 94
          local aL1 = acquireText(11.5)
          aL1:SetPoint("TOPLEFT", aRow, "TOPLEFT", 38, -5)
          aL1:SetWidth(aTextW)
          aL1:SetWordWrap(false)
          aL1:SetText(qualityHex(aQual) .. alt.recipeName .. "|r")

          local aL2 = acquireText(10)
          aL2:SetPoint("TOPLEFT", aRow, "TOPLEFT", 38, -21)
          aL2:SetWidth(aTextW)
          aL2:SetWordWrap(false)
          aL2:SetTextColor(C.textMute[1], C.textMute[2], C.textMute[3])
          aL2:SetText(describeAlternative(st, alt, profSlug))
        end
      end

      y = y + slatH + 6
    end
  end

  -- Pinned Footer
  local t = result.totals or {}
  local displayNet = opts.useBags and (t.outOfPocketNet or t.netCost or 0) or (t.netCost or 0)
  widgets.footerLeft:SetText(string.format(
    "|cffebe3d3Net:|r %s  |cff9e988e· %d crafts · %s|r",
    fmtCoins(displayNet, displayNet < 0 and C.optCreditTrue or C.optCreditFalse),
    t.totalCrafts or 0,
    fmtShortDur(t.estimatedCraftTimeMs or 0)
  ))
  widgets.footerBtn.label:SetText("Go to Shopping")
  widgets.footerBtn:SetVariant("primary")
  widgets.footerBtn:FitWidth(122, 24)
  widgets.footerBtn._onClick = H.goShopping

  return y, true
end

----------------------------------------------------------------------
-- TAB 3: SHOPPING (Auction House vs Vendor & Trainer Split)
----------------------------------------------------------------------
local function renderShoppingTab(result)
  local opts = result.options
  local savedOpts = getOpts() or {}
  local w = WELL_CONTENT_W
  local y = 2
  local profSlug = opts.profession or "tailoring"
  local faction = opts.faction or (ns.PlayerSync and ns.PlayerSync.GetPlayerFaction()) or "alliance"
  local liveSkill, liveMaxSkill = nil, nil
  if ns.PlayerSync then
    liveSkill, liveMaxSkill = ns.PlayerSync.GetProfessionSkill(profSlug)
  end
  local atAH = ns.PriceSource and ns.PriceSource.IsAuctionHouseOpen and ns.PriceSource.IsAuctionHouseOpen() or false
  local liveOwnedMap = ns.PlayerSync and ns.PlayerSync.GetOwnedCounts and ns.PlayerSync.GetOwnedCounts(opts.useAlts == true) or nil

  -- Top Row: Shopping List + Lock badge + Buy All Now / Buy Underway toggle
  local title = acquireText(13)
  title:SetTextColor(C.textGold[1], C.textGold[2], C.textGold[3])
  title:SetPoint("TOPLEFT", 2, -y)
  title:SetText("Shopping List")

  local curBudget = tonumber(savedOpts.cashflowBudget) or 0
  local isUnderway = (curBudget ~= 0)

  local underBtn = acquireButton()
  underBtn:SetHeight(21)
  underBtn.label:SetText("Buy Underway")
  underBtn:SetVariant(isUnderway and "active" or "secondary")
  underBtn:FitWidth(86, 16)
  underBtn:SetPoint("TOPRIGHT", widgets.scrollChild, "TOPLEFT", w, -y + 2)
  underBtn._tipTitle = "Buy Underway (Bag-Safe Phases)"
  underBtn._tipBody = "Split your shopping list into trainer-cap & bag-safe batches."
  underBtn._onClick = H.buyUnderway

  local allBtn = acquireButton()
  allBtn:SetHeight(21)
  allBtn.label:SetText("Buy All Now")
  allBtn:SetVariant((not isUnderway) and "active" or "secondary")
  allBtn:FitWidth(80, 16)
  allBtn:SetPoint("RIGHT", underBtn, "LEFT", -5, 0)
  allBtn._tipTitle = "Buy All Now"
  allBtn._tipBody = "Single combined shopping list for the entire route."
  allBtn._onClick = H.buyAllNow

  local isLocked = ns.IsRouteLocked and ns.IsRouteLocked(profSlug) or false
  local lockBtn = acquireButton()
  lockBtn:SetHeight(21)
  lockBtn.label:SetText(isLocked and "Locked" or "Lock")
  lockBtn:SetVariant(isLocked and "active" or "secondary")
  lockBtn:FitWidth(46, 14)
  lockBtn:SetPoint("RIGHT", allBtn, "LEFT", -5, 0)
  lockBtn._tipTitle = isLocked and "Route Locked" or "Lock Route"
  lockBtn._tipBody = isLocked
    and "Your recipe steps & shopping list are frozen to protect bought mats. Click to unlock."
    or "Freeze your route before buying materials so scans or tweaks never change your list."
  lockBtn._arg1 = isLocked
  lockBtn._onClick = H.toggleLock

  y = y + 28

  -- Phase pills when Buy Underway produced > 1 phase
  local plan = result.phasePlan
  local _, activePhaseIdx = nil, 1
  if ns.GetActivePhase then
    _, activePhaseIdx = ns.GetActivePhase(result)
  end
  if plan and plan.phases and #plan.phases > 1 then
    local px = 0
    for pi = 1, #plan.phases do
      local ph = plan.phases[pi]
      local pBtn = acquireButton()
      pBtn:SetHeight(20)
      pBtn.label:SetText(string.format("P%d: %d-%d", pi, ph.fromSkill, ph.toSkill))
      pBtn:SetVariant(pi == activePhaseIdx and "active" or "secondary")
      local pw = pBtn:FitWidth(62, 12)
      if px + pw > w then
        px = 0
        y = y + 24
      end
      pBtn:SetPoint("TOPLEFT", px, -y)
      pBtn._tipTitle = "Phase " .. tostring(pi)
      pBtn._tipBody = string.format("Skills %d-%d · Spend ~%s · Sell back ~%s", ph.fromSkill, ph.toSkill, fmtPlain(ph.spendCopper), fmtPlain(ph.sellBackCopper))
      pBtn._arg1 = pi
      pBtn._onClick = H.selectPhase
      px = px + pw + 4
    end
    y = y + 26
  end

  local activeAhList, activeVendorList = result.ahShoppingList or {}, result.vendorShoppingList or {}
  if ns.GetActiveShoppingLists then
    activeAhList, activeVendorList = ns.GetActiveShoppingLists(result)
  end

  local function buildEffList(list)
    local rows = {}
    local remCost = 0
    for i = 1, #list do
      local it = list[i]
      local eff = ns.GetEffectiveShoppingItem and ns.GetEffectiveShoppingItem(it, liveOwnedMap) or {
        itemId = it.itemId, name = it.name, source = it.source, unitPrice = it.unitPrice or 0,
        isPattern = it.isPattern, owned = it.owned or 0, inMail = 0, extraQty = 0,
        needed = it.quantity or 0, have = opts.useBags and (it.owned or 0) or 0,
        remaining = opts.useBags and (it.toBuy or 0) or (it.quantity or 0),
        isManual = false, isDone = opts.useBags and ((it.toBuy or 0) <= 0) or false,
        remainingCost = opts.useBags and (it.remainingCost or 0) or (it.totalCost or 0),
      }
      if not eff.isDone then
        remCost = remCost + (eff.remainingCost or 0)
      end
      rows[#rows + 1] = { item = it, eff = eff }
    end
    return rows, remCost
  end

  local ahEntries, ahNeedCopper = buildEffList(activeAhList)
  local vendEntries, vendNeedCopper = buildEffList(activeVendorList)

  -- Shared shopping item row renderer
  local function renderShopRows(sec, syStart, entries, isAH)
    local sy = syStart
    if #entries == 0 then
      local empty = acquireText(11)
      empty:SetTextColor(C.textMute[1], C.textMute[2], C.textMute[3])
      empty:SetPoint("TOPLEFT", sec, "TOPLEFT", 12, -sy)
      empty:SetText(isAH and "No Auction House items needed for this route." or "No vendor trade supplies needed.")
      return sy + 22
    end

    local listH = #entries * 30
    local listBox = acquireBoxFrame(2)
    listBox:SetSize(w - 24, listH)
    listBox:SetPoint("TOPLEFT", sec, "TOPLEFT", 12, -sy)
    stylePanel(listBox, C.bgWell, C.borderDim)

    for idx = 1, #entries do
      local entry = entries[idx]
      local it = entry.item
      local eff = entry.eff
      local row = acquireClickableRow()
      row:SetSize(w - 26, 30)
      row:SetPoint("TOPLEFT", listBox, "TOPLEFT", 1, -(idx - 1) * 30)
      row._baseBg = (idx % 2 == 1) and C.bgRowStripe or C.bgWell
      row._baseBd = C.transparent
      row._hoverBg = C.bgHover
      row._hoverBd = C.transparent
      stylePanel(row, row._baseBg, row._baseBd)

      local ic = acquireIconBox()
      ic:SetSize(20, 20)
      ic:SetPoint("LEFT", row, "LEFT", 7, 0)
      stylePanel(ic, C.bgWell, (eff.isDone or it.isPattern) and C.borderGreen or C.borderBronze)
      ic.tex:SetTexture(getItemIconSafe(it.itemId, "Interface\\Icons\\INV_Misc_Coin_02"))

      local rightActionW = 64
      if eff.isDone then
        local stFs = acquireText(10.5)
        stFs:SetJustifyH("RIGHT")
        stFs:SetWidth(58)
        stFs:SetPoint("RIGHT", row, "RIGHT", -8, 0)
        stFs:SetTextColor(C.textGreen[1], C.textGreen[2], C.textGreen[3])
        if eff.isManual then
          stFs:SetText("Bought")
        elseif eff.inMail > 0 and eff.owned < eff.needed then
          stFs:SetText("In mail")
        else
          stFs:SetText("In bags")
        end
      else
        local bBtn = acquireButton()
        bBtn:SetHeight(19)
        bBtn.label:SetText("Bought")
        bBtn:SetVariant("secondary")
        bBtn:SetWidth(56)
        bBtn:SetPoint("RIGHT", row, "RIGHT", -6, 0)
        bBtn._tipTitle = "Mark as Bought"
        bBtn._tipBody = "Sign off this item manually (also auto-locks your route)."
        bBtn._arg1 = it.itemId
        bBtn._onClick = H.toggleManualCheck
      end

      local qtyFs = acquireText(10.5)
      qtyFs:SetJustifyH("RIGHT")
      qtyFs:SetWidth(114)
      qtyFs:SetWordWrap(false)
      qtyFs:SetPoint("RIGHT", row, "RIGHT", -(rightActionW + 6), 0)
      if eff.isDone then
        qtyFs:SetTextColor(C.textGreen[1], C.textGreen[2], C.textGreen[3])
        qtyFs:SetText(string.format("%d/%d", eff.needed, eff.needed))
      else
        qtyFs:SetTextColor(C.textSub[1], C.textSub[2], C.textSub[3])
        qtyFs:SetText(string.format("%d/%d · %s", eff.have, eff.needed, fmtPlain(eff.remainingCost)))
      end

      local nameFs = acquireText(11.5)
      nameFs:SetPoint("LEFT", ic, "RIGHT", 7, 0)
      nameFs:SetPoint("RIGHT", qtyFs, "LEFT", -6, 0)
      nameFs:SetWidth(w - 26 - 36 - rightActionW - 122)
      nameFs:SetWordWrap(false)
      if eff.isDone then
        nameFs:SetTextColor(C.textMute[1], C.textMute[2], C.textMute[3])
      elseif it.isPattern then
        nameFs:SetTextColor(C.textGreen[1], C.textGreen[2], C.textGreen[3])
      else
        nameFs:SetTextColor(C.textMain[1], C.textMain[2], C.textMain[3])
      end
      nameFs:SetText(it.name or ("Item " .. tostring(it.itemId)))

      row._arg1 = it
      row._arg2 = eff
      row._arg3 = isAH
      row._arg4 = atAH
      row._onEnter = H.enterShopRow
      row._onClick = H.clickShopRow
    end

    return sy + listH + 8
  end

  -- SECTION 1: Auction House
  local ahSec = acquireBoxFrame()
  ahSec:SetPoint("TOPLEFT", 0, -y)
  stylePanel(ahSec, C.bgSection, C.borderSubtle)

  local ahY = 10
  local ahTitle = acquireText(12)
  ahTitle:SetTextColor(C.textGold[1], C.textGold[2], C.textGold[3])
  ahTitle:SetPoint("TOPLEFT", ahSec, "TOPLEFT", 12, -ahY)
  ahTitle:SetText("Auction House")

  local ahRightX = -12
  if atAH and ahNeedCopper > 0 then
    local drawerBtn = acquireButton()
    drawerBtn:SetHeight(20)
    drawerBtn.label:SetText("Open AH Drawer")
    drawerBtn:SetVariant("primary")
    local dw = drawerBtn:FitWidth(104, 16)
    drawerBtn:SetPoint("TOPRIGHT", ahSec, "TOPRIGHT", ahRightX, -ahY + 2)
    drawerBtn._tipTitle = "Auction House Click-Buy Drawer"
    drawerBtn._tipBody = "Opens the docked Buy List right next to the Auction House for fast 2-click commodity purchases."
    drawerBtn._onClick = H.openAHDrawer
    ahRightX = ahRightX - dw - 6
  end
  if ns.HasShoppingOverrides and ns.HasShoppingOverrides() then
    local rstShop = acquireButton()
    rstShop:SetHeight(19)
    rstShop.label:SetText("Reset checks")
    rstShop:SetVariant("secondary")
    local rw = rstShop:FitWidth(78, 12)
    rstShop:SetPoint("TOPRIGHT", ahSec, "TOPRIGHT", ahRightX, -ahY + 2)
    rstShop._onClick = H.clearManualChecks
    ahRightX = ahRightX - rw - 6
  end

  local ahSub = acquireText(11)
  ahSub:SetJustifyH("RIGHT")
  ahSub:SetPoint("TOPRIGHT", ahSec, "TOPRIGHT", ahRightX, -ahY - 1)
  if ahNeedCopper <= 0 then
    ahSub:SetText("|cff3ee03eAll in bags|r")
  else
    ahSub:SetText(fmtCoins(ahNeedCopper))
  end

  ahY = ahY + 24
  ahY = renderShopRows(ahSec, ahY, ahEntries, true)
  if not atAH and ahNeedCopper > 0 then
    local ahHint = acquireText(10)
    ahHint:SetTextColor(C.textMute[1], C.textMute[2], C.textMute[3])
    ahHint:SetPoint("TOPLEFT", ahSec, "TOPLEFT", 12, -ahY)
    ahHint:SetWidth(w - 24)
    ahHint:SetText("Visit an Auctioneer to click-search rows or use the docked AH Buy Drawer.")
    ahY = ahY + 18
  end

  ahSec:SetSize(w, ahY + 4)
  y = y + ahY + 14

  -- SECTION 2: Vendor & Trainer
  local vSec = acquireBoxFrame()
  vSec:SetPoint("TOPLEFT", 0, -y)
  stylePanel(vSec, C.bgSection, C.borderSubtle)

  local vY = 10
  local vTitle = acquireText(12)
  vTitle:SetTextColor(C.textGold[1], C.textGold[2], C.textGold[3])
  vTitle:SetPoint("TOPLEFT", vSec, "TOPLEFT", 12, -vY)
  vTitle:SetText("Vendor & Trainer")

  local atMerchant = ns.AHDrawer and ns.AHDrawer.IsMerchantOpen and ns.AHDrawer.IsMerchantOpen() or false
  local vRightX = -12
  if atMerchant and vendNeedCopper > 0 then
    local buySupBtn = acquireButton()
    buySupBtn:SetHeight(20)
    buySupBtn.label:SetText("Buy Supplies")
    buySupBtn:SetVariant("primary")
    local bw = buySupBtn:FitWidth(88, 16)
    buySupBtn:SetPoint("TOPRIGHT", vSec, "TOPRIGHT", vRightX, -vY + 2)
    buySupBtn._tipTitle = "Buy Vendor Supplies"
    buySupBtn._tipBody = "Automatically purchases remaining supplies on your shopping list sold by this vendor."
    buySupBtn._onClick = H.buySupplies
    vRightX = vRightX - bw - 8
  end

  local vSub = acquireText(11)
  vSub:SetJustifyH("RIGHT")
  vSub:SetPoint("TOPRIGHT", vSec, "TOPRIGHT", vRightX, -vY - 1)
  if vendNeedCopper <= 0 then
    vSub:SetText("|cff3ee03eSupplies ready|r")
  else
    vSub:SetText(fmtCoins(vendNeedCopper))
  end
  vY = vY + 24

  if #vendEntries > 0 then
    vY = renderShopRows(vSec, vY, vendEntries, false)
  end

  -- Rank-Up Trainers sub-section
  local timeline = buildUnifiedTimeline(result, liveSkill, liveMaxSkill)
  local rankRows = {}
  local recipeChips = {}
  local seenChip = {}
  for i = 1, #timeline do
    local item = timeline[i]
    if item.kind == "trainer" then
      rankRows[#rankRows + 1] = item
    elseif item.kind == "craft" and item.step and not seenChip[item.step.recipeId] then
      seenChip[item.step.recipeId] = true
      recipeChips[#recipeChips + 1] = item.step
    end
  end

  if #rankRows > 0 then
    local rDiv = acquireDivider()
    rDiv:SetPoint("TOPLEFT", vSec, "TOPLEFT", 12, -vY)
    rDiv:SetWidth(w - 24)
    rDiv:SetColorTexture(0.26, 0.21, 0.15, 0.75)
    vY = vY + 8

    local rHdr = acquireText(10.5)
    rHdr:SetTextColor(C.textBuyTag[1], C.textBuyTag[2], C.textBuyTag[3])
    rHdr:SetPoint("TOPLEFT", vSec, "TOPLEFT", 12, -vY)
    rHdr:SetText("Rank-Up Trainers")
    vY = vY + 18

    local rBox = acquireBoxFrame(2)
    rBox:SetSize(w - 24, #rankRows * 38)
    rBox:SetPoint("TOPLEFT", vSec, "TOPLEFT", 12, -vY)
    stylePanel(rBox, C.bgWell, C.borderDim)

    for ri = 1, #rankRows do
      local rr = rankRows[ri]
      local tr = rr.trainer
      local act = rr.action
      local statTxt, statCol = trainStatus(tr.unlockSkill or act.atSkill, liveSkill or opts.fromSkill, rr.done)

      local row = acquireBoxFrame(3)
      row:SetSize(w - 26, 38)
      row:SetPoint("TOPLEFT", rBox, "TOPLEFT", 1, -(ri - 1) * 38)
      stylePanel(row, (ri % 2 == 1) and C.bgRankStripe or C.bgWell, C.transparent)

      local ic = acquireIconBox()
      ic:SetSize(22, 22)
      ic:SetPoint("LEFT", row, "LEFT", 7, 0)
      stylePanel(ic, C.bgWell, C.borderBronze)
      ic.tex:SetTexture("Interface\\Icons\\INV_Misc_Book_09")

      local mBtn = acquireButton()
      mBtn:SetHeight(20)
      mBtn:SetIcon("Interface\\Icons\\INV_Misc_Map_01", 0.95, 0.82, 0.42)
      mBtn.label:SetText("Map")
      mBtn:SetVariant("secondary")
      local mw = mBtn:FitWidth(54, 14)
      mBtn:SetPoint("RIGHT", row, "RIGHT", -6, 0)
      mBtn._tipTitle = tr.name
      mBtn._tipBody = (act.plan and act.plan.routeText) or (tr.zone or "")
      mBtn._arg1 = tr
      mBtn._arg2 = faction
      mBtn._onClick = H.pinTrainer

      local sHex = string.format("|cff%02x%02x%02x", math.floor(statCol[1] * 255), math.floor(statCol[2] * 255), math.floor(statCol[3] * 255))
      local rl1 = acquireText(11)
      rl1:SetPoint("TOPLEFT", row, "TOPLEFT", 36, -5)
      rl1:SetWidth(w - 26 - 44 - mw)
      rl1:SetWordWrap(false)
      rl1:SetText(string.format("|cffebe3d3Train %s|r %s· %s|r", act.tierLabel, sHex, statTxt))

      local rl2 = acquireText(10)
      rl2:SetPoint("TOPLEFT", row, "TOPLEFT", 36, -20)
      rl2:SetWidth(w - 26 - 44 - mw)
      rl2:SetWordWrap(false)
      rl2:SetTextColor(C.textMute[1], C.textMute[2], C.textMute[3])
      rl2:SetText(string.format("%s · %s%s", tr.name, tr.zone or "", tr.coords and (" (" .. tr.coords .. ")") or ""))
    end
    vY = vY + #rankRows * 38 + 10
  end

  -- Recipes to Learn / Buy sub-section
  if #recipeChips > 0 then
    local primaryTr = ns.Waypoints and ns.Waypoints.GetTrainerForSkill(profSlug, faction, opts.fromSkill or 1)
    local recHdr = acquireText(11)
    recHdr:SetTextColor(C.textSub[1], C.textSub[2], C.textSub[3])
    recHdr:SetPoint("TOPLEFT", vSec, "TOPLEFT", 12, -vY)
    recHdr:SetText("Recipes at |cffebe3d3" .. (primaryTr and primaryTr.name or "City Trainer") .. "|r")

    if primaryTr then
      local tpBtn = acquireButton()
      tpBtn:SetHeight(20)
      tpBtn:SetIcon("Interface\\Icons\\INV_Misc_Map_01", 0.95, 0.82, 0.42)
      tpBtn.label:SetText("Show on Map")
      tpBtn:SetVariant("secondary")
      local tpw = tpBtn:FitWidth(84, 14)
      tpBtn:SetPoint("TOPRIGHT", vSec, "TOPRIGHT", -12, -vY + 3)
      tpBtn._tipTitle = primaryTr.name
      tpBtn._tipBody = (primaryTr.zone or "") .. (primaryTr.coords and (" (" .. primaryTr.coords .. ")") or "")
      tpBtn._arg1 = primaryTr
      tpBtn._arg2 = faction
      tpBtn._onClick = H.pinTrainer
      recHdr:SetWidth(w - 32 - tpw)
      recHdr:SetWordWrap(false)
    end
    vY = vY + 24

    local cx = 12
    local maxCX = w - 12
    for ci = 1, #recipeChips do
      local st = recipeChips[ci]
      local known = ns.PlayerSync and ns.PlayerSync.IsRecipeKnown(st.recipeId, st.recipeName, profSlug) == true
      local chip = acquireButton()
      chip:SetHeight(21)
      chip:SetIcon(getRecipeIcon(profSlug, st.recipeId, st.resultItemId))
      chip.label:SetText(st.recipeName)
      chip:SetVariant(known and "active" or "secondary")
      local cw = math.min(w - 24, chip:FitWidth(72, 16))
      chip:SetWidth(cw)
      if cx + cw > maxCX and cx > 12 then
        cx = 12
        vY = vY + 25
      end
      chip:SetPoint("TOPLEFT", vSec, "TOPLEFT", cx, -vY)
      chip._tipTitle = st.recipeName
      chip._tipBody = known and "Learned (click to toggle)" or "Click to mark as learned"
      chip._arg1 = profSlug
      chip._arg2 = st
      chip._arg3 = known
      chip._onClick = H.toggleRecipeChip
      cx = cx + cw + 5
    end
    vY = vY + 28
  end

  vSec:SetSize(w, vY + 6)
  y = y + vY + 14

  -- Pinned Footer: Step 1 readiness + Start Crafting
  local step1Ready = false
  local firstCraftStep = nil
  for i = 1, #timeline do
    if timeline[i].kind == "craft" and not timeline[i].done then
      firstCraftStep = timeline[i].step
      break
    end
  end
  if firstCraftStep and ns.PlayerSync then
    local canCraft = ns.PlayerSync.GetCraftableFromBags(firstCraftStep.materials) or 0
    local needCrafts = (firstCraftStep.crafts or 1) + (firstCraftStep.extraCrafted or 0)
    step1Ready = (canCraft >= needCrafts)
  end

  local totalToBuy = ahNeedCopper + vendNeedCopper
  if step1Ready then
    widgets.footerLeft:SetText("|cff3ee03eStep 1 materials ready in bags|r")
  elseif totalToBuy > 0 then
    widgets.footerLeft:SetText("|cffc8c0b4Remaining:|r " .. fmtCoins(totalToBuy))
  else
    widgets.footerLeft:SetText("|cff3ee03eAll materials ready|r")
  end
  widgets.footerBtn.label:SetText("Start Crafting")
  widgets.footerBtn:SetVariant("primary")
  widgets.footerBtn:FitWidth(116, 24)
  widgets.footerBtn._onClick = H.goGuide

  return y, true
end

----------------------------------------------------------------------
-- TAB 4: GUIDE / CRAFT NOW (One Continuous Vertical Accordion!)
----------------------------------------------------------------------
local function renderGuideTab(result)
  local opts = result.options
  local w = WELL_CONTENT_W
  local y = 2
  local profSlug = opts.profession or "tailoring"
  local profName = getProfName(profSlug)
  local faction = opts.faction or (ns.PlayerSync and ns.PlayerSync.GetPlayerFaction()) or "alliance"
  local liveSkill, liveMaxSkill = nil, nil
  if ns.PlayerSync then
    liveSkill, liveMaxSkill = ns.PlayerSync.GetProfessionSkill(profSlug)
  end

  local timeline = buildUnifiedTimeline(result, liveSkill, liveMaxSkill)
  local activeIdx = nil
  for i = 1, #timeline do
    if not timeline[i].done then
      activeIdx = i
      break
    end
  end

  -- Route complete state
  if not activeIdx then
    local box = acquireBoxFrame()
    box:SetSize(w, 160)
    box:SetPoint("TOPLEFT", 0, -(y + 36))
    stylePanel(box, C.bgSection, C.borderGold)

    local ic = acquireIconBox()
    ic:SetSize(40, 40)
    ic:SetPoint("TOP", box, "TOP", 0, -24)
    stylePanel(ic, C.bgWell, C.borderGold)
    ic.tex:SetTexture(getProfIcon(profSlug))

    local doneTxt = acquireText(14)
    doneTxt:SetJustifyH("CENTER")
    doneTxt:SetWidth(w - 24)
    doneTxt:SetTextColor(C.textGold[1], C.textGold[2], C.textGold[3])
    doneTxt:SetPoint("TOP", ic, "BOTTOM", 0, -12)
    doneTxt:SetText(string.format("%s %d / %d Complete", profName, opts.toSkill or 300, opts.toSkill or 300))

    local restartBtn = acquireButton()
    restartBtn:SetHeight(26)
    restartBtn.label:SetText("Start Another Profession")
    restartBtn:SetVariant("primary")
    restartBtn:FitWidth(168, 24)
    restartBtn:SetPoint("TOP", doneTxt, "BOTTOM", 0, -16)
    restartBtn._onClick = H.restartProf

    return y + 210, false
  end

  local activeItem = timeline[activeIdx]
  local openKey = state.peekGuideKey or activeItem.key
  -- If peeked item no longer exists in timeline, fall back to activeItem
  local foundOpen = false
  for i = 1, #timeline do
    if timeline[i].key == openKey then foundOpen = true; break end
  end
  if not foundOpen then
    openKey = activeItem.key
    state.peekGuideKey = nil
  end

  local bagCounts = ns.PlayerSync and ns.PlayerSync.GetBagCounts and ns.PlayerSync.GetBagCounts() or {}
  local isMiniShown = ns.CraftCompanion and ns.CraftCompanion.IsMiniShown and ns.CraftCompanion.IsMiniShown() or false

  for tIdx = 1, #timeline do
    local item = timeline[tIdx]
    local isCurrent = (tIdx == activeIdx)
    local isDone = item.done
    local isOpen = (item.key == openKey)

    if tIdx > 1 and timeline[tIdx - 1].kind == "craft" then
      y = y + 3
      local sep = acquireDivider()
      sep:SetPoint("TOPLEFT", 12, -y)
      sep:SetWidth(w - 24)
      sep:SetColorTexture(0.55, 0.45, 0.30, 0.35)
      y = y + 7
    end

    if not isOpen then
      -- Folded single-line accordion row (strictly calm neutral dark — ONLY the open card highlights!)
      local row = acquireClickableRow()
      row:SetSize(w, 34)
      row:SetPoint("TOPLEFT", 0, -y)
      row._baseBg = isDone and C.bgFolded or C.bgGuideIdle
      row._baseBd = C.borderDim
      row._hoverBg = C.bgHover
      row._hoverBd = C.borderBronze
      stylePanel(row, row._baseBg, row._baseBd)

      local ic = acquireIconBox()
      ic:SetSize(20, 20)
      ic:SetPoint("LEFT", row, "LEFT", 10, 0)
      if isDone then
        ic.tex:SetVertexColor(0.55, 0.55, 0.55, 1)
      end

      local leftStr, rightStr, rightCol
      if item.kind == "trainer" then
        stylePanel(ic, C.bgWell, C.borderBronze)
        ic.tex:SetTexture("Interface\\Icons\\INV_Misc_Book_09")
        local act = item.action
        local stT = trainStatus(item.trainer.unlockSkill or act.atSkill, liveSkill or opts.fromSkill, isDone)
        leftStr = (isDone and "|cff9e988e" or "|cffdfd7c8") .. "Train " .. act.tierLabel .. " " .. act.profName .. "|r"
        rightStr = isDone and "Done" or stT
        rightCol = isDone and C.textGreen or C.textMute
      elseif item.kind == "learn" then
        stylePanel(ic, C.bgWell, C.borderBronze)
        ic.tex:SetTexture("Interface\\Icons\\INV_Misc_Note_01")
        local st = item.step
        local stT = trainStatus(st.recipeMinSkill or st.fromSkill, liveSkill or opts.fromSkill, isDone)
        leftStr = (isDone and "|cff9e988e" or "|cffdfd7c8") .. (item.isBuy and "Buy " or "Learn ") .. st.recipeName .. "|r"
        rightStr = isDone and "Done" or (item.isBuy and (st.sourceType == "vendor_pattern" and "Vendor" or "Buy on AH") or stT)
        rightCol = isDone and C.textGreen or C.textMute
      else
        local st = item.step
        local q = getRecipeQuality(profSlug, st.recipeId)
        stylePanel(ic, C.bgWell, (q == 2) and C.borderGreen or C.borderBronze)
        ic.tex:SetTexture(getRecipeIcon(profSlug, st.recipeId, st.resultItemId))
        leftStr = string.format("%s%s|r", isDone and "|cff9e988e" or qualityHex(q), st.recipeName)
        rightStr = isDone and string.format("%d-%d · Done", st.fromSkill, st.toSkill) or string.format("%d-%d · %dx", st.fromSkill, st.toSkill, st.crafts or 1)
        rightCol = isDone and C.textGreen or C.textMute
      end

      local rt = acquireText(10.5)
      rt:SetJustifyH("RIGHT")
      rt:SetWidth(118)
      rt:SetWordWrap(false)
      rt:SetPoint("RIGHT", row, "RIGHT", -10, 0)
      rt:SetTextColor(rightCol[1], rightCol[2], rightCol[3])
      rt:SetText(rightStr)

      local lt = acquireText(11.5)
      lt:SetPoint("LEFT", ic, "RIGHT", 8, 0)
      lt:SetPoint("RIGHT", rt, "LEFT", -6, 0)
      lt:SetWidth(w - 172)
      lt:SetWordWrap(false)
      lt:SetText(leftStr)

      row._arg1 = item.key
      row._onClick = H.peekGuide

      y = y + 40

    elseif item.kind == "trainer" then
      -- EXPANDED: Rank-Up Trainer Card
      local act = item.action
      local tr = item.trainer
      local statTxt, statCol = trainStatus(tr.unlockSkill or act.atSkill, liveSkill or opts.fromSkill, isDone)
      local cStr = (tr.coords and tr.coords ~= "") and (" (" .. tr.coords .. ")") or ""
      local locPlain = string.format("Visit %s in %s%s", tr.name or "Trainer", tr.zone or "", cStr)
      local locW = w - 72
      local locLines = math.max(1, math.ceil((#locPlain * 6.3) / locW))
      local locExtra = math.max(0, (locLines - 1) * 14)

      local routeLine = (act.plan and not act.plan.isSameZone and act.plan.routeText and act.plan.routeText ~= "") and act.plan.routeText or nil
      local routeH = 0
      if routeLine then
        local approxLines = math.max(1, math.ceil((#routeLine * 6.0) / (w - 28)))
        routeH = approxLines * 14 + 10
      end
      local cardH = 122 + locExtra + routeH

      local card = acquireBoxFrame()
      card:SetSize(w, cardH)
      card:SetPoint("TOPLEFT", 0, -y)
      stylePanel(card, C.bgTrainer, C.borderGuideHi)

      local hdr = acquireText(12.5)
      hdr:SetTextColor(C.textGold[1], C.textGold[2], C.textGold[3])
      hdr:SetPoint("TOPLEFT", card, "TOPLEFT", 14, -12)
      hdr:SetText(isCurrent and "Now · Train Rank" or "Upcoming · Train Rank")

      if (not isCurrent) or statTxt ~= "Can train now" then
        local stFs = acquireText(11)
        stFs:SetJustifyH("RIGHT")
        stFs:SetTextColor(statCol[1], statCol[2], statCol[3])
        stFs:SetPoint("TOPRIGHT", card, "TOPRIGHT", -14, -13)
        stFs:SetText(statTxt)
      end

      local ic = acquireIconBox()
      ic:SetSize(34, 34)
      ic:SetPoint("TOPLEFT", card, "TOPLEFT", 14, -36)
      stylePanel(ic, C.bgWell, C.borderGold)
      ic.tex:SetTexture("Interface\\Icons\\INV_Misc_Book_09")

      local nm = acquireText(13.5)
      nm:SetTextColor(C.textGold[1], C.textGold[2], C.textGold[3])
      nm:SetPoint("TOPLEFT", ic, "TOPRIGHT", 10, -1)
      nm:SetWidth(locW)
      nm:SetWordWrap(false)
      nm:SetText(string.format("Train %s %s", act.tierLabel, act.profName))

      local loc = acquireText(11)
      loc:SetTextColor(C.textSub[1], C.textSub[2], C.textSub[3])
      loc:SetPoint("TOPLEFT", ic, "TOPRIGHT", 10, -19)
      loc:SetWidth(locW)
      loc:SetWordWrap(true)
      loc:SetText(string.format("Visit |cffffffff%s|r in %s%s", tr.name or "Trainer", tr.zone or "", cStr))

      if routeLine then
        local routeTop = math.max(76, 55 + locLines * 14 + 4)
        local rt = acquireText(10.5)
        rt:SetTextColor(C.textMute[1], C.textMute[2], C.textMute[3])
        rt:SetPoint("TOPLEFT", card, "TOPLEFT", 14, -routeTop)
        rt:SetWidth(w - 28)
        rt:SetWordWrap(true)
        rt:SetJustifyH("LEFT")
        rt:SetText(routeLine)
      end

      local rightAnchor = nil
      if isCurrent then
        local trDoneBtn = acquireButton()
        trDoneBtn:SetHeight(25)
        trDoneBtn.label:SetText("I Trained " .. act.tierLabel)
        trDoneBtn:SetVariant("primary")
        trDoneBtn:FitWidth(116, 20)
        trDoneBtn:SetPoint("BOTTOMRIGHT", card, "BOTTOMRIGHT", -14, 12)
        trDoneBtn._tipTitle = "Refresh Skill Cap"
        trDoneBtn._tipBody = "Syncs your character skills and advances to the next step."
        trDoneBtn._arg1 = item.tierKey
        trDoneBtn._onClick = H.trainDone
        rightAnchor = trDoneBtn
      end

      local mapBtn = acquireButton()
      mapBtn:SetHeight(25)
      mapBtn:SetIcon("Interface\\Icons\\INV_Misc_Map_01", 0.95, 0.82, 0.42)
      mapBtn.label:SetText("Show on Map")
      mapBtn:SetVariant("secondary")
      mapBtn:FitWidth(104, 18)
      if rightAnchor then
        mapBtn:SetPoint("RIGHT", rightAnchor, "LEFT", -8, 0)
      else
        mapBtn:SetPoint("BOTTOMRIGHT", card, "BOTTOMRIGHT", -14, 12)
      end
      mapBtn._tipTitle = tr.name
      mapBtn._tipBody = routeLine or (tr.zone or "")
      mapBtn._arg1 = tr
      mapBtn._arg2 = faction
      mapBtn._onClick = H.pinTrainer

      y = y + cardH + 8

    elseif item.kind == "learn" then
      -- EXPANDED: Learn / Buy Recipe Card
      local st = item.step
      local tr = item.trainer
      local statTxt, statCol
      if item.isBuy then
        statTxt = (st.sourceType == "vendor_pattern") and "Buy from vendor" or "Buy on AH"
        statCol = C.textGold
      else
        statTxt, statCol = trainStatus(st.recipeMinSkill or st.fromSkill, liveSkill or opts.fromSkill, isDone)
      end

      local locText
      if tr then
        locText = string.format("%s · %s%s", tr.name, tr.zone or "", tr.coords and (" (" .. tr.coords .. ")") or "")
      else
        local patNote = (st.sourceType == "vendor_pattern") and "Vendor pattern" or "Auction House pattern"
        for ni = 1, #(st.notes or {}) do
          local n = st.notes[ni]
          if n:find("pattern", 1, true) then patNote = n; break end
        end
        locText = patNote
      end
      local locW = w - 72
      local locLines = math.max(1, math.ceil((#locText * 6.2) / locW))
      local cardH = 124 + math.max(0, (locLines - 1) * 14)

      local card = acquireBoxFrame()
      card:SetSize(w, cardH)
      card:SetPoint("TOPLEFT", 0, -y)
      stylePanel(card, C.bgTrainer, C.borderGuideHi)

      local hdr = acquireText(12.5)
      hdr:SetTextColor(C.textGold[1], C.textGold[2], C.textGold[3])
      hdr:SetPoint("TOPLEFT", card, "TOPLEFT", 14, -12)
      hdr:SetText((isCurrent and "Now · " or "Upcoming · ") .. (item.isBuy and "Buy Recipe" or "Learn Recipe"))

      if (not isCurrent) or item.isBuy or statTxt ~= "Can train now" then
        local stFs = acquireText(11)
        stFs:SetJustifyH("RIGHT")
        stFs:SetTextColor(statCol[1], statCol[2], statCol[3])
        stFs:SetPoint("TOPRIGHT", card, "TOPRIGHT", -14, -13)
        stFs:SetText(statTxt)
      end

      local ic = acquireIconBox()
      ic:SetSize(34, 34)
      ic:SetPoint("TOPLEFT", card, "TOPLEFT", 14, -36)
      stylePanel(ic, C.bgWell, C.borderBronze)
      ic.tex:SetTexture("Interface\\Icons\\INV_Misc_Note_01")

      local nm = acquireText(13.5)
      nm:SetTextColor(C.textGold[1], C.textGold[2], C.textGold[3])
      nm:SetPoint("TOPLEFT", ic, "TOPRIGHT", 10, -1)
      nm:SetWidth(locW)
      nm:SetWordWrap(false)
      nm:SetText((item.isBuy and "Buy " or "Learn ") .. st.recipeName)

      local loc = acquireText(11)
      loc:SetTextColor(C.textSub[1], C.textSub[2], C.textSub[3])
      loc:SetPoint("TOPLEFT", ic, "TOPRIGHT", 10, -19)
      loc:SetWidth(locW)
      loc:SetWordWrap(true)
      loc:SetText(locText)

      local rightAnchor = nil
      if isCurrent then
        local doneBtn = acquireButton()
        doneBtn:SetHeight(25)
        doneBtn.label:SetText(item.isBuy and "Got Recipe" or "I Learned It")
        doneBtn:SetVariant("primary")
        doneBtn:FitWidth(104, 20)
        doneBtn:SetPoint("BOTTOMRIGHT", card, "BOTTOMRIGHT", -14, 12)
        doneBtn._arg1 = profSlug
        doneBtn._arg2 = st
        doneBtn._onClick = H.learnedRecipe
        rightAnchor = doneBtn
      end

      local secBtn = acquireButton()
      secBtn:SetHeight(25)
      if tr and tr.coords and tr.coords ~= "" then
        secBtn:SetIcon("Interface\\Icons\\INV_Misc_Map_01", 0.95, 0.82, 0.42)
        secBtn.label:SetText("Show on Map")
        secBtn:SetVariant("secondary")
        secBtn:FitWidth(104, 18)
        secBtn._tipTitle = tr.name
        secBtn._tipBody = (tr.zone or "") .. " (" .. tr.coords .. ")"
        secBtn._arg1 = tr
        secBtn._arg2 = faction
        secBtn._onClick = H.pinTrainer
      else
        secBtn.label:SetText("Open Shopping")
        secBtn:SetVariant("secondary")
        secBtn:FitWidth(106, 18)
        secBtn._onClick = H.goShopping
      end
      if rightAnchor then
        secBtn:SetPoint("RIGHT", rightAnchor, "LEFT", -8, 0)
      else
        secBtn:SetPoint("BOTTOMRIGHT", card, "BOTTOMRIGHT", -14, 12)
      end

      y = y + cardH + 8

    else
      -- EXPANDED: Craft Step Card
      local st = item.step
      local q = getRecipeQuality(profSlug, st.recipeId)
      local totalMake = (st.crafts or 1) + (st.extraCrafted or 0)
      local craftable = ns.PlayerSync and ns.PlayerSync.GetCraftableFromBags(st.materials) or 0
      local allReady = (craftable >= totalMake)
      local mats = st.materials or {}

      local card = acquireBoxFrame()
      card:SetPoint("TOPLEFT", 0, -y)
      stylePanel(card, C.bgSection, C.borderGuideCraft)

      local cy = 12
      local hdr = acquireText(12.5)
      hdr:SetTextColor(C.textGold[1], C.textGold[2], C.textGold[3])
      hdr:SetPoint("TOPLEFT", card, "TOPLEFT", 14, -cy)
      hdr:SetText(isCurrent and "Now · Craft" or "Upcoming · Craft")

      local spanFs = acquireText(11)
      spanFs:SetJustifyH("RIGHT")
      spanFs:SetTextColor(C.textMute[1], C.textMute[2], C.textMute[3])
      spanFs:SetPoint("TOPRIGHT", card, "TOPRIGHT", -14, -(cy + 1))
      spanFs:SetText(string.format("%d -> %d · %s", st.fromSkill, st.toSkill, fmtShortDur(st.craftTimeMs)))
      cy = cy + 24

      local ic = acquireIconBox()
      ic:SetSize(34, 34)
      ic:SetPoint("TOPLEFT", card, "TOPLEFT", 14, -cy)
      stylePanel(ic, C.bgWell, (q == 2) and C.borderGreen or C.borderGold)
      ic.tex:SetTexture(getRecipeIcon(profSlug, st.recipeId, st.resultItemId))
      ic._arg1 = st
      setIconHandlers(ic, nil, H.selectRecipe)

      local nm = acquireText(13.5)
      nm:SetPoint("TOPLEFT", ic, "TOPRIGHT", 10, -1)
      nm:SetWidth(w - 72)
      nm:SetWordWrap(false)
      nm:SetText((q == 2 and "|cff3ee03e" or "|cfff3c83a") .. st.recipeName .. "|r")

      local recCue = ""
      if st.resaleSource == "de" then
        recCue = " · |cffc59bffDisenchant crafted|r"
      elseif st.resaleSource == "vendor" then
        recCue = " · |cffd8ba4eVendor crafted|r"
      elseif st.resaleSource == "ah" then
        recCue = " · |cff7dd3fcSell on AH|r"
      elseif st.resaleSource == "intermediate" then
        recCue = " · |cff3ee03eKeep for later steps|r"
      end

      local sub = acquireText(11.5)
      sub:SetTextColor(C.textSub[1], C.textSub[2], C.textSub[3])
      sub:SetPoint("TOPLEFT", ic, "TOPRIGHT", 10, -19)
      sub:SetWidth(w - 72)
      sub:SetWordWrap(false)
      sub:SetText(string.format("Craft |cffffffff%dx|r until skill |cffffffff%d|r%s", totalMake, st.toSkill, recCue))

      cy = cy + 44

      -- Step-only Reagents List (zero overlap between mName and mQty!)
      if #mats > 0 then
        local mRowW = w - 30
        local mBox = acquireBoxFrame(2)
        mBox:SetSize(w - 28, #mats * 28)
        mBox:SetPoint("TOPLEFT", card, "TOPLEFT", 14, -cy)
        stylePanel(mBox, C.bgWell, C.borderDim)

        local mNameMaxW = mRowW - 32 - 156 - 6
        for mi = 1, #mats do
          local m = mats[mi]
          local need = totalMake * (m.countPerCraft or 1)
          local have = bagCounts[m.itemId] or 0
          local ok = (have >= need)

          local mRow = acquireBoxFrame(3)
          mRow:SetSize(mRowW, 28)
          mRow:SetPoint("TOPLEFT", mBox, "TOPLEFT", 1, -(mi - 1) * 28)
          stylePanel(mRow, (mi % 2 == 1) and C.bgRowStripe or C.bgWell, C.transparent)

          local mIc = acquireIconBox()
          mIc:SetSize(18, 18)
          mIc:SetPoint("LEFT", mRow, "LEFT", 7, 0)
          stylePanel(mIc, C.bgWell, ok and C.borderGreen or C.borderBronze)
          mIc.tex:SetTexture(getItemIconSafe(m.itemId, "Interface\\Icons\\INV_Misc_Bag_08"))

          local mSrc = (m.source == "vendor") and "Vendor" or ((m.source == "crafted") and "Craft" or "AH")
          local mQty = acquireText(11)
          mQty:SetJustifyH("RIGHT")
          mQty:SetWidth(148)
          mQty:SetWordWrap(false)
          mQty:SetPoint("RIGHT", mRow, "RIGHT", -8, 0)
          if ok then
            mQty:SetTextColor(C.textGreen[1], C.textGreen[2], C.textGreen[3])
            mQty:SetText(string.format("%d / %d ready", have, need))
          else
            mQty:SetTextColor(C.textAmber[1], C.textAmber[2], C.textAmber[3])
            mQty:SetText(string.format("%d / %d · Get at %s", have, need, mSrc))
          end

          local mName = acquireText(11.5)
          mName:SetPoint("LEFT", mIc, "RIGHT", 7, 0)
          mName:SetPoint("RIGHT", mQty, "LEFT", -6, 0)
          mName:SetWidth(mNameMaxW)
          mName:SetWordWrap(false)
          mName:SetTextColor(C.textMain[1], C.textMain[2], C.textMain[3])
          mName:SetText(m.name or ("Item " .. tostring(m.itemId)))
        end
        cy = cy + #mats * 28 + 8
      end

      if not allReady then
        local warn = acquireText(11)
        warn:SetTextColor(C.textWarn[1], C.textWarn[2], C.textWarn[3])
        warn:SetPoint("TOPLEFT", card, "TOPLEFT", 14, -cy)
        warn:SetWidth(w - 28)
        local warnTxt = (craftable > 0)
          and string.format("Have mats for %d of %d crafts — craft now or grab the rest from Shopping.", craftable, totalMake)
          or "Missing materials for this step — grab them from your Shopping list first."
        warn:SetText(warnTxt)
        local wLines = math.max(1, math.ceil((#warnTxt * 6.3) / (w - 28)))
        cy = cy + wLines * 15 + 6
      end

      -- Action Row: Mini-HUD (left) + Go to Shopping List / Craft All (right)
      local miniBtn = acquireButton()
      miniBtn:SetHeight(24)
      miniBtn.label:SetText(isMiniShown and "Mini-HUD On" or "Mini-HUD")
      miniBtn:SetVariant(isMiniShown and "active" or "secondary")
      miniBtn:FitWidth(76, 16)
      miniBtn:SetPoint("TOPLEFT", card, "TOPLEFT", 14, -(cy + 2))
      miniBtn._tipTitle = "Floating Mini-HUD"
      miniBtn._tipBody = "Toggle compact always-on-top crafting HUD (/fc mini)."
      miniBtn._onClick = H.toggleMini

      local rightAnchor = nil
      if isCurrent then
        local doQty = math.min(craftable, totalMake)
        local cBtn = acquireButton()
        cBtn:SetHeight(25)
        if doQty > 0 then
          cBtn.label:SetText(string.format("Craft All (%d)", doQty))
          cBtn:SetVariant("primary")
          cBtn:FitWidth(104, 22)
          cBtn._tipTitle = "Craft " .. st.recipeName
          cBtn._tipBody = "Selects and crafts this step in your open profession window."
          cBtn._arg1 = st
          cBtn._arg2 = doQty
          cBtn._arg3 = profName
          cBtn._onClick = H.craftAll
        else
          cBtn.label:SetText("Need Mats")
          cBtn:SetVariant("disabled")
          cBtn:FitWidth(86, 20)
        end
        cBtn:SetPoint("TOPRIGHT", card, "TOPRIGHT", -14, -(cy + 2))
        rightAnchor = cBtn
      end

      if not allReady then
        local shopBtn = acquireButton()
        shopBtn:SetHeight(25)
        shopBtn.label:SetText("Go to Shopping List")
        shopBtn:SetVariant("secondary")
        shopBtn:FitWidth(134, 18)
        if rightAnchor then
          shopBtn:SetPoint("RIGHT", rightAnchor, "LEFT", -8, 0)
        else
          shopBtn:SetPoint("TOPRIGHT", card, "TOPRIGHT", -14, -(cy + 2))
        end
        shopBtn._onClick = H.goShopping
      end

      cy = cy + 38
      card:SetSize(w, cy)
      y = y + cy + 8
    end
  end

  return y, false
end

----------------------------------------------------------------------
-- IMPORT / EXPORT MODAL (/fc export — Native WoW: Forever Chrome)
----------------------------------------------------------------------
local function ensureModal()
  if widgets.modalFrame then
    return widgets.modalFrame
  end

  local m = makeBox("Frame", "ForeverCraftImportModal", UIParent)
  m:SetSize(500, 250)
  m:SetPoint("CENTER", UIParent, "CENTER", 0, 40)
  m:SetFrameStrata("DIALOG")
  m:SetFrameLevel(40)
  m:SetClampedToScreen(true)
  m:EnableMouse(true)
  m:SetMovable(true)
  m:RegisterForDrag("LeftButton")
  m:SetScript("OnDragStart", m.StartMoving)
  m:SetScript("OnDragStop", m.StopMovingOrSizing)
  if m.SetBackdrop then
    m:SetBackdrop(DIALOG_BACKDROP)
    m:SetBackdropColor(C.bgShell[1], C.bgShell[2], C.bgShell[3], 0.98)
    m:SetBackdropBorderColor(C.borderBronze[1], C.borderBronze[2], C.borderBronze[3], 1)
  end

  local title = m:CreateFontString(nil, "OVERLAY", "GameFontNormal")
  title:SetPoint("TOPLEFT", 18, -16)
  title:SetText("|cfff2c95cImport / Export|r")
  m.title = title

  local sub = m:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
  sub:SetPoint("TOPLEFT", 18, -36)
  sub:SetWidth(460)
  sub:SetJustifyH("LEFT")
  sub:SetTextColor(C.textMute[1], C.textMute[2], C.textMute[3])
  m.sub = sub

  local closeBtn = createStyledButton(m, 22, 22, "X", "secondary", function() m:Hide() end)
  closeBtn:SetPoint("TOPRIGHT", -12, -12)

  local boxBg = makeBox("Frame", nil, m)
  boxBg:SetPoint("TOPLEFT", 18, -60)
  boxBg:SetPoint("BOTTOMRIGHT", -18, 52)
  boxBg:EnableMouse(true)
  stylePanel(boxBg, C.bgWell, C.borderBronze)

  local editBox = CreateFrame("EditBox", nil, boxBg)
  editBox:SetMultiLine(true)
  editBox:SetFontObject(ChatFontNormal)
  editBox:SetWidth(428)
  editBox:SetHeight(120)
  editBox:SetAutoFocus(false)
  editBox:SetScript("OnEscapePressed", function() m:Hide() end)
  editBox:SetScript("OnTextChanged", function(self, userInput)
    if m._readOnlyText and userInput then
      self:SetText(m._readOnlyText)
      self:HighlightText()
    end
  end)

  local scroll, _, modalSb = createVerticalScroll(boxBg, "ForeverCraftModalScroll", 428, editBox, nil)
  scroll:SetPoint("TOPLEFT", 8, -8)
  scroll:SetPoint("BOTTOMRIGHT", modalSb and -22 or -28, 8)
  if modalSb then
    modalSb:SetPoint("TOPRIGHT", boxBg, "TOPRIGHT", -4, -8)
    modalSb:SetPoint("BOTTOMRIGHT", boxBg, "BOTTOMRIGHT", -4, 8)
  end
  boxBg:SetScript("OnMouseDown", function()
    editBox:SetFocus()
  end)
  m:SetScript("OnHide", function()
    if editBox.ClearFocus then editBox:ClearFocus() end
  end)
  m.editBox = editBox

  local statusMsg = m:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
  statusMsg:SetPoint("BOTTOMLEFT", 18, 18)
  statusMsg:SetTextColor(C.textGreen[1], C.textGreen[2], C.textGreen[3])
  m.statusMsg = statusMsg

  local applyBtn = createStyledButton(m, 108, 25, "Apply Code", "primary", function()
    local text = editBox:GetText() or ""
    local decoded, err = ns.Codec and ns.Codec.DecodeConfig(text)
    if not decoded then
      statusMsg:SetTextColor(C.textRed[1], C.textRed[2], C.textRed[3])
      statusMsg:SetText(err or "Invalid string")
      return
    end
    m:Hide()
    guardedChange("Import share code", function()
      local opts = getOpts()
      if opts then
        local importedPins = decoded.pinnedSegments
        for k, v in pairs(decoded) do
          if k ~= "pinnedSegments" then
            opts[k] = v
          end
        end
        opts.pinnedSegments = nil
        opts.autoSkill = false
        if ForeverCraftCharDB then
          ForeverCraftCharDB.pinnedSegments = ForeverCraftCharDB.pinnedSegments or {}
          ForeverCraftCharDB.pinnedSegments[decoded.profession or opts.profession] = importedPins
        end
        state.profChosen = true
        unlockSetupTabs()
        state.setupStage = 6
      end
    end)
  end)
  applyBtn:SetPoint("BOTTOMRIGHT", -18, 14)
  m.applyBtn = applyBtn

  local tsmBtn = createStyledButton(m, 112, 25, "Shopping List", "secondary", function()
    UI.OpenModal("tsm")
  end)
  tsmBtn:SetPoint("RIGHT", applyBtn, "LEFT", -8, 0)
  m.tsmModeBtn = tsmBtn

  m:Hide()
  if UISpecialFrames then
    table.insert(UISpecialFrames, "ForeverCraftImportModal")
  end
  widgets.modalFrame = m
  return m
end

function UI.OpenModal(mode)
  if inCombat() then
    state.pendingCombatModal = mode or "config"
    ensureCombatFrame()
    return
  end
  local m = ensureModal()
  m.statusMsg:SetText("")
  if mode == "tsm" then
    m.title:SetText("|cfff2c95cTSM / Auctionator Shopping String|r")
    m.sub:SetText("Press Ctrl+C to copy exact AH items for TSM or Auctionator shopping lists.")
    local list = ns.lastResult and ns.lastResult.ahShoppingList or {}
    if ns.lastResult and ns.GetActiveShoppingLists then
      list = ns.GetActiveShoppingLists(ns.lastResult)
    end
    local str = ns.Codec and ns.Codec.FormatTsmString(list) or ""
    local displayStr = str ~= "" and str or "(No AH items needed)"
    m._readOnlyText = displayStr
    m.editBox:SetText(displayStr)
    m.applyBtn:Hide()
    m.tsmModeBtn:Hide()
  else
    m.title:SetText("|cfff2c95cShare / Sync Route Code|r")
    m.sub:SetText("Copy this route code, or paste a valid FC1 route string and click Apply.")
    local opts = getOpts() or {}
    local exportOpts = {}
    for k, v in pairs(opts) do
      exportOpts[k] = v
    end
    if ns.GetPinnedSegments then
      local pins = ns.GetPinnedSegments(opts.profession)
      if type(pins) == "table" and #pins > 0 then
        exportOpts.pinnedSegments = pins
      end
    end
    m._readOnlyText = nil
    m.editBox:SetText(ns.Codec and ns.Codec.EncodeConfig(exportOpts) or "")
    m.applyBtn:Show()
    m.tsmModeBtn:Show()
  end
  m:Show()
  m.editBox:SetFocus()
  m.editBox:HighlightText()
end

----------------------------------------------------------------------
-- SIDE TAB VISUAL REFRESH
----------------------------------------------------------------------
local function updateSideTabs(profSlug)
  local hasPack = (ns.DataPackLoaded == true and ns.lastResult ~= nil)
  local unlocked = isSetupUnlocked()
  local craftIcon = getProfIcon(profSlug)

  for i = 1, #SIDE_TABS do
    local def = SIDE_TABS[i]
    local tab = widgets.sideTabs[def.id]
    if tab then
      local isActive = (state.activeTab == def.id)
      local isLocked = (def.id ~= "setup") and (not unlocked)
      tab._isActive = isActive
      tab._isLocked = isLocked
      tab._missingPack = (not hasPack)

      local tex = def.icon or craftIcon
      tab.icon:SetTexture(tex)

      if tab.SetChecked then
        pcall(tab.SetChecked, tab, isActive)
      end

      if isActive then
        if tab.icon.SetDesaturated then pcall(tab.icon.SetDesaturated, tab.icon, false) end
        tab.icon:SetVertexColor(1, 1, 1, 1)
        if tab.flange then tab.flange:SetVertexColor(1.0, 0.88, 0.54, 1) end
        if tab.checkedTex then tab.checkedTex:Show() end
        tab:SetAlpha(1)
      elseif isLocked then
        if tab.icon.SetDesaturated then pcall(tab.icon.SetDesaturated, tab.icon, true) end
        tab.icon:SetVertexColor(0.50, 0.48, 0.45, 1)
        if tab.flange then tab.flange:SetVertexColor(0.68, 0.56, 0.40, 1) end
        if tab.checkedTex then tab.checkedTex:Hide() end
        tab:SetAlpha(0.52)
      else
        if tab.icon.SetDesaturated then pcall(tab.icon.SetDesaturated, tab.icon, false) end
        tab.icon:SetVertexColor(0.92, 0.90, 0.86, 1)
        if tab.flange then tab.flange:SetVertexColor(1.0, 0.82, 0.56, 1) end
        if tab.checkedTex then tab.checkedTex:Hide() end
        tab:SetAlpha(1)
      end
    end
  end
end

----------------------------------------------------------------------
-- MAIN WINDOW BUILD (Native WoW: Forever PortraitFrameTemplate + 4 Right Tabs)
----------------------------------------------------------------------
function UI.Build()
  if widgets.mainFrame or not CreateFrame then
    return widgets.mainFrame
  end

  local usePortraitTpl = hasTemplate("PortraitFrameTemplate")
  local f
  if usePortraitTpl then
    f = CreateFrame("Frame", "ForeverCraftMainFrame", UIParent, "PortraitFrameTemplate")
  else
    f = makeBox("Frame", "ForeverCraftMainFrame", UIParent)
    if f.SetBackdrop then
      f:SetBackdrop(DIALOG_BACKDROP)
      f:SetBackdropColor(C.bgShell[1], C.bgShell[2], C.bgShell[3], 0.98)
      f:SetBackdropBorderColor(C.borderBronze[1], C.borderBronze[2], C.borderBronze[3], 1)
    end
  end

  f:SetSize(FRAME_W, FRAME_H)
  f:SetPoint("CENTER", UIParent, "CENTER", 0, 20)
  f:SetFrameStrata("HIGH")
  f:SetClampedToScreen(true)
  if f.SetClampRectInsets then
    f:SetClampRectInsets(0, 52, 0, 0)
  end
  f:EnableMouse(true)
  f:SetMovable(true)
  f:RegisterForDrag("LeftButton")
  f:SetScript("OnDragStart", f.StartMoving)
  f:SetScript("OnDragStop", function(self)
    self:StopMovingOrSizing()
    if ForeverCraftDB then
      local point, _, relPoint, x, y = self:GetPoint()
      ForeverCraftDB.framePos = { point = point, relPoint = relPoint, x = x, y = y }
    end
  end)
  f:SetScript("OnHide", function()
    clearAllEditFocus()
    closeProfMenu()
  end)

  if UISpecialFrames then
    table.insert(UISpecialFrames, "ForeverCraftMainFrame")
  end

  if ForeverCraftDB and ForeverCraftDB.framePos then
    local p = ForeverCraftDB.framePos
    f:ClearAllPoints()
    f:SetPoint(p.point or "CENTER", UIParent, p.relPoint or "CENTER", p.x or 0, p.y or 20)
  end

  -- Titlebar strictly "ForeverCraft" (warm gold) & portrait medallion
  if usePortraitTpl then
    if f.SetTitle then
      pcall(f.SetTitle, f, "ForeverCraft")
    end
    if type(f.TitleContainer) == "table" and type(f.TitleContainer.TitleText) == "table" then
      f.TitleContainer.TitleText:SetText("ForeverCraft")
      f.TitleContainer.TitleText:SetTextColor(C.textGold[1], C.textGold[2], C.textGold[3])
    elseif type(f.TitleText) == "table" then
      f.TitleText:SetText("ForeverCraft")
      f.TitleText:SetTextColor(C.textGold[1], C.textGold[2], C.textGold[3])
    end
  else
    -- Clean native-textured fallback titlebar + circular portrait medallion + UIPanelCloseButton
    local tbar = makeBox("Frame", nil, f)
    tbar:SetPoint("TOPLEFT", 5, -5)
    tbar:SetPoint("TOPRIGHT", -5, -5)
    tbar:SetHeight(24)
    stylePanel(tbar, C.bgTitle, C.borderSubtle)

    local tTxt = tbar:CreateFontString(nil, "OVERLAY", "GameFontNormal")
    tTxt:SetPoint("CENTER", 0, 0)
    tTxt:SetTextColor(C.textGold[1], C.textGold[2], C.textGold[3])
    tTxt:SetText("ForeverCraft")

    local med = CreateFrame("Frame", nil, f)
    med:SetSize(48, 48)
    med:SetPoint("TOPLEFT", -6, 6)
    med:SetFrameLevel((f.GetFrameLevel and f:GetFrameLevel() or 10) + 12)
    local pTex = med:CreateTexture(nil, "ARTWORK")
    pTex:SetSize(38, 38)
    pTex:SetPoint("CENTER", 0, 0)
    pTex:SetTexCoord(0.08, 0.92, 0.08, 0.92)
    widgets.portraitFallbackTex = pTex
    local ring = med:CreateTexture(nil, "OVERLAY")
    ring:SetSize(64, 64)
    ring:SetPoint("TOPLEFT", -2, 2)
    ring:SetTexture("Interface\\Minimap\\MiniMap-TrackingBorder")

    if hasTemplate("UIPanelCloseButton") then
      local cb = CreateFrame("Button", nil, f, "UIPanelCloseButton")
      cb:SetPoint("TOPRIGHT", 2, 2)
    else
      local cb = createStyledButton(f, 22, 22, "X", "primary", function() f:Hide() end)
      cb:SetPoint("TOPRIGHT", -6, -6)
    end
  end

  widgets.mainFrame = f
  setPortraitIcon("Interface\\Icons\\INV_Misc_Book_09")

  -- Main Recessed Content Well (InsetFrameTemplate guarded with dark soot interior!)
  local well
  if hasTemplate("InsetFrameTemplate") then
    well = CreateFrame("Frame", nil, f, "InsetFrameTemplate")
  else
    well = makeBox("Frame", nil, f)
    stylePanel(well, C.bgWell, C.borderBronze)
  end
  local topOff = usePortraitTpl and 60 or 44
  well:SetPoint("TOPLEFT", 10, -topOff)
  well:SetPoint("BOTTOMRIGHT", -10, 10)
  local wellBg = well:CreateTexture(nil, "BACKGROUND", nil, 2)
  wellBg:SetPoint("TOPLEFT", 3, -3)
  wellBg:SetPoint("BOTTOMRIGHT", -3, 3)
  wellBg:SetColorTexture(C.bgWell[1], C.bgWell[2], C.bgWell[3], C.bgWell[4])
  widgets.wellFrame = well

  -- ScrollFrame inside well: shared guarded factory (SetScrollChild BEFORE ScrollUtil init + wheel)
  local scroll, child, sb = createVerticalScroll(well, "ForeverCraftMainScroll", WELL_CONTENT_W, nil, closeProfMenu)
  scroll:SetPoint("TOPLEFT", 10, -8)
  scroll:SetPoint("BOTTOMRIGHT", sb and -24 or -28, 8)
  if sb then
    sb:SetPoint("TOPRIGHT", well, "TOPRIGHT", -6, -10)
    sb:SetPoint("BOTTOMRIGHT", well, "BOTTOMRIGHT", -6, 10)
    widgets.scrollBar = sb
  end
  widgets.scrollFrame = scroll
  widgets.scrollChild = child

  -- Deterministic 6-depth Z-order layers inside scrollChild (prevents backdrops covering text!)
  local baseLvl = (child.GetFrameLevel and child:GetFrameLevel()) or 10
  widgets.layers = {}
  for d = 1, 6 do
    local lf = CreateFrame("Frame", nil, child)
    lf:SetAllPoints(child)
    lf:SetFrameLevel(baseLvl + d)
    lf:EnableMouse(false)
    widgets.layers[d] = lf
  end

  -- Pinned Top Guard Banner inside well (always visible whenever route is locked or bought mats affected!)
  local guard = makeBox("Frame", "ForeverCraftGuardBanner", well)
  guard:SetPoint("TOPLEFT", 6, -6)
  guard:SetPoint("TOPRIGHT", -6, -6)
  guard:SetHeight(48)
  guard:SetFrameLevel(((well.GetFrameLevel and well:GetFrameLevel()) or 10) + 15)
  stylePanel(guard, C.bgBanner, C.borderGold)

  local gMsg = guard:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
  setFontSize(gMsg, 10.5)
  gMsg:SetPoint("LEFT", guard, "LEFT", 10, 0)
  gMsg:SetJustifyH("LEFT")
  gMsg:SetWordWrap(true)
  gMsg:SetTextColor(C.textMain[1], C.textMain[2], C.textMain[3])
  guard.msg = gMsg

  local gSec = createStyledButton(guard, 72, 22, "Keep Locked", "secondary", nil)
  guard.secBtn = gSec
  local gPrim = createStyledButton(guard, 96, 22, "Unlock & Switch", "primary", nil)
  guard.primBtn = gPrim
  guard:Hide()
  widgets.guardBanner = guard

  -- Pinned Bottom Footer inside well (shown on Tab 2 Route & Tab 3 Shopping)
  local footer = makeBox("Frame", nil, well)
  footer:SetPoint("BOTTOMLEFT", 3, 3)
  footer:SetPoint("BOTTOMRIGHT", -3, 3)
  footer:SetHeight(FOOTER_H)
  stylePanel(footer, C.bgFooter, C.borderFooter)

  local footLeft = footer:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
  setFontSize(footLeft, 11.5)
  footLeft:SetPoint("LEFT", 12, 0)
  footLeft:SetWidth(316)
  footLeft:SetJustifyH("LEFT")
  footLeft:SetWordWrap(false)
  widgets.footerLeft = footLeft

  local footBtn = createStyledButton(footer, 120, 26, "Go to Shopping", "primary", nil)
  footBtn:SetPoint("RIGHT", -12, 0)
  widgets.footerBtn = footBtn
  footer:Hide()
  widgets.footerFrame = footer

  -- Neutral, Blizzard-policy-compliant Empty Data Pack panel (ZERO URLs/prices/ads)
  local ep = makeBox("Frame", nil, well)
  ep:SetPoint("TOPLEFT", 8, -8)
  ep:SetPoint("BOTTOMRIGHT", -8, 8)
  stylePanel(ep, C.bgSection, C.borderBronze)

  local epTitle = ep:CreateFontString(nil, "OVERLAY", "GameFontNormalLarge")
  epTitle:SetPoint("CENTER", 0, 22)
  epTitle:SetTextColor(C.textGold[1], C.textGold[2], C.textGold[3])
  epTitle:SetText("ForeverCraft Engine Ready — No Data Pack Loaded")

  local epBody = ep:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
  epBody:SetPoint("TOP", epTitle, "BOTTOM", 0, -12)
  epBody:SetWidth(380)
  epBody:SetJustifyH("CENTER")
  epBody:SetTextColor(C.textSub[1], C.textSub[2], C.textSub[3])
  epBody:SetText("The free ForeverCraft solver engine is active, but no recipe Data Pack was found in Interface/AddOns/ForeverCraft_Data/. Install a compatible ForeverCraft_Data addon folder and reload your UI (/reload).")
  ep:Hide()
  widgets.emptyPanel = ep

  -- 4 Native Blizzard Right-Side Vertical Tabs (pixel-matched to WoW: Forever Professions side tabs!)
  for i = 1, #SIDE_TABS do
    local def = SIDE_TABS[i]
    local tab = CreateFrame("CheckButton", "ForeverCraftSideTab" .. tostring(i), f)
    tab:SetSize(44, 44)
    tab:SetPoint("TOPLEFT", f, "TOPRIGHT", 3, -(63 + (i - 1) * 58))
    tab:RegisterForClicks("LeftButtonUp")

    -- Scaled bronze-tinted chamfered flange matching Professions (54x53 outer bevel, ~4.5u gap)
    local flange = tab:CreateTexture(nil, "BACKGROUND")
    flange:SetSize(86, 82)
    flange:SetPoint("TOPLEFT", tab, "TOPLEFT", -4, 10)
    flange:SetTexture("Interface\\SpellBook\\SpellBook-SkillLineTab")
    flange:SetVertexColor(1.0, 0.82, 0.56, 1)
    tab.flange = flange

    -- Centered 44x44 tab icon inside the bronze flange
    local icon = tab:CreateTexture(nil, "ARTWORK")
    icon:SetAllPoints(tab)
    icon:SetTexCoord(0.06, 0.94, 0.06, 0.94)
    icon:SetTexture(def.icon or "Interface\\Icons\\Trade_BlackSmithing")
    tab.icon = icon

    -- Crisp gold perimeter glow on active tab (keeps icon artwork sharp, no washed-out fill!)
    local checked = tab:CreateTexture(nil, "OVERLAY")
    checked:SetSize(76, 76)
    checked:SetPoint("CENTER", tab, "CENTER", 0, 0)
    checked:SetTexture("Interface\\Buttons\\UI-ActionButton-Border")
    checked:SetBlendMode("ADD")
    checked:SetVertexColor(1.0, 0.88, 0.28, 0.92)
    checked:Hide()
    tab.checkedTex = checked

    local hilight = tab:CreateTexture(nil, "HIGHLIGHT")
    hilight:SetAllPoints(tab)
    hilight:SetTexture("Interface\\Buttons\\ButtonHilight-Square")
    hilight:SetBlendMode("ADD")
    tab.hilightTex = hilight

    tab:SetScript("OnEnter", function(self)
      if not self._isLocked and not self._isActive then
        self.icon:SetVertexColor(1, 1, 1, 1)
      end
      local lines = { def.sub }
      if self._isLocked then
        if self._missingPack then
          lines[#lines + 1] = { "Load ForeverCraft_Data and /reload to use this tab.", 1.0, 0.42, 0.37 }
        else
          lines[#lines + 1] = { "Complete Setup & scan Auction House (or continue with bundled prices) first.", 0.95, 0.78, 0.36 }
        end
      end
      setTooltip(self, def.title, lines, "ANCHOR_RIGHT")
    end)

    tab:SetScript("OnLeave", function(self)
      if not self._isLocked and not self._isActive then
        self.icon:SetVertexColor(0.90, 0.88, 0.84, 1)
      end
      hideTooltipOwned(self)
    end)

    tab:SetScript("OnClick", function(self)
      if self._isLocked then
        if self.SetChecked then pcall(self.SetChecked, self, false) end
        return
      end
      UI.SetTab(def.id)
    end)

    widgets.sideTabs[def.id] = tab
  end

  ensureCombatFrame()
  f:Hide()
  return f
end

----------------------------------------------------------------------
-- PUBLIC LIFECYCLE & SCAN PROGRESS API
----------------------------------------------------------------------
function UI.SetSetupStage(stage)
  local n = tonumber(stage)
  if not n or n < 1 or n > 6 then
    return
  end
  clearAllEditFocus()
  closeProfMenu()
  state.activeTab = "setup"
  state.setupStage = math.floor(n)
  rerenderNow()
end

function UI.SetTab(tabId)
  if not VALID_TABS[tabId] then
    return
  end
  if tabId ~= "setup" and not isSetupUnlocked() then
    return
  end
  clearAllEditFocus()
  closeProfMenu()
  state.activeTab = tabId
  if ForeverCraftCharDB then
    ForeverCraftCharDB.lastTab = tabId
  end
  rerenderNow()
end

--- Lightweight live progress bar update — MUST NEVER call Solver.OptimizeRoute!
function UI.UpdateScanProgress(progress)
  local p = progress or (ns.PriceSource and ns.PriceSource.GetScanProgress and ns.PriceSource.GetScanProgress())
  if not p then
    return
  end
  if p.cancelled == true then
    state.lastScanCancelled = true
  end

  if p.scanning then
    -- Transition Stage 4 idle buttons -> progress bar + Cancel if not yet rendered
    if state.activeTab == "setup" and state.setupStage == 4 and UI.IsShown() and not inCombat() then
      if not widgets.scanBarContainer or not widgets.scanBarContainer:IsShown() then
        rerenderNow()
      end
    end
    if not widgets.scanBarContainer or not widgets.scanBarLabel or not widgets.scanBarFill then
      return
    end
    local pct = math.max(2, math.min(100, tonumber(p.pct) or 0))
    local opts = getOpts() or {}
    local targetLbl = (state.lastScanMode == "all") and "all professions" or getProfName(opts.profession)
    local stageTxt = (p.stageLabel and p.stageLabel ~= "") and p.stageLabel or ("Scanning " .. targetLbl .. "...")
    widgets.scanBarLabel:SetText(string.format("%s  (%d%%)", stageTxt, pct))
    local barW = (widgets.scanBar and widgets.scanBar.GetWidth and widgets.scanBar:GetWidth()) or (WELL_CONTENT_W - 28)
    if barW < 40 then barW = WELL_CONTENT_W - 28 end
    widgets.scanBarFill:SetWidth(math.max(2, math.floor((barW - 4) * (pct / 100))))
  else
    -- Scan transitioned from active -> stopped (including Stage 1 completion with 0 Stage-2 items or Cancel)
    if state.wasScanning and UI.IsShown() and not inCombat() then
      rerenderNow()
    end
  end
end

function UI.Render(result)
  if not widgets.mainFrame then
    return
  end
  if inCombat() then
    state.pendingCombatRender = true
    ensureCombatFrame()
    return
  end
  state.pendingCombatRender = false

  -- Close popup menu on full re-render so it never floats detached from a recycled row
  if state.profMenuOpen then
    closeProfMenu()
  end

  -- Handle Empty Data Pack cleanly (zero errors, zero ads/URLs)
  if not ns.DataPackLoaded or not result then
    resetAllPools()
    hideUnusedPools()
    clearAllEditFocus()
    if widgets.fromBox then widgets.fromBox:Hide() end
    if widgets.toBox then widgets.toBox:Hide() end
    if widgets.scanBarContainer then widgets.scanBarContainer:Hide() end
    if widgets.guardBanner then widgets.guardBanner:Hide() end
    if widgets.footerFrame then widgets.footerFrame:Hide() end
    if widgets.scrollFrame then widgets.scrollFrame:Hide() end
    if widgets.emptyPanel then widgets.emptyPanel:Show() end
    setPortraitIcon("Interface\\Icons\\INV_Misc_Book_09")
    updateSideTabs(nil)
    return
  end

  if widgets.emptyPanel and widgets.emptyPanel:IsShown() then widgets.emptyPanel:Hide() end
  if widgets.scrollFrame and not widgets.scrollFrame:IsShown() then widgets.scrollFrame:Show() end

  local opts = result.options or getOpts() or {}
  local profSlug = opts.profession or "tailoring"

  -- Auto-advance from Setup Stage 4 (Scan) -> Stage 5 (Preferences) only on non-cancelled completion
  local isScanningNow = ns.PriceSource and ns.PriceSource.IsScanning and ns.PriceSource.IsScanning() or false
  if state.wasScanning and not isScanningNow then
    state.wasScanning = false
    local wasCancelled = state.lastScanCancelled == true
    state.lastScanCancelled = false
    if wasCancelled then
      state.lastScanMode = nil
    elseif state.activeTab == "setup" and state.setupStage == 4 then
      unlockSetupTabs()
      state.setupStage = 5
    end
  end

  -- Portrait medallion displays active profession icon (or book icon before first choice)
  if state.activeTab == "setup" and state.setupStage == 1 and not state.profChosen then
    setPortraitIcon("Interface\\Icons\\INV_Misc_Book_09")
  else
    setPortraitIcon(getProfIcon(profSlug))
  end

  updateSideTabs(profSlug)
  resetAllPools()

  -- Do NOT hide fromBox/toBox while activeTab == "setup" (preserves focus during background re-renders on Stage 3!)
  if state.activeTab ~= "setup" then
    if widgets.fromBox and widgets.fromBox:IsShown() then
      widgets.fromBox:ClearFocus()
      widgets.fromBox:Hide()
    end
    if widgets.toBox and widgets.toBox:IsShown() then
      widgets.toBox:ClearFocus()
      widgets.toBox:Hide()
    end
    if widgets.scanBarContainer and widgets.scanBarContainer:IsShown() then
      widgets.scanBarContainer:Hide()
    end
  end

  local contentH = 0
  local hasFooter = false

  if state.activeTab == "setup" then
    contentH, hasFooter = renderSetupTab(result)
  elseif state.activeTab == "route" then
    contentH, hasFooter = renderRouteTab(result)
  elseif state.activeTab == "shopping" then
    contentH, hasFooter = renderShoppingTab(result)
  else
    contentH, hasFooter = renderGuideTab(result)
  end

  hideUnusedPools()

  -- Update pinned top guard banner & adjust scroll viewport top/bottom pads cleanly
  local bannerH = updateGuardBanner()
  local topPad = 8 + bannerH
  local botPad = hasFooter and (FOOTER_H + 8) or 8
  local rightPad = widgets.scrollBar and -24 or -28
  if widgets._lastTopPad ~= topPad or widgets._lastBotPad ~= botPad or widgets._lastRightPad ~= rightPad then
    widgets._lastTopPad = topPad
    widgets._lastBotPad = botPad
    widgets._lastRightPad = rightPad
    widgets.scrollFrame:ClearAllPoints()
    widgets.scrollFrame:SetPoint("TOPLEFT", 10, -topPad)
    widgets.scrollFrame:SetPoint("BOTTOMRIGHT", rightPad, botPad)
    if widgets.scrollBar then
      widgets.scrollBar:ClearAllPoints()
      widgets.scrollBar:SetPoint("TOPRIGHT", widgets.wellFrame, "TOPRIGHT", -6, -(topPad + 2))
      widgets.scrollBar:SetPoint("BOTTOMRIGHT", widgets.wellFrame, "BOTTOMRIGHT", -6, hasFooter and (FOOTER_H + 10) or 10)
    end
  end

  if hasFooter then
    if not widgets.footerFrame:IsShown() then widgets.footerFrame:Show() end
  else
    if widgets.footerFrame:IsShown() then widgets.footerFrame:Hide() end
  end

  local childH = math.max(1, contentH + 10)
  widgets.scrollChild:SetHeight(childH)
  if state.lastRenderedTab ~= state.activeTab then
    if widgets.scrollFrame.SetVerticalScroll then
      pcall(widgets.scrollFrame.SetVerticalScroll, widgets.scrollFrame, 0)
    end
    if type(widgets.scrollBar) == "table" and widgets.scrollBar.SetScrollPercentage then
      pcall(widgets.scrollBar.SetScrollPercentage, widgets.scrollBar, 0)
    elseif type(widgets.scrollFrame.ScrollBar) == "table" and widgets.scrollFrame.ScrollBar.SetValue then
      pcall(widgets.scrollFrame.ScrollBar.SetValue, widgets.scrollFrame.ScrollBar, 0)
    end
    state.lastRenderedTab = state.activeTab
  elseif widgets.scrollFrame.GetVerticalScroll and widgets.scrollFrame.SetVerticalScroll then
    local curScroll = widgets.scrollFrame:GetVerticalScroll() or 0
    local viewH = (widgets.scrollFrame.GetHeight and widgets.scrollFrame:GetHeight()) or 420
    if viewH < 40 then viewH = 420 end
    local maxScroll = math.max(0, childH - viewH)
    if curScroll > maxScroll then
      pcall(widgets.scrollFrame.SetVerticalScroll, widgets.scrollFrame, maxScroll)
      if type(widgets.scrollFrame.ScrollBar) == "table" and widgets.scrollFrame.ScrollBar.SetValue then
        pcall(widgets.scrollFrame.ScrollBar.SetValue, widgets.scrollFrame.ScrollBar, maxScroll)
      end
    end
  end
end

local function initFirstOpenState()
  if state._sessionInit then
    return
  end
  state._sessionInit = true
  local opts = getOpts()
  local isDone = (ForeverCraftCharDB ~= nil and ForeverCraftCharDB.v2SetupDone == true)
  local isLocked = (ns.IsRouteLocked and ns.IsRouteLocked()) == true

  -- Returning user (or locked route): always restore saved tab/profession, never hijack via open TradeSkill!
  if isDone or isLocked then
    state.profChosen = true
    state.setupUnlocked = isDone
    state.setupStage = 6
    local savedTab = ForeverCraftCharDB and ForeverCraftCharDB.lastTab
    if savedTab and VALID_TABS[savedTab] and (savedTab == "setup" or isDone) then
      state.activeTab = savedTab
    else
      state.activeTab = "setup"
    end
    return
  end

  local openProf = ns.PlayerSync and ns.PlayerSync.GetOpenProfessionSlug and ns.PlayerSync.GetOpenProfessionSlug()
  if openProf and openProf ~= "__other__" and opts then
    local switchedProf = (opts.profession ~= openProf)
    opts.profession = openProf
    if switchedProf or opts.autoSkill ~= false then
      local liveSkill = ns.PlayerSync.GetProfessionSkill and ns.PlayerSync.GetProfessionSkill(openProf)
      if liveSkill and liveSkill < 300 then
        opts.fromSkill = math.max(1, math.min(299, liveSkill))
        if switchedProf then
          opts.toSkill = 300
        end
        opts.autoSkill = true
      end
    end
    state.profChosen = true
    local hasMats = ns.PlayerSync.HasRelevantMatsForProfession and ns.PlayerSync.HasRelevantMatsForProfession(openProf, opts.useAlts == true) or false
    opts.useBags = hasMats
    if not hasMats then
      opts.bagAware = false
    end
    state.setupStage = hasMats and 2 or 3
  else
    state.profChosen = false
    state.setupUnlocked = false
    state.setupStage = 1
    state.activeTab = "setup"
  end
end

local function isLastResultFreshForOpts(opts)
  local res = ns.lastResult
  if ns.needsRecompute or not res or type(res.options) ~= "table" or not opts then
    return false
  end
  local ro = res.options
  return ro.profession == opts.profession
    and ro.fromSkill == opts.fromSkill
    and ro.toSkill == opts.toSkill
    and (ro.useBags ~= false) == (opts.useBags ~= false)
    and (ro.bagAware == true) == (opts.bagAware == true)
    and (ro.includeDisenchant == true) == (opts.includeDisenchant == true)
    and (ro.trainerOnly ~= false) == (opts.trainerOnly ~= false)
    and (ro.greenTolerance or "full") == (opts.greenTolerance or "full")
    and (ro.timeValueGoldPerHour or 0) == (opts.timeValueGoldPerHour or 0)
end

function UI.FlushCombatRefresh()
  if inCombat() then
    return
  end
  if state.pendingCombatReset then
    state.pendingCombatReset = false
    UI.ResetPosition()
  end
  local vis = state.pendingVisibility
  state.pendingVisibility = nil
  if vis == "hide" then
    UI.Hide()
  elseif vis == "show" then
    UI.Show()
  end
  local modalMode = state.pendingCombatModal
  state.pendingCombatModal = nil
  if modalMode then
    UI.OpenModal(modalMode)
  end
  if state.pendingCombatRender then
    state.pendingCombatRender = false
    if UI.IsShown() then
      if ns.needsRecompute or (ns.DataPackLoaded and not ns.lastResult) then
        triggerSolve()
      else
        UI.Render(ns.lastResult)
      end
    end
  end
end

function UI.Show()
  if inCombat() then
    state.pendingVisibility = "show"
    ensureCombatFrame()
    return
  end
  state.pendingVisibility = nil
  if not widgets.mainFrame then
    UI.Build()
  end
  if ForeverCraftCharDB then
    ForeverCraftCharDB.hasOpenedMain = true
  end
  initFirstOpenState()
  if widgets.mainFrame then
    widgets.mainFrame:Show()
    local opts = getOpts()
    if not ns.DataPackLoaded then
      UI.Render(nil)
    elseif not isLastResultFreshForOpts(opts) then
      ns.needsRecompute = false
      triggerSolve()
    else
      UI.Render(ns.lastResult)
    end
  end
end

function UI.Hide()
  if inCombat() then
    state.pendingVisibility = "hide"
    ensureCombatFrame()
    return
  end
  state.pendingVisibility = nil
  clearAllEditFocus()
  closeProfMenu()
  if widgets.mainFrame then
    widgets.mainFrame:Hide()
  end
end

function UI.Toggle()
  if inCombat() then
    ensureCombatFrame()
    local targetShown = (state.pendingVisibility == "show")
      or (state.pendingVisibility == nil and widgets.mainFrame ~= nil and widgets.mainFrame:IsShown())
    state.pendingVisibility = targetShown and "hide" or "show"
    return
  end
  if not widgets.mainFrame then
    UI.Build()
  end
  if widgets.mainFrame then
    if widgets.mainFrame:IsShown() then
      UI.Hide()
    else
      UI.Show()
    end
  end
end

function UI.IsShown()
  return widgets.mainFrame and widgets.mainFrame:IsShown() or false
end

function UI.ResetPosition()
  if inCombat() then
    state.pendingCombatReset = true
    ensureCombatFrame()
    return
  end
  if widgets.mainFrame and UIParent then
    widgets.mainFrame:ClearAllPoints()
    widgets.mainFrame:SetPoint("CENTER", UIParent, "CENTER", 0, 20)
  end
end
