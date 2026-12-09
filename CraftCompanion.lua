-- CraftCompanion.lua — Optional floating Mini-HUD (current + next step),
-- Professions/TradeSkill window companion bar, Auto-Stop on Overcraft,
-- and "Short 1 Ding" bad-RNG rescue helper.
local _, ns = ...

local CraftCompanion = {}
ns.CraftCompanion = CraftCompanion

local C = {
  bgCanvas  = { 0.055, 0.067, 0.090, 0.96 },
  bgPanel   = { 0.067, 0.082, 0.118, 0.98 },
  bgInset   = { 0.047, 0.059, 0.086, 1.00 },
  bgHover   = { 0.098, 0.120, 0.172, 1.00 },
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

local miniFrame = nil
local craftBar = nil
local craftBarDismissed = false
local isTradeSkillOpen = false

-- Tracking for Auto-Stop on Overcraft & dynamic banners
local lastSkillByProf = {}
local trackedStep = nil -- { profession, fromSkill, toSkill, recipeName, recipeId, nextRecipeName }
local alertState = {
  kind = nil, -- "stopped" | "rescue_bag" | "rescue_buy"
  text = "",
  expiresAt = 0,
  rescueRecipe = nil, -- { id, name }
  rescueStep = nil,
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
  applyCompactFont(fs, 10)
  fs:SetPoint("LEFT", 3, 0)
  fs:SetPoint("RIGHT", -3, 0)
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

--- Locate current active action (Trainer/Travel or Craft) and next action from the unified timeline.
local function findCurrentAndNextAction(result)
  if not result or not result.steps or #result.steps == 0 then
    return nil, nil, nil, nil
  end
  local opts = result.options
  local liveSkill, liveMaxSkill = nil, nil
  if ns.PlayerSync then
    liveSkill, liveMaxSkill = ns.PlayerSync.GetProfessionSkill(opts.profession)
  end

  local timeline = ns.BuildActionTimeline and ns.BuildActionTimeline(result, liveSkill, liveMaxSkill) or {}
  for i = 1, #timeline do
    if not timeline[i].isDone then
      return timeline[i], timeline[i + 1], liveSkill, liveMaxSkill
    end
  end
  return nil, nil, liveSkill, liveMaxSkill
end

--- Find a bag-ready 1-point bridge craft when player runs out of mats just shy of the next step.
local function findBagRescueRecipe(profession, skill, workingOvertimeRank)
  local recipes = ns.RecipesByProfession and ns.RecipesByProfession[profession]
  if not recipes or not ns.PlayerSync or not ns.Solver then
    return nil
  end
  local best = nil
  local bestProb = 0
  for i = 1, #recipes do
    local r = recipes[i]
    local p = ns.Solver.SkillUpProbability(r, skill, workingOvertimeRank or 0)
    if p >= 0.25 then
      local craftable = ns.PlayerSync.GetCraftableFromBags(r[6])
      if craftable >= 1 then
        local known = ns.PlayerSync.IsRecipeKnown(r[1])
        -- Prefer known (or trainer) recipes with highest skill-up probability
        if known ~= false then
          local score = p + (known == true and 0.5 or 0) + (r[9] == "trainer" and 0.1 or 0)
          if score > bestProb then
            bestProb = score
            best = { id = r[1], name = r[2], prob = p }
          end
        end
      end
    end
  end
  return best
end

--- Add 1 craft's missing materials for a step straight into the shopping list & AH drawer.
local function addOneCraftTopUp(step)
  if not step or not step.materials or not ns.PlayerSync or not ns.AddExtraTopUp then
    return
  end
  local bags = ns.PlayerSync.GetBagCounts()
  local added = {}
  for i = 1, #step.materials do
    local m = step.materials[i]
    local have = bags[m.itemId] or 0
    local short = math.max(0, (m.countPerCraft or 1) - have)
    if short > 0 then
      ns.AddExtraTopUp(m.itemId, short)
      added[#added + 1] = string.format("%dx %s", short, m.name)
    end
  end
  if ns.Print then
    if #added > 0 then
      ns.Print("Added +1 craft top-up to shopping list: " .. table.concat(added, ", "))
    else
      ns.Print("You already have enough mats in bags for 1 craft of " .. step.recipeName .. ".")
    end
  end
end

local function trySafeStopRepeat()
  -- Legacy Classic Era only (removed in WoW 11.0/12.0 / Forever 1.60.1).
  -- Never call protected SpellStopCasting() from an event/timer (causes ADDON_ACTION_BLOCKED).
  if type(StopTradeSkillRepeat) == "function" then
    pcall(StopTradeSkillRepeat)
    return true
  end
  return false
end

--- Called by Core.lua on skill-up events to alert immediately & stop overcrafting cleanly without taint!
function CraftCompanion.OnSkillChanged(profession, newSkill, reason)
  if not profession or not newSkill then
    return
  end
  local prevSkill = lastSkillByProf[profession]
  lastSkillByProf[profession] = newSkill

  if not prevSkill or newSkill <= prevSkill then
    return
  end

  local opts = ForeverCraftCharDB and ForeverCraftCharDB.options
  local autoStop = not opts or opts.autoStopCraft ~= false

  if trackedStep and trackedStep.profession == profession and prevSkill < trackedStep.toSkill and newSkill >= trackedStep.toSkill then
    local nextName = trackedStep.nextRecipeName
    local targetHit = trackedStep.toSkill
    local autoStoppedQueue = false

    if autoStop then
      autoStoppedQueue = trySafeStopRepeat()
    end

    if PlaySound and SOUNDKIT and SOUNDKIT.READY_CHECK then
      pcall(PlaySound, SOUNDKIT.READY_CHECK)
    end

    local nextHint = nextName and ("Switch to: " .. nextName) or "Route target reached!"
    alertState.kind = "stopped"
    alertState.text = string.format(
      "Hit %d! %s%s",
      targetHit,
      autoStoppedQueue and "Stopped craft · " or (autoStop and "STOP CRAFTING · " or ""),
      nextHint
    )
    alertState.expiresAt = (GetTime and GetTime() or 0) + 14
    alertState.rescueRecipe = nil
    alertState.rescueStep = nil

    if autoStop and UIErrorsFrame and UIErrorsFrame.AddMessage then
      pcall(
        UIErrorsFrame.AddMessage,
        UIErrorsFrame,
        string.format("Forever Craft: Hit %d! STOP CRAFTING — %s", targetHit, nextHint),
        0.204,
        0.827,
        0.600,
        1.0
      )
    end

    if ns.Print then
      ns.Print(string.format(
        "|cff34d399Target skill %d reached!|r %s%s",
        targetHit,
        autoStoppedQueue and "Auto-stopped crafting — " or (autoStop and "Stop crafting — " or ""),
        nextHint
      ))
    end
  end
end

local function evaluateShortOneDing(result, curStep, liveSkill)
  -- Don't overwrite a recent emerald Auto-Stop banner
  local now = GetTime and GetTime() or 0
  if alertState.kind == "stopped" and now < (alertState.expiresAt or 0) then
    return alertState
  end
  if alertState.kind == "stopped" and now >= (alertState.expiresAt or 0) then
    alertState.kind = nil
    alertState.text = ""
  end

  if not curStep or not liveSkill or not ns.PlayerSync then
    return nil
  end
  local ptsLeft = curStep.toSkill - liveSkill
  if ptsLeft <= 0 or ptsLeft > 3 then
    return nil
  end
  -- Only alert when the player actually has the profession learned & 0 craftable in bags right now
  local craftableNow = ns.PlayerSync.GetCraftableFromBags(curStep.materials)
  if craftableNow > 0 then
    return nil
  end

  -- Only trigger if player has started this step OR already opened their TradeSkill window
  if not isTradeSkillOpen and liveSkill <= curStep.fromSkill then
    return nil
  end

  local opts = result.options
  local bridge = findBagRescueRecipe(opts.profession, liveSkill, opts.workingOvertimeRank)
  if bridge then
    return {
      kind = "rescue_bag",
      text = string.format(
        "Short %d pt for %d! Bag craft: %s (%d%%)",
        ptsLeft,
        curStep.toSkill,
        bridge.name,
        math.floor(bridge.prob * 100 + 0.5)
      ),
      rescueRecipe = bridge,
      rescueStep = curStep,
    }
  end

  return {
    kind = "rescue_buy",
    text = string.format("Short %d pt for %d — out of mats for %s", ptsLeft, curStep.toSkill, curStep.recipeName),
    rescueRecipe = nil,
    rescueStep = curStep,
  }
end

----------------------------------------------------------------------
-- OPTIONAL FLOATING MINI-HUD (Current Step + Next Step)
----------------------------------------------------------------------
local function ensureMiniFrame()
  if miniFrame or not CreateFrame then
    return miniFrame
  end

  miniFrame = makeBox("Frame", "ForeverCraftMiniHUD", UIParent)
  miniFrame:SetSize(280, 114)
  miniFrame:SetPoint("TOPRIGHT", UIParent, "TOPRIGHT", -36, -180)
  miniFrame:SetFrameStrata("MEDIUM")
  miniFrame:SetClampedToScreen(true)
  miniFrame:EnableMouse(true)
  miniFrame:SetMovable(true)
  miniFrame:RegisterForDrag("LeftButton")
  miniFrame:SetScript("OnDragStart", miniFrame.StartMoving)
  miniFrame:SetScript("OnDragStop", function(self)
    self:StopMovingOrSizing()
    if ForeverCraftDB then
      local point, _, relPoint, x, y = self:GetPoint()
      ForeverCraftDB.miniPos = { point = point, relPoint = relPoint, x = x, y = y }
    end
  end)
  stylePanel(miniFrame, C.bgCanvas, C.borderHi)

  if ForeverCraftDB and ForeverCraftDB.miniPos then
    local p = ForeverCraftDB.miniPos
    miniFrame:ClearAllPoints()
    miniFrame:SetPoint(p.point or "TOPRIGHT", UIParent, p.relPoint or "TOPRIGHT", p.x or -36, p.y or -180)
  end

  -- Header (24px)
  local hdr = makeBox("Frame", nil, miniFrame)
  hdr:SetPoint("TOPLEFT", 1, -1)
  hdr:SetPoint("TOPRIGHT", -1, -1)
  hdr:SetHeight(24)
  stylePanel(hdr, C.bgPanel, C.border)

  local title = hdr:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
  applyCompactFont(title, 10.5)
  title:SetPoint("LEFT", 8, 0)
  title:SetWidth(186)
  title:SetJustifyH("LEFT")
  title:SetWordWrap(false)
  miniFrame.title = title

  local closeBtn = makeBtn(hdr, 18, 18, "X", function()
    CraftCompanion.HideMini()
  end, "Close Mini-HUD (/fc mini to reopen)")
  closeBtn:SetPoint("RIGHT", -4, 0)

  local fullBtn = makeBtn(hdr, 34, 18, "Full", function()
    if ns.UI then
      ns.UI.Show()
    end
  end, "Open full Forever Craft window")
  fullBtn:SetPoint("RIGHT", closeBtn, "LEFT", -3, 0)

  -- Current Step row
  local curBar = miniFrame:CreateTexture(nil, "OVERLAY")
  curBar:SetSize(3, 34)
  curBar:SetPoint("TOPLEFT", 6, -30)
  curBar:SetColorTexture(C.gold[1], C.gold[2], C.gold[3], 1)

  local curTitle = miniFrame:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
  applyCompactFont(curTitle, 11)
  curTitle:SetPoint("TOPLEFT", 14, -30)
  curTitle:SetWidth(182)
  curTitle:SetJustifyH("LEFT")
  curTitle:SetWordWrap(false)
  miniFrame.curTitle = curTitle

  local curSub = miniFrame:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
  applyCompactFont(curSub, 10)
  curSub:SetPoint("TOPLEFT", 14, -46)
  curSub:SetWidth(182)
  curSub:SetJustifyH("LEFT")
  curSub:SetWordWrap(false)
  curSub:SetTextColor(C.textMute[1], C.textMute[2], C.textMute[3])
  miniFrame.curSub = curSub

  local selBtn = makeBtn(miniFrame, 46, 20, "Select", function()
    if miniFrame._curStep and ns.PlayerSync then
      local ok = ns.PlayerSync.SelectTradeSkillByName(miniFrame._curStep.recipeName, miniFrame._curStep.recipeId)
      if not ok and ns.Print then
        ns.Print("Open your profession window first to select: " .. miniFrame._curStep.recipeName)
      end
    end
  end, "Select current step recipe in open profession window")
  selBtn:SetPoint("TOPRIGHT", -6, -34)
  selBtn:SetStyle(C.bgGold, C.borderAu, C.gold)
  miniFrame.selBtn = selBtn

  -- Divider
  local div = miniFrame:CreateTexture(nil, "ARTWORK")
  div:SetHeight(1)
  div:SetPoint("TOPLEFT", 6, -68)
  div:SetPoint("TOPRIGHT", -6, -68)
  div:SetColorTexture(C.border[1], C.border[2], C.border[3], 1)

  -- Next Step row
  local nextTxt = miniFrame:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
  applyCompactFont(nextTxt, 10)
  nextTxt:SetPoint("TOPLEFT", 10, -75)
  nextTxt:SetWidth(212)
  nextTxt:SetJustifyH("LEFT")
  nextTxt:SetWordWrap(false)
  nextTxt:SetTextColor(C.textSub[1], C.textSub[2], C.textSub[3])
  miniFrame.nextTxt = nextTxt

  local pinBtn = makeBtn(miniFrame, 38, 18, "Pin", function()
    if miniFrame._pinTrainer and ns.Waypoints then
      local fac = ns.PlayerSync and ns.PlayerSync.GetPlayerFaction() or "alliance"
      ns.Waypoints.PinTrainer(miniFrame._pinTrainer, fac, IsShiftKeyDown and IsShiftKeyDown())
    end
  end, "Pin trainer waypoint (Shift-click for boat/zeppelin hub)")
  pinBtn:SetPoint("TOPRIGHT", -6, -73)
  pinBtn:SetStyle(C.bgInset, C.borderAu, C.gold)
  pinBtn:Hide()
  miniFrame.pinBtn = pinBtn

  -- Optional Alert / Rescue line at bottom
  local alertTxt = miniFrame:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
  applyCompactFont(alertTxt, 10)
  alertTxt:SetPoint("BOTTOMLEFT", 10, 7)
  alertTxt:SetWidth(202)
  alertTxt:SetJustifyH("LEFT")
  alertTxt:SetWordWrap(false)
  miniFrame.alertTxt = alertTxt

  local rescueBtn = makeBtn(miniFrame, 56, 18, "+1 AH", function()
    local a = miniFrame._alert
    if not a then return end
    if a.kind == "rescue_bag" and a.rescueRecipe and ns.PlayerSync then
      ns.PlayerSync.SelectTradeSkillByName(a.rescueRecipe.name, a.rescueRecipe.id)
    elseif a.kind == "rescue_buy" and a.rescueStep then
      addOneCraftTopUp(a.rescueStep)
    end
  end, "Quick action for bad-RNG rescue")
  rescueBtn:SetPoint("BOTTOMRIGHT", -6, 5)
  rescueBtn:SetStyle(C.bgWarn, C.borderAu, C.gold)
  rescueBtn:Hide()
  miniFrame.rescueBtn = rescueBtn

  miniFrame:Hide()
  return miniFrame
end

----------------------------------------------------------------------
-- PROFESSIONS / TRADESKILL WINDOW COMPANION BAR
----------------------------------------------------------------------
local function ensureCraftBar()
  if craftBar or not CreateFrame then
    return craftBar
  end

  craftBar = makeBox("Frame", "ForeverCraftTradeSkillBar", UIParent)
  craftBar:SetSize(460, 44)
  craftBar:SetFrameStrata("HIGH")
  craftBar:SetFrameLevel(20)
  stylePanel(craftBar, C.bgCanvas, C.borderAu)

  local topTxt = craftBar:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
  applyCompactFont(topTxt, 10.5)
  topTxt:SetPoint("TOPLEFT", 10, -6)
  topTxt:SetJustifyH("LEFT")
  topTxt:SetWordWrap(false)
  craftBar.topTxt = topTxt

  local closeBtn = makeBtn(craftBar, 18, 18, "X", function()
    craftBarDismissed = true
    craftBar:Hide()
  end, "Hide companion bar for this session")
  closeBtn:SetPoint("TOPRIGHT", -5, -4)

  local stopBtn = makeBtn(craftBar, 74, 18, "Stop Alert", function()
    local opts = ForeverCraftCharDB and ForeverCraftCharDB.options
    if opts then
      opts.autoStopCraft = not (opts.autoStopCraft ~= false)
      CraftCompanion.Refresh(ns.lastResult)
    end
  end, "Alert + chime + 1-click secure Stop Cast when you hit the target skill for the next recipe")
  stopBtn:SetPoint("RIGHT", closeBtn, "LEFT", -4, 0)
  craftBar.stopBtn = stopBtn

  local selBtn = makeBtn(craftBar, 52, 18, "Select", function()
    if craftBar._curStep and ns.PlayerSync then
      ns.PlayerSync.SelectTradeSkillByName(craftBar._curStep.recipeName, craftBar._curStep.recipeId)
    end
  end, "Jump directly to the current Forever Craft step recipe")
  selBtn:SetPoint("RIGHT", stopBtn, "LEFT", -4, 0)
  selBtn:SetStyle(C.bgGold, C.borderAu, C.gold)
  craftBar.selBtn = selBtn

  local pinBtn = makeBtn(craftBar, 38, 18, "Pin", function()
    if craftBar._pinTrainer and ns.Waypoints then
      local fac = ns.PlayerSync and ns.PlayerSync.GetPlayerFaction() or "alliance"
      ns.Waypoints.PinTrainer(craftBar._pinTrainer, fac, IsShiftKeyDown and IsShiftKeyDown())
    end
  end, "Pin next trainer waypoint (Shift-click for boat/zeppelin hub)")
  pinBtn:SetPoint("RIGHT", selBtn, "LEFT", -4, 0)
  pinBtn:SetStyle(C.bgInset, C.borderAu, C.gold)
  pinBtn:Hide()
  craftBar.pinBtn = pinBtn

  topTxt:SetPoint("RIGHT", pinBtn, "LEFT", -6, 0)

  local botTxt = craftBar:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
  applyCompactFont(botTxt, 10)
  botTxt:SetPoint("BOTTOMLEFT", 10, 6)
  botTxt:SetJustifyH("LEFT")
  botTxt:SetWordWrap(false)
  botTxt:SetTextColor(C.textMute[1], C.textMute[2], C.textMute[3])
  craftBar.botTxt = botTxt

  -- Secure 1-click /stopcasting button (zero ADDON_ACTION_BLOCKED taint!) shown when overcraft alert triggers
  local secureStopBtn = makeBox("Button", "ForeverCraftSecureStopBtn", craftBar, "SecureActionButtonTemplate")
  secureStopBtn:SetSize(72, 18)
  secureStopBtn:SetPoint("BOTTOMRIGHT", -5, 4)
  stylePanel(secureStopBtn, C.bgEmerald, C.borderEm)
  if secureStopBtn.SetAttribute then
    pcall(secureStopBtn.SetAttribute, secureStopBtn, "type", "macro")
    pcall(secureStopBtn.SetAttribute, secureStopBtn, "macrotext", "/stopcasting")
  end
  local secLbl = secureStopBtn:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
  applyCompactFont(secLbl, 10)
  secLbl:SetPoint("CENTER", 0, 0)
  secLbl:SetText("|cff34d399Stop Cast|r")
  secureStopBtn:Hide()
  craftBar.secureStopBtn = secureStopBtn

  local rescueBtn = makeBtn(craftBar, 64, 18, "+1 to AH", function()
    local a = craftBar._alert
    if not a then return end
    if a.kind == "rescue_bag" and a.rescueRecipe and ns.PlayerSync then
      ns.PlayerSync.SelectTradeSkillByName(a.rescueRecipe.name, a.rescueRecipe.id)
    elseif a.kind == "rescue_buy" and a.rescueStep then
      addOneCraftTopUp(a.rescueStep)
    end
  end, "Rescue bad RNG when 1-3 points short of next recipe")
  rescueBtn:SetPoint("BOTTOMRIGHT", -5, 4)
  rescueBtn:SetStyle(C.bgWarn, C.borderAu, C.gold)
  rescueBtn:Hide()
  craftBar.rescueBtn = rescueBtn

  botTxt:SetPoint("RIGHT", secureStopBtn, "LEFT", -6, 0)

  craftBar:Hide()
  return craftBar
end

local function anchorCraftBar()
  if not craftBar then
    return
  end
  local host = ProfessionsFrame or TradeSkillFrame
  craftBar:ClearAllPoints()
  if host then
    craftBar:SetPoint("BOTTOMLEFT", host, "TOPLEFT", 0, 4)
    if host.GetWidth then
      local okW, hw = pcall(host.GetWidth, host)
      if okW and type(hw) == "number" and hw >= 380 and hw <= 960 then
        craftBar:SetWidth(math.min(620, hw))
      end
    end
  else
    craftBar:SetPoint("TOP", UIParent, "TOP", 0, -90)
  end
end

----------------------------------------------------------------------
-- PUBLIC API
----------------------------------------------------------------------
function CraftCompanion.ShowMini()
  ensureMiniFrame()
  if ForeverCraftCharDB then
    ForeverCraftCharDB.miniShown = true
  end
  if miniFrame then
    miniFrame:Show()
  end
  if not ns.lastResult and ns.RecomputeAndRender then
    ns.RecomputeAndRender()
  elseif ns.lastResult then
    CraftCompanion.Refresh(ns.lastResult)
  end
end

function CraftCompanion.HideMini()
  if ForeverCraftCharDB then
    ForeverCraftCharDB.miniShown = false
  end
  if miniFrame then
    miniFrame:Hide()
  end
end

function CraftCompanion.ToggleMini()
  if miniFrame and miniFrame:IsShown() then
    CraftCompanion.HideMini()
  else
    CraftCompanion.ShowMini()
  end
end

function CraftCompanion.IsMiniShown()
  return miniFrame and miniFrame:IsShown() or false
end

function CraftCompanion.ResetMiniPosition()
  if miniFrame and UIParent then
    miniFrame:ClearAllPoints()
    miniFrame:SetPoint("TOPRIGHT", UIParent, "TOPRIGHT", -36, -180)
  end
end

function CraftCompanion.IsActive()
  return CraftCompanion.IsMiniShown() or isTradeSkillOpen
end

function CraftCompanion.OnTradeSkillShow()
  isTradeSkillOpen = true
  craftBarDismissed = false
  if ns.lastResult then
    CraftCompanion.Refresh(ns.lastResult)
  end
end

function CraftCompanion.OnTradeSkillClosed()
  isTradeSkillOpen = false
  if craftBar then
    craftBar:Hide()
  end
end

function CraftCompanion.Refresh(result)
  if not result then
    return
  end
  local opts = result.options
  local curAct, nextAct, liveSkill, liveMaxSkill = findCurrentAndNextAction(result)
  local curStep = (curAct and curAct.kind == "craft") and curAct.step or nil

  -- Keep trackedStep updated for Overcraft alert boundary detection (knows when next action is a Trainer!)
  if curStep then
    local nextLabel = nil
    if nextAct then
      nextLabel = (nextAct.kind == "trainer") and nextAct.shortTitle or (nextAct.step and nextAct.step.recipeName)
    end
    trackedStep = {
      profession = opts.profession,
      fromSkill = curStep.fromSkill,
      toSkill = curStep.toSkill,
      recipeName = curStep.recipeName,
      recipeId = curStep.recipeId,
      nextRecipeName = nextLabel,
    }
    if liveSkill and not lastSkillByProf[opts.profession] then
      lastSkillByProf[opts.profession] = liveSkill
    end
  else
    trackedStep = nil
  end

  local activeAlert = evaluateShortOneDing(result, curStep, liveSkill)
  local pinTrainer = (curAct and curAct.kind == "trainer" and curAct.trainer)
    or (nextAct and nextAct.kind == "trainer" and nextAct.trainer)
    or nil
  local pMeta = ns.PROFESSION_MAP and ns.PROFESSION_MAP[opts.profession]
  local pName = pMeta and pMeta.name or opts.profession
  local skillLabel = liveSkill
    and (liveMaxSkill and string.format("%d/%d", liveSkill, liveMaxSkill) or string.format("%d/%d", liveSkill, opts.toSkill))
    or string.format("%d->%d", opts.fromSkill, opts.toSkill)

  -- 1. Render Floating Mini-HUD (if shown)
  if miniFrame and miniFrame:IsShown() then
    miniFrame._curStep = curStep
    miniFrame._pinTrainer = pinTrainer
    miniFrame._alert = activeAlert
    miniFrame.title:SetText(string.format("|cfff2c95cFC|r · %s |cff34d399%s|r", pName, skillLabel))

    if curAct and curAct.kind == "trainer" then
      local t = curAct.trainer
      miniFrame.curTitle:SetText("|cfff2c95c" .. curAct.title .. "|r")
      miniFrame.curSub:SetText(string.format("%s — %s", t.name, t.zone))
      miniFrame.selBtn:Hide()
    elseif curStep then
      local bagCan = ns.PlayerSync and ns.PlayerSync.GetCraftableFromBags(curStep.materials) or 0
      miniFrame.curTitle:SetText("|cfff2c95c" .. curStep.recipeName .. "|r")
      miniFrame.curSub:SetText(string.format("%d->%d · ~%dx (bags: %d)", curStep.fromSkill, curStep.toSkill, curStep.crafts, bagCan))
      miniFrame.selBtn:Show()
    else
      miniFrame.curTitle:SetText("|cff34d399Route Complete!|r")
      miniFrame.curSub:SetText(string.format("Reached target %d in %s", opts.toSkill, pName))
      miniFrame.selBtn:Hide()
    end

    if nextAct and nextAct.kind == "trainer" then
      miniFrame.nextTxt:SetText("|cfff2c95cNext:|r " .. nextAct.shortTitle .. " — " .. nextAct.trainer.zone)
    elseif nextAct and nextAct.step then
      miniFrame.nextTxt:SetText(string.format("|cff7c8496Next:|r %d->%d %s", nextAct.step.fromSkill, nextAct.step.toSkill, nextAct.step.recipeName))
    else
      miniFrame.nextTxt:SetText("|cff7c8496Final step of this route|r")
    end

    if pinTrainer then
      miniFrame.pinBtn:Show()
      if ns.Waypoints then
        local fac = ns.PlayerSync and ns.PlayerSync.GetPlayerFaction() or "alliance"
        local plan = ns.Waypoints.BuildTrainerPlan(pinTrainer, fac)
        miniFrame.pinBtn._tooltip = plan and ("Pin " .. pinTrainer.name .. "\n" .. plan.routeText .. "\n(Shift-click for boat/zeppelin hub)") or "Pin trainer"
      end
    else
      miniFrame.pinBtn:Hide()
    end

    if activeAlert then
      miniFrame:SetHeight(118)
      if activeAlert.kind == "stopped" then
        miniFrame.alertTxt:SetText("|cff34d399" .. activeAlert.text .. "|r")
        miniFrame.rescueBtn:Hide()
      elseif activeAlert.kind == "rescue_bag" then
        miniFrame.alertTxt:SetText("|cfff2c95c" .. activeAlert.text .. "|r")
        miniFrame.rescueBtn.label:SetText("Select")
        miniFrame.rescueBtn:Show()
      else
        miniFrame.alertTxt:SetText("|cfff2c95c" .. activeAlert.text .. "|r")
        miniFrame.rescueBtn.label:SetText("+1 AH")
        miniFrame.rescueBtn:Show()
      end
    else
      miniFrame:SetHeight(98)
      miniFrame.alertTxt:SetText("")
      miniFrame.rescueBtn:Hide()
    end
  end

  -- 2. Render Professions / TradeSkill Companion Bar (if open & matching tracked profession)
  if isTradeSkillOpen and not craftBarDismissed then
    local openSlug = ns.PlayerSync and ns.PlayerSync.GetOpenProfessionSlug() or nil
    if openSlug and openSlug ~= opts.profession then
      if craftBar then craftBar:Hide() end
      return
    end
    local bar = ensureCraftBar()
    if not bar then
      return
    end
    anchorCraftBar()
    bar._curStep = curStep
    bar._pinTrainer = pinTrainer
    bar._alert = activeAlert

    local savedOpts = ForeverCraftCharDB and ForeverCraftCharDB.options
    local autoStop = not savedOpts or savedOpts.autoStopCraft ~= false
    if autoStop then
      bar.stopBtn.label:SetText("StopAlert ON")
      bar.stopBtn:SetStyle(C.bgEmerald, C.borderEm, C.emerald)
    else
      bar.stopBtn.label:SetText("StopAlert OFF")
      bar.stopBtn:SetStyle(C.bgInset, C.border, C.textMute)
    end

    if curAct and curAct.kind == "trainer" then
      bar.topTxt:SetText(string.format("|cfff2c95cFC TRAIN:|r %s — %s (%s)", curAct.title, curAct.trainer.name, curAct.trainer.zone))
      bar.selBtn:Hide()
    elseif curStep then
      local bagCan = ns.PlayerSync and ns.PlayerSync.GetCraftableFromBags(curStep.materials) or 0
      bar.topTxt:SetText(string.format("|cfff2c95cFC:|r %s (%d->%d) · ~%dx (bags %d)", curStep.recipeName, curStep.fromSkill, curStep.toSkill, curStep.crafts, bagCan))
      bar.selBtn:Show()
    else
      bar.topTxt:SetText("|cff34d399FC: Target skill " .. tostring(opts.toSkill) .. " reached!|r")
      bar.selBtn:Hide()
    end

    if pinTrainer then
      bar.pinBtn:Show()
    else
      bar.pinBtn:Hide()
    end

    if activeAlert then
      if activeAlert.kind == "stopped" then
        bar.botTxt:SetText("|cff34d399" .. activeAlert.text .. "|r")
        bar.rescueBtn:Hide()
        if bar.secureStopBtn and not (InCombatLockdown and InCombatLockdown()) then
          bar.secureStopBtn:Show()
        end
      elseif activeAlert.kind == "rescue_bag" then
        bar.botTxt:SetText("|cfff2c95c" .. activeAlert.text .. "|r")
        bar.rescueBtn.label:SetText("Select")
        bar.rescueBtn:Show()
        if bar.secureStopBtn and not (InCombatLockdown and InCombatLockdown()) then
          bar.secureStopBtn:Hide()
        end
      else
        bar.botTxt:SetText("|cfff2c95c" .. activeAlert.text .. "|r")
        bar.rescueBtn.label:SetText("+1 to AH")
        bar.rescueBtn:Show()
        if bar.secureStopBtn and not (InCombatLockdown and InCombatLockdown()) then
          bar.secureStopBtn:Hide()
        end
      end
    elseif curAct and curAct.kind == "trainer" and curAct.plan then
      bar.botTxt:SetText("|cff7dd3fcTravel:|r " .. curAct.plan.routeText)
      bar.rescueBtn:Hide()
      if bar.secureStopBtn and not (InCombatLockdown and InCombatLockdown()) then
        bar.secureStopBtn:Hide()
      end
    elseif nextAct and nextAct.kind == "trainer" then
      bar.botTxt:SetText("|cfff2c95cNext:|r " .. nextAct.shortTitle .. " — " .. nextAct.trainer.zone)
      bar.rescueBtn:Hide()
      if bar.secureStopBtn and not (InCombatLockdown and InCombatLockdown()) then
        bar.secureStopBtn:Hide()
      end
    elseif nextAct and nextAct.step then
      bar.botTxt:SetText(string.format("Next: %d->%d %s", nextAct.step.fromSkill, nextAct.step.toSkill, nextAct.step.recipeName))
      bar.rescueBtn:Hide()
      if bar.secureStopBtn and not (InCombatLockdown and InCombatLockdown()) then
        bar.secureStopBtn:Hide()
      end
    else
      bar.botTxt:SetText("Final step — chime & alert will trigger on ding.")
      bar.rescueBtn:Hide()
      if bar.secureStopBtn and not (InCombatLockdown and InCombatLockdown()) then
        bar.secureStopBtn:Hide()
      end
    end

    bar:Show()
  elseif craftBar then
    craftBar:Hide()
  end
end

function CraftCompanion.Init()
  -- Events are coordinated through PlayerSync & Core.lua so zero duplicate handlers exist.
end
