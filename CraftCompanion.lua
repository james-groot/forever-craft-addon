-- CraftCompanion.lua — Optional floating Mini-HUD (current + next step),
-- Professions/TradeSkill window companion bar, Auto-Stop on Overcraft,
-- and "Short 1 Ding" bad-RNG rescue helper.
local _, ns = ...

local CraftCompanion = {}
ns.CraftCompanion = CraftCompanion

local C = {
  bgCanvas  = { 0.078, 0.063, 0.051, 0.97 }, -- #14100d warm dark soot shell
  bgPanel   = { 0.098, 0.075, 0.055, 0.98 }, -- #19130e warm dark bronze slat
  bgInset   = { 0.051, 0.039, 0.031, 1.00 }, -- #0d0a08 recessed soot well
  bgHover   = { 0.175, 0.130, 0.088, 1.00 }, -- warm bronze hover
  bgGold    = { 0.431, 0.098, 0.094, 0.96 }, -- #6e1918 matte wine-claret primary
  bgEmerald = { 0.090, 0.255, 0.120, 0.92 }, -- warm uncommon green confirm
  bgWarn    = { 0.310, 0.175, 0.055, 0.85 }, -- amber caution
  border    = { 0.245, 0.195, 0.140, 1.00 }, -- subtle dark bronze
  borderHi  = { 0.416, 0.329, 0.208, 1.00 }, -- #6a5435 antique bronze
  borderAu  = { 0.949, 0.788, 0.361, 0.78 }, -- #f2c95c warm gold
  borderEm  = { 0.243, 0.878, 0.243, 0.75 }, -- #3ee03e uncommon green
  textMain  = { 0.922, 0.890, 0.827 },       -- #ebe3d3 warm parchment
  textSub   = { 0.784, 0.753, 0.706 },       -- #c8c0b4
  textMute  = { 0.643, 0.620, 0.588 },       -- #a49e96
  gold      = { 0.949, 0.788, 0.361 },       -- #f2c95c
  emerald   = { 0.243, 0.878, 0.243 },       -- #3ee03e
}

local SOLID_BACKDROP = {
  bgFile = "Interface\\Buttons\\WHITE8x8",
  edgeFile = "Interface\\Buttons\\WHITE8x8",
  edgeSize = 1,
  insets = { left = 1, right = 1, top = 1, bottom = 1 },
}

local miniFrame = nil
local craftBar = nil
local combatFrame = nil
local craftBarDismissed = false
local isTradeSkillOpen = false
local pendingCombatRefresh = false
local lastTopUpAt = 0
local alertExpireSeq = 0

-- Tracking for Stop Alert boundary detection & dynamic banners
local lastSkillByProf = {}
local trackedStep = nil -- { profession, fromSkill, toSkill, recipeName, recipeId, nextRecipeName, extraCrafted }
local alertState = {
  kind = nil, -- "stopped" | "keep_crafting" | "rescue_bag" | "rescue_buy"
  text = "",
  expiresAt = 0,
  rescueRecipe = nil, -- { id, name }
  rescueStep = nil,
  keepRecipe = nil, -- { id, name, qty }
}

local function inCombat()
  return InCombatLockdown and InCombatLockdown() == true or false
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
  local savedOpts = ForeverCraftCharDB and ForeverCraftCharDB.options
  local liveSkill, liveMaxSkill = nil, nil
  if ns.PlayerSync then
    liveSkill, liveMaxSkill = ns.PlayerSync.GetProfessionSkill(opts.profession)
  end

  local trackSkill, trackMax = liveSkill, liveMaxSkill
  if savedOpts and savedOpts.autoSkill == false and liveSkill and (liveSkill < opts.fromSkill or liveSkill >= opts.toSkill) then
    trackSkill, trackMax = nil, nil
  end

  local timeline = ns.BuildActionTimeline and ns.BuildActionTimeline(result, trackSkill, trackMax) or {}
  for i = 1, #timeline do
    if not timeline[i].isDone then
      return timeline[i], timeline[i + 1], trackSkill, trackMax
    end
  end
  return nil, nil, trackSkill, trackMax
end

--- Scale remaining crafts for a step based on liveSkill (prevents overcrafting on locked routes!).
local function computeRemainingCrafts(st, liveSkill, opts)
  if not st then
    return 0
  end
  local crafts = st.crafts or 0
  local extra = st.extraCrafted or 0
  local fromS = st.fromSkill or 0
  local toS = st.toSkill or 0

  if liveSkill and liveSkill > fromS and liveSkill < toS and crafts > 0 then
    local scaled = nil
    local prof = opts and opts.profession
    local recipes = prof and ns.RecipesByProfession and ns.RecipesByProfession[prof]
    if recipes and st.recipeId and ns.Solver and ns.Solver.SkillUpStatsAtSkill then
      local r = nil
      for i = 1, #recipes do
        if recipes[i][1] == st.recipeId then
          r = recipes[i]
          break
        end
      end
      if r then
        local otRank = (opts and opts.workingOvertimeRank) or 0
        local expTotal, expRem = 0, 0
        for s = fromS, toS - 1 do
          local _, mean = ns.Solver.SkillUpStatsAtSkill(r, s, otRank)
          if mean and mean < math.huge then
            expTotal = expTotal + mean
            if s >= liveSkill then
              expRem = expRem + mean
            end
          end
        end
        if expTotal > 0 and expRem > 0 then
          scaled = math.max(1, math.ceil(crafts * (expRem / expTotal)))
        end
      end
    end
    if not scaled then
      scaled = math.max(1, math.ceil(crafts * ((toS - liveSkill) / math.max(1, toS - fromS))))
    end
    crafts = math.min(crafts, scaled)
  end

  if extra > 0 and st.consumedUnits and st.consumedUnits > 0 and st.resultItemId and ns.PlayerSync and ns.PlayerSync.GetOwnedCounts then
    local ownedOut = ns.PlayerSync.GetOwnedCounts(false)[st.resultItemId] or 0
    if ownedOut > 0 then
      local outQty = math.max(1, st.outputQuantity or 1)
      local stillNeedUnits = math.max(0, st.consumedUnits - ownedOut)
      extra = math.min(extra, math.ceil(stillNeedUnits / outQty))
    end
  end

  return math.max(0, crafts + extra)
