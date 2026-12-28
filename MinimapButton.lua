-- MinimapButton.lua — Draggable minimap toggle button for Forever Craft
local _, ns = ...

local MinimapButton = {}
ns.MinimapButton = MinimapButton

local button = nil

local function getRadius()
  if Minimap and Minimap.GetWidth then
    local w = Minimap:GetWidth()
    if type(w) == "number" and w > 40 then
      return (w / 2) + 8
    end
  end
  return 80
end

local function sanitizeAngle(angleDeg)
  local n = tonumber(angleDeg)
  if type(n) ~= "number" or n ~= n or n == math.huge or n == -math.huge then
    return 220
  end
  return n
end

local function updatePosition(angleDeg)
  if not button then
    return
  end
  local radius = getRadius()
  local rad = math.rad(sanitizeAngle(angleDeg))
  local x = math.cos(rad) * radius
  local y = math.sin(rad) * radius
  button:ClearAllPoints()
  button:SetPoint("CENTER", Minimap, "CENTER", x, y)
end

MinimapButton.UpdatePosition = updatePosition

function MinimapButton.Init()
  if not CreateFrame or not Minimap or button then
    return
  end

  button = CreateFrame("Button", "ForeverCraftMinimapButton", Minimap)
  button:SetSize(32, 32)
  button:SetFrameStrata("MEDIUM")
  local baseLevel = (Minimap.GetFrameLevel and Minimap:GetFrameLevel()) or 3
  button:SetFrameLevel(math.max(8, baseLevel + 5))
  button:RegisterForClicks("LeftButtonUp", "RightButtonUp")
  button:RegisterForDrag("LeftButton")
  button:SetHighlightTexture("Interface\\Minimap\\UI-Minimap-ZoomButton-Highlight")
  button:Show()

  -- Clean circular addon icon (matches ForeverCraft.toc IconTexture & window medallion)
  local bg = button:CreateTexture(nil, "BACKGROUND")
  bg:SetSize(21, 21)
  bg:SetPoint("CENTER", 0, 0)
  bg:SetColorTexture(0.085, 0.063, 0.047, 0.96)

  local icon = button:CreateTexture(nil, "ARTWORK")
  icon:SetSize(20, 20)
  icon:SetPoint("CENTER", 0, 0)
  icon:SetTexture("Interface\\Icons\\INV_Misc_Book_09")
  icon:SetTexCoord(0.08, 0.92, 0.08, 0.92)
  if button.CreateMaskTexture and icon.AddMaskTexture then
    local okMask, mask = pcall(button.CreateMaskTexture, button)
    if okMask and mask then
      mask:SetTexture("Interface\\CharacterFrame\\TempPortraitAlphaMask")
      mask:SetSize(21, 21)
      mask:SetPoint("CENTER", 0, 0)
      pcall(icon.AddMaskTexture, icon, mask)
      if bg.AddMaskTexture then
        pcall(bg.AddMaskTexture, bg, mask)
      end
    end
  end

  -- Native WoW minimap ring border
  local border = button:CreateTexture(nil, "OVERLAY")
  border:SetSize(53, 53)
  border:SetPoint("TOPLEFT", 0, 0)
  border:SetTexture("Interface\\Minimap\\MiniMap-TrackingBorder")

  local angle = sanitizeAngle(ForeverCraftDB and ForeverCraftDB.minimapAngle)
  if ForeverCraftDB then
    ForeverCraftDB.minimapAngle = angle
  end
  updatePosition(angle)

  local isDragging = false
  button:SetScript("OnDragStart", function(self)
    isDragging = true
    if GameTooltip then
      GameTooltip:Hide()
    end
    self:SetScript("OnUpdate", function()
      local mx, my = Minimap:GetCenter()
      local scale = Minimap:GetEffectiveScale()
      if not mx or not my or not scale or scale == 0 then
        return
      end
      local cx, cy = GetCursorPosition()
      cx, cy = cx / scale, cy / scale
      local deg = sanitizeAngle(math.deg(math.atan2(cy - my, cx - mx)))
      if ForeverCraftDB then
        ForeverCraftDB.minimapAngle = deg
      end
      updatePosition(deg)
    end)
  end)

  button:SetScript("OnDragStop", function(self)
    isDragging = false
    self:SetScript("OnUpdate", nil)
  end)

  button:SetScript("OnHide", function(self)
    isDragging = false
    self:SetScript("OnUpdate", nil)
  end)

  button:SetScript("OnClick", function(_, mouseButton)
    if isDragging then
      return
    end
    if mouseButton == "RightButton" then
      if ns.PriceSource and ns.PriceSource.IsAuctionHouseOpen() then
        local prof = (ForeverCraftCharDB and ForeverCraftCharDB.options and ForeverCraftCharDB.options.profession)
          or "tailoring"
        ns.PriceSource.StartScan(prof, IsShiftKeyDown and IsShiftKeyDown())
      elseif IsShiftKeyDown and IsShiftKeyDown() and ns.CraftCompanion and ns.CraftCompanion.ToggleMini then
        ns.CraftCompanion.ToggleMini()
      else
        if ns.SyncCharacterToWizard then
          ns.SyncCharacterToWizard(true, false)
        end
        if ns.UI then
          ns.UI.Show()
        end
      end
    else
      if ns.UI then
        ns.UI.Toggle()
      end
    end
  end)

  button:SetScript("OnEnter", function(self)
    if not GameTooltip then
      return
    end
    GameTooltip:SetOwner(self, "ANCHOR_LEFT")
    GameTooltip:AddLine("|cfff2c95cForever Craft|r", 1, 1, 1)

    local res = ns.lastResult
    if res and type(res.options) == "table" and type(res.totals) == "table" and ns.PROFESSION_MAP and ns.Pricing and ns.Pricing.FormatCopper then
      local profSlug = res.options.profession
      local pMeta = profSlug and ns.PROFESSION_MAP[profSlug]
      local pName = (pMeta and pMeta.name) or tostring(profSlug or "Profession")
      local fromS = tonumber(res.options.fromSkill) or 1
      local toS = tonumber(res.options.toSkill) or 300
      local costCopper = res.options.useBags and res.totals.outOfPocketNet or res.totals.netCost
      GameTooltip:AddDoubleLine(
        string.format("%s (%d -> %d)", pName, fromS, toS),
        ns.Pricing.FormatCopper(costCopper or 0),
        0.81,
        0.84,
        0.89
      )
    end

    if ns.PriceSource then
      local statusText = ns.PriceSource.GetStatusSummary()
      GameTooltip:AddLine("Prices: " .. statusText, 0.54, 0.58, 0.65)
    end

    GameTooltip:AddLine(" ")
    GameTooltip:AddLine("|cffcfd5e2Left-click:|r Open optimizer", 0.7, 0.75, 0.82)
    if ns.PriceSource and ns.PriceSource.IsAuctionHouseOpen() then
      GameTooltip:AddLine("|cfff2c95cRight-click:|r Live AH scan", 0.7, 0.75, 0.82)
    else
      GameTooltip:AddLine("|cffcfd5e2Right-click:|r Sync character & open", 0.7, 0.75, 0.82)
      GameTooltip:AddLine("|cffcfd5e2Shift+Right-click:|r Toggle Mini-HUD", 0.7, 0.75, 0.82)
    end
    GameTooltip:AddLine("|cff7c8496Drag to reposition|r")
    GameTooltip:Show()
  end)

  button:SetScript("OnLeave", function(self)
    if GameTooltip and (not GameTooltip.IsOwned or GameTooltip:IsOwned(self)) then
      GameTooltip:Hide()
    end
  end)
end
