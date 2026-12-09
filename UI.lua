-- UI.lua — Forever Craft in-game window, configuration wizard, live route table,
-- shopping list with AH search helper, and FC1/TSM Import/Export modal.
local _, ns = ...

local UI = {}
ns.UI = UI

local mainFrame = nil
local modalFrame = nil
local controls = {}
local kpiTexts = {}
local routeRows = {}
local shopRows = {}
local routeScrollChild = nil
local shopScrollChild = nil
local routeHeaderTitle = nil
local routeHeaderSub = nil
local warningBanner = nil
local warningText = nil
local actionBanner = nil
local actionText = nil
local actionConfirmBtn = nil
local actionCancelBtn = nil
local phaseStrip = nil
local phasePills = {}
local emptyPackPanel = nil
local shopFooter = {}
local syncFeedbackSeq = 0
local optionsExpanded = false

local FRAME_W = 960
local FRAME_H = 684
local LEFT_W = 602
local RIGHT_W = 318

-- Forever Craft dark design tokens (matching apps/forever-craft/src/components/ProfessionOptimizerApp.tsx)
local C = {
  bgCanvas = { 0.055, 0.067, 0.090, 0.98 },   -- #0e1117
  bgPanel  = { 0.067, 0.082, 0.118, 0.98 },   -- #11151e
  bgInset  = { 0.047, 0.059, 0.086, 1.00 },   -- #0c0f16
  bgActive = { 0.133, 0.161, 0.227, 1.00 },   -- #22293a
  bgHover  = { 0.090, 0.110, 0.157, 1.00 },   -- #171c28
  bgGold   = { 0.250, 0.200, 0.075, 0.45 },   -- amber-400/15
  border   = { 0.122, 0.145, 0.200, 1.00 },   -- #1f2533
  borderHi = { 0.227, 0.278, 0.388, 1.00 },   -- #3a4763
  borderAu = { 0.949, 0.788, 0.361, 0.55 },   -- #f2c95c
  textMain = { 0.933, 0.945, 0.973 },         -- #eef1f8
  textSub  = { 0.812, 0.835, 0.886 },         -- #cfd5e2
  textMute = { 0.486, 0.518, 0.588 },         -- #7c8496
  gold     = { 0.949, 0.788, 0.361 },         -- #f2c95c
  emerald  = { 0.204, 0.827, 0.600 },         -- #34d399
  sky      = { 0.490, 0.827, 0.988 },         -- sky-300
}

local SOLID_BACKDROP = {
  bgFile = "Interface\\Buttons\\WHITE8x8",
  edgeFile = "Interface\\Buttons\\WHITE8x8",
  edgeSize = 1,
  insets = { left = 1, right = 1, top = 1, bottom = 1 },
}

local function makeBox(frameType, name, parent, template)
  local tpl = template
  if BackdropTemplateMixin then
    tpl = tpl and (tpl .. ",BackdropTemplate") or "BackdropTemplate"
  end
  local f = CreateFrame(frameType, name, parent, tpl)
  return f
end

local function stylePanel(frame, bg, border)
  if frame.SetBackdrop then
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

local function makeFlatButton(parent, width, height, text, onClick, tooltip)
  local btn = makeBox("Button", nil, parent)
  btn:SetSize(width, height)
  stylePanel(btn, C.bgInset, C.border)

  local fs = btn:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
  applyCompactFont(fs, 10.5)
  fs:SetPoint("LEFT", 3, 0)
  fs:SetPoint("RIGHT", -3, 0)
  fs:SetJustifyH("CENTER")
  fs:SetWordWrap(false)
  fs:SetText(text)
  btn.label = fs
  btn._active = false
  btn._accentGold = false

  function btn:SetActive(active, accentGold)
    self._active = active
    self._accentGold = accentGold
    if active then
      if accentGold then
        stylePanel(self, C.bgGold, C.borderAu)
        self.label:SetTextColor(C.gold[1], C.gold[2], C.gold[3])
      else
        stylePanel(self, C.bgActive, C.borderHi)
        self.label:SetTextColor(C.textMain[1], C.textMain[2], C.textMain[3])
      end
    else
      stylePanel(self, C.bgInset, C.border)
      self.label:SetTextColor(C.textMute[1], C.textMute[2], C.textMute[3])
    end
  end

  btn:SetScript("OnEnter", function(self)
    if not self._active then
      stylePanel(self, C.bgHover, C.borderHi)
      self.label:SetTextColor(C.textSub[1], C.textSub[2], C.textSub[3])
    end
    if self._tooltip and GameTooltip then
      GameTooltip:SetOwner(self, "ANCHOR_TOP")
      GameTooltip:AddLine(self._tooltip, 0.9, 0.92, 0.96, true)
      GameTooltip:Show()
    end
  end)

  btn:SetScript("OnLeave", function(self)
    self:SetActive(self._active, self._accentGold)
    if GameTooltip then
      GameTooltip:Hide()
    end
  end)

  btn._tooltip = tooltip
  if onClick then
    btn:SetScript("OnClick", onClick)
  end
  btn:SetActive(false, false)
  return btn
end

local function getOpts()
  return ForeverCraftCharDB and ForeverCraftCharDB.options
end

local function triggerSolve()
  if ns.RecomputeAndRender then
    ns.RecomputeAndRender()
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

local function getActiveBalancePreset(opts)
  for i = 1, #ns.BALANCE_PRESETS do
    local p = ns.BALANCE_PRESETS[i]
    if
      p.greenTolerance == opts.greenTolerance
      and p.trainerOnly == opts.trainerOnly
      and p.rngRisk == opts.rngRisk
    then
      return p.id
    end
  end
  return nil
end

--- Create the FC1 Import/Export + TSM copy popup modal
local function ensureModal()
  if modalFrame then
    return modalFrame
  end

  modalFrame = makeBox("Frame", "ForeverCraftImportModal", UIParent)
  modalFrame:SetSize(520, 250)
  modalFrame:SetPoint("CENTER", UIParent, "CENTER", 0, 40)
  modalFrame:SetFrameStrata("DIALOG")
  modalFrame:SetFrameLevel(30)
  modalFrame:EnableMouse(true)
  modalFrame:SetMovable(true)
  modalFrame:RegisterForDrag("LeftButton")
  modalFrame:SetScript("OnDragStart", modalFrame.StartMoving)
  modalFrame:SetScript("OnDragStop", modalFrame.StopMovingOrSizing)
  stylePanel(modalFrame, C.bgCanvas, C.borderHi)

  local title = modalFrame:CreateFontString(nil, "OVERLAY", "GameFontNormal")
  title:SetPoint("TOPLEFT", 16, -14)
  title:SetText("|cfff2c95cImport / Export|r")
  modalFrame.title = title

  local sub = modalFrame:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
  sub:SetPoint("TOPLEFT", 16, -34)
  sub:SetWidth(488)
  sub:SetJustifyH("LEFT")
  sub:SetTextColor(C.textMute[1], C.textMute[2], C.textMute[3])
  modalFrame.sub = sub

  local closeBtn = makeFlatButton(modalFrame, 24, 22, "X", function()
    modalFrame:Hide()
  end)
  closeBtn:SetPoint("TOPRIGHT", -12, -10)

  local boxBg = makeBox("Frame", nil, modalFrame)
  boxBg:SetPoint("TOPLEFT", 16, -58)
  boxBg:SetPoint("BOTTOMRIGHT", -16, 52)
  stylePanel(boxBg, C.bgInset, C.border)

  local scroll = CreateFrame("ScrollFrame", "ForeverCraftModalScroll", boxBg, "UIPanelScrollFrameTemplate")
  scroll:SetPoint("TOPLEFT", 8, -8)
  scroll:SetPoint("BOTTOMRIGHT", -28, 8)

  local editBox = CreateFrame("EditBox", nil, scroll)
  editBox:SetMultiLine(true)
  editBox:SetFontObject(ChatFontNormal)
  editBox:SetWidth(452)
  editBox:SetAutoFocus(true)
  editBox:SetScript("OnEscapePressed", function()
    modalFrame:Hide()
  end)
  scroll:SetScrollChild(editBox)
  modalFrame.editBox = editBox

  local statusMsg = modalFrame:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
  statusMsg:SetPoint("BOTTOMLEFT", 16, 18)
  statusMsg:SetTextColor(C.emerald[1], C.emerald[2], C.emerald[3])
  modalFrame.statusMsg = statusMsg

  local applyBtn = makeFlatButton(modalFrame, 112, 26, "Apply Code", function()
    local text = editBox:GetText() or ""
    local decoded, err = ns.Codec.DecodeConfig(text)
    if not decoded then
      statusMsg:SetTextColor(0.95, 0.45, 0.45)
      statusMsg:SetText(err or "Invalid string")
      return
    end
    modalFrame:Hide()
    guardedChange("Import share code", function()
      local opts = getOpts()
      if opts then
        for k, v in pairs(decoded) do
          opts[k] = v
        end
        opts.autoSkill = false
      end
    end)
  end)
  applyBtn:SetPoint("BOTTOMRIGHT", -16, 14)
  applyBtn:SetActive(true, true)
  modalFrame.applyBtn = applyBtn

  local tsmModeBtn = makeFlatButton(modalFrame, 112, 26, "Shopping List", function()
    UI.OpenModal("tsm")
  end)
  tsmModeBtn:SetPoint("RIGHT", applyBtn, "LEFT", -8, 0)
  modalFrame.tsmModeBtn = tsmModeBtn

  modalFrame:Hide()
  if UISpecialFrames then
    table.insert(UISpecialFrames, "ForeverCraftImportModal")
  end
  return modalFrame
end