end

--- Find a bag-ready 1-point bridge craft when player runs out of mats just shy of the next step.
local function findBagRescueRecipe(profession, skill, workingOvertimeRank, faction)
  local recipes = ns.RecipesByProfession and ns.RecipesByProfession[profession]
  if not recipes or not ns.PlayerSync or not ns.Solver then
    return nil
  end
  local playerFac = faction or (ns.PlayerSync.GetPlayerFaction and ns.PlayerSync.GetPlayerFaction()) or "alliance"
  local best = nil
  local bestProb = 0
  for i = 1, #recipes do
    local r = recipes[i]
    local rf = r[14]
    local cd = r[15]
    if (not rf or playerFac == "neutral" or rf == playerFac) and (not cd or cd < 3600000) then
      local p = ns.Solver.SkillUpProbability(r, skill, workingOvertimeRank or 0)
      if p >= 0.25 then
        local craftable = ns.PlayerSync.GetCraftableFromBags(r[6])
        if craftable >= 1 then
          local known = ns.PlayerSync.IsRecipeKnown(r[1], r[2], profession)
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
  end
  return best
end

--- Build lookup of itemIds present in current shopping lists so top-ups expand intermediates to buyable raw mats.
local function buildShopItemSet(result)
  local set = {}
  if not result then
    return set
  end
  if result.ahShoppingList then
    for i = 1, #result.ahShoppingList do set[result.ahShoppingList[i].itemId] = true end
  end
  if result.vendorShoppingList then
    for i = 1, #result.vendorShoppingList do set[result.vendorShoppingList[i].itemId] = true end
  end
  return set
end

local function findProducerRecipe(profession, itemId)
  local recipes = ns.RecipesByProfession and ns.RecipesByProfession[profession]
  if not recipes then
    return nil
  end
  local best = nil
  for i = 1, #recipes do
    local r = recipes[i]
    local res = r[8]
    if res and res[1] == itemId and r[9] ~= "bop_or_rep" then
      if not best or (r[9] == "trainer" and best[9] ~= "trainer") or (r[9] == best[9] and r[3] < best[3]) then
        best = r
      end
    end
  end
  return best
end

--- Add 1 craft's missing materials (recursively expanding crafted intermediates to raw AH/vendor mats).
local function addOneCraftTopUp(step)
  if not step or not step.materials or not ns.PlayerSync or not ns.AddExtraTopUp then
    return
  end
  local now = GetTime and GetTime() or 0
  if lastTopUpAt > 0 and now >= lastTopUpAt and (now - lastTopUpAt) < 1.0 then
    return
  end
  local opts = ns.lastResult and ns.lastResult.options
  local prof = opts and opts.profession or "tailoring"

  local shopSet = buildShopItemSet(ns.lastResult)
  local liveBags = ns.PlayerSync.GetBagCounts()
  local remBags = {}
  for id, cnt in pairs(liveBags) do
    remBags[id] = cnt
  end
  local rawShortages = {}
  local rawNames = {}

  local function collectShort(itemId, name, needQty, visited)
    local have = remBags[itemId] or 0
    local used = math.min(have, needQty)
    remBags[itemId] = have - used
    local short = needQty - used
    if short <= 0 then
      return
    end
    if not shopSet[itemId] and not (visited and visited[itemId]) then
      local prod = findProducerRecipe(prof, itemId)
      if prod and prod[6] and #prod[6] > 0 then
        local nextVisited = {}
        if visited then
          for k, v in pairs(visited) do nextVisited[k] = v end
        end
        nextVisited[itemId] = true
        local outQty = math.max(1, prod[7] or 1)
        local subCrafts = math.ceil(short / outQty)
        for j = 1, #prod[6] do
          local sm = prod[6][j]
          collectShort(sm[1], sm[3], subCrafts * sm[2], nextVisited)
        end
        return
      end
    end
    rawShortages[itemId] = (rawShortages[itemId] or 0) + short
    rawNames[itemId] = name
  end

  for i = 1, #step.materials do
    local m = step.materials[i]
    collectShort(m.itemId, m.name, m.countPerCraft or 1, nil)
  end

  local added = {}
  for itemId, short in pairs(rawShortages) do
    ns.AddExtraTopUp(itemId, short, true)
    added[#added + 1] = string.format("%dx %s", short, rawNames[itemId] or ("Item " .. tostring(itemId)))
  end

  if #added > 0 then
    lastTopUpAt = now
    if ns.RefreshAllViews then
      ns.RefreshAllViews()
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

  if trackedStep and trackedStep.profession == profession and prevSkill < trackedStep.toSkill and newSkill >= trackedStep.toSkill then
    -- Clear any bad-RNG top-ups once the step target is reached
    lastTopUpAt = 0
    if ns.ClearExtraTopUps then
      ns.ClearExtraTopUps()
    end

    local opts = ForeverCraftCharDB and ForeverCraftCharDB.options
    local autoStop = not opts or opts.autoStopCraft ~= false
    if not autoStop then
      return
    end

    local nextName = trackedStep.nextRecipeName
    local targetHit = trackedStep.toSkill
    local extraDownstream = trackedStep.extraCrafted or 0

    if extraDownstream > 0 then
      alertState.kind = "keep_crafting"
      alertState.text = string.format("Hit %d! Keep crafting ~%dx more for later steps", targetHit, extraDownstream)
      alertState.expiresAt = (GetTime and GetTime() or 0) + 14
      alertState.rescueRecipe = nil
      alertState.rescueStep = nil
      alertState.keepRecipe = {
        id = trackedStep.recipeId,
        name = trackedStep.recipeName,
        qty = extraDownstream,
      }
      if ns.Print then
        ns.Print(string.format("|cff34d399Hit %d!|r Keep crafting ~%dx more %s for later steps.", targetHit, extraDownstream, trackedStep.recipeName))
      end
    else
      local autoStoppedQueue = trySafeStopRepeat()
      if PlaySound and SOUNDKIT and SOUNDKIT.READY_CHECK then
        pcall(PlaySound, SOUNDKIT.READY_CHECK)
      end

      local nextHint = nextName and ("Switch to: " .. nextName) or "Route target reached!"
      alertState.kind = "stopped"
      alertState.text = string.format(
        "Hit %d! %s%s",
        targetHit,
        autoStoppedQueue and "Stopped craft · " or "STOP CRAFTING · ",
        nextHint
      )
      alertState.expiresAt = (GetTime and GetTime() or 0) + 14
      alertState.rescueRecipe = nil
      alertState.rescueStep = nil
      alertState.keepRecipe = nil

      if UIErrorsFrame and UIErrorsFrame.AddMessage then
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
          autoStoppedQueue and "Auto-stopped crafting — " or "Stop crafting — ",
          nextHint
        ))
      end
    end

    alertExpireSeq = alertExpireSeq + 1
    local seq = alertExpireSeq
    if C_Timer and C_Timer.After then
      C_Timer.After(14.1, function()
        if seq == alertExpireSeq and ns.lastResult then
          CraftCompanion.Refresh(ns.lastResult)
        end
      end)
    end
  end
