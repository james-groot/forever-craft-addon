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
local shopFooter = {}
local syncFeedbackSeq = 0

local FRAME_W = 960
local FRAME_H = 656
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

  local applyBtn = makeFlatButton(modalFrame, 128, 26, "Apply FC1 String", function()
    local text = editBox:GetText() or ""
    local decoded, err = ns.Codec.DecodeConfig(text)
    if not decoded then
      statusMsg:SetTextColor(0.95, 0.45, 0.45)
      statusMsg:SetText(err or "Invalid string")
      return
    end
    local opts = getOpts()
    if opts then
      for k, v in pairs(decoded) do
        opts[k] = v
      end
      opts.autoSkill = false
    end
    triggerSolve()
    modalFrame:Hide()
  end)
  applyBtn:SetPoint("BOTTOMRIGHT", -16, 14)
  applyBtn:SetActive(true, true)
  modalFrame.applyBtn = applyBtn

  local tsmModeBtn = makeFlatButton(modalFrame, 110, 26, "Show TSM List", function()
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

function UI.OpenModal(mode)
  local m = ensureModal()
  m.statusMsg:SetText("")
  if mode == "tsm" then
    m.title:SetText("|cfff2c95cTSM / Auctionator Shopping String|r")
    m.sub:SetText("Press Ctrl+C to copy exact AH items for TSM or Auctionator shopping lists.")
    local list = ns.lastResult and ns.lastResult.ahShoppingList or {}
    local str = ns.Codec.FormatTsmString(list)
    m.editBox:SetText(str ~= "" and str or "(No AH items needed)")
    m.applyBtn:Hide()
    m.tsmModeBtn:Hide()
  else
    m.title:SetText("|cfff2c95cSync Config with Forever Craft Web|r")
    m.sub:SetText("Copy this FC1 string to the website, or paste one from the site and click Apply.")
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

  local ioBtn = makeFlatButton(header, 88, 24, "Import/Export", function()
    UI.OpenModal("config")
  end, "Copy or paste an FC1 config string to sync with the Forever Craft website")
  ioBtn:SetPoint("RIGHT", closeBtn, "LEFT", -6, 0)

  local miniBtn = makeFlatButton(header, 46, 24, "Mini", function()
    if ns.CraftCompanion and ns.CraftCompanion.ToggleMini then
      ns.CraftCompanion.ToggleMini()
      if ns.lastResult then
        UI.Render(ns.lastResult)
      end
    end
  end, "Toggle compact floating Mini-HUD (current step + next step)")
  miniBtn:SetPoint("RIGHT", ioBtn, "LEFT", -6, 0)
  controls.miniBtn = miniBtn

  local syncBtn = makeFlatButton(header, 84, 24, "Sync Char", function(self)
    if ns.SyncCharacterToWizard then
      local info = ns.SyncCharacterToWizard(true, false)
      if info then
        syncFeedbackSeq = syncFeedbackSeq + 1
        local seq = syncFeedbackSeq
        self.label:SetText(info.matchedProf and "|cff34d399Synced!|r" or "|cfff2c95cBags Synced|r")
        self:SetActive(true, not info.matchedProf)
        if C_Timer and C_Timer.After then
          C_Timer.After(1.8, function()
            if seq == syncFeedbackSeq and self and self.label then
              self.label:SetText("Sync Char")
              self:SetActive(false, false)
            end
          end)
        end
      end
    end
  end, "Sync your current tab's live skill level (if learned), faction, and bags/bank without switching tabs")
  syncBtn:SetPoint("RIGHT", miniBtn, "LEFT", -6, 0)
  controls.syncBtn = syncBtn

  local scanBtn = makeFlatButton(header, 76, 24, "Scan AH", function()
    if ns.PriceSource then
      local opts = getOpts()
      local prof = opts and opts.profession or "tailoring"
      ns.PriceSource.StartScan(prof, IsShiftKeyDown and IsShiftKeyDown())
    end
  end, "Click at an Auctioneer for a live AH scan (Full scan when ready, or Shift-click for fast profession-only scan)")
  scanBtn:SetPoint("RIGHT", syncBtn, "LEFT", -6, 0)
  controls.scanBtn = scanBtn

  -- Live price source status pill
  local pricePill = makeBox("Frame", nil, header)
  pricePill:SetHeight(24)
  pricePill:SetWidth(205)
  pricePill:SetPoint("RIGHT", scanBtn, "LEFT", -8, 0)
  stylePanel(pricePill, C.bgInset, C.border)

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
  -- CONFIGURATION WIZARD STRIP (4 rows)
  --------------------------------------------------------------------
  local wiz = makeBox("Frame", nil, mainFrame)
  wiz:SetPoint("TOPLEFT", 12, -52)
  wiz:SetPoint("TOPRIGHT", -12, -52)
  wiz:SetHeight(132)
  stylePanel(wiz, C.bgPanel, C.border)

  -- Row 1: 8 Profession tabs
  controls.profButtons = {}
  local px = 10
  for i = 1, #ns.PROFESSIONS do
    local p = ns.PROFESSIONS[i]
    local w = math.max(76, #p.name * 7 + 22)
    local btn = makeFlatButton(wiz, w, 24, p.name, function()
      local opts = getOpts()
      if not opts then
        return
      end
      opts.profession = p.slug
      if opts.autoSkill and ns.PlayerSync then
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
    -- Subtle emerald indicator dot for professions learned on this character
    local dot = btn:CreateTexture(nil, "OVERLAY")
    dot:SetSize(5, 5)
    dot:SetPoint("TOPRIGHT", -4, -4)
    dot:SetColorTexture(C.emerald[1], C.emerald[2], C.emerald[3], 1)
    dot:Hide()
    btn.learnedDot = dot
    controls.profButtons[p.slug] = btn
    px = px + w + 5
  end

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
    opts.fromSkill = clamped
    opts.autoSkill = false
    if opts.toSkill <= clamped then
      opts.toSkill = math.min(300, clamped + 1)
    end
    triggerSolve()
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
    opts.toSkill = clamped
    if opts.fromSkill >= clamped then
      opts.fromSkill = math.max(1, clamped - 1)
    end
    triggerSolve()
  end, function()
    local opts = getOpts()
    return opts and opts.toSkill or 300
  end)
  toBox:SetPoint("LEFT", arrowLbl, "RIGHT", 5, 0)
  controls.toBox = toBox

  local autoBtn = makeFlatButton(wiz, 48, 22, "Auto", function()
    local opts = getOpts()
    if not opts then
      return
    end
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
    triggerSolve()
  end, "Auto-track your character's live skill level as you craft")
  autoBtn:SetPoint("LEFT", toBox, "RIGHT", 6, 0)
  controls.autoBtn = autoBtn

  -- Alt Presets
  controls.presetButtons = {}
  local anchor = autoBtn
  for i = 1, #ns.ALT_PRESETS do
    local preset = ns.ALT_PRESETS[i]
    local pw = math.max(66, #preset.shortLabel * 6 + 16)
    local pBtn = makeFlatButton(wiz, pw, 22, preset.shortLabel, function()
      local opts = getOpts()
      if not opts then
        return
      end
      if preset.id ~= "max-300" then
        opts.profession = preset.profession
      end
      opts.fromSkill = preset.fromSkill
      opts.toSkill = preset.toSkill
      opts.autoSkill = false
      triggerSolve()
    end, preset.note)
    pBtn:SetPoint("LEFT", anchor, "RIGHT", i == 1 and 12 or 4, 0)
    controls.presetButtons[preset.id] = pBtn
    anchor = pBtn
  end

  -- Priority segmented control (right-aligned on Row 2)
  controls.priorityButtons = {}
  local rightAnchor = nil
  for i = #ns.BALANCE_PRESETS, 1, -1 do
    local bp = ns.BALANCE_PRESETS[i]
    local bBtn = makeFlatButton(wiz, 68, 22, bp.label, function()
      local opts = getOpts()
      if not opts then
        return
      end
      opts.greenTolerance = bp.greenTolerance
      opts.trainerOnly = bp.trainerOnly
      opts.rngRisk = bp.rngRisk
      triggerSolve()
    end)
    if not rightAnchor then
      bBtn:SetPoint("TOPRIGHT", wiz, "TOPRIGHT", -10, -40)
    else
      bBtn:SetPoint("RIGHT", rightAnchor, "LEFT", -3, 0)
    end
    controls.priorityButtons[bp.id] = bBtn
    rightAnchor = bBtn
  end

  local prioLbl = wiz:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
  prioLbl:SetPoint("RIGHT", rightAnchor, "LEFT", -7, 0)
  prioLbl:SetText("Priority")
  prioLbl:SetTextColor(C.textMute[1], C.textMute[2], C.textMute[3])

  -- Row 3: Fine-Grained Modifiers (Green, RNG Risk, Overtime, Vendor, Trainer-only, AH resale, Use Bags)
  local r3x = 10
  local r3y = -72

  local greenLbl = wiz:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
  greenLbl:SetPoint("TOPLEFT", r3x, r3y - 4)
  greenLbl:SetText("Green:")
  greenLbl:SetTextColor(C.textMute[1], C.textMute[2], C.textMute[3])
  r3x = r3x + 42

  controls.greenButtons = {}
  local greenOpts = {
    { id = "none", label = "None", w = 44, tip = "Orange & high-yellow only (p >= 65%)" },
    { id = "light", label = "Light", w = 44, tip = "Light green allowed (p >= 25%)" },
    { id = "full", label = "Full", w = 38, tip = "Allow all green crafts for lowest gold cost" },
  }
  for i = 1, #greenOpts do
    local g = greenOpts[i]
    local btn = makeFlatButton(wiz, g.w, 22, g.label, function()
      local opts = getOpts()
      if opts then
        opts.greenTolerance = g.id
        triggerSolve()
      end
    end, g.tip)
    btn:SetPoint("TOPLEFT", r3x, r3y)
    controls.greenButtons[g.id] = btn
    r3x = r3x + g.w + 3
  end

  r3x = r3x + 8
  local riskLbl = wiz:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
  riskLbl:SetPoint("TOPLEFT", r3x, r3y - 4)
  riskLbl:SetText("RNG:")
  riskLbl:SetTextColor(C.textMute[1], C.textMute[2], C.textMute[3])
  r3x = r3x + 34

  controls.riskButtons = {}
  local riskOpts = {
    { id = "expected", label = "Expected", w = 62, tip = "Mean craft count (50th pct)" },
    { id = "safe", label = "+1s Safe", w = 60, tip = "Closed-loop +1 sigma bad-luck margin (~84th pct)" },
    { id = "worst", label = "+2s Worst", w = 64, tip = "Closed-loop +2 sigma bad-luck proof (~95th pct)" },
  }
  for i = 1, #riskOpts do
    local rk = riskOpts[i]
    local btn = makeFlatButton(wiz, rk.w, 22, rk.label, function()
      local opts = getOpts()
      if opts then
        opts.rngRisk = rk.id
        triggerSolve()
      end
    end, rk.tip)
    btn:SetPoint("TOPLEFT", r3x, r3y)
    controls.riskButtons[rk.id] = btn
    r3x = r3x + rk.w + 3
  end

  r3x = r3x + 8
  local overtimeBtn = makeFlatButton(wiz, 96, 22, "Overtime 5/5", function()
    local opts = getOpts()
    if opts then
      opts.workingOvertimeRank = (opts.workingOvertimeRank == 5) and 0 or ((opts.workingOvertimeRank or 0) + 1)
      triggerSolve()
    end
  end, "Forever Legacy Perk: Working Overtime (click to cycle 0-5 ranks = +0% to +20% skill-up chance)")
  overtimeBtn:SetPoint("TOPLEFT", r3x, r3y)
  controls.overtimeBtn = overtimeBtn
  r3x = r3x + 100

  local vendorBtn = makeFlatButton(wiz, 82, 22, "Vendor 0%", function()
    local opts = getOpts()
    if opts then
      local d = opts.vendorDiscountPct or 0
      opts.vendorDiscountPct = (d == 0 and 10) or (d == 10 and 20) or 0
      triggerSolve()
    end
  end, "Vendor discount from Honored (-10%) and/or Legacy Bartering (-10%). Click to cycle.")
  vendorBtn:SetPoint("TOPLEFT", r3x, r3y)
  controls.vendorBtn = vendorBtn
  r3x = r3x + 86

  local trainerBtn = makeFlatButton(wiz, 84, 22, "Trainer-only", function()
    local opts = getOpts()
    if opts then
      opts.trainerOnly = not opts.trainerOnly
      triggerSolve()
    end
  end, "Skip AH/vendor pattern hunting (auto-fills literal game gaps)")
  trainerBtn:SetPoint("TOPLEFT", r3x, r3y)
  controls.trainerBtn = trainerBtn
  r3x = r3x + 88

  local resaleBtn = makeFlatButton(wiz, 72, 22, "AH resale", function()
    local opts = getOpts()
    if opts then
      opts.includeAhResale = not opts.includeAhResale
      triggerSolve()
    end
  end, "Credit liquid consumables/bags/trade goods at AH price x 0.95")
  resaleBtn:SetPoint("TOPLEFT", r3x, r3y)
  controls.resaleBtn = resaleBtn
  r3x = r3x + 76

  local bagsBtn = makeFlatButton(wiz, 76, 22, "Use Bags", function()
    local opts = getOpts()
    if opts then
      opts.useBags = not opts.useBags
      triggerSolve()
    end
  end, "Subtract reagents already in your bags & cached bank from shopping list and out-of-pocket gold")
  bagsBtn:SetPoint("TOPLEFT", r3x, r3y)
  controls.bagsBtn = bagsBtn

  -- Row 4: Phase 2 (Time Value) + Phase 3 (Disenchant & DE Risk)
  local r4x = 10
  local r4y = -100

  local timeLbl = wiz:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
  timeLbl:SetPoint("TOPLEFT", r4x, r4y - 4)
  timeLbl:SetText("Time:")
  timeLbl:SetTextColor(C.textMute[1], C.textMute[2], C.textMute[3])
  r4x = r4x + 38

  controls.timeButtons = {}
  local timeOpts = {
    { id = 0, label = "Off", w = 36, tip = "Pure gold cost (ignore craft cast times)" },
    { id = 30, label = "30g/h", w = 46, tip = "Value crafting time at 30g/hour (0.5g/min)" },
    { id = 60, label = "60g/h", w = 46, tip = "Value crafting time at 60g/hour (1g/min) - fast crafts beat slow green grinds" },
    { id = 120, label = "120g/h", w = 52, tip = "Value crafting time at 120g/hour (2g/min)" },
  }
  for i = 1, #timeOpts do
    local tOpt = timeOpts[i]
    local btn = makeFlatButton(wiz, tOpt.w, 22, tOpt.label, function()
      local opts = getOpts()
      if opts then
        opts.timeValueGoldPerHour = tOpt.id
        triggerSolve()
      end
    end, tOpt.tip)
    btn:SetPoint("TOPLEFT", r4x, r4y)
    controls.timeButtons[tOpt.id] = btn
    r4x = r4x + tOpt.w + 3
  end

  r4x = r4x + 12
  local deBtn = makeFlatButton(wiz, 82, 22, "Disenchant", function()
    local opts = getOpts()
    if opts then
      opts.includeDisenchant = not opts.includeDisenchant
      triggerSolve()
    end
  end, "Compare vendor sell-back vs disenchanting BoE green/blue gear into enchanting mats (after 5% AH cut)")
  deBtn:SetPoint("TOPLEFT", r4x, r4y)
  controls.deBtn = deBtn
  r4x = r4x + 92

  local deRiskLbl = wiz:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
  deRiskLbl:SetPoint("TOPLEFT", r4x, r4y - 4)
  deRiskLbl:SetText("DE Risk:")
  deRiskLbl:SetTextColor(C.textMute[1], C.textMute[2], C.textMute[3])
  r4x = r4x + 54

  controls.deRiskButtons = {}
  local deRiskOpts = {
    { id = "expected", label = "Expected", w = 62, tip = "Mean disenchant EV after 5% AH cut" },
    { id = "safe", label = "Safe -1s", w = 62, tip = "Conservative EV - 1 sigma batch floor; falls back to vendor on small batches" },
  }
  for i = 1, #deRiskOpts do
    local dr = deRiskOpts[i]
    local btn = makeFlatButton(wiz, dr.w, 22, dr.label, function()
      local opts = getOpts()
      if opts then
        opts.deRisk = dr.id
        triggerSolve()
      end
    end, dr.tip)
    btn:SetPoint("TOPLEFT", r4x, r4y)
    controls.deRiskButtons[dr.id] = btn
    r4x = r4x + dr.w + 3
  end

  r4x = r4x + 12
  local autoStopBtn = makeFlatButton(wiz, 82, 22, "Stop Alert", function()
    local opts = getOpts()
    if opts then
      opts.autoStopCraft = not (opts.autoStopCraft ~= false)
      triggerSolve()
    end
  end, "Chime + center-screen banner + 1-click Stop Cast button when you ding the target skill for the next step")
  autoStopBtn:SetPoint("TOPLEFT", r4x, r4y)
  controls.autoStopBtn = autoStopBtn

  --------------------------------------------------------------------
  -- KPI STRIP (5 uniform cells)
  --------------------------------------------------------------------
  local kpiStrip = makeBox("Frame", nil, mainFrame)
  kpiStrip:SetPoint("TOPLEFT", 12, -192)
  kpiStrip:SetPoint("TOPRIGHT", -12, -192)
  kpiStrip:SetHeight(56)
  stylePanel(kpiStrip, C.bgPanel, C.border)

  local cellW = (FRAME_W - 24) / 5
  local kpiDefs = {
    { key = "net", label = "NET COST" },
    { key = "ah", label = "GROSS AH COST" },
    { key = "vendor", label = "VENDOR SUPPLIES" },
    { key = "sellback", label = "VENDOR SELL-BACK" },
    { key = "crafts", label = "EXPECTED CRAFTS" },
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

  -- Optional warning bar (hidden unless warnings/gaps exist)
  warningBanner = makeBox("Frame", nil, mainFrame)
  warningBanner:SetPoint("TOPLEFT", 12, -254)
  warningBanner:SetPoint("TOPRIGHT", -12, -254)
  warningBanner:SetHeight(24)
  stylePanel(warningBanner, C.bgGold, C.borderAu)
  warningText = warningBanner:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
  warningText:SetPoint("LEFT", 10, 0)
  warningText:SetPoint("RIGHT", -10, 0)
  warningText:SetJustifyH("LEFT")
  warningText:SetTextColor(C.gold[1], C.gold[2], C.gold[3])
  warningBanner:Hide()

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

  routeHeaderSub = leftHdr:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
  routeHeaderSub:SetPoint("RIGHT", -12, 0)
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
    { x = 270, text = "Y/G" },
    { x = 320, text = "QTY" },
    { x = 372, text = "MATS / CRAFT" },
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
  routeScroll:SetPoint("BOTTOMRIGHT", -24, 22)

  routeScrollChild = CreateFrame("Frame", nil, routeScroll)
  routeScrollChild:SetWidth(LEFT_W - 26)
  routeScrollChild:SetHeight(1)
  routeScroll:SetScrollChild(routeScrollChild)

  local routeFoot = makeBox("Frame", nil, leftPanel)
  routeFoot:SetPoint("BOTTOMLEFT", 0, 0)
  routeFoot:SetPoint("BOTTOMRIGHT", 0, 0)
  routeFoot:SetHeight(20)
  stylePanel(routeFoot, C.bgInset, C.border)

  local routeFootTxt = routeFoot:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
  routeFootTxt:SetPoint("LEFT", 10, 0)
  routeFootTxt:SetPoint("RIGHT", -10, 0)
  routeFootTxt:SetJustifyH("LEFT")
  routeFootTxt:SetTextColor(C.textMute[1], C.textMute[2], C.textMute[3])
  routeFootTxt:SetText("Trainer tiers/locations reflect Classic Era data — double-check your city trainer in WoW: Forever.")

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

  local tsmBtn = makeFlatButton(rightHdr, 44, 20, "TSM", function()
    UI.OpenModal("tsm")
  end, "Copy TSM / Auctionator exact shopping string")
  tsmBtn:SetPoint("RIGHT", -8, 0)

  local hideDoneBtn = makeFlatButton(rightHdr, 64, 20, "Hide Done", function()
    local opts = getOpts()
    if opts then
      opts.hideDoneShop = not (opts.hideDoneShop == true)
      if ns.RefreshAllViews then
        ns.RefreshAllViews()
      end
    end
  end, "Hide signed-off / already-owned items from the shopping list")
  hideDoneBtn:SetPoint("RIGHT", tsmBtn, "LEFT", -4, 0)
  controls.hideDoneBtn = hideDoneBtn

  local resetChecksBtn = makeFlatButton(rightHdr, 42, 20, "Reset", function()
    if ns.ClearManualChecks then
      ns.ClearManualChecks()
    end
  end, "Clear manual check-offs and +1 AH top-ups")
  resetChecksBtn:SetPoint("RIGHT", hideDoneBtn, "LEFT", -4, 0)
  resetChecksBtn:Hide()
  controls.resetChecksBtn = resetChecksBtn

  local shopScroll = CreateFrame("ScrollFrame", "ForeverCraftShopScroll", rightPanel, "UIPanelScrollFrameTemplate")
  shopScroll:SetPoint("TOPLEFT", 2, -32)
  shopScroll:SetPoint("BOTTOMRIGHT", -24, 72)

  shopScrollChild = CreateFrame("Frame", nil, shopScroll)
  shopScrollChild:SetWidth(RIGHT_W - 26)
  shopScrollChild:SetHeight(1)
  shopScroll:SetScrollChild(shopScrollChild)

  -- Shopping footer summary
  local foot = makeBox("Frame", nil, rightPanel)
  foot:SetPoint("BOTTOMLEFT", 0, 0)
  foot:SetPoint("BOTTOMRIGHT", 0, 0)
  foot:SetHeight(70)
  stylePanel(foot, C.bgInset, C.border)

  local function makeFootRow(yOff, leftLabel, isBold)
    local l = foot:CreateFontString(nil, "OVERLAY", isBold and "GameFontNormalSmall" or "GameFontHighlightSmall")
    l:SetPoint("TOPLEFT", 12, yOff)
    l:SetText(leftLabel)
    if isBold then
      l:SetTextColor(C.textMain[1], C.textMain[2], C.textMain[3])
    else
      l:SetTextColor(C.textMute[1], C.textMute[2], C.textMute[3])
    end
    local r = foot:CreateFontString(nil, "OVERLAY", isBold and "GameFontNormalSmall" or "GameFontHighlightSmall")
    r:SetPoint("TOPRIGHT", -12, yOff)
    r:SetJustifyH("RIGHT")
    return l, r
  end

  shopFooter.upfrontL, shopFooter.upfrontR = makeFootRow(-8, "Upfront (AH + vendor)", false)
  shopFooter.creditL, shopFooter.creditR = makeFootRow(-26, "Sell-back credit", false)
  shopFooter.netL, shopFooter.netR = makeFootRow(-46, "Net cost", true)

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
  row.nameTxt:SetWidth(194)
  row.nameTxt:SetJustifyH("LEFT")
  row.nameTxt:SetWordWrap(false)

  row.noteTxt = row:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
  applyCompactFont(row.noteTxt, 10)
  row.noteTxt:SetPoint("TOPLEFT", 72, -21)
  row.noteTxt:SetWidth(194)
  row.noteTxt:SetJustifyH("LEFT")
  row.noteTxt:SetWordWrap(true)

  row.ygTxt = row:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
  applyCompactFont(row.ygTxt, 10.5)
  row.ygTxt:SetPoint("TOPLEFT", 270, -7)
  row.ygTxt:SetWidth(46)
  row.ygTxt:SetJustifyH("LEFT")
  row.ygTxt:SetWordWrap(false)

  row.qtyTxt = row:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
  applyCompactFont(row.qtyTxt, 10.5)
  row.qtyTxt:SetPoint("TOPLEFT", 320, -7)
  row.qtyTxt:SetWidth(48)
  row.qtyTxt:SetJustifyH("LEFT")

  row.matsTxt = row:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
  applyCompactFont(row.matsTxt, 10)
  row.matsTxt:SetPoint("TOPLEFT", 372, -6)
  row.matsTxt:SetWidth(118)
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
        string.format("Skill %d -> %d | Crafts: %dx (exp %.1f +/- %.1f) | %s (%.1fs/ea)",
          self._step.fromSkill, self._step.toSkill, self._step.crafts, self._step.expectedCrafts, self._step.craftSigma,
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
      GameTooltip:AddLine("Click to select in open TradeSkill window", 0.5, 0.55, 0.65)
      GameTooltip:Show()
    end
  end)

  row:SetScript("OnLeave", function(self)
    stylePanel(self, self._baseBg or C.bgPanel, self._baseBd or C.border)
    if GameTooltip then
      GameTooltip:Hide()
    end
  end)

  row:SetScript("OnClick", function(self)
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
  if not mainFrame or not result then
    return
  end

  local opts = result.options
  local FormatCopper = ns.Pricing.FormatCopper
  local learned = ns.PlayerSync and ns.PlayerSync.GetLearnedProfessions() or {}
  local mySkill, myMaxSkill = nil, nil
  if ns.PlayerSync then
    mySkill, myMaxSkill = ns.PlayerSync.GetProfessionSkill(opts.profession)
  end

  -- Header status pill + scan button state
  if ns.PriceSource then
    local statusText, statusKind = ns.PriceSource.GetStatusSummary()
    controls.priceLabel:SetText(statusText)
    if statusKind == "live" then
      controls.priceDot:SetColorTexture(C.emerald[1], C.emerald[2], C.emerald[3], 1)
    elseif statusKind == "scanning" then
      controls.priceDot:SetColorTexture(C.gold[1], C.gold[2], C.gold[3], 1)
    else
      controls.priceDot:SetColorTexture(C.textMute[1], C.textMute[2], C.textMute[3], 1)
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
  controls.vendorBtn.label:SetText(vd > 0 and string.format("Vendor -%d%%", vd) or "Vendor 0%")
  controls.vendorBtn:SetActive(vd > 0, false)

  controls.trainerBtn:SetActive(opts.trainerOnly == true, false)
  controls.resaleBtn:SetActive(opts.includeAhResale == true, false)
  controls.bagsBtn:SetActive(opts.useBags == true, false)

  local tv = opts.timeValueGoldPerHour or 0
  for id, btn in pairs(controls.timeButtons) do
    btn:SetActive(id == tv, false)
  end
  controls.deBtn:SetActive(opts.includeDisenchant == true, false)
  local activeDeRisk = opts.deRisk or "expected"
  for id, btn in pairs(controls.deRiskButtons) do
    btn:SetActive(id == activeDeRisk, false)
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
    kpiTexts.net.label:SetText("OUT-OF-POCKET NET")
  elseif opts.rngRisk == "safe" then
    kpiTexts.net.label:SetText("NET COST (+1s)")
  elseif opts.rngRisk == "worst" then
    kpiTexts.net.label:SetText("NET COST (+2s)")
  else
    kpiTexts.net.label:SetText("NET COST")
  end
  kpiTexts.net.value:SetText(FormatCopper(displayNet, { creditTone = displayNet < 0 }))

  kpiTexts.ah.value:SetText(FormatCopper(t.grossAhCost))
  kpiTexts.vendor.label:SetText(t.patternCost > 0 and "VENDOR & PATTERNS" or "VENDOR SUPPLIES")
  kpiTexts.vendor.value:SetText(FormatCopper(vendorPlusPat))

  local sellLabel = "VENDOR SELL-BACK"
  if deRec > 0 and t.ahResaleValue > 0 then
    sellLabel = "SELL-BACK / DE / AH"
  elseif deRec > 0 then
    sellLabel = "SELL-BACK & DE"
  elseif t.ahResaleValue > 0 then
    sellLabel = "SELL-BACK & AH"
  end
  kpiTexts.sellback.label:SetText(sellLabel)
  kpiTexts.sellback.value:SetText(
    FormatCopper(totalSellBack, { forceMinus = totalSellBack > 0, creditTone = totalSellBack > 0 })
  )

  kpiTexts.crafts.label:SetText(opts.rngRisk == "expected" and "EXPECTED CRAFTS" or "BUFFERED CRAFTS")
  local durTxt = ns.Pricing.FormatDuration(t.estimatedCraftTimeMs or 0)
  local craftExtra = (t.routeSigmaCrafts >= 1)
    and string.format(" |cff7c8496+/-%d - %s|r", math.floor(t.routeSigmaCrafts + 0.5), durTxt)
    or string.format(" |cff7c8496%s|r", durTxt)
  kpiTexts.crafts.value:SetText("|cffeef1f8" .. tostring(t.totalCrafts) .. "|r" .. craftExtra)

  -- Warnings banner
  local warnLines = {}
  if #result.gaps > 0 then
    local gParts = {}
    for i = 1, #result.gaps do
      gParts[#gParts + 1] = result.gaps[i].fromSkill .. "->" .. result.gaps[i].toSkill
    end
    warnLines[#warnLines + 1] = "Uncovered gaps: " .. table.concat(gParts, ", ") .. " (try Cheapest)."
  end
  for i = 1, #result.warnings do
    warnLines[#warnLines + 1] = result.warnings[i]
  end

  if #warnLines > 0 then
    warningText:SetText(table.concat(warnLines, "  |  "))
    warningBanner:Show()
    controls.leftPanel:ClearAllPoints()
    controls.leftPanel:SetPoint("TOPLEFT", 12, -284)
    controls.leftPanel:SetPoint("BOTTOMLEFT", 12, 12)
  else
    warningBanner:Hide()
    controls.leftPanel:ClearAllPoints()
    controls.leftPanel:SetPoint("TOPLEFT", 12, -256)
    controls.leftPanel:SetPoint("BOTTOMLEFT", 12, 12)
  end

  -- Route Table Header
  local pMeta = ns.PROFESSION_MAP and ns.PROFESSION_MAP[opts.profession]
  local pName = pMeta and pMeta.name or opts.profession
  routeHeaderTitle:SetText(string.format("%s Route (%d -> %d)", pName, opts.fromSkill, opts.toSkill))
  local timeTag = (tv > 0) and string.format(" | %dg/h", tv) or ""
  local factionTag = (opts.faction == "horde" and "Horde" or "Alliance") .. " | ~" .. durTxt .. timeTag
  if mySkill then
    local capStr = myMaxSkill and string.format("%d/%d", mySkill, myMaxSkill) or tostring(mySkill)
    local capWarn = (myMaxSkill and mySkill >= myMaxSkill and myMaxSkill < 300) and " |cfff2c95c(CAP!)|r" or ""
    routeHeaderSub:SetText(string.format("Your skill: |cff34d399%s|r%s | %s", capStr, capWarn, factionTag))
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

      row.ygTxt:SetText("")
      row.qtyTxt:SetText("")
      row.matsTxt:SetText("")
      row.costTxt:SetText("")

      if row.pinBtn then
        row.pinBtn._tooltip = act.plan
          and string.format("Pin %s (%s)\n%s\nLeft-click: pin trainer | Shift-click: pin boat/zeppelin", t.name, t.zone, act.plan.routeText)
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
      row.nameTxt:SetWidth(194)
      row.noteTxt:SetWidth(194)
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
      local nameColor = isDone and "|cff7c8496" or (isCurrent and "|cfff2c95c" or "|cffeef1f8")
      row.nameTxt:SetText(nameColor .. st.recipeName .. "|r" .. qtyTag)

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

      row.ygTxt:SetText(string.format("|cffd9b44a%d|r|cff525a6c/|r|cff7c8496%d|r", st.yellowSkill, st.greySkill))

      local stepDur = ns.Pricing.FormatDuration(st.craftTimeMs or 0)
      local subQty = st.craftSigma >= 1
        and string.format("\n|cff6f788c+/-%d %s|r", math.floor(st.craftSigma + 0.5), stepDur)
        or ("\n|cff6f788c" .. stepDur .. "|r")
      local qtyMain = (st.extraCrafted and st.extraCrafted > 0)
        and string.format("|cffdce1ec%d|r|cff34d399+%d|r", st.crafts, st.extraCrafted)
        or ("|cffdce1ec" .. tostring(st.crafts) .. "x|r")
      row.qtyTxt:SetText(qtyMain .. subQty)

      -- Mats per craft
      local matLines = {}
      for mi = 1, #st.materials do
        local m = st.materials[mi]
        local tag = (m.source == "vendor" and " |cff748096v|r")
          or (m.source == "crafted" and " |cff34d399c|r")
          or ""
        matLines[#matLines + 1] = string.format("|cff7c8496%dx|r |cffcfd5e2%s|r%s", m.countPerCraft, m.name, tag)
      end
      row.matsTxt:SetText(table.concat(matLines, "\n"))

      -- Step Net Cost
      if st.resaleSource == "intermediate" and st.netCost == 0 then
        row.costTxt:SetText("|cff34d3990c|r\n|cff34d399reused|r")
      else
        local costLine = FormatCopper(st.netCost, { creditTone = st.netCost < 0 })
        if st.resaleCredit > 0 then
          local srcTag = (st.resaleSource == "ah" and "AH -")
            or (st.resaleSource == "de" and "DE -")
            or "vend -"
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
      row.chk.label:SetText("|cff34d399v|r")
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
      stacks = string.format(" - %g st", stCount)
    end
    local extraTag = ""
    if eff.inMail > 0 and not eff.isDone then
      extraTag = string.format(" |cff7dd3fc(+%dm)|r", eff.inMail)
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

  local ahTotal = renderShopSection("BUY ON AH", result.ahShoppingList)
  local vendorTotal = renderShopSection("BUY FROM VENDOR", result.vendorShoppingList)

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

  -- Shopping footer summary (reconciled so Row 1 - Row 2 == Row 3!)
  local upfrontCash = ahTotal + vendorTotal
  local remainingNet = upfrontCash - totalSellBack
  shopFooter.upfrontL:SetText(opts.useBags and "Remaining to buy (AH + vend)" or "Upfront gold (AH + vend)")
  shopFooter.upfrontR:SetText(FormatCopper(upfrontCash, { muted = true }))

  local footLbl = "Vendor sell-back"
  if deRec > 0 and t.ahResaleValue > 0 then
    footLbl = "Sell-back / DE / AH"
  elseif deRec > 0 then
    footLbl = "Sell-back & DE"
  elseif t.ahResaleValue > 0 then
    footLbl = "Sell-back & AH resale"
  end
  shopFooter.creditL:SetText(footLbl)
  shopFooter.creditR:SetText(FormatCopper(totalSellBack, { forceMinus = totalSellBack > 0, creditTone = totalSellBack > 0 }))

  shopFooter.netL:SetText(opts.useBags and "Remaining net (after sell)" or "Net cost")
  shopFooter.netR:SetText(FormatCopper(remainingNet, { creditTone = remainingNet < 0 }))
end

function UI.Show()
  if not mainFrame then
    UI.Build()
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