local function ensureProfessionTabs()
  if not controls.wiz or not ns.PROFESSIONS or #ns.PROFESSIONS == 0 then
    return
  end
  controls.profButtons = controls.profButtons or {}
  if next(controls.profButtons) ~= nil then
    return
  end
  local px = 10
  for i = 1, #ns.PROFESSIONS do
    local p = ns.PROFESSIONS[i]
    local w = math.max(76, #p.name * 7 + 22)
    local btn = makeFlatButton(controls.wiz, w, 24, p.name, function()
      local opts = getOpts()
      if not opts then
        return
      end
      opts.profession = p.slug
      if opts.autoSkill and not (ns.IsRouteLocked and ns.IsRouteLocked(p.slug)) and ns.PlayerSync then
        local liveSkill = ns.PlayerSync.GetProfessionSkill(p.slug)
        if liveSkill and liveSkill < 300 then
          opts.fromSkill = math.max(1, math.min(299, liveSkill))
          if opts.toSkill <= opts.fromSkill then
            opts.toSkill = 300
          end
        end
      end
      triggerSolve()
    end)
    btn:SetPoint("TOPLEFT", px, -9)
    local dot = btn:CreateTexture(nil, "OVERLAY")
    dot:SetSize(5, 5)
    dot:SetPoint("TOPRIGHT", -4, -4)
    dot:SetColorTexture(C.emerald[1], C.emerald[2], C.emerald[3], 1)
    dot:Hide()
    btn.learnedDot = dot
    controls.profButtons[p.slug] = btn
    px = px + w + 5
  end
end

function UI.OpenModal(mode)
  local m = ensureModal()
  m.statusMsg:SetText("")
  if mode == "tsm" then
    m.title:SetText("|cfff2c95cTSM / Auctionator Shopping String|r")
    m.sub:SetText("Press Ctrl+C to copy exact AH items for TSM or Auctionator shopping lists.")
    local list = ns.lastResult and ns.lastResult.ahShoppingList or {}
    if ns.lastResult and ns.GetActiveShoppingLists then
      list = ns.GetActiveShoppingLists(ns.lastResult)
    end
    local str = ns.Codec.FormatTsmString(list)
    m.editBox:SetText(str ~= "" and str or "(No AH items needed)")
    m.applyBtn:Hide()
    m.tsmModeBtn:Hide()
  else
    m.title:SetText("|cfff2c95cShare / Sync Route Code|r")
    m.sub:SetText("Copy this code to the Forever Craft website, or paste one from the site and click Apply.")
    local opts = getOpts() or {}
    m.editBox:SetText(ns.Codec.EncodeConfig(opts))
    m.applyBtn:Show()
    m.tsmModeBtn:Show()
  end
  m:Show()
  m.editBox:SetFocus()
  m.editBox:HighlightText()
end

--- Build the main Forever Craft window once on first open (or init).
function UI.Build()
  if mainFrame or not CreateFrame then
    return mainFrame
  end

  mainFrame = makeBox("Frame", "ForeverCraftMainFrame", UIParent)
  mainFrame:SetSize(FRAME_W, FRAME_H)
  mainFrame:SetPoint("CENTER", UIParent, "CENTER", 0, 20)
  mainFrame:SetFrameStrata("HIGH")
  mainFrame:SetClampedToScreen(true)
  mainFrame:EnableMouse(true)
  mainFrame:SetMovable(true)
  mainFrame:RegisterForDrag("LeftButton")
  mainFrame:SetScript("OnDragStart", mainFrame.StartMoving)
  mainFrame:SetScript("OnDragStop", function(self)
    self:StopMovingOrSizing()
    if ForeverCraftDB then
      local point, _, relPoint, x, y = self:GetPoint()
      ForeverCraftDB.framePos = { point = point, relPoint = relPoint, x = x, y = y }
    end
  end)
  stylePanel(mainFrame, C.bgCanvas, C.borderHi)

  if UISpecialFrames then
    table.insert(UISpecialFrames, "ForeverCraftMainFrame")
  end

  -- Restore saved window position if present
  if ForeverCraftDB and ForeverCraftDB.framePos then
    local p = ForeverCraftDB.framePos
    mainFrame:ClearAllPoints()
    mainFrame:SetPoint(p.point or "CENTER", UIParent, p.relPoint or "CENTER", p.x or 0, p.y or 20)
  end

  --------------------------------------------------------------------
  -- HEADER BAR (42px)
  --------------------------------------------------------------------
  local header = makeBox("Frame", nil, mainFrame)
  header:SetPoint("TOPLEFT", 1, -1)
  header:SetPoint("TOPRIGHT", -1, -1)
  header:SetHeight(42)
  stylePanel(header, C.bgPanel, C.border)

  local badge = makeBox("Frame", nil, header)
  badge:SetSize(24, 24)
  badge:SetPoint("LEFT", 14, 0)
  stylePanel(badge, C.bgGold, C.borderAu)
  local badgeTxt = badge:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
  badgeTxt:SetPoint("CENTER", 0, 0)
  badgeTxt:SetText("|cfff2c95cFC|r")

  local title = header:CreateFontString(nil, "OVERLAY", "GameFontNormal")
  title:SetPoint("LEFT", badge, "RIGHT", 9, 0)
  title:SetText("|cffeef1f8Forever Craft|r")

  local closeBtn = makeFlatButton(header, 24, 24, "X", function()
    mainFrame:Hide()
  end, "Close window (Esc)")
  closeBtn:SetPoint("RIGHT", -10, 0)

  local optionsBtn = makeFlatButton(header, 84, 24, "Options", function()
    optionsExpanded = not optionsExpanded
    if ns.lastResult then
      UI.Render(ns.lastResult)
    end
  end, "Show or hide advanced route tuning (Overtime perk, vendor discount, green recipes, buffers, Disenchant, share code)")
  optionsBtn:SetPoint("RIGHT", closeBtn, "LEFT", -6, 0)
  controls.optionsBtn = optionsBtn

  local miniBtn = makeFlatButton(header, 46, 24, "Mini", function()
    if ns.CraftCompanion and ns.CraftCompanion.ToggleMini then
      ns.CraftCompanion.ToggleMini()
      if ns.lastResult then
        UI.Render(ns.lastResult)
      end
    end
  end, "Toggle compact floating Mini-HUD (current step + next step)")
  miniBtn:SetPoint("RIGHT", optionsBtn, "LEFT", -6, 0)
  controls.miniBtn = miniBtn

  local scanBtn = makeFlatButton(header, 76, 24, "Scan AH", function()
    if ns.PriceSource then
      local opts = getOpts()
      local prof = opts and opts.profession or "tailoring"
      ns.PriceSource.StartScan(prof, IsShiftKeyDown and IsShiftKeyDown())
    end
  end, "Click at an Auctioneer for a live AH scan (Full scan when ready, or Shift-click for fast profession-only scan)")
  scanBtn:SetPoint("RIGHT", miniBtn, "LEFT", -6, 0)
  controls.scanBtn = scanBtn

  -- Live price source status pill
  local pricePill = makeBox("Frame", nil, header)
  pricePill:SetHeight(24)
  pricePill:SetWidth(205)
  pricePill:SetPoint("RIGHT", scanBtn, "LEFT", -8, 0)
  stylePanel(pricePill, C.bgInset, C.border)
  controls.pricePill = pricePill

  local priceDot = pricePill:CreateTexture(nil, "OVERLAY")
  priceDot:SetSize(7, 7)
  priceDot:SetPoint("LEFT", 9, 0)
  priceDot:SetColorTexture(C.emerald[1], C.emerald[2], C.emerald[3], 1)
  controls.priceDot = priceDot

  local priceLabel = pricePill:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
  applyCompactFont(priceLabel, 10)
  priceLabel:SetPoint("LEFT", priceDot, "RIGHT", 6, 0)
  priceLabel:SetPoint("RIGHT", -6, 0)
  priceLabel:SetJustifyH("LEFT")
  priceLabel:SetWordWrap(false)
  priceLabel:SetTextColor(C.textSub[1], C.textSub[2], C.textSub[3])
  controls.priceLabel = priceLabel

  --------------------------------------------------------------------
  -- CONFIGURATION WIZARD STRIP (2 core rows + collapsible Options drawer)
  --------------------------------------------------------------------
  local wiz = makeBox("Frame", nil, mainFrame)
  wiz:SetPoint("TOPLEFT", 12, -52)
  wiz:SetPoint("TOPRIGHT", -12, -52)
  wiz:SetHeight(68)
  stylePanel(wiz, C.bgPanel, C.border)
  controls.wiz = wiz

  -- Row 1: 8 Profession tabs (lazily created once Data Pack registers PROFESSIONS)
  controls.profButtons = {}
  ensureProfessionTabs()

  -- Row 2: Skill From -> To + Auto-skill chip + Alt Presets + Priority dial
  local skillLbl = wiz:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
  skillLbl:SetPoint("TOPLEFT", 12, -45)
  skillLbl:SetText("Skill")
  skillLbl:SetTextColor(C.textMute[1], C.textMute[2], C.textMute[3])

  local function makeNumInput(parent, width, onCommit, getCurrentVal)
    local box = makeBox("EditBox", nil, parent)
    box:SetSize(width, 22)
    box:SetFontObject(GameFontHighlightSmall)
    box:SetJustifyH("CENTER")
    box:SetAutoFocus(false)
    box:SetNumeric(true)
    box:SetMaxLetters(3)
    stylePanel(box, C.bgInset, C.borderHi)
    box:SetScript("OnEnterPressed", function(self)
      self._cancelled = false
      self:ClearFocus()
    end)
    box:SetScript("OnEditFocusLost", function(self)
      local val = tonumber(self:GetText())
      if self._cancelled or not val then
        self._cancelled = false
        local cur = getCurrentVal and getCurrentVal()
        if cur then
          self:SetText(tostring(cur))
        end
        return
      end
      onCommit(val)
    end)
    box:SetScript("OnEscapePressed", function(self)
      self._cancelled = true
      self:ClearFocus()
    end)
    return box
  end

  local fromBox = makeNumInput(wiz, 42, function(val)
    local opts = getOpts()
    if not opts or not val then
      return
    end
    local clamped = math.max(1, math.min(299, math.floor(val)))
    if clamped == opts.fromSkill then
      controls.fromBox:SetText(tostring(clamped))
      return
    end
    guardedChange("Start skill " .. tostring(clamped), function()
      opts.fromSkill = clamped
      opts.autoSkill = false
      if opts.toSkill <= clamped then
        opts.toSkill = math.min(300, clamped + 1)
      end
    end)
  end, function()
    local opts = getOpts()
    return opts and opts.fromSkill or 1
  end)
  fromBox:SetPoint("LEFT", skillLbl, "RIGHT", 6, 0)
  controls.fromBox = fromBox

  local arrowLbl = wiz:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
  arrowLbl:SetPoint("LEFT", fromBox, "RIGHT", 5, 0)
  arrowLbl:SetText("->")
  arrowLbl:SetTextColor(C.textMute[1], C.textMute[2], C.textMute[3])

  local toBox = makeNumInput(wiz, 42, function(val)
    local opts = getOpts()
    if not opts or not val then
      return
    end
    local clamped = math.max(2, math.min(300, math.floor(val)))
    if clamped == opts.toSkill then
      controls.toBox:SetText(tostring(clamped))
      return
    end
    guardedChange("Target skill " .. tostring(clamped), function()
      opts.toSkill = clamped
      if opts.fromSkill >= clamped then
        opts.fromSkill = math.max(1, clamped - 1)
      end
    end)
  end, function()
    local opts = getOpts()
    return opts and opts.toSkill or 300
  end)
  toBox:SetPoint("LEFT", arrowLbl, "RIGHT", 5, 0)
  controls.toBox = toBox

  local autoBtn = makeFlatButton(wiz, 44, 22, "Auto", function()
    local opts = getOpts()
    if not opts then
      return
    end
    guardedChange("Auto skill tracking", function()
      opts.autoSkill = not opts.autoSkill
      if opts.autoSkill and ns.PlayerSync then
        local liveSkill = ns.PlayerSync.GetProfessionSkill(opts.profession)
        if liveSkill and liveSkill < 300 then
          opts.fromSkill = math.max(1, math.min(299, liveSkill))
          if opts.toSkill <= opts.fromSkill then
            opts.toSkill = 300
          end
        end
      end
    end)
  end, "Auto-track your character's live skill level as you craft")
  autoBtn:SetPoint("LEFT", toBox, "RIGHT", 6, 0)
  controls.autoBtn = autoBtn

  -- Alt Presets
  controls.presetButtons = {}
  local anchor = autoBtn
  for i = 1, #ns.ALT_PRESETS do
    local preset = ns.ALT_PRESETS[i]
    local pw = math.max(62, #preset.shortLabel * 6 + 14)
    local pBtn = makeFlatButton(wiz, pw, 22, preset.shortLabel, function()
      local opts = getOpts()
      if not opts then
        return
      end
      guardedChange("Preset " .. preset.shortLabel, function()
        if preset.id ~= "max-300" then
          opts.profession = preset.profession
        end
        opts.fromSkill = preset.fromSkill
        opts.toSkill = preset.toSkill
        opts.autoSkill = false
      end)
    end, preset.note)
    pBtn:SetPoint("LEFT", anchor, "RIGHT", i == 1 and 10 or 4, 0)
    controls.presetButtons[preset.id] = pBtn
    anchor = pBtn
  end

  -- Alts + Use Bags + Priority segmented control (right-aligned on Row 2)
  local altsBtn = makeFlatButton(wiz, 44, 22, "Alts", function()
    local opts = getOpts()
    if opts then
      opts.useAlts = not (opts.useAlts == true)
      triggerSolve()
    end
  end, "Include reagent inventory cached on your same-realm/faction alts in bags & bank counts")
  altsBtn:SetPoint("TOPRIGHT", wiz, "TOPRIGHT", -10, -40)
  controls.altsBtn = altsBtn

  local bagsBtn = makeFlatButton(wiz, 64, 22, "Use Bags", function()
    local opts = getOpts()
    if opts then
      opts.useBags = not opts.useBags
      triggerSolve()
    end
  end, "Subtract reagents already in your bags & cached bank (and prioritize owned mats when planning)")
  bagsBtn:SetPoint("RIGHT", altsBtn, "LEFT", -4, 0)
  controls.bagsBtn = bagsBtn

  controls.priorityButtons = {}
  local rightAnchor = bagsBtn
  for i = #ns.BALANCE_PRESETS, 1, -1 do
    local bp = ns.BALANCE_PRESETS[i]
    local bBtn = makeFlatButton(wiz, 60, 22, bp.label, function()
      local opts = getOpts()
      if not opts then
        return
      end
      guardedChange(bp.label .. " mode", function()
        opts.greenTolerance = bp.greenTolerance
        opts.trainerOnly = bp.trainerOnly
        opts.rngRisk = bp.rngRisk
      end)
    end)
    bBtn:SetPoint("RIGHT", rightAnchor, "LEFT", i == #ns.BALANCE_PRESETS and -8 or -3, 0)
    controls.priorityButtons[bp.id] = bBtn
    rightAnchor = bBtn
  end

  -- Collapsible Advanced Options panel (Rows 3 & 4, hidden by default)
  local optPanel = CreateFrame("Frame", nil, wiz)
  optPanel:SetPoint("TOPLEFT", 0, -68)
  optPanel:SetPoint("TOPRIGHT", 0, -68)
  optPanel:SetHeight(68)
  optPanel:Hide()
  controls.optPanel = optPanel

  local optDiv = optPanel:CreateTexture(nil, "ARTWORK")
  optDiv:SetHeight(1)
  optDiv:SetPoint("TOPLEFT", 10, 0)
  optDiv:SetPoint("TOPRIGHT", -10, 0)
  optDiv:SetColorTexture(C.border[1], C.border[2], C.border[3], 1)

  -- Options Row 1: Green recipes, Bad-luck buffer, Overtime, Rep Discount, Trainer-only, Sell on AH, Sync, Share
  local r3x = 10
  local r3y = -8

  local greenLbl = optPanel:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
  greenLbl:SetPoint("TOPLEFT", r3x, r3y - 4)
  greenLbl:SetText("Green:")
  greenLbl:SetTextColor(C.textMute[1], C.textMute[2], C.textMute[3])
  r3x = r3x + 40

  controls.greenButtons = {}
  local greenOpts = {
    { id = "none", label = "Avoid", w = 44, tip = "Skip low-chance green recipes (fastest skill-ups)" },
    { id = "light", label = "Some", w = 42, tip = "Allow moderate-chance green recipes" },
    { id = "full", label = "Any", w = 36, tip = "Allow all green recipes for lowest gold cost" },
  }
  for i = 1, #greenOpts do
    local g = greenOpts[i]
    local btn = makeFlatButton(optPanel, g.w, 22, g.label, function()
      local opts = getOpts()
      if opts then
        guardedChange("Green: " .. g.label, function()
          opts.greenTolerance = g.id
        end)
      end
    end, g.tip)
    btn:SetPoint("TOPLEFT", r3x, r3y)
    controls.greenButtons[g.id] = btn
    r3x = r3x + g.w + 3
  end

  r3x = r3x + 8
  local riskLbl = optPanel:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
  riskLbl:SetPoint("TOPLEFT", r3x, r3y - 4)
  riskLbl:SetText("Buffer:")
  riskLbl:SetTextColor(C.textMute[1], C.textMute[2], C.textMute[3])
  r3x = r3x + 42

  controls.riskButtons = {}
  local riskOpts = {
    { id = "expected", label = "Exact", w = 44, tip = "Average crafts only (no bad-luck mat buffer)" },
    { id = "safe", label = "Safe", w = 42, tip = "Recommended: pack a ~15% safety buffer for unlucky streaks" },
    { id = "worst", label = "Extra", w = 44, tip = "Heavy bad-luck buffer so you almost never run back to the AH" },
  }
  for i = 1, #riskOpts do
    local rk = riskOpts[i]
    local btn = makeFlatButton(optPanel, rk.w, 22, rk.label, function()
      local opts = getOpts()
      if opts then
        guardedChange("Buffer: " .. rk.label, function()
          opts.rngRisk = rk.id
        end)
      end
    end, rk.tip)
    btn:SetPoint("TOPLEFT", r3x, r3y)
    controls.riskButtons[rk.id] = btn
    r3x = r3x + rk.w + 3
  end

  r3x = r3x + 8
  local overtimeBtn = makeFlatButton(optPanel, 92, 22, "Overtime 0/5", function()
    local opts = getOpts()
    if opts then
      local nextRank = (opts.workingOvertimeRank == 5) and 0 or ((opts.workingOvertimeRank or 0) + 1)
      guardedChange("Overtime " .. tostring(nextRank) .. "/5", function()
        opts.workingOvertimeRank = nextRank
      end)
    end
  end, "Forever Legacy Perk: Working Overtime (click to cycle 0-5 ranks = +0% to +20% skill-up chance)")
  overtimeBtn:SetPoint("TOPLEFT", r3x, r3y)
  controls.overtimeBtn = overtimeBtn
  r3x = r3x + 96

  local vendorBtn = makeFlatButton(optPanel, 74, 22, "Rep 0%", function()
    local opts = getOpts()
    if opts then
      local d = opts.vendorDiscountPct or 0
      local nextD = (d == 0 and 10) or (d == 10 and 20) or 0
      guardedChange("Rep -" .. tostring(nextD) .. "%", function()
        opts.vendorDiscountPct = nextD
      end)
    end
  end, "Vendor discount from Honored (-10%) and/or Legacy Bartering (-10%). Click to cycle.")
  vendorBtn:SetPoint("TOPLEFT", r3x, r3y)
  controls.vendorBtn = vendorBtn
  r3x = r3x + 78

  local trainerBtn = makeFlatButton(optPanel, 82, 22, "Trainer-only", function()
    local opts = getOpts()
    if opts then
      guardedChange("Trainer-only", function()
        opts.trainerOnly = not opts.trainerOnly
      end)
    end
  end, "Skip AH/vendor pattern hunting (auto-fills literal game gaps)")
  trainerBtn:SetPoint("TOPLEFT", r3x, r3y)
  controls.trainerBtn = trainerBtn
  r3x = r3x + 86

  local resaleBtn = makeFlatButton(optPanel, 74, 22, "Sell on AH", function()
    local opts = getOpts()
    if opts then
      guardedChange("Sell on AH", function()
        opts.includeAhResale = not opts.includeAhResale
      end)
    end
  end, "Count gold you make reselling liquid potions/bags on the AH (minus 5% AH fee)")
  resaleBtn:SetPoint("TOPLEFT", r3x, r3y)
  controls.resaleBtn = resaleBtn

  local ioBtn = makeFlatButton(optPanel, 76, 22, "Share Code", function()
    UI.OpenModal("config")
  end, "Copy or paste a share code to sync this route with the website")
  ioBtn:SetPoint("TOPRIGHT", optPanel, "TOPRIGHT", -10, r3y)

  local syncBtn = makeFlatButton(optPanel, 70, 22, "Sync Now", function(self)
    if ns.SyncCharacterToWizard then
      local info = ns.SyncCharacterToWizard(true, false)
      if info then
        syncFeedbackSeq = syncFeedbackSeq + 1
        local seq = syncFeedbackSeq
        self.label:SetText(info.matchedProf and "|cff34d399Synced!|r" or "|cfff2c95cBags OK|r")
        self:SetActive(true, not info.matchedProf)
        if C_Timer and C_Timer.After then
          C_Timer.After(1.8, function()
            if seq == syncFeedbackSeq and self and self.label then
              self.label:SetText("Sync Now")
              self:SetActive(false, false)
            end
          end)
        end
      end
    end
  end, "Refresh your current profession skill, faction, and bags/bank immediately")
  syncBtn:SetPoint("RIGHT", ioBtn, "LEFT", -4, 0)
  controls.syncBtn = syncBtn

  -- Options Row 2: Craft Time Value, Disenchant (+ conditional DE estimate), Ding Alert
  local r4x = 10
  local r4y = -38

  local timeLbl = optPanel:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
  timeLbl:SetPoint("TOPLEFT", r4x, r4y - 4)
  timeLbl:SetText("Time:")
  timeLbl:SetTextColor(C.textMute[1], C.textMute[2], C.textMute[3])
  r4x = r4x + 36

  controls.timeButtons = {}
  local timeOpts = {
    { id = 0, label = "Off", w = 36, tip = "Pure gold cost (ignore craft cast times)" },
    { id = 30, label = "30g/h", w = 46, tip = "Value your crafting time at 30g/hour" },
    { id = 60, label = "60g/h", w = 46, tip = "Value your crafting time at 60g/hour - fast crafts beat slow grinds" },
    { id = 120, label = "120g/h", w = 52, tip = "Value your crafting time at 120g/hour" },
  }
  for i = 1, #timeOpts do
    local tOpt = timeOpts[i]
    local btn = makeFlatButton(optPanel, tOpt.w, 22, tOpt.label, function()
      local opts = getOpts()
      if opts then
        guardedChange("Time: " .. tOpt.label, function()
          opts.timeValueGoldPerHour = tOpt.id
        end)
      end
    end, tOpt.tip)
    btn:SetPoint("TOPLEFT", r4x, r4y)
    controls.timeButtons[tOpt.id] = btn
    r4x = r4x + tOpt.w + 3
  end

  r4x = r4x + 12
  local deBtn = makeFlatButton(optPanel, 82, 22, "Disenchant", function()
    local opts = getOpts()
    if opts then
      guardedChange("Disenchant", function()
        opts.includeDisenchant = not opts.includeDisenchant
      end)
    end
  end, "Compare vendor sell-back vs disenchanting BoE green/blue gear into enchanting mats (after 5% AH fee)")
  deBtn:SetPoint("TOPLEFT", r4x, r4y)
  controls.deBtn = deBtn
  r4x = r4x + 92

  local deRiskLbl = optPanel:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
  deRiskLbl:SetPoint("TOPLEFT", r4x, r4y - 4)
  deRiskLbl:SetText("DE Est:")
  deRiskLbl:SetTextColor(C.textMute[1], C.textMute[2], C.textMute[3])
  controls.deRiskLbl = deRiskLbl
  r4x = r4x + 46

  controls.deRiskButtons = {}
  local deRiskOpts = {
    { id = "expected", label = "Average", w = 58, tip = "Average disenchant value after 5% AH fee" },
    { id = "safe", label = "Safe", w = 48, tip = "Conservative disenchant floor; sticks to vendor on small batches" },
  }
  for i = 1, #deRiskOpts do
    local dr = deRiskOpts[i]
    local btn = makeFlatButton(optPanel, dr.w, 22, dr.label, function()
      local opts = getOpts()
      if opts then
        guardedChange("DE Est: " .. dr.label, function()
          opts.deRisk = dr.id
        end)
      end
    end, dr.tip)
    btn:SetPoint("TOPLEFT", r4x, r4y)
    controls.deRiskButtons[dr.id] = btn
    r4x = r4x + dr.w + 3
  end

  local autoStopBtn = makeFlatButton(optPanel, 82, 22, "Ding Alert", function()
    local opts = getOpts()
    if opts then
      opts.autoStopCraft = not (opts.autoStopCraft ~= false)
      triggerSolve()
    end
  end, "Chime + banner + 1-click Stop Cast button when you reach the skill for the next recipe")
  autoStopBtn:SetPoint("TOPRIGHT", optPanel, "TOPRIGHT", -10, r4y)
  controls.autoStopBtn = autoStopBtn

  --------------------------------------------------------------------
  -- KPI STRIP (5 uniform cells)
  --------------------------------------------------------------------
  local kpiStrip = makeBox("Frame", nil, mainFrame)
  kpiStrip:SetPoint("TOPLEFT", 12, -128)
  kpiStrip:SetPoint("TOPRIGHT", -12, -128)
  kpiStrip:SetHeight(56)
  stylePanel(kpiStrip, C.bgPanel, C.border)
  controls.kpiStrip = kpiStrip

  local cellW = (FRAME_W - 24) / 5
  local kpiDefs = {
    { key = "net", label = "TOTAL COST" },
    { key = "ah", label = "BUY ON AH" },
    { key = "vendor", label = "VENDOR MATS" },
    { key = "sellback", label = "GOLD BACK" },
    { key = "crafts", label = "CRAFTS" },
  }
  for i = 1, #kpiDefs do
    local def = kpiDefs[i]
    local cell = CreateFrame("Frame", nil, kpiStrip)
    cell:SetPoint("TOPLEFT", (i - 1) * cellW, 0)
    cell:SetSize(cellW, 56)

    if i > 1 then
      local div = cell:CreateTexture(nil, "ARTWORK")
      div:SetSize(1, 44)
      div:SetPoint("LEFT", 0, 0)
      div:SetColorTexture(C.border[1], C.border[2], C.border[3], 1)
    end

    local lbl = cell:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    lbl:SetPoint("TOPLEFT", 12, -10)
    lbl:SetText(def.label)
    lbl:SetTextColor(C.textMute[1], C.textMute[2], C.textMute[3])

    local val = cell:CreateFontString(nil, "OVERLAY", i == 1 and "GameFontNormalLarge" or "GameFontNormal")
    val:SetPoint("TOPLEFT", 12, -28)
    val:SetText("--")

    kpiTexts[def.key] = { label = lbl, value = val }
  end

  --------------------------------------------------------------------
  -- CASHFLOW PHASE STRIP (28px: Budget cap + Phase pills + Peak Gold)
  --------------------------------------------------------------------
  phaseStrip = makeBox("Frame", nil, mainFrame)
  phaseStrip:SetPoint("TOPLEFT", 12, -190)
  phaseStrip:SetPoint("TOPRIGHT", -12, -190)
  phaseStrip:SetHeight(28)
  stylePanel(phaseStrip, C.bgPanel, C.border)
  controls.phaseStrip = phaseStrip

  local budLbl = phaseStrip:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
  applyCompactFont(budLbl, 10)
  budLbl:SetPoint("LEFT", 10, 0)
  budLbl:SetText("Budget:")
  budLbl:SetTextColor(C.textMute[1], C.textMute[2], C.textMute[3])

  controls.budgetButtons = {}
  local budgetDefs = {
    { val = 0, label = "All", w = 32, tip = "Single shopping list for the full route" },
    { val = -1, label = "Bag-Safe", w = 60, tip = "Split into bag-safe & trainer phases so bags never overflow" },
    { val = 1000000, label = "100g", w = 40, tip = "Phase buying & vendor sell-back to stay near 100g peak wallet" },
    { val = 500000, label = "50g", w = 36, tip = "Phase buying & vendor sell-back to stay near 50g peak wallet" },
    { val = 300000, label = "30g", w = 36, tip = "Low-gold starter phases: buy -> craft -> vendor -> reinvest" },
    { val = -2, label = "My Gold", w = 56, tip = "Match phases to your character's current wallet gold" },
  }
  local bx = 56
  for i = 1, #budgetDefs do
    local bd = budgetDefs[i]
    local bBtn = makeFlatButton(phaseStrip, bd.w, 20, bd.label, function()
      if ns.SetCashflowBudget then
        ns.SetCashflowBudget(bd.val)
      end
    end, bd.tip)
    bBtn:SetPoint("LEFT", bx, 0)
    controls.budgetButtons[bd.val] = bBtn
    bx = bx + bd.w + 3
  end
  controls.phasePillsStartX = bx + 8

  local phaseSummaryTxt = phaseStrip:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
  applyCompactFont(phaseSummaryTxt, 10)
  phaseSummaryTxt:SetPoint("RIGHT", -10, 0)
  phaseSummaryTxt:SetJustifyH("RIGHT")
  phaseSummaryTxt:SetTextColor(C.textSub[1], C.textSub[2], C.textSub[3])
  controls.phaseSummaryTxt = phaseSummaryTxt

  -- Interactive Route Lock-In / Change-Warning / Orphan-Mat Banner (hidden unless triggered)
  actionBanner = makeBox("Frame", nil, mainFrame)
  actionBanner:SetPoint("TOPLEFT", 12, -222)
  actionBanner:SetPoint("TOPRIGHT", -12, -222)
  actionBanner:SetHeight(28)
  stylePanel(actionBanner, { 0.300, 0.165, 0.055, 0.85 }, C.borderAu)

  actionCancelBtn = makeFlatButton(actionBanner, 84, 20, "Keep Locked", function()
    if ns.pendingChange then
      ns.CancelPendingChange()
    elseif ns.orphanWarning then
      ns.DismissOrphanWarning()
    elseif ns.lockedScanNotice then
      ns.lockedScanNotice = nil
      ns.RefreshAllViews()
    end
  end)
  actionCancelBtn:SetPoint("RIGHT", -8, 0)

  actionConfirmBtn = makeFlatButton(actionBanner, 104, 20, "Unlock & Apply", function()
    if ns.pendingChange then
      ns.ConfirmPendingChange()
    elseif ns.orphanWarning then
      ns.UndoLastRouteChange()
    elseif ns.lockedScanNotice then
      ns.RequestUnlockRoute()
    end
  end)
  actionConfirmBtn:SetPoint("RIGHT", actionCancelBtn, "LEFT", -6, 0)
  actionConfirmBtn:SetActive(true, true)

  actionText = actionBanner:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
  applyCompactFont(actionText, 10)
  actionText:SetPoint("LEFT", 10, 0)
  actionText:SetPoint("RIGHT", actionConfirmBtn, "LEFT", -8, 0)
  actionText:SetJustifyH("LEFT")
  actionText:SetWordWrap(false)
  actionText:SetTextColor(C.gold[1], C.gold[2], C.gold[3])
  actionBanner:Hide()

  -- Optional warning bar (gaps, pre-flight readiness, sample prices)
  warningBanner = makeBox("Frame", nil, mainFrame)
  warningBanner:SetPoint("TOPLEFT", 12, -254)
  warningBanner:SetPoint("TOPRIGHT", -12, -254)
  warningBanner:SetHeight(24)
  stylePanel(warningBanner, C.bgGold, C.borderAu)
  warningText = warningBanner:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
  applyCompactFont(warningText, 10)
  warningText:SetPoint("LEFT", 10, 0)
  warningText:SetPoint("RIGHT", -10, 0)
  warningText:SetJustifyH("LEFT")
  warningText:SetWordWrap(false)
  warningText:SetTextColor(C.gold[1], C.gold[2], C.gold[3])
  warningBanner:Hide()

  -- Neutral, ad-free Empty Data Pack state panel (Blizzard Add-On Policy compliant)
  emptyPackPanel = makeBox("Frame", nil, mainFrame)
  emptyPackPanel:SetPoint("TOPLEFT", 12, -52)
  emptyPackPanel:SetPoint("BOTTOMRIGHT", -12, 12)
  stylePanel(emptyPackPanel, C.bgPanel, C.border)

  local epTitle = emptyPackPanel:CreateFontString(nil, "OVERLAY", "GameFontNormalLarge")
  epTitle:SetPoint("CENTER", 0, 26)
  epTitle:SetText("|cffeef1f8Forever Craft Engine Ready — No Data Pack Loaded|r")

  local epBody = emptyPackPanel:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
  epBody:SetPoint("TOP", epTitle, "BOTTOM", 0, -12)
  epBody:SetWidth(540)
  epBody:SetJustifyH("CENTER")
  epBody:SetTextColor(C.textSub[1], C.textSub[2], C.textSub[3])
  epBody:SetText("The free Forever Craft solver engine is active, but no recipe Data Pack was found in Interface/AddOns/ForeverCraft_Data/. Install a compatible ForeverCraft_Data addon folder and reload your UI (/reload).")
  emptyPackPanel:Hide()

  --------------------------------------------------------------------
  -- TWO-COLUMN MAIN BODY: LEFT ROUTE TABLE | RIGHT SHOPPING LIST
  --------------------------------------------------------------------
  local leftPanel = makeBox("Frame", nil, mainFrame)
  leftPanel:SetPoint("TOPLEFT", 12, -256)
  leftPanel:SetPoint("BOTTOMLEFT", 12, 12)
  leftPanel:SetWidth(LEFT_W)
  stylePanel(leftPanel, C.bgPanel, C.border)
  controls.leftPanel = leftPanel

  local leftHdr = makeBox("Frame", nil, leftPanel)
  leftHdr:SetPoint("TOPLEFT", 0, 0)
  leftHdr:SetPoint("TOPRIGHT", 0, 0)
  leftHdr:SetHeight(30)
  stylePanel(leftHdr, C.bgInset, C.border)

  routeHeaderTitle = leftHdr:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
  routeHeaderTitle:SetPoint("LEFT", 12, 0)
  routeHeaderTitle:SetTextColor(C.textMain[1], C.textMain[2], C.textMain[3])

  local lockBtn = makeFlatButton(leftHdr, 88, 20, "Lock Route", function()
    if ns.IsRouteLocked and ns.IsRouteLocked() then
      ns.RequestUnlockRoute()
    elseif ns.LockCurrentRoute then
      ns.LockCurrentRoute("manual")
    end
  end, "Lock your recipe route before buying mats so filter clicks or AH scans never rewrite your path")
  lockBtn:SetPoint("RIGHT", -8, 0)
  controls.lockBtn = lockBtn

  local resetOverridesBtn = makeFlatButton(leftHdr, 78, 20, "Overrides", function()
    if ns.ClearItemDispositions then
      ns.ClearItemDispositions()
    end
  end, "Clear all per-item Keep / Vendor / DE / AH overrides")
  resetOverridesBtn:SetPoint("RIGHT", lockBtn, "LEFT", -4, 0)
  resetOverridesBtn:Hide()
  controls.resetOverridesBtn = resetOverridesBtn

  local resetSkippedBtn = makeFlatButton(leftHdr, 72, 20, "Skipped", function()
    if ns.ClearExcludedItems then
      ns.ClearExcludedItems()
    end
  end, "Restore AH materials you excluded via Re-Route")
  resetSkippedBtn:SetPoint("RIGHT", lockBtn, "LEFT", -4, 0)
  resetSkippedBtn:Hide()
  controls.resetSkippedBtn = resetSkippedBtn

  routeHeaderSub = leftHdr:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
  routeHeaderSub:SetPoint("RIGHT", lockBtn, "LEFT", -8, 0)
  routeHeaderSub:SetTextColor(C.textMute[1], C.textMute[2], C.textMute[3])

  -- Column headers
  local colHdr = makeBox("Frame", nil, leftPanel)
  colHdr:SetPoint("TOPLEFT", 0, -30)
  colHdr:SetPoint("TOPRIGHT", 0, -30)
  colHdr:SetHeight(22)
  stylePanel(colHdr, C.bgCanvas, C.border)

  local cols = {
    { x = 8, text = "SKILL" },
    { x = 72, text = "RECIPE" },
    { x = 320, text = "QTY" },
    { x = 374, text = "MATS / CRAFT" },
    { x = 516, text = "NET COST" },
  }
  for i = 1, #cols do
    local fs = colHdr:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    applyCompactFont(fs, 10)
    fs:SetPoint("LEFT", cols[i].x, 0)
    fs:SetText(cols[i].text)
    fs:SetTextColor(C.textMute[1], C.textMute[2], C.textMute[3])
  end

  local routeScroll = CreateFrame("ScrollFrame", "ForeverCraftRouteScroll", leftPanel, "UIPanelScrollFrameTemplate")
  routeScroll:SetPoint("TOPLEFT", 2, -53)
  routeScroll:SetPoint("BOTTOMRIGHT", -24, 6)

  routeScrollChild = CreateFrame("Frame", nil, routeScroll)
  routeScrollChild:SetWidth(LEFT_W - 26)
  routeScrollChild:SetHeight(1)
  routeScroll:SetScrollChild(routeScrollChild)

  -- Right panel: Shopping list
  local rightPanel = makeBox("Frame", nil, mainFrame)
  rightPanel:SetPoint("TOPLEFT", leftPanel, "TOPRIGHT", 10, 0)
  rightPanel:SetPoint("BOTTOMRIGHT", -12, 12)
  stylePanel(rightPanel, C.bgPanel, C.border)
  controls.rightPanel = rightPanel

  local rightHdr = makeBox("Frame", nil, rightPanel)
  rightHdr:SetPoint("TOPLEFT", 0, 0)
  rightHdr:SetPoint("TOPRIGHT", 0, 0)
  rightHdr:SetHeight(30)
  stylePanel(rightHdr, C.bgInset, C.border)

  local shopTitle = rightHdr:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
  shopTitle:SetPoint("LEFT", 12, 0)
  shopTitle:SetText("|cffeef1f8Shopping List|r")

  local tsmBtn = makeFlatButton(rightHdr, 48, 20, "Export", function()
    UI.OpenModal("tsm")
  end, "Copy shopping list for TSM or Auctionator")
  tsmBtn:SetPoint("RIGHT", -8, 0)

  local hideDoneBtn = makeFlatButton(rightHdr, 64, 20, "Hide Done", function()
    local opts = getOpts()
    if opts then
      opts.hideDoneShop = not (opts.hideDoneShop == true)
      if ns.RefreshAllViews then
        ns.RefreshAllViews()
      end
    end
  end, "Hide checked-off / already-owned items from the shopping list")
  hideDoneBtn:SetPoint("RIGHT", tsmBtn, "LEFT", -4, 0)
  controls.hideDoneBtn = hideDoneBtn

  local resetChecksBtn = makeFlatButton(rightHdr, 42, 20, "Reset", function()
    if ns.ClearManualChecks then
      ns.ClearManualChecks()
    end
  end, "Clear manual check-offs and +1 Mats top-ups")
  resetChecksBtn:SetPoint("RIGHT", hideDoneBtn, "LEFT", -4, 0)
  resetChecksBtn:Hide()
  controls.resetChecksBtn = resetChecksBtn

  local shopScroll = CreateFrame("ScrollFrame", "ForeverCraftShopScroll", rightPanel, "UIPanelScrollFrameTemplate")
  shopScroll:SetPoint("TOPLEFT", 2, -32)
  shopScroll:SetPoint("BOTTOMRIGHT", -24, 30)

  shopScrollChild = CreateFrame("Frame", nil, shopScroll)
  shopScrollChild:SetWidth(RIGHT_W - 26)
  shopScrollChild:SetHeight(1)
  shopScroll:SetScrollChild(shopScrollChild)

  -- Compact single-line Shopping footer (breakdown available on hover)
  local foot = makeBox("Frame", nil, rightPanel)
  foot:SetPoint("BOTTOMLEFT", 0, 0)
  foot:SetPoint("BOTTOMRIGHT", 0, 0)
  foot:SetHeight(28)
  foot:EnableMouse(true)
  stylePanel(foot, C.bgInset, C.border)
  shopFooter.frame = foot

  shopFooter.left = foot:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
  shopFooter.left:SetPoint("LEFT", 12, 0)
  shopFooter.left:SetTextColor(C.textMain[1], C.textMain[2], C.textMain[3])

  shopFooter.right = foot:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
  shopFooter.right:SetPoint("RIGHT", -12, 0)
  shopFooter.right:SetJustifyH("RIGHT")

  foot:SetScript("OnEnter", function(self)
    if GameTooltip and shopFooter._tipLines then
      GameTooltip:SetOwner(self, "ANCHOR_TOP")
      GameTooltip:AddLine("Shopping Summary", 0.95, 0.79, 0.36)
      for i = 1, #shopFooter._tipLines do
        GameTooltip:AddLine(shopFooter._tipLines[i], 0.85, 0.88, 0.93)
      end
      GameTooltip:Show()
    end
  end)
  foot:SetScript("OnLeave", function()
    if GameTooltip then GameTooltip:Hide() end
  end)

  mainFrame:Hide()
  return mainFrame
end

local function getOrCreateRouteRow(idx)
  local row = routeRows[idx]
  if row then
    return row
  end

  row = makeBox("Button", nil, routeScrollChild)
  row:SetWidth(LEFT_W - 26)
  row:SetHeight(44)
  row:RegisterForClicks("LeftButtonUp", "RightButtonUp")
  stylePanel(row, C.bgPanel, C.border)

  local bar = row:CreateTexture(nil, "OVERLAY")
  bar:SetWidth(3)
  bar:SetPoint("TOPLEFT", 1, -1)
  bar:SetPoint("BOTTOMLEFT", 1, 1)
  bar:Hide()
  row.accentBar = bar

  row.skillTxt = row:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
  applyCompactFont(row.skillTxt, 10.5)
  row.skillTxt:SetPoint("TOPLEFT", 8, -7)
  row.skillTxt:SetWidth(60)
  row.skillTxt:SetJustifyH("LEFT")
  row.skillTxt:SetWordWrap(false)

  row.nameTxt = row:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
  applyCompactFont(row.nameTxt, 11)
  row.nameTxt:SetPoint("TOPLEFT", 72, -6)
  row.nameTxt:SetWidth(242)
  row.nameTxt:SetJustifyH("LEFT")
  row.nameTxt:SetWordWrap(false)

  row.noteTxt = row:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
  applyCompactFont(row.noteTxt, 10)
  row.noteTxt:SetPoint("TOPLEFT", 72, -21)
  row.noteTxt:SetWidth(242)
  row.noteTxt:SetJustifyH("LEFT")
  row.noteTxt:SetWordWrap(true)

  row.qtyTxt = row:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
  applyCompactFont(row.qtyTxt, 10.5)
  row.qtyTxt:SetPoint("TOPLEFT", 320, -7)
  row.qtyTxt:SetWidth(50)
  row.qtyTxt:SetJustifyH("LEFT")

  row.matsTxt = row:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
  applyCompactFont(row.matsTxt, 10)
  row.matsTxt:SetPoint("TOPLEFT", 374, -6)
  row.matsTxt:SetWidth(122)
  row.matsTxt:SetJustifyH("LEFT")
  row.matsTxt:SetWordWrap(true)

  row.costTxt = row:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
  applyCompactFont(row.costTxt, 10.5)
  row.costTxt:SetPoint("TOPRIGHT", -8, -7)
  row.costTxt:SetWidth(76)
  row.costTxt:SetJustifyH("RIGHT")

  local pinBtn = makeFlatButton(row, 48, 20, "Pin", function(self)
    local parentRow = self:GetParent()
    local trainer = (parentRow._action and parentRow._action.trainer) or (parentRow._step and parentRow._step.trainer)
    if trainer and ns.Waypoints then
      local fac = ns.PlayerSync and ns.PlayerSync.GetPlayerFaction() or "alliance"
      ns.Waypoints.PinTrainer(trainer, fac, IsShiftKeyDown and IsShiftKeyDown())
    end
  end)
  pinBtn:SetPoint("RIGHT", -8, 0)
  pinBtn:SetActive(true, true)
  pinBtn:Hide()
  row.pinBtn = pinBtn

  row:SetScript("OnEnter", function(self)
    stylePanel(self, C.bgHover, C.borderHi)
    if GameTooltip and self._action and self._action.kind == "trainer" then
      local a = self._action
      local t = a.trainer
      GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
      GameTooltip:AddLine(a.title, 0.95, 0.79, 0.36)
      GameTooltip:AddLine(string.format("%s — %s (%s)", t.name, t.zone, t.coords or "see route"), 0.85, 0.88, 0.94, true)
      if t.extra then
        GameTooltip:AddLine(t.extra, 0.95, 0.79, 0.36, true)
      end
      if a.plan and a.plan.routeText then
        GameTooltip:AddLine(" ")
        GameTooltip:AddLine("Travel: " .. a.plan.routeText, 0.49, 0.83, 0.99, true)
      end
      if t.travelTip then
        GameTooltip:AddLine(" ")
        GameTooltip:AddLine(t.travelTip, 0.2, 0.83, 0.6, true)
      end
      GameTooltip:AddLine(" ")
      GameTooltip:AddLine("Click: Pin trainer on map & print route", 0.95, 0.79, 0.36)
      if a.plan and a.plan.transitHub then
        GameTooltip:AddLine("Shift-click: Pin departure boat/zeppelin hub", 0.65, 0.72, 0.82)
      end
      GameTooltip:Show()
      return
    end
    if GameTooltip and self._step then
      GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
      if self._step.resultItemId and GameTooltip.SetItemByID then
        GameTooltip:SetItemByID(self._step.resultItemId)
      else
        GameTooltip:AddLine(self._step.recipeName, 0.95, 0.79, 0.36)
      end
      GameTooltip:AddLine(" ")
      local castSec = (self._step.castTimeMs or 3000) / 1000
      GameTooltip:AddLine(
        string.format("Skill %d -> %d (Yellow %d / Grey %d) | Crafts: %dx (+/-%d) | %s (%.1fs/ea)",
          self._step.fromSkill, self._step.toSkill, self._step.yellowSkill or 0, self._step.greySkill or 0,
          self._step.crafts, math.floor((self._step.craftSigma or 0) + 0.5),
          ns.Pricing.FormatDuration(self._step.craftTimeMs or 0), castSec),
        0.8, 0.84, 0.9
      )
      if self._step.disenchant then
        local de = self._step.disenchant
        local fmtP = ns.Pricing.FormatCopperPlain
        if de.usedDe then
          GameTooltip:AddLine(
            string.format("DE (%s iLvl %d): %s vs %s vend (EV %s)",
              de.category, de.itemLevel, fmtP(de.riskAdjustedTotal), fmtP(de.vendorTotal), fmtP(de.expectedTotal)),
            0.2, 0.83, 0.6
          )
        else
          local reason = (de.skipReason == "small_batch_risk")
            and string.format("-1s floor %s < vend %s", fmtP(de.riskAdjustedTotal), fmtP(de.vendorTotal))
            or string.format("DE EV %s < vend %s", fmtP(de.evPerItem), fmtP(de.vendorPerItem))
          GameTooltip:AddLine(
            string.format("Keep vendor (%s iLvl %d): %s", de.category, de.itemLevel, reason),
            0.95, 0.79, 0.36
          )
        end
        if de.yields and #de.yields > 0 then
          local yParts = {}
          for yi = 1, #de.yields do
            local y = de.yields[yi]
            local qStr = (y.minQty == y.maxQty) and (tostring(y.minQty) .. "x") or (y.minQty .. "-" .. y.maxQty .. "x")
            yParts[#yParts + 1] = string.format("%d%% %s (%s @ %s)", math.floor(y.probability * 100 + 0.5), y.name, qStr, fmtP(y.unitAhNet))
          end
          GameTooltip:AddLine("DE drops: " .. table.concat(yParts, ", "), 0.65, 0.7, 0.8, true)
        end
      end
      GameTooltip:AddLine("Left-click: select in open TradeSkill window", 0.5, 0.55, 0.65)
      if self._step.resultItemId and self._step.resaleSource ~= "intermediate" then
        GameTooltip:AddLine("Right-click: cycle output mode (Auto / Keep / Vendor / DE / AH)", 0.95, 0.79, 0.36)
      end
      GameTooltip:Show()
    end
  end)

  row:SetScript("OnLeave", function(self)
    stylePanel(self, self._baseBg or C.bgPanel, self._baseBd or C.border)
    if GameTooltip then
      GameTooltip:Hide()
    end
  end)

  row:SetScript("OnClick", function(self, mouseBtn)
    if mouseBtn == "RightButton" then
      if self._step and self._step.resultItemId and self._step.resaleSource ~= "intermediate" and ns.CycleItemDisposition then
        local isDeElig = self._step.disenchant ~= nil
        ns.CycleItemDisposition(self._step.resultItemId, isDeElig, self._step.resultItemName or self._step.recipeName)
      end
      return
    end
    if self._action and self._action.kind == "trainer" and self._action.trainer and ns.Waypoints then
      local fac = ns.PlayerSync and ns.PlayerSync.GetPlayerFaction() or "alliance"
      ns.Waypoints.PinTrainer(self._action.trainer, fac, IsShiftKeyDown and IsShiftKeyDown())
      return
    end
    if self._step and ns.PlayerSync then
      local ok = ns.PlayerSync.SelectTradeSkillByName(self._step.recipeName, self._step.recipeId)
      if not ok and ns.Print then
        ns.Print("Open your profession window first to select: " .. self._step.recipeName)
      end
    end
  end)

  routeRows[idx] = row
  return row
end

local function getOrCreateShopRow(idx)
  local row = shopRows[idx]
  if row then
    return row
  end

  row = makeBox("Button", nil, shopScrollChild)
  row:SetWidth(RIGHT_W - 26)
  row:SetHeight(30)
  row:RegisterForClicks("LeftButtonUp", "RightButtonUp")
  stylePanel(row, C.bgPanel, C.bgPanel)

  local chk = makeBox("Button", nil, row)
  chk:SetSize(14, 14)
  chk:SetPoint("LEFT", 6, 0)
  stylePanel(chk, C.bgInset, C.borderHi)
  local chkTxt = chk:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
  applyCompactFont(chkTxt, 9.5)
  chkTxt:SetPoint("CENTER", 0, 0)
  chk.label = chkTxt
  chk:SetScript("OnClick", function(self)
    local item = self:GetParent()._item
    if item and ns.ToggleManualCheck then
      ns.ToggleManualCheck(item.itemId)
    end
  end)
  row.chk = chk

  row.leftTxt = row:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
  applyCompactFont(row.leftTxt, 10.5)
  row.leftTxt:SetPoint("TOPLEFT", 26, -4)
  row.leftTxt:SetWidth(182)
  row.leftTxt:SetJustifyH("LEFT")
  row.leftTxt:SetWordWrap(false)

  row.subTxt = row:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
  applyCompactFont(row.subTxt, 9.5)
  row.subTxt:SetPoint("TOPLEFT", 26, -17)
  row.subTxt:SetWidth(182)
  row.subTxt:SetJustifyH("LEFT")
  row.subTxt:SetWordWrap(false)

  row.rightTxt = row:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
  applyCompactFont(row.rightTxt, 10.5)
  row.rightTxt:SetPoint("TOPRIGHT", -6, -7)
  row.rightTxt:SetWidth(76)
  row.rightTxt:SetJustifyH("RIGHT")
  row.rightTxt:SetWordWrap(false)

  row:SetScript("OnEnter", function(self)
    if self._isHeader then
      return
    end
    stylePanel(self, C.bgHover, C.border)
    if GameTooltip and self._item then
      local eff = self._eff
      GameTooltip:SetOwner(self, "ANCHOR_LEFT")
      if self._item.itemId and GameTooltip.SetItemByID then
        GameTooltip:SetItemByID(self._item.itemId)
      else
        GameTooltip:AddLine(self._item.name, 1, 1, 1)
      end
      GameTooltip:AddLine(" ")
      if eff then
        local mailPart = eff.inMail > 0 and string.format(" + %d in mail", eff.inMail) or ""
        GameTooltip:AddLine(string.format("Owned: %d%s / %d needed", eff.owned, mailPart, eff.needed), 0.2, 0.83, 0.6)
      end
      if ns.PlayerSync and ns.PlayerSync.GetAltBreakdown then
        local alts = ns.PlayerSync.GetAltBreakdown(self._item.itemId)
        if alts and #alts > 0 then
          local aParts = {}
          for ai = 1, math.min(4, #alts) do
            aParts[#aParts + 1] = string.format("%s (%d)", alts[ai].name, alts[ai].count)
          end
          GameTooltip:AddLine("On alts: " .. table.concat(aParts, ", "), 0.49, 0.83, 0.99, true)
        end
      end
      if self._item.source == "ah" then
        GameTooltip:AddLine("Left-click at Auction House to search this item", 0.95, 0.79, 0.36)
      end
      GameTooltip:AddLine("Click checkbox or Right-click to sign off / uncheck", 0.55, 0.6, 0.7)
      GameTooltip:Show()
    end
  end)

  row:SetScript("OnLeave", function(self)
    if not self._isHeader then
      stylePanel(self, self._baseBg or C.bgPanel, self._baseBg or C.bgPanel)
    end
    if GameTooltip then
      GameTooltip:Hide()
    end
  end)

  row:SetScript("OnClick", function(self, mouseBtn)
    if self._isHeader or not self._item then
      return
    end
    if mouseBtn == "RightButton" then
      if ns.ToggleManualCheck then
        ns.ToggleManualCheck(self._item.itemId)
      end
      return
    end
    if self._item.source == "ah" and ns.PriceSource then
      ns.PriceSource.SearchItemInAH(self._item.name, self._item.itemId)
    end
  end)

  shopRows[idx] = row
  return row
end

--- Render the latest SolverResult and control states into the UI.
function UI.Render(result)
  if not mainFrame then
    return
  end

  -- Handle Empty Data Pack cleanly (zero errors, zero ads/URLs)
  if not ns.DataPackLoaded or not result then
    if emptyPackPanel then emptyPackPanel:Show() end
    if controls.wiz then controls.wiz:Hide() end
    if controls.kpiStrip then controls.kpiStrip:Hide() end
    if controls.phaseStrip then controls.phaseStrip:Hide() end
    if actionBanner then actionBanner:Hide() end
    if warningBanner then warningBanner:Hide() end
    if controls.leftPanel then controls.leftPanel:Hide() end
    if controls.rightPanel then controls.rightPanel:Hide() end
    if controls.priceLabel then controls.priceLabel:SetText("No Data Pack loaded") end
    if controls.priceDot then controls.priceDot:SetColorTexture(C.textMute[1], C.textMute[2], C.textMute[3], 1) end
    return
  end

  if emptyPackPanel then emptyPackPanel:Hide() end
  if controls.wiz then controls.wiz:Show() end
  if controls.kpiStrip then controls.kpiStrip:Show() end
  if controls.phaseStrip then controls.phaseStrip:Show() end
  if controls.leftPanel then controls.leftPanel:Show() end
  if controls.rightPanel then controls.rightPanel:Show() end
  ensureProfessionTabs()

  local opts = result.options
  local FormatCopper = ns.Pricing.FormatCopper
  local learned = ns.PlayerSync and ns.PlayerSync.GetLearnedProfessions() or {}
  local mySkill, myMaxSkill = nil, nil
  if ns.PlayerSync then
    mySkill, myMaxSkill = ns.PlayerSync.GetProfessionSkill(opts.profession)
  end

  -- Header status pill + scan button state
  local priceStatusKind = "snapshot"
  if ns.PriceSource then
    local statusText, statusKind = ns.PriceSource.GetStatusSummary()
    priceStatusKind = statusKind or "snapshot"
    controls.priceLabel:SetText(statusText)
    if statusKind == "live" then
      controls.priceDot:SetColorTexture(C.emerald[1], C.emerald[2], C.emerald[3], 1)
      if controls.pricePill then stylePanel(controls.pricePill, C.bgInset, C.border) end
    elseif statusKind == "scanning" or statusKind == "snapshot" then
      controls.priceDot:SetColorTexture(C.gold[1], C.gold[2], C.gold[3], 1)
      if controls.pricePill then stylePanel(controls.pricePill, C.bgInset, C.borderAu) end
    else
      controls.priceDot:SetColorTexture(C.textMute[1], C.textMute[2], C.textMute[3], 1)
      if controls.pricePill then stylePanel(controls.pricePill, C.bgInset, C.border) end
    end

    if ns.PriceSource.IsScanning() then
      controls.scanBtn.label:SetText("Stop Scan")
      controls.scanBtn:SetActive(true, true)
    elseif ns.PriceSource.IsAuctionHouseOpen() then
      controls.scanBtn.label:SetText("Scan AH")
      controls.scanBtn:SetActive(true, true)
    else
      controls.scanBtn.label:SetText("Scan AH")
      controls.scanBtn:SetActive(false, false)
    end
  end

  -- Count non-default advanced tweaks for the Options button badge
  local advCount = 0
  if (opts.workingOvertimeRank or 0) > 0 then advCount = advCount + 1 end
  if (opts.vendorDiscountPct or 0) > 0 then advCount = advCount + 1 end
  if opts.includeAhResale then advCount = advCount + 1 end
  if (opts.timeValueGoldPerHour or 0) > 0 then advCount = advCount + 1 end
  if opts.includeDisenchant then advCount = advCount + 1 end
  local savedOptsForHdr = getOpts()
  if savedOptsForHdr and savedOptsForHdr.autoStopCraft == false then advCount = advCount + 1 end
  if controls.optionsBtn then
    local arrow = optionsExpanded and "^" or "v"
    controls.optionsBtn.label:SetText(advCount > 0 and string.format("Options (%d)", advCount) or ("Options " .. arrow))
    controls.optionsBtn:SetActive(optionsExpanded or advCount > 0, optionsExpanded)
  end

  if controls.optPanel and controls.wiz then
    if optionsExpanded then
      controls.wiz:SetHeight(136)
      controls.optPanel:Show()
    else
      controls.wiz:SetHeight(68)
      controls.optPanel:Hide()
    end
  end

  if controls.miniBtn and ns.CraftCompanion then
    controls.miniBtn:SetActive(ns.CraftCompanion.IsMiniShown and ns.CraftCompanion.IsMiniShown() or false, true)
  end

  -- Row 1: Profession tabs
  for slug, btn in pairs(controls.profButtons) do
    btn:SetActive(slug == opts.profession, false)
    local pMetaTab = ns.PROFESSION_MAP and ns.PROFESSION_MAP[slug]
    local pTabName = pMetaTab and pMetaTab.name or slug
    if learned[slug] then
      btn.learnedDot:Show()
      btn._tooltip = string.format("%s — Learned on this character (%d/%d)", pTabName, learned[slug].skill, learned[slug].maxSkill)
    else
      btn.learnedDot:Hide()
      btn._tooltip = string.format("%s — Not learned on this character (planning mode)", pTabName)
    end
  end

  -- Row 2: Skill inputs, Auto chip, Alt Presets, Priority dial
  if not controls.fromBox:HasFocus() then
    controls.fromBox:SetText(tostring(opts.fromSkill))
  end
  if not controls.toBox:HasFocus() then
    controls.toBox:SetText(tostring(opts.toSkill))
  end
  local savedOpts = getOpts()
  controls.autoBtn:SetActive(savedOpts and savedOpts.autoSkill == true, false)

  for i = 1, #ns.ALT_PRESETS do
    local p = ns.ALT_PRESETS[i]
    local active = opts.fromSkill == p.fromSkill
      and opts.toSkill == p.toSkill
      and (p.id == "max-300" or opts.profession == p.profession)
    controls.presetButtons[p.id]:SetActive(active, true)
  end

  local activePrio = getActiveBalancePreset(opts)
  for id, btn in pairs(controls.priorityButtons) do
    btn:SetActive(id == activePrio, false)
  end

  -- Row 3: Fine-grained modifiers
  for id, btn in pairs(controls.greenButtons) do
    btn:SetActive(id == opts.greenTolerance, false)
  end
  for id, btn in pairs(controls.riskButtons) do
    btn:SetActive(id == opts.rngRisk, false)
  end

  local ot = opts.workingOvertimeRank or 0
  controls.overtimeBtn.label:SetText(string.format("Overtime %d/5", ot))
  controls.overtimeBtn._tooltip = string.format(
    "Forever Legacy Perk: Working Overtime %d/5 (+%d%% skill-up chance on yellow/green). Click to cycle.",
    ot,
    ot * 4
  )
  controls.overtimeBtn:SetActive(ot > 0, false)

  local vd = opts.vendorDiscountPct or 0
  controls.vendorBtn.label:SetText(vd > 0 and string.format("Rep -%d%%", vd) or "Rep 0%")
  controls.vendorBtn:SetActive(vd > 0, false)

  controls.trainerBtn:SetActive(opts.trainerOnly == true, false)
  controls.resaleBtn:SetActive(opts.includeAhResale == true, false)
  controls.bagsBtn:SetActive(opts.useBags == true, false)
  if controls.altsBtn then
    controls.altsBtn:SetActive(savedOpts and savedOpts.useAlts == true, false)
  end

  local tv = opts.timeValueGoldPerHour or 0
  for id, btn in pairs(controls.timeButtons) do
    btn:SetActive(id == tv, false)
  end
  local showDe = (opts.includeDisenchant == true)
  controls.deBtn:SetActive(showDe, false)
  if controls.deRiskLbl then
    if showDe then controls.deRiskLbl:Show() else controls.deRiskLbl:Hide() end
  end
  local activeDeRisk = opts.deRisk or "expected"
  for id, btn in pairs(controls.deRiskButtons) do
    btn:SetActive(id == activeDeRisk, false)
    if showDe then btn:Show() else btn:Hide() end
  end
  if controls.autoStopBtn then
    local autoStop = not savedOpts or savedOpts.autoStopCraft ~= false
    controls.autoStopBtn:SetActive(autoStop, false)
  end
  if controls.hideDoneBtn then
    controls.hideDoneBtn:SetActive(savedOpts and savedOpts.hideDoneShop == true, false)
  end

  -- KPI Strip
  local t = result.totals
  local deRec = t.deRecoveryValue or 0
  local totalSellBack = t.vendorSellBack + t.ahResaleValue + deRec
  local vendorPlusPat = t.vendorSuppliesCost + t.patternCost
  local displayNet = opts.useBags and t.outOfPocketNet or t.netCost

  if opts.useBags and t.bagSavings > 0 then
    kpiTexts.net.label:SetText("COST TO BUY")
  elseif opts.rngRisk == "safe" then
    kpiTexts.net.label:SetText("TOTAL COST (SAFE)")
  elseif opts.rngRisk == "worst" then
    kpiTexts.net.label:SetText("TOTAL COST (EXTRA)")
  else
    kpiTexts.net.label:SetText("TOTAL COST")
  end
  kpiTexts.net.value:SetText(FormatCopper(displayNet, { creditTone = displayNet < 0 }))

  kpiTexts.ah.value:SetText(FormatCopper(t.grossAhCost))
  kpiTexts.vendor.label:SetText(t.patternCost > 0 and "VENDOR & PATTERNS" or "VENDOR MATS")
  kpiTexts.vendor.value:SetText(FormatCopper(vendorPlusPat))

  local sellLabel = "GOLD BACK"
  if deRec > 0 and t.ahResaleValue > 0 then
    sellLabel = "BACK (VEND/DE/AH)"
  elseif deRec > 0 then
    sellLabel = "BACK (VEND & DE)"
  elseif t.ahResaleValue > 0 then
    sellLabel = "BACK (VEND & AH)"
  end
  kpiTexts.sellback.label:SetText(sellLabel)
  kpiTexts.sellback.value:SetText(
    FormatCopper(totalSellBack, { forceMinus = totalSellBack > 0, creditTone = totalSellBack > 0 })
  )

  kpiTexts.crafts.label:SetText("CRAFTS")
  local durTxt = ns.Pricing.FormatDuration(t.estimatedCraftTimeMs or 0)
  kpiTexts.crafts.value:SetText("|cffeef1f8" .. tostring(t.totalCrafts) .. "|r |cff7c8496~" .. durTxt .. "|r")

  -- Cashflow Phase Strip rendering
  local curBudget = savedOpts and tonumber(savedOpts.cashflowBudget) or 0
  if controls.budgetButtons then
    for bVal, bBtn in pairs(controls.budgetButtons) do
      bBtn:SetActive(bVal == curBudget, bVal ~= 0 and bVal == curBudget)
    end
  end
  local plan = result.phasePlan
  local activePhase, activePhaseIdx, totalPhases = nil, 1, 1
  if ns.GetActivePhase then
    activePhase, activePhaseIdx, totalPhases = ns.GetActivePhase(result)
  end
  local px = controls.phasePillsStartX or 340
  local maxPillX = FRAME_W - 260
  if plan and plan.phases and #plan.phases > 1 then
    for i = 1, #plan.phases do
      local ph = plan.phases[i]
      local pill = phasePills[i]
      if not pill then
        pill = makeFlatButton(phaseStrip, 66, 20, "P" .. tostring(i), function(self)
          if self._phaseIdx and ns.SetActivePhase then
            ns.SetActivePhase(self._phaseIdx)
          end
        end)
        phasePills[i] = pill
      end
      pill._phaseIdx = i
      local lbl = string.format("P%d:%d-%d", i, ph.fromSkill, ph.toSkill)
      local pw = math.max(54, #lbl * 6 + 10)
      if px + pw <= maxPillX then
        pill:SetWidth(pw)
        pill.label:SetText(lbl)
        pill._tooltip = string.format(
          "Phase %d (%d -> %d)\nUpfront buy: %s\nVendor back: -%s\nEst. bag slots: %d",
          i, ph.fromSkill, ph.toSkill,
          ns.Pricing.FormatCopperPlain(ph.spendCopper or 0),
          ns.Pricing.FormatCopperPlain(ph.sellBackCopper or 0),
          ph.peakBagSlots or 0
        )
        pill:ClearAllPoints()
        pill:SetPoint("LEFT", px, 0)
        pill:SetActive(i == activePhaseIdx, i == activePhaseIdx)
        pill:Show()
        px = px + pw + 3
      else
        pill:Hide()
      end
    end
    for i = #plan.phases + 1, #phasePills do
      phasePills[i]:Hide()
    end
    if controls.phaseSummaryTxt then
      local peakStr = ns.Pricing.FormatCopperPlain(plan.peakWalletCopper or 0)
      local fullStr = ns.Pricing.FormatCopperPlain(plan.allAtOnceCopper or 0)
      if plan.reachableSkill and plan.reachableSkill < opts.toSkill then
        controls.phaseSummaryTxt:SetText(string.format("|cfff2c95cReach %d/%d|r · Peak %s", plan.reachableSkill, opts.toSkill, peakStr))
      else
        controls.phaseSummaryTxt:SetText(string.format("|cff34d399Peak %s|r |cff7c8496(vs %s)|r", peakStr, fullStr))
      end
    end
  else
    for i = 1, #phasePills do
      phasePills[i]:Hide()
    end
    if controls.phaseSummaryTxt then
      controls.phaseSummaryTxt:SetText("|cff7c8496Pick Bag-Safe or a gold cap to split buy/vendor loops|r")
    end
  end

  -- Interactive Route Lock-In / Change-Warning Banner
  local showActionBanner = false
  if ns.pendingChange then
    showActionBanner = true
    local p = ns.pendingChange
    local mats = formatProtectedList(p.protectedMats)
    if p.isUnlockOnly then
      actionText:SetText("Locked Route has bought/owned mats (" .. mats .. ") — unlock to re-plan?")
      actionConfirmBtn.label:SetText("Confirm Unlock")
      actionCancelBtn.label:SetText("Keep Locked")
    elseif mats ~= "" then
      actionText:SetText(string.format("Route Locked: '%s' may strand mats (%s).", p.label or "change", mats))
      actionConfirmBtn.label:SetText("Unlock & Apply")
      actionCancelBtn.label:SetText("Keep Locked")
    else
      actionText:SetText(string.format("Route Locked: unlock to apply '%s'?", p.label or "change"))
      actionConfirmBtn.label:SetText("Unlock & Apply")
      actionCancelBtn.label:SetText("Keep Locked")
    end
  elseif ns.orphanWarning then
    showActionBanner = true
    local w = ns.orphanWarning
    local mats = formatProtectedList(w.items)
    actionText:SetText(string.format("Route changed (%s) — unused bought/owned mats: %s.", w.label or "filter", mats))
    actionConfirmBtn.label:SetText("Undo Change")
    actionCancelBtn.label:SetText("Keep New")
  elseif ns.lockedScanNotice then
    showActionBanner = true
    actionText:SetText(ns.lockedScanNotice)
    actionConfirmBtn.label:SetText("Unlock")
    actionCancelBtn.label:SetText("Dismiss")
  end

  -- Warnings, Pre-Flight Readiness & first-run sample-price nudge banner + dynamic layout anchoring
  local warnLines = {}
  if #result.gaps > 0 then
    local gParts = {}
    for i = 1, #result.gaps do
      gParts[#gParts + 1] = result.gaps[i].fromSkill .. "->" .. result.gaps[i].toSkill
    end
    warnLines[#warnLines + 1] = "Uncovered gaps: " .. table.concat(gParts, ", ") .. " (try Cheapest)."
  end
  if result.preFlightAlerts then
    for i = 1, math.min(2, #result.preFlightAlerts) do
      local al = result.preFlightAlerts[i]
      warnLines[#warnLines + 1] = type(al) == "table" and al.text or tostring(al)
    end
  end
  for i = 1, #result.warnings do
    warnLines[#warnLines + 1] = result.warnings[i]
  end
  if #warnLines == 0 and priceStatusKind == "snapshot" then
    warnLines[#warnLines + 1] = "Using sample prices - visit any Auctioneer and click Scan AH for your realm's live prices."
  end

  local wizH = optionsExpanded and 136 or 68
  local curY = -(52 + wizH + 8)
  if controls.kpiStrip then
    controls.kpiStrip:ClearAllPoints()
    controls.kpiStrip:SetPoint("TOPLEFT", 12, curY)
    controls.kpiStrip:SetPoint("TOPRIGHT", -12, curY)
  end
  curY = curY - 56 - 6
  if controls.phaseStrip then
    controls.phaseStrip:ClearAllPoints()
    controls.phaseStrip:SetPoint("TOPLEFT", 12, curY)
    controls.phaseStrip:SetPoint("TOPRIGHT", -12, curY)
  end
  curY = curY - 28 - 6

  if showActionBanner and actionBanner then
    actionBanner:ClearAllPoints()
    actionBanner:SetPoint("TOPLEFT", 12, curY)
    actionBanner:SetPoint("TOPRIGHT", -12, curY)
    actionBanner:Show()
    curY = curY - 28 - 4
  elseif actionBanner then
    actionBanner:Hide()
  end

  if #warnLines > 0 then
    warningText:SetText(table.concat(warnLines, "  |  "))
    warningBanner:ClearAllPoints()
    warningBanner:SetPoint("TOPLEFT", 12, curY)
    warningBanner:SetPoint("TOPRIGHT", -12, curY)
    warningBanner:Show()
    curY = curY - 24 - 4
  else
    warningBanner:Hide()
  end

  controls.leftPanel:ClearAllPoints()
  controls.leftPanel:SetPoint("TOPLEFT", 12, curY)
  controls.leftPanel:SetPoint("BOTTOMLEFT", 12, 12)

  -- Route Table Header + Lock Route + Override/Skipped Reset pills
  local pMeta = ns.PROFESSION_MAP and ns.PROFESSION_MAP[opts.profession]
  local pName = pMeta and pMeta.name or opts.profession
  local lockBadge = result.isLocked and " |cff34d399[LOCKED]|r" or ""
  routeHeaderTitle:SetText(string.format("%s Route (%d -> %d)%s", pName, opts.fromSkill, opts.toSkill, lockBadge))

  local hdrLeftAnchor = controls.lockBtn
  if controls.lockBtn then
    if result.isLocked then
      controls.lockBtn.label:SetText("Locked · Unlock")
      controls.lockBtn:SetWidth(96)
      controls.lockBtn:SetActive(true, true)
    else
      controls.lockBtn.label:SetText("Lock Route")
      controls.lockBtn:SetWidth(76)
      controls.lockBtn:SetActive(false, false)
    end
  end

  local ovCount = ns.CountItemDispositions and ns.CountItemDispositions() or 0
  if controls.resetOverridesBtn then
    if ovCount > 0 then
      controls.resetOverridesBtn.label:SetText(string.format("Reset (%d)", ovCount))
      controls.resetOverridesBtn:ClearAllPoints()
      controls.resetOverridesBtn:SetPoint("RIGHT", hdrLeftAnchor, "LEFT", -4, 0)
      controls.resetOverridesBtn:Show()
      hdrLeftAnchor = controls.resetOverridesBtn
    else
      controls.resetOverridesBtn:Hide()
    end
  end

  local skCount = ns.CountExcludedItems and ns.CountExcludedItems() or 0
  if controls.resetSkippedBtn then
    if skCount > 0 then
      controls.resetSkippedBtn.label:SetText(string.format("Skipped (%d)", skCount))
      controls.resetSkippedBtn:ClearAllPoints()
      controls.resetSkippedBtn:SetPoint("RIGHT", hdrLeftAnchor, "LEFT", -4, 0)
      controls.resetSkippedBtn:Show()
      hdrLeftAnchor = controls.resetSkippedBtn
    else
      controls.resetSkippedBtn:Hide()
    end
  end

  routeHeaderSub:ClearAllPoints()
  routeHeaderSub:SetPoint("RIGHT", hdrLeftAnchor, "LEFT", -8, 0)
  local timeTag = (tv > 0) and string.format(" | %dg/h", tv) or ""
  local factionTag = (opts.faction == "horde" and "Horde" or "Alliance") .. " | ~" .. durTxt .. timeTag
  if mySkill then
    local capStr = myMaxSkill and string.format("%d/%d", mySkill, myMaxSkill) or tostring(mySkill)
    local capWarn = (myMaxSkill and mySkill >= myMaxSkill and myMaxSkill < 300) and " |cfff2c95c(CAP!)|r" or ""
    routeHeaderSub:SetText(string.format("Skill: |cff34d399%s|r%s | %s", capStr, capWarn, factionTag))
  else
    routeHeaderSub:SetText(factionTag)
  end

  -- Build explicit action timeline (interleaving Trainer/Travel action rows with Craft steps)
  -- In manual planning mode (Auto OFF + player skill outside chosen range), show neutral planning view
  local trackSkill, trackMax = mySkill, myMaxSkill
  if savedOpts and savedOpts.autoSkill == false and mySkill and (mySkill < opts.fromSkill or mySkill >= opts.toSkill) then
    trackSkill, trackMax = nil, nil
  end
  local timeline = ns.BuildActionTimeline and ns.BuildActionTimeline(result, trackSkill, trackMax) or {}
  if #timeline == 0 then
    for i = 1, #result.steps do
      timeline[i] = {
        kind = "craft",
        step = result.steps[i],
        isCurrent = mySkill and mySkill >= result.steps[i].fromSkill and mySkill < result.steps[i].toSkill,
        isDone = mySkill and mySkill >= result.steps[i].toSkill,
      }
    end
  end

  -- Render Route & Action Rows
  local yOffset = 0
  for i = 1, #timeline do
    local act = timeline[i]
    local row = getOrCreateRouteRow(i)
    row._action = act

    if act.kind == "trainer" then
      row._step = nil
      local t = act.trainer
      local isCurrent = act.isCurrent
      local isDone = act.isDone

      if isCurrent then
        row._baseBg = { 0.165, 0.135, 0.055, 0.98 }
        row._baseBd = C.borderAu
        row.accentBar:SetColorTexture(C.gold[1], C.gold[2], C.gold[3], 1)
        row.accentBar:Show()
      elseif isDone then
        row._baseBg = { 0.055, 0.068, 0.095, 0.95 }
        row._baseBd = C.border
        row.accentBar:SetColorTexture(C.emerald[1], C.emerald[2], C.emerald[3], 0.6)
        row.accentBar:Show()
      else
        row._baseBg = { 0.095, 0.088, 0.072, 0.98 }
        row._baseBd = { 0.30, 0.25, 0.12, 0.85 }
        row.accentBar:SetColorTexture(C.gold[1], C.gold[2], C.gold[3], 0.7)
        row.accentBar:Show()
      end
      stylePanel(row, row._baseBg, row._baseBd)

      local badgePrefix = isDone and "|cff34d399* TRAIN|r" or "|cfff2c95cTRAIN|r"
      local atTag = act.atSkill and string.format("\n|cff7c8496at %d|r", act.atSkill) or ""
      row.skillTxt:SetText(badgePrefix .. atTag)

      row.nameTxt:SetWidth(424)
      local titleCol = isDone and "|cff7c8496" or "|cfff2c95c"
      row.nameTxt:SetText(titleCol .. act.title .. "|r  |cffcfd5e2— " .. t.name .. "|r")

      row.noteTxt:SetWidth(424)
      local detailLines = {}
      local wrappedLines = 0
      local locLine = string.format("%s (%s)%s", t.zone, t.coords or "map pin", t.extra and (" · " .. t.extra) or "")
      detailLines[#detailLines + 1] = "|cffcfd5e2" .. locLine .. "|r"
      wrappedLines = wrappedLines + math.max(1, math.ceil(#locLine / 72))

      if act.plan and act.plan.routeText then
        local rtLine = "Travel: " .. act.plan.routeText
        detailLines[#detailLines + 1] = "|cff7dd3fc" .. rtLine .. "|r"
        wrappedLines = wrappedLines + math.max(1, math.ceil(#rtLine / 72))
      end
      if t.travelTip then
        detailLines[#detailLines + 1] = "|cff34d399" .. t.travelTip .. "|r"
        wrappedLines = wrappedLines + math.max(1, math.ceil(#t.travelTip / 72))
      end
      row.noteTxt:SetText(table.concat(detailLines, "\n"))

      row.qtyTxt:SetText("")
      row.matsTxt:SetText("")
      row.costTxt:SetText("")

      if row.pinBtn then
        row.pinBtn._tooltip = act.plan
          and string.format("Pin %s (%s)\n%s\nLeft-click: pin trainer | Shift-click: pin boat/zeppelin\nNote: Trainer locations reflect Classic Era data.", t.name, t.zone, act.plan.routeText)
          or ("Pin " .. t.name)
        row.pinBtn:Show()
      end

      local rowH = math.max(46, 22 + wrappedLines * 13)
      row:SetHeight(rowH)
      row:ClearAllPoints()
      row:SetPoint("TOPLEFT", 0, -yOffset)
      row:Show()
      yOffset = yOffset + rowH + 2
    else
      local st = act.step
      row._step = st
      row.nameTxt:SetWidth(242)
      row.noteTxt:SetWidth(242)
      if row.pinBtn then
        row.pinBtn:Hide()
      end

      local isCurrent = act.isCurrent
      local isDone = act.isDone

      if isCurrent then
        row._baseBg = { 0.10, 0.125, 0.18, 1 }
        row._baseBd = C.border
        row.accentBar:SetColorTexture(C.gold[1], C.gold[2], C.gold[3], 1)
        row.accentBar:Show()
      elseif isDone then
        row._baseBg = { 0.055, 0.068, 0.095, 0.95 }
        row._baseBd = C.border
        row.accentBar:SetColorTexture(C.emerald[1], C.emerald[2], C.emerald[3], 0.6)
        row.accentBar:Show()
      else
        row._baseBg = (i % 2 == 0) and { 0.062, 0.076, 0.108, 0.98 } or C.bgPanel
        row._baseBd = C.border
        row.accentBar:Hide()
      end
      stylePanel(row, row._baseBg, row._baseBd)

      local prefix = isDone and "|cff34d399*|r " or ""
      row.skillTxt:SetText(string.format("%s|cffb9c1d2%d|r|cff596175->|r|cffb9c1d2%d|r", prefix, st.fromSkill, st.toSkill))

      local qtyTag = st.outputQuantity > 1 and string.format(" |cff8f99ad(%dx)|r", st.outputQuantity) or ""
      local dispTag = ""
      if st.disposition == "keep" then
        dispTag = " |cfff2c95c[KEEP]|r"
      elseif st.disposition == "vendor" then
        dispTag = " |cff7c8496[VEND]|r"
      elseif st.disposition == "de" then
        dispTag = " |cff34d399[DE]|r"
      elseif st.disposition == "ah" then
        dispTag = " |cff7dd3fc[AH]|r"
      elseif st.isBag and st.resaleSource ~= "ah" then
        dispTag = " |cfff2c95c[BAG]|r"
      end
      local nameColor = isDone and "|cff7c8496" or (isCurrent and "|cfff2c95c" or "|cffeef1f8")
      row.nameTxt:SetText(nameColor .. st.recipeName .. "|r" .. qtyTag .. dispTag)

      -- Craft notes (trainer & Theramore travel notes now have their own dedicated TRAIN action row)
      local noteLines = {}
      local wrappedLines = 0
      for ni = 1, #st.notes do
        local n = st.notes[ni]
        if n:sub(1, 6) ~= "Train " and n:sub(1, 14) ~= "Theramore tip:" and #noteLines < 3 then
          wrappedLines = wrappedLines + math.max(1, math.ceil(#n / 40))
          if n:find("tip:", 1, true) or n:sub(1, 12) == "Keep vendor " then
            noteLines[#noteLines + 1] = "|cfff2c95c" .. n .. "|r"
          elseif n:sub(1, 9) == "Mandatory" then
            noteLines[#noteLines + 1] = "|cff7dd3fc" .. n .. "|r"
          elseif n:find("0g waste", 1, true) or n:sub(1, 11) == "Disenchant " then
            noteLines[#noteLines + 1] = "|cff34d399" .. n .. "|r"
          else
            noteLines[#noteLines + 1] = "|cff80899d" .. n .. "|r"
          end
        end
      end
      row.noteTxt:SetText(table.concat(noteLines, "\n"))

      local stepDur = ns.Pricing.FormatDuration(st.craftTimeMs or 0)
      local subQty = "\n|cff6f788c~" .. stepDur .. "|r"
      local qtyMain = (st.extraCrafted and st.extraCrafted > 0)
        and string.format("|cffdce1ec%d|r|cff34d399+%d|r", st.crafts, st.extraCrafted)
        or ("|cffdce1ec" .. tostring(st.crafts) .. "x|r")
      row.qtyTxt:SetText(qtyMain .. subQty)

      -- Mats per craft
      local matLines = {}
      for mi = 1, #st.materials do
        local m = st.materials[mi]
        local tag = (m.source == "vendor" and " |cff748096(vend)|r")
          or (m.source == "crafted" and " |cff34d399(craft)|r")
          or ""
        matLines[#matLines + 1] = string.format("|cff7c8496%dx|r |cffcfd5e2%s|r%s", m.countPerCraft, m.name, tag)
      end
      row.matsTxt:SetText(table.concat(matLines, "\n"))

      -- Step Net Cost
      if st.resaleSource == "intermediate" and st.netCost == 0 then
        row.costTxt:SetText("|cff34d399Free|r\n|cff34d399(reused)|r")
      else
        local costLine = FormatCopper(st.netCost, { creditTone = st.netCost < 0 })
        if st.resaleCredit > 0 then
          local srcTag = (st.resaleSource == "ah" and "AH -")
            or (st.resaleSource == "de" and "DE -")
            or "Vend -"
          costLine = costLine .. "\n|cff6f788c" .. srcTag .. ns.Pricing.FormatCopperPlain(st.resaleCredit) .. "|r"
        end
        row.costTxt:SetText(costLine)
      end

      local rawMatH = (row.matsTxt.GetStringHeight and row.matsTxt:GetStringHeight()) or 0
      local rawNoteH = (row.noteTxt.GetStringHeight and row.noteTxt:GetStringHeight()) or 0
      local matHeight = math.max(math.max(1, #st.materials) * 13 + 12, math.ceil(rawMatH) + 12)
      local noteHeight = (wrappedLines > 0) and math.max(22 + wrappedLines * 13, math.ceil(rawNoteH) + 24) or 28
      local rowH = math.max(36, matHeight, noteHeight)
      row:SetHeight(rowH)
      row:ClearAllPoints()
      row:SetPoint("TOPLEFT", 0, -yOffset)
      row:Show()
      yOffset = yOffset + rowH + 2
    end
  end

  for i = #timeline + 1, #routeRows do
    routeRows[i]:Hide()
  end
  routeScrollChild:SetHeight(math.max(1, yOffset))

  -- Render Shopping List (Buy on AH + Buy from Vendor) with sign-off, in-mail tracking & Hide Done
  local sy = 0
  local sIdx = 0
  local hideDone = savedOpts and savedOpts.hideDoneShop == true

  local function addShopHeader(titleText, rightValue)
    sIdx = sIdx + 1
    local row = getOrCreateShopRow(sIdx)
    row._isHeader = true
    row._item = nil
    row._eff = nil
    row._baseBg = C.bgInset
    stylePanel(row, C.bgInset, C.border)
    row:SetHeight(24)
    row.chk:Hide()
    row.leftTxt:ClearAllPoints()
    row.leftTxt:SetPoint("TOPLEFT", 8, -6)
    row.leftTxt:SetWidth(200)
    row.leftTxt:SetText("|cff9ba3b4" .. titleText .. "|r")
    row.subTxt:SetText("")
    row.rightTxt:SetText(rightValue)
    row:ClearAllPoints()
    row:SetPoint("TOPLEFT", 0, -sy)
    row:Show()
    sy = sy + 26
  end

  local function addShopItem(item, eff)
    sIdx = sIdx + 1
    local row = getOrCreateShopRow(sIdx)
    row._isHeader = false
    row._item = item
    row._eff = eff
    row._baseBg = eff.isDone and C.bgInset or C.bgPanel
    stylePanel(row, row._baseBg, row._baseBg)
    row:SetHeight(30)

    row.chk:Show()
    if eff.isDone then
      stylePanel(row.chk, { 0.070, 0.235, 0.175, 0.65 }, { 0.204, 0.827, 0.600, 0.75 })
      row.chk.label:SetText("|cff34d399*|r")
    else
      stylePanel(row.chk, C.bgInset, C.borderHi)
      row.chk.label:SetText("")
    end

    row.leftTxt:ClearAllPoints()
    row.leftTxt:SetPoint("TOPLEFT", 26, -4)
    row.leftTxt:SetWidth(182)

    local qtyDisplay
    if eff.isDone then
      local mailTag = eff.inMail > 0 and " |cff7dd3fc(mail)|r" or ""
      qtyDisplay = string.format("|cff34d399%dx|r |cff7c8496%s|r%s", eff.needed, item.name, mailTag)
    elseif eff.have > 0 then
      qtyDisplay = string.format("|cfff2c95c%d|r|cff7c8496/%dx|r |cffcfd5e2%s|r", eff.remaining, eff.needed, item.name)
    else
      qtyDisplay = string.format("|cffe2e7f2%dx|r |cffcfd5e2%s|r", eff.needed, item.name)
    end
    row.leftTxt:SetText(qtyDisplay)

    local stacks = ""
    local effectiveQty = eff.isDone and 0 or eff.remaining
    if effectiveQty >= 20 then
      local stCount = math.floor((effectiveQty / 20) * 10 + 0.5) / 10
      stacks = string.format(" - %g stacks", stCount)
    end
    local extraTag = ""
    if eff.inMail > 0 and not eff.isDone then
      extraTag = string.format(" |cff7dd3fc(+%d mail)|r", eff.inMail)
    elseif eff.extraQty > 0 then
      extraTag = string.format(" |cfff2c95c(+%d)|r", eff.extraQty)
    end
    row.subTxt:SetText("|cff737c90" .. ns.Pricing.FormatCopperPlain(item.unitPrice) .. " ea" .. stacks .. "|r" .. extraTag)

    local costToShow = eff.remainingCost
    row.rightTxt:SetText(eff.isDone and "|cff34d399OK|r" or FormatCopper(costToShow, { muted = (costToShow == 0) }))
    row:ClearAllPoints()
    row:SetPoint("TOPLEFT", 0, -sy)
    row:Show()
    sy = sy + 31
  end

  local function renderShopSection(label, list)
    local pending = {}
    local done = {}
    local remTotal = 0
    for i = 1, #list do
      local it = list[i]
      local eff = ns.GetEffectiveShoppingItem and ns.GetEffectiveShoppingItem(it) or {
        itemId = it.itemId, needed = it.quantity, owned = it.owned or 0, inMail = 0, extraQty = 0,
        have = opts.useBags and (it.owned or 0) or 0,
        remaining = opts.useBags and it.toBuy or it.quantity,
        isDone = opts.useBags and (it.toBuy <= 0) or false,
        remainingCost = opts.useBags and it.remainingCost or it.totalCost,
      }
      if eff.isDone then
        done[#done + 1] = { item = it, eff = eff }
      else
        pending[#pending + 1] = { item = it, eff = eff }
        remTotal = remTotal + eff.remainingCost
      end
    end
    local countTag = (#done > 0) and string.format("%d/%d", #pending, #list) or tostring(#list)
    addShopHeader(string.format("%s (%s)", label, countTag), FormatCopper(remTotal, { muted = remTotal == 0 }))
    for i = 1, #pending do
      addShopItem(pending[i].item, pending[i].eff)
    end
    if not hideDone then
      for i = 1, #done do
        addShopItem(done[i].item, done[i].eff)
      end
    end
    return remTotal
  end

  local activeAhList, activeVendorList = result.ahShoppingList, result.vendorShoppingList
  if ns.GetActiveShoppingLists then
    activeAhList, activeVendorList = ns.GetActiveShoppingLists(result)
  end
  local phaseTag = (activePhase and totalPhases > 1) and string.format(" (P%d/%d)", activePhaseIdx, totalPhases) or ""
  local ahTotal = renderShopSection("BUY ON AH" .. phaseTag, activeAhList)
  local vendorTotal = renderShopSection("BUY FROM VENDOR" .. phaseTag, activeVendorList)

  for i = sIdx + 1, #shopRows do
    shopRows[i]:Hide()
  end
  shopScrollChild:SetHeight(math.max(1, sy))

  if controls.resetChecksBtn then
    if ns.HasShoppingOverrides and ns.HasShoppingOverrides() then
      controls.resetChecksBtn:Show()
    else
      controls.resetChecksBtn:Hide()
    end
  end

  -- Compact single-line Shopping footer (reconciled breakdown on hover!)
  local upfrontCash = ahTotal + vendorTotal
  local remainingNet = upfrontCash - totalSellBack
  if upfrontCash <= 0 then
    shopFooter.left:SetText("|cff34d399All mats ready!|r")
    shopFooter.right:SetText("")
  else
    shopFooter.left:SetText(opts.useBags and "Remaining to buy" or "Upfront gold needed")
    shopFooter.right:SetText(FormatCopper(upfrontCash))
  end
  local fmtP = ns.Pricing.FormatCopperPlain
  shopFooter._tipLines = {
    "Remaining to buy (AH + vendor): " .. fmtP(upfrontCash),
    "Gold back (vendor/DE/AH): -" .. fmtP(totalSellBack),
    "Net after selling crafts: " .. fmtP(remainingNet),
  }
end

function UI.Show()
  if not mainFrame then
    UI.Build()
  end
  if ForeverCraftCharDB then
    ForeverCraftCharDB.hasOpenedMain = true
  end
  if mainFrame then
    mainFrame:Show()
    triggerSolve()
  end
end

function UI.Hide()
  if mainFrame then
    mainFrame:Hide()
  end
end

function UI.Toggle()
  if not mainFrame then
    UI.Build()
  end
  if mainFrame then
    if mainFrame:IsShown() then
      mainFrame:Hide()
    else
      if ForeverCraftCharDB then
        ForeverCraftCharDB.hasOpenedMain = true
      end
      mainFrame:Show()
      triggerSolve()
    end
  end
end

function UI.IsShown()
  return mainFrame and mainFrame:IsShown() or false
end

function UI.ResetPosition()
  if mainFrame and UIParent then
    mainFrame:ClearAllPoints()
    mainFrame:SetPoint("CENTER", UIParent, "CENTER", 0, 20)
  end
end