end

local function evaluateShortOneDing(result, curStep, liveSkill)
  -- Don't overwrite a recent emerald Auto-Stop / Keep-Crafting banner
  local now = GetTime and GetTime() or 0
  if (alertState.kind == "stopped" or alertState.kind == "keep_crafting") and now < (alertState.expiresAt or 0) then
    return alertState
  end
  if (alertState.kind == "stopped" or alertState.kind == "keep_crafting") and now >= (alertState.expiresAt or 0) then
    alertState.kind = nil
    alertState.text = ""
    alertState.keepRecipe = nil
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
  local bridge = findBagRescueRecipe(opts.profession, liveSkill, opts.workingOvertimeRank, opts.faction)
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
  miniFrame:SetScript("OnDragStart", function(self)
    if not inCombat() then
      self._isDragging = true
      self:StartMoving()
    end
  end)
  miniFrame:SetScript("OnDragStop", function(self)
    self._isDragging = false
    if not inCombat() then
      self:StopMovingOrSizing()
      if ForeverCraftDB then
        local point, _, relPoint, x, y = self:GetPoint()
        ForeverCraftDB.miniPos = { point = point, relPoint = relPoint, x = x, y = y }
      end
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

  -- Phase & stage strip (22px, shown right below header)
  local stageBg = makeBox("Frame", nil, miniFrame)
  stageBg:SetPoint("TOPLEFT", 6, -28)
  stageBg:SetPoint("TOPRIGHT", -6, -28)
  stageBg:SetHeight(16)
  stylePanel(stageBg, C.bgInset, C.border)
  miniFrame.stageBg = stageBg

  local stageFill = stageBg:CreateTexture(nil, "ARTWORK")
  stageFill:SetPoint("TOPLEFT", 1, -1)
  stageFill:SetPoint("BOTTOMLEFT", 1, 1)
  stageFill:SetWidth(1)
  stageFill:SetColorTexture(C.emerald[1], C.emerald[2], C.emerald[3], 0.25)
  miniFrame.stageFill = stageFill

  local stageTxt = stageBg:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
  applyCompactFont(stageTxt, 9.5)
  stageTxt:SetPoint("LEFT", 6, 0)
  stageTxt:SetPoint("RIGHT", -6, 0)
  stageTxt:SetJustifyH("LEFT")
  stageTxt:SetWordWrap(false)
  stageTxt:SetTextColor(C.textSub[1], C.textSub[2], C.textSub[3])
  miniFrame.stageTxt = stageTxt

  -- Current Step row
  local curBar = miniFrame:CreateTexture(nil, "OVERLAY")
  curBar:SetSize(3, 34)
  curBar:SetPoint("TOPLEFT", 6, -49)
  curBar:SetColorTexture(C.gold[1], C.gold[2], C.gold[3], 1)

  local curTitle = miniFrame:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
  applyCompactFont(curTitle, 11)
  curTitle:SetPoint("TOPLEFT", 14, -49)
  curTitle:SetWidth(182)
  curTitle:SetJustifyH("LEFT")
  curTitle:SetWordWrap(false)
  miniFrame.curTitle = curTitle

  local curSub = miniFrame:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
  applyCompactFont(curSub, 10)
  curSub:SetPoint("TOPLEFT", 14, -65)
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
  selBtn:SetPoint("TOPRIGHT", -6, -53)
  selBtn:SetStyle(C.bgGold, C.borderAu, C.gold)
  miniFrame.selBtn = selBtn

  -- Divider
  local div = miniFrame:CreateTexture(nil, "ARTWORK")
  div:SetHeight(1)
  div:SetPoint("TOPLEFT", 6, -87)
  div:SetPoint("TOPRIGHT", -6, -87)
  div:SetColorTexture(C.border[1], C.border[2], C.border[3], 1)

  -- Next Step row
  local nextTxt = miniFrame:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
  applyCompactFont(nextTxt, 10)
  nextTxt:SetPoint("TOPLEFT", 10, -94)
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
  pinBtn:SetPoint("TOPRIGHT", -6, -92)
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

  local rescueBtn = makeBtn(miniFrame, 60, 18, "+1 Mats", function()
    local a = miniFrame._alert
    if not a then return end
    if a.kind == "keep_crafting" and a.keepRecipe and ns.PlayerSync then
      ns.PlayerSync.SelectTradeSkillByName(a.keepRecipe.name, a.keepRecipe.id)
    elseif a.kind == "rescue_bag" and a.rescueRecipe and ns.PlayerSync then
      ns.PlayerSync.SelectTradeSkillByName(a.rescueRecipe.name, a.rescueRecipe.id)
    elseif a.kind == "rescue_buy" and a.rescueStep then
      addOneCraftTopUp(a.rescueStep)
    end
  end, "Add 1 craft's missing mats to your Shopping List")
  rescueBtn:SetPoint("BOTTOMRIGHT", -6, 5)
  rescueBtn:SetStyle(C.bgWarn, C.borderAu, C.gold)
  rescueBtn:Hide()
  miniFrame.rescueBtn = rescueBtn

  -- Secure 1-click /stopcasting button on Mini-HUD (combat-guarded!)
  local miniStopBtn = makeBox("Button", "ForeverCraftMiniSecureStopBtn", miniFrame, "SecureActionButtonTemplate")
  miniStopBtn:SetSize(68, 18)
  miniStopBtn:SetPoint("BOTTOMRIGHT", -6, 5)
  stylePanel(miniStopBtn, C.bgEmerald, C.borderEm)
  local mSecLbl = miniStopBtn:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
  applyCompactFont(mSecLbl, 10)
  mSecLbl:SetPoint("CENTER", 0, 0)
  mSecLbl:SetText("|cff34d399Stop Cast|r")
  miniStopBtn:SetScript("PostClick", function()
    alertState.kind = nil
    alertState.text = ""
    alertState.expiresAt = 0
    alertState.keepRecipe = nil
    if not inCombat() and ns.lastResult then
      CraftCompanion.Refresh(ns.lastResult)
    else
      pendingCombatRefresh = true
    end
  end)
  miniStopBtn:Hide()
  miniFrame.secureStopBtn = miniStopBtn

  miniFrame:Hide()
  return miniFrame
end

----------------------------------------------------------------------
-- PROFESSIONS / TRADESKILL WINDOW COMPANION BAR
----------------------------------------------------------------------
local secureStopApplied = {}
local function ensureSecureStopAttributes(btn)
  if not btn or secureStopApplied[btn] or inCombat() then
    if btn and not secureStopApplied[btn] and inCombat() then
      pendingCombatRefresh = true
    end
    return
  end
  if btn.RegisterForClicks then
    pcall(btn.RegisterForClicks, btn, "AnyUp", "AnyDown")
  end
  if btn.SetAttribute then
    local ok1 = pcall(btn.SetAttribute, btn, "type", "macro")
    local ok2 = pcall(btn.SetAttribute, btn, "macrotext", "/stopcasting")
    if ok1 and ok2 then
      secureStopApplied[btn] = true
    end
  end
end

local function ensureCraftBar()
  if craftBar or not CreateFrame then
    if craftBar and craftBar.secureStopBtn then
      ensureSecureStopAttributes(craftBar.secureStopBtn)
    end
    return craftBar
  end
  if inCombat() then
    pendingCombatRefresh = true
    return nil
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
    if inCombat() then
      pendingCombatRefresh = true
    else
      craftBar:Hide()
    end
  end, "Hide companion bar for this session")
  closeBtn:SetPoint("TOPRIGHT", -5, -4)
  craftBar.closeBtn = closeBtn

  local craftBtn = makeBtn(craftBar, 54, 18, "Craft", function()
    if inCombat() or not craftBar._curStep or not ns.PlayerSync then
      return
    end
    local st = craftBar._curStep
    local bagCan = ns.PlayerSync.GetCraftableFromBags(st.materials) or 0
    local opts = ns.lastResult and ns.lastResult.options
    local liveSkill = opts and ns.PlayerSync.GetProfessionSkill and ns.PlayerSync.GetProfessionSkill(opts.profession) or nil
    local targetQty = computeRemainingCrafts(st, liveSkill, opts)
    if targetQty <= 0 then
      return
    end
    local count = math.max(1, math.min(bagCan > 0 and bagCan or 1, targetQty))
    ns.PlayerSync.CraftRecipe(st.recipeName, st.recipeId, count)
  end, "1-click hardware Craft for the active Forever Craft step (auto-selects and crafts from bags)")
  craftBtn:SetPoint("RIGHT", closeBtn, "LEFT", -4, 0)
  craftBtn:SetStyle(C.bgEmerald, C.borderEm, C.emerald)
  craftBtn:Hide()
  craftBar.craftBtn = craftBtn

  local selBtn = makeBtn(craftBar, 48, 18, "Select", function()
    if craftBar._curStep and ns.PlayerSync then
      ns.PlayerSync.SelectTradeSkillByName(craftBar._curStep.recipeName, craftBar._curStep.recipeId)
    end
  end, "Jump directly to the current Forever Craft step recipe")
  selBtn:SetPoint("RIGHT", craftBtn, "LEFT", -4, 0)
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
  botTxt:SetPoint("RIGHT", -8, 0)
  botTxt:SetJustifyH("LEFT")
  botTxt:SetWordWrap(false)
  botTxt:SetTextColor(C.textMute[1], C.textMute[2], C.textMute[3])
  craftBar.botTxt = botTxt

  -- Secure 1-click /stopcasting button (AnyUp+AnyDown for WoW 12.0 ActionButtonUseKeyDown, zero taint!)
  local secureStopBtn = makeBox("Button", "ForeverCraftSecureStopBtn", craftBar, "SecureActionButtonTemplate")
  secureStopBtn:SetSize(72, 18)
  secureStopBtn:SetPoint("BOTTOMRIGHT", -5, 4)
  stylePanel(secureStopBtn, C.bgEmerald, C.borderEm)
  ensureSecureStopAttributes(secureStopBtn)
  local secLbl = secureStopBtn:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
  applyCompactFont(secLbl, 10)
  secLbl:SetPoint("CENTER", 0, 0)
  secLbl:SetText("|cff34d399Stop Cast|r")
  secureStopBtn:SetScript("PostClick", function()
    alertState.kind = nil
    alertState.text = ""
    alertState.expiresAt = 0
    alertState.keepRecipe = nil
    if not inCombat() and ns.lastResult then
      CraftCompanion.Refresh(ns.lastResult)
    else
      pendingCombatRefresh = true
    end
  end)
  secureStopBtn:Hide()
  craftBar.secureStopBtn = secureStopBtn

  local rescueBtn = makeBtn(craftBar, 64, 18, "+1 Mats", function()
    local a = craftBar._alert
    if not a then return end
    if a.kind == "keep_crafting" and a.keepRecipe and ns.PlayerSync then
      if not inCombat() and a.keepRecipe.qty and a.keepRecipe.qty > 0 then
        ns.PlayerSync.CraftRecipe(a.keepRecipe.name, a.keepRecipe.id, a.keepRecipe.qty)
      else
        ns.PlayerSync.SelectTradeSkillByName(a.keepRecipe.name, a.keepRecipe.id)
      end
    elseif a.kind == "rescue_bag" and a.rescueRecipe and ns.PlayerSync then
      ns.PlayerSync.SelectTradeSkillByName(a.rescueRecipe.name, a.rescueRecipe.id)
    elseif a.kind == "rescue_buy" and a.rescueStep then
      addOneCraftTopUp(a.rescueStep)
    end
  end, "Add 1 craft's missing mats to your Shopping List")
  rescueBtn:SetPoint("BOTTOMRIGHT", -5, 4)
  rescueBtn:SetStyle(C.bgWarn, C.borderAu, C.gold)
  rescueBtn:Hide()
  craftBar.rescueBtn = rescueBtn

  craftBar:Hide()
  return craftBar
end

local function anchorCraftBar()
  if not craftBar then
    return
  end
  if inCombat() then
    pendingCombatRefresh = true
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
  if ForeverCraftCharDB then
    ForeverCraftCharDB.miniShown = true
  end
  if inCombat() then
    pendingCombatRefresh = true
    return
  end
  ensureMiniFrame()
  if miniFrame then
    if miniFrame.secureStopBtn then
      ensureSecureStopAttributes(miniFrame.secureStopBtn)
    end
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
  if inCombat() then
    pendingCombatRefresh = true
    return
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
  if inCombat() then
    pendingCombatRefresh = true
    return
  end
  if miniFrame and UIParent then
    miniFrame:ClearAllPoints()
    miniFrame:SetPoint("TOPRIGHT", UIParent, "TOPRIGHT", -36, -180)
  end
end

function CraftCompanion.IsActive()
  return CraftCompanion.IsMiniShown() or isTradeSkillOpen
end

function CraftCompanion.SetTradeSkillOpen(open)
  isTradeSkillOpen = open == true
  if isTradeSkillOpen then
    craftBarDismissed = false
    if C_Timer and C_Timer.After then
      C_Timer.After(0, anchorCraftBar)
    end
  end
end

function CraftCompanion.OnTradeSkillShow()
  CraftCompanion.SetTradeSkillOpen(true)
  if ns.lastResult then
    CraftCompanion.Refresh(ns.lastResult)
  end
end

function CraftCompanion.OnTradeSkillClosed()
  isTradeSkillOpen = false
  if craftBar then
    if inCombat() then
      pendingCombatRefresh = true
    else
      craftBar:Hide()
    end
  end
end

function CraftCompanion.Refresh(result)
  if not result or not ns.DataPackLoaded then
    if craftBar and not inCombat() then
      craftBar:Hide()
    end
    return
  end
  local opts = result.options
  local miniShown = (miniFrame and miniFrame:IsShown()) == true
  local wantBar = (isTradeSkillOpen and not craftBarDismissed) == true

  -- Fast-path when both Mini-HUD and TradeSkill bar are hidden: avoid BuildActionTimeline / bag scans!
  if not miniShown and not wantBar then
    if craftBar and craftBar:IsShown() then
      if inCombat() then
        pendingCombatRefresh = true
      else
        craftBar:Hide()
      end
    end
    -- Keep trackedStep updated cheaply for Auto-Stop boundary detection
    local liveSkill = ns.PlayerSync and ns.PlayerSync.GetProfessionSkill and ns.PlayerSync.GetProfessionSkill(opts.profession) or nil
    local steps = result.steps
    local foundStep, nextStep = nil, nil
    if steps then
      for i = 1, #steps do
        local st = steps[i]
        if not liveSkill or liveSkill < (st.toSkill or 0) then
          foundStep = st
          nextStep = steps[i + 1]
          break
        end
      end
    end
    if foundStep then
      trackedStep = {
        profession = opts.profession,
        fromSkill = foundStep.fromSkill,
        toSkill = foundStep.toSkill,
        recipeName = foundStep.recipeName,
        recipeId = foundStep.recipeId,
        nextRecipeName = nextStep and nextStep.recipeName or nil,
        extraCrafted = foundStep.extraCrafted or 0,
      }
      if liveSkill and not lastSkillByProf[opts.profession] then
        lastSkillByProf[opts.profession] = liveSkill
      end
    else
      trackedStep = nil
    end
    return
  end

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
      extraCrafted = curStep.extraCrafted or 0,
    }
    if liveSkill and not lastSkillByProf[opts.profession] then
      lastSkillByProf[opts.profession] = liveSkill
    end
  else
    trackedStep = nil
  end

  local activeAlert = evaluateShortOneDing(result, curStep, liveSkill)
  local pinAct = (curAct and curAct.kind == "trainer" and curAct)
    or (nextAct and nextAct.kind == "trainer" and nextAct)
    or nil
  local pinTrainer = pinAct and pinAct.trainer or nil
  local pMeta = ns.PROFESSION_MAP and ns.PROFESSION_MAP[opts.profession]
  local pName = pMeta and pMeta.name or opts.profession
  local skillLabel = liveSkill
    and (liveMaxSkill and string.format("%d/%d", liveSkill, liveMaxSkill) or string.format("%d/%d", liveSkill, opts.toSkill))
    or string.format("%d->%d", opts.fromSkill, opts.toSkill)

  -- 1. Render Floating Mini-HUD (if shown)
  if miniShown then
    if inCombat() then
      pendingCombatRefresh = true
    else
      if miniFrame.secureStopBtn then
        ensureSecureStopAttributes(miniFrame.secureStopBtn)
      end
      miniFrame._curStep = curStep
      miniFrame._pinTrainer = pinTrainer
      miniFrame._alert = activeAlert
      local lockTag = result.isLocked and " |cff34d399[L]|r" or ""
      miniFrame.title:SetText(string.format("|cfff2c95cFC|r · %s |cff34d399%s|r%s", pName, skillLabel, lockTag))

      -- Compute guided stage progress (Buy -> Train -> Craft -> Vendor)
      if miniFrame.stageTxt then
        local activePhase, pIdx, pCount = nil, 1, 1
        if ns.GetActivePhase then
          activePhase, pIdx, pCount = ns.GetActivePhase(result)
        end
        local ahList, vendorList = nil, nil
        if ns.GetActiveShoppingLists then
          ahList, vendorList = ns.GetActiveShoppingLists(result)
        end
        local savedOpts = ForeverCraftCharDB and ForeverCraftCharDB.options
        local ownedMap = ns.PlayerSync and ns.PlayerSync.GetOwnedCounts and ns.PlayerSync.GetOwnedCounts(savedOpts and savedOpts.useAlts == true) or nil
        local remBuy = 0
        local function countRem(list)
          if not list then return end
          for i = 1, #list do
            local eff = ns.GetEffectiveShoppingItem and ns.GetEffectiveShoppingItem(list[i], ownedMap)
            if eff and not eff.isDone then remBuy = remBuy + 1 end
          end
        end
        countRem(ahList)
        countRem(vendorList)

        local phaseCraftDone = (not curStep) or (pCount > 1 and activePhase and liveSkill and liveSkill >= (activePhase.toSkill or 300))
        local stageLabel
        if curAct and curAct.kind == "trainer" then
          stageLabel = "|cfff2c95cStage: Visit Trainer|r"
        elseif remBuy > 0 then
          stageLabel = string.format("|cfff2c95cStage: Buy %d mat%s|r", remBuy, remBuy == 1 and "" or "s")
        elseif not phaseCraftDone then
          stageLabel = "|cff34d399Stage: Craft|r"
        else
          -- Lazy bag scan ONLY when buy & craft are done for this phase!
          local sellReady = 0
          if ns.AHDrawer and ns.AHDrawer.CollectMerchantSellItems then
            local sSlots = ns.AHDrawer.CollectMerchantSellItems(result)
            sellReady = sSlots and #sSlots or 0
          end
          if sellReady > 0 then
            stageLabel = string.format("|cff34d399Stage: Vendor %d stack%s|r", sellReady, sellReady == 1 and "" or "s")
          else
            stageLabel = "|cff34d399Stage: Complete|r"
          end
        end
        local phasePrefix = (pCount > 1 and activePhase)
          and string.format("P%d/%d (%d->%d) · ", pIdx, pCount, activePhase.fromSkill, activePhase.toSkill)
          or ""
        miniFrame.stageTxt:SetText(phasePrefix .. stageLabel)

        if miniFrame.stageFill then
          local span = math.max(1, (opts.toSkill or 300) - (opts.fromSkill or 1))
          local curS = liveSkill or opts.fromSkill or 1
          local pct = math.max(0.02, math.min(1, (curS - (opts.fromSkill or 1)) / span))
          miniFrame.stageFill:SetWidth(math.max(2, math.floor(266 * pct)))
        end
      end

      local isCurTrainer = (curAct and curAct.kind == "trainer")
      if isCurTrainer then
        local t = curAct.trainer
        miniFrame.curTitle:SetText("|cfff2c95c" .. curAct.title .. "|r")
        miniFrame.curSub:SetText(string.format("%s - %s", t.name, t.zone))
        miniFrame.selBtn:Hide()
      elseif curStep then
        local bagCan = ns.PlayerSync and ns.PlayerSync.GetCraftableFromBags(curStep.materials) or 0
        local totalMake = computeRemainingCrafts(curStep, liveSkill, opts)
        local bagTag = bagCan == 0 and "|cfff2c95c(have 0)|r" or string.format("(have %d)", bagCan)
        miniFrame.curTitle:SetText("|cfff2c95c" .. curStep.recipeName .. "|r")
        miniFrame.curSub:SetText(string.format("%d->%d · Make ~%d %s", curStep.fromSkill, curStep.toSkill, totalMake, bagTag))
        miniFrame.selBtn:Show()
      else
        miniFrame.curTitle:SetText("|cff34d399Route Complete!|r")
        miniFrame.curSub:SetText(string.format("Reached target %d in %s", opts.toSkill, pName))
        miniFrame.selBtn:Hide()
      end

      if nextAct and nextAct.kind == "trainer" then
        miniFrame.nextTxt:SetText("|cfff2c95cNext:|r " .. nextAct.shortTitle .. " - " .. nextAct.trainer.zone)
      elseif nextAct and nextAct.step then
        miniFrame.nextTxt:SetText(string.format("|cff7c8496Next:|r %d->%d %s", nextAct.step.fromSkill, nextAct.step.toSkill, nextAct.step.recipeName))
      else
        miniFrame.nextTxt:SetText("|cff7c8496Final step of this route|r")
      end

      if pinTrainer then
        miniFrame.pinBtn:ClearAllPoints()
        if isCurTrainer then
          miniFrame.pinBtn:SetPoint("TOPRIGHT", -6, -53)
        else
          miniFrame.pinBtn:SetPoint("TOPRIGHT", -6, -92)
        end
        miniFrame.pinBtn:Show()
        local plan = pinAct and pinAct.plan or nil
        if not plan and ns.Waypoints then
          local fac = ns.PlayerSync and ns.PlayerSync.GetPlayerFaction() or "alliance"
          plan = ns.Waypoints.BuildTrainerPlan(pinTrainer, fac)
        end
        miniFrame.pinBtn._tooltip = plan and ("Pin " .. pinTrainer.name .. (plan.routeText and ("\n" .. plan.routeText) or ("\n" .. (pinTrainer.zone or ""))) .. (plan.transitHub and "\n(Shift-click for boat or zeppelin hub)" or "")) or "Pin trainer"
      else
        miniFrame.pinBtn:Hide()
      end

      if activeAlert then
        miniFrame:SetHeight(138)
        if activeAlert.kind == "stopped" then
          miniFrame.alertTxt:SetText("|cff34d399" .. activeAlert.text .. "|r")
          miniFrame.rescueBtn:Hide()
          if miniFrame.secureStopBtn then miniFrame.secureStopBtn:Show() end
        elseif activeAlert.kind == "keep_crafting" then
          miniFrame.alertTxt:SetText("|cff34d399" .. activeAlert.text .. "|r")
          if activeAlert.keepRecipe then
            miniFrame.rescueBtn.label:SetText("Select")
            miniFrame.rescueBtn:Show()
          else
            miniFrame.rescueBtn:Hide()
          end
          if miniFrame.secureStopBtn then miniFrame.secureStopBtn:Hide() end
        elseif activeAlert.kind == "rescue_bag" then
          miniFrame.alertTxt:SetText("|cfff2c95c" .. activeAlert.text .. "|r")
          miniFrame.rescueBtn.label:SetText("Select")
          miniFrame.rescueBtn:Show()
          if miniFrame.secureStopBtn then miniFrame.secureStopBtn:Hide() end
        else
          miniFrame.alertTxt:SetText("|cfff2c95c" .. activeAlert.text .. "|r")
          miniFrame.rescueBtn.label:SetText("+1 Mats")
          miniFrame.rescueBtn:Show()
          if miniFrame.secureStopBtn then miniFrame.secureStopBtn:Hide() end
        end
      else
        miniFrame:SetHeight(118)
        miniFrame.alertTxt:SetText("")
        miniFrame.rescueBtn:Hide()
        if miniFrame.secureStopBtn then miniFrame.secureStopBtn:Hide() end
      end
    end
  end

  -- 2. Render Professions / TradeSkill Companion Bar (if open & matching tracked profession)
  if wantBar then
    local openSlug = ns.PlayerSync and ns.PlayerSync.GetOpenProfessionSlug() or nil
    if not openSlug or openSlug ~= opts.profession then
      if craftBar then
        if inCombat() then
          pendingCombatRefresh = true
        else
          craftBar:Hide()
        end
      end
      return
    end
    if inCombat() then
      pendingCombatRefresh = true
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

    local showSel = false
    local showCraft = false
    if curAct and curAct.kind == "trainer" then
      bar.topTxt:SetText(string.format("|cfff2c95cFC TRAIN:|r %s - %s (%s)", curAct.title, curAct.trainer.name, curAct.trainer.zone))
      bar.selBtn:Hide()
      if bar.craftBtn then bar.craftBtn:Hide() end
    elseif curStep then
      local bagCan = ns.PlayerSync and ns.PlayerSync.GetCraftableFromBags(curStep.materials) or 0
      local totalMake = computeRemainingCrafts(curStep, liveSkill, opts)
      local bagTag = bagCan == 0 and "|cfff2c95c(have 0)|r" or string.format("(have %d)", bagCan)
      bar.topTxt:SetText(string.format("|cfff2c95cFC:|r %s (%d->%d) · Make ~%d %s", curStep.recipeName, curStep.fromSkill, curStep.toSkill, totalMake, bagTag))
      if bar.craftBtn then
        local doQty = math.min(bagCan, totalMake)
        if bagCan > 0 and doQty >= 1 then
          bar.craftBtn.label:SetText(string.format("Craft %d", doQty))
          bar.craftBtn:Show()
          showCraft = true
        else
          bar.craftBtn:Hide()
        end
      end
      bar.selBtn:ClearAllPoints()
      bar.selBtn:SetPoint("RIGHT", showCraft and bar.craftBtn or bar.closeBtn, "LEFT", -4, 0)
      bar.selBtn:Show()
      showSel = true
    else
      bar.topTxt:SetText("|cff34d399FC: Target skill " .. tostring(opts.toSkill) .. " reached!|r")
      bar.selBtn:Hide()
      if bar.craftBtn then bar.craftBtn:Hide() end
    end

    local showPin = pinTrainer ~= nil
    if showPin then
      bar.pinBtn:ClearAllPoints()
      bar.pinBtn:SetPoint("RIGHT", showSel and bar.selBtn or (showCraft and bar.craftBtn or bar.closeBtn), "LEFT", -4, 0)
      bar.pinBtn:Show()
    else
      bar.pinBtn:Hide()
    end

    -- Dynamically anchor topTxt RIGHT to the leftmost visible right-side button
    local topRightAnchor = showPin and bar.pinBtn or (showSel and bar.selBtn or (showCraft and bar.craftBtn or bar.closeBtn))
    bar.topTxt:ClearAllPoints()
    bar.topTxt:SetPoint("TOPLEFT", 10, -6)
    bar.topTxt:SetPoint("RIGHT", topRightAnchor, "LEFT", -6, 0)

    local showBotBtn = nil
    if activeAlert then
      if activeAlert.kind == "stopped" then
        bar.botTxt:SetText("|cff34d399" .. activeAlert.text .. "|r")
        bar.rescueBtn:Hide()
        if bar.secureStopBtn then
          bar.secureStopBtn:Show()
          showBotBtn = bar.secureStopBtn
        end
      elseif activeAlert.kind == "keep_crafting" then
        bar.botTxt:SetText("|cff34d399" .. activeAlert.text .. "|r")
        if activeAlert.keepRecipe and (activeAlert.keepRecipe.qty or 0) > 0 then
          bar.rescueBtn.label:SetText(string.format("Craft %d", activeAlert.keepRecipe.qty))
          bar.rescueBtn:Show()
          showBotBtn = bar.rescueBtn
        else
          bar.rescueBtn:Hide()
        end
        if bar.secureStopBtn then bar.secureStopBtn:Hide() end
      elseif activeAlert.kind == "rescue_bag" then
        bar.botTxt:SetText("|cfff2c95c" .. activeAlert.text .. "|r")
        bar.rescueBtn.label:SetText("Select")
        bar.rescueBtn:Show()
        showBotBtn = bar.rescueBtn
        if bar.secureStopBtn then bar.secureStopBtn:Hide() end
      else
        bar.botTxt:SetText("|cfff2c95c" .. activeAlert.text .. "|r")
        bar.rescueBtn.label:SetText("+1 Mats")
        bar.rescueBtn:Show()
        showBotBtn = bar.rescueBtn
        if bar.secureStopBtn then bar.secureStopBtn:Hide() end
      end
    elseif curAct and curAct.kind == "trainer" and curAct.plan then
      bar.botTxt:SetText(curAct.plan.routeText or (curAct.trainer and ((curAct.trainer.zone or "") .. (curAct.trainer.coords and (" (" .. curAct.trainer.coords .. ")") or "")) or "You are already in this city."))
      bar.rescueBtn:Hide()
      if bar.secureStopBtn then bar.secureStopBtn:Hide() end
    elseif nextAct and nextAct.kind == "trainer" then
      bar.botTxt:SetText("|cfff2c95cNext:|r " .. nextAct.shortTitle .. " - " .. nextAct.trainer.zone)
      bar.rescueBtn:Hide()
      if bar.secureStopBtn then bar.secureStopBtn:Hide() end
    elseif nextAct and nextAct.step then
      bar.botTxt:SetText(string.format("Next: %d->%d %s", nextAct.step.fromSkill, nextAct.step.toSkill, nextAct.step.recipeName))
      bar.rescueBtn:Hide()
      if bar.secureStopBtn then bar.secureStopBtn:Hide() end
    else
      bar.botTxt:SetText("Final step - chime & alert will trigger on ding.")
      bar.rescueBtn:Hide()
      if bar.secureStopBtn then bar.secureStopBtn:Hide() end
    end

    bar.botTxt:ClearAllPoints()
    bar.botTxt:SetPoint("BOTTOMLEFT", 10, 6)
    if showBotBtn then
      bar.botTxt:SetPoint("RIGHT", showBotBtn, "LEFT", -6, 0)
    else
      bar.botTxt:SetPoint("RIGHT", bar, "RIGHT", -8, 0)
    end

    bar:Show()
  elseif craftBar then
    if inCombat() then
      pendingCombatRefresh = true
    else
      craftBar:Hide()
    end
  end
end

function CraftCompanion.Init()
  if not CreateFrame or combatFrame then
    return
  end
  combatFrame = CreateFrame("Frame")
  ns.SafeRegisterEvent(combatFrame, "PLAYER_REGEN_ENABLED")
  ns.SafeRegisterEvent(combatFrame, "PLAYER_REGEN_DISABLED")
  combatFrame:SetScript("OnEvent", function(_, event)
    if event == "PLAYER_REGEN_DISABLED" then
      if miniFrame and miniFrame._isDragging then
        miniFrame._isDragging = false
        if not inCombat() then
          pcall(miniFrame.StopMovingOrSizing, miniFrame)
        end
      end
      return
    end
    if pendingCombatRefresh then
      pendingCombatRefresh = false
      if craftBar and craftBar.secureStopBtn then
        ensureSecureStopAttributes(craftBar.secureStopBtn)
      end
      if ForeverCraftCharDB and ForeverCraftCharDB.miniShown then
        ensureMiniFrame()
        if miniFrame then
          if miniFrame.secureStopBtn then ensureSecureStopAttributes(miniFrame.secureStopBtn) end
          miniFrame:Show()
        end
      elseif miniFrame then
        miniFrame:Hide()
      end
      if not isTradeSkillOpen or craftBarDismissed then
        if craftBar then craftBar:Hide() end
      end
      if ns.lastResult then
        CraftCompanion.Refresh(ns.lastResult)
      end
    end
  end)
end
