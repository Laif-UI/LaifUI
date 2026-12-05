local addonName, ns = ...
local L = ns.L

-- Loss of Control: WoW's own alert while you are stunned, feared, silenced ... (the big
-- icon with the remaining time) in the Laif UI look: without the dark background and the
-- red lines, with a thin border, scalable and placed where you want it:
-- * docked to the Defensive Display (above / below / left / right of it, so the two never
--   overlap and move together), or
-- * free, as an offset from the screen center (X / Y).
-- Only the frame's position, scale and its background textures are changed; the alert
-- itself (what, how long) stays WoW's. Which alerts show and for how long is set by the
-- lossOfControl CVars (Recommended CVars module).

local MODULE = "lossOfControlStyle"
local GAP = 6

local DEFAULTS = {
  scale  = 80,       -- %
  plain  = true,     -- no dark background / red lines, thin icon border
  anchor = "above",  -- above / below / left / right (of the Defensive Display) or free
  x      = 0,
  y      = 60,
}

local DECOR = { "blackBg", "RedLineTop", "RedLineBottom" }

local enabled = false
local unlocked = false

local function DB()
  if type(LaifUIDB.lossOfControlSettings) ~= "table" then LaifUIDB.lossOfControlSettings = {} end
  return LaifUIDB.lossOfControlSettings
end

local function Get(key)
  local v = LaifUIDB and DB()[key]
  if v == nil then return DEFAULTS[key] end
  return v
end

local function Frame() return LossOfControlFrame end

-- Docked only while the Defensive Display is on (else its frame is hidden).
local function DockTarget()
  local anchor = Get("anchor")
  if anchor == "free" then return nil end
  local holder = _G.LaifUIDefensiveDisplay
  if not (holder and LaifUI.IsEnabled("defensiveDisplay")) then return nil end
  return holder, anchor
end

-------------------------------------------------------------------------------
-- Preview (while unlocked): a stand-in of the alert's size that can be dragged
-------------------------------------------------------------------------------
local preview = CreateFrame("Frame", "LaifUILossOfControlPreview", UIParent, "BackdropTemplate")
preview:SetFrameStrata("HIGH")
preview:SetClampedToScreen(true)
preview:SetMovable(true)
preview:RegisterForDrag("LeftButton")
preview:SetBackdrop({ bgFile = "Interface\\Buttons\\WHITE8X8", edgeFile = "Interface\\Buttons\\WHITE8X8", edgeSize = 1 })
preview:SetBackdropColor(0, 0.6, 1, 0.15)
preview:SetBackdropBorderColor(0, 0.8, 1, 0.8)
preview:Hide()
preview.icon = preview:CreateTexture(nil, "ARTWORK")
preview.icon:SetSize(48, 48)
preview.icon:SetPoint("LEFT", 8, 0)
preview.icon:SetTexCoord(0.08, 0.92, 0.08, 0.92)
preview.text = preview:CreateFontString(nil, "OVERLAY", "GameFontNormalLarge")
preview.text:SetPoint("LEFT", preview.icon, "RIGHT", 10, 0)
preview.label = preview:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
preview.label:SetPoint("BOTTOM", preview, "TOP", 0, 4)

-------------------------------------------------------------------------------
-- Look and position
-------------------------------------------------------------------------------
local original          -- the alert's points and scale before Laif UI changed them
local border
local decorHooked = false

local function Plain() return enabled and Get("plain") end

local function UpdateDecor()
  local f = Frame()
  if not f then return end
  for _, key in ipairs(DECOR) do
    local t = f[key]
    if t then
      if Plain() then t:Hide() else t:Show() end
      if not decorHooked and t.Show then
        hooksecurefunc(t, "Show", function(self) if Plain() then self:Hide() end end)
      end
    end
  end
  decorHooked = true
  if f.Icon and not border then
    border = LaifUI.CreateBorder(f, 1)
    border:SetPoint("TOPLEFT", f.Icon, "TOPLEFT", -1, 1)
    border:SetPoint("BOTTOMRIGHT", f.Icon, "BOTTOMRIGHT", 1, -1)
    border:SetBorderColor(0, 0, 0, 1)
  end
  if border then border:SetShown(Plain() and true or false) end
end

-- Places a frame (the alert or the preview) docked or free.
local function Place(f)
  f:ClearAllPoints()
  local holder, anchor = DockTarget()
  if holder then
    if anchor == "below" then
      f:SetPoint("TOP", holder, "BOTTOM", 0, -GAP)
    elseif anchor == "left" then
      f:SetPoint("RIGHT", holder, "LEFT", -GAP, 0)
    elseif anchor == "right" then
      f:SetPoint("LEFT", holder, "RIGHT", GAP, 0)
    else
      f:SetPoint("BOTTOM", holder, "TOP", 0, GAP)
    end
  else
    -- Offsets in UIParent units: divided by the frame's own scale.
    local s = f:GetScale()
    f:SetPoint("CENTER", UIParent, "CENTER", Get("x") / s, Get("y") / s)
  end
end

local function Layout()
  local f = Frame()
  if not f then return end
  if enabled then
    if not original then
      original = { scale = f:GetScale(), points = {} }
      for i = 1, f:GetNumPoints() do original.points[i] = { f:GetPoint(i) } end
    end
    f:SetScale(Get("scale") / 100)
    Place(f)
  elseif original then
    f:SetScale(original.scale)
    f:ClearAllPoints()
    for _, p in ipairs(original.points) do f:SetPoint(unpack(p)) end
    original = nil
  end
  UpdateDecor()

  if unlocked then
    preview:SetScale(Get("scale") / 100)
    preview:SetSize(f:GetWidth(), f:GetHeight())
    Place(preview)
    preview:EnableMouse(DockTarget() == nil)
    preview.icon:SetTexture(C_Spell.GetSpellTexture(107570) or 132298)  -- Storm Bolt
    preview.text:SetText(LOSS_OF_CONTROL_DISPLAY_STUN or "Stunned")
    preview.label:SetText(DockTarget() and L["LOC_DOCKED_NOTE"] or L["LOC_DRAG"])
    preview:Show()
  else
    preview:Hide()
  end
end
LaifUI.LayoutLossOfControl = Layout  -- the Defensive Display calls it when it moves

-------------------------------------------------------------------------------
-- Dragging (free position)
-------------------------------------------------------------------------------
local OnMoved
preview:SetScript("OnDragStart", function(self) if unlocked and not DockTarget() then self:StartMoving() end end)
preview:SetScript("OnDragStop", function(self)
  self:StopMovingOrSizing()
  local s = self:GetScale()
  local px, py = self:GetCenter()
  local ux, uy = UIParent:GetCenter()
  if px and ux then
    local db = DB()
    db.x, db.y = math.floor(px * s - ux + 0.5), math.floor(py * s - uy + 0.5)
  end
  Layout()
  if OnMoved then OnMoved() end
end)

local function SetUnlocked(on)
  unlocked = on and enabled and Frame() ~= nil
  Layout()
end

-------------------------------------------------------------------------------
-- Module
-------------------------------------------------------------------------------
local hooked = false
local events = CreateFrame("Frame")
events:RegisterEvent("PLAYER_LOGIN")
events:SetScript("OnEvent", function()
  local f = Frame()
  if f and not hooked then
    hooked = true
    -- WoW shows the alert anew each time: keep our place and look.
    f:HookScript("OnShow", function()
      if enabled then
        Place(f)
        UpdateDecor()
      end
    end)
  end
  Layout()
end)

local function Apply(isEnabled)
  enabled = isEnabled
  if not enabled then unlocked = false end
  if IsLoggedIn() then Layout() end
end

-------------------------------------------------------------------------------
-- Settings page
-------------------------------------------------------------------------------
local page = LaifUI.CreatePage(L["LOC_LABEL"])
local function ModuleOn() return enabled and Frame() ~= nil end
local function Free() return ModuleOn() and DockTarget() == nil end
local function Setting(key)
  return function() return Get(key) end, function(v)
    DB()[key] = v
    if enabled then Layout() end
  end
end

page:Header(L["LOC_PAGE_POSITION"])
local get, set = Setting("anchor")
page:Dropdown(L["LOC_OPT_ANCHOR"], L["LOC_OPT_ANCHOR_TIP"], {
  { value = "above", text = L["LOC_ANCHOR_ABOVE"] },
  { value = "below", text = L["LOC_ANCHOR_BELOW"] },
  { value = "left",  text = L["LOC_ANCHOR_LEFT"] },
  { value = "right", text = L["LOC_ANCHOR_RIGHT"] },
  { value = "free",  text = L["LOC_ANCHOR_FREE"] },
}, get, set, { enabledIf = ModuleOn })
local halfW = math.floor((UIParent:GetWidth() or 2000) / 2)
local halfH = math.floor((UIParent:GetHeight() or 1200) / 2)
get, set = Setting("x")
page:Slider(L["LOC_OPT_X"], L["LOC_OPT_XY_TIP"], -halfW, halfW, 1, get, set, { format = "%d", enabledIf = Free })
get, set = Setting("y")
page:Slider(L["LOC_OPT_Y"], L["LOC_OPT_XY_TIP"], -halfH, halfH, 1, get, set, { format = "%d", enabledIf = Free })
local moveButton = page:Buttons({ { text = L["LOC_SHOW"], width = 200, onClick = function()
  SetUnlocked(not unlocked)
  page:Refresh()
end } })
page:Text(L["LOC_PAGE_POSITION_NOTE"], { font = "GameFontDisableSmall", height = 30 })
OnMoved = function() page:Refresh() end

page:Header(L["LOC_PAGE_LOOK"])
get, set = Setting("scale")
page:Slider(L["LOC_OPT_SCALE"], nil, 40, 150, 5, get, set, { format = "%d %%", enabledIf = ModuleOn })
get, set = Setting("plain")
page:Check(L["LOC_OPT_PLAIN"], L["LOC_OPT_PLAIN_TIP"], get, set, { enabledIf = ModuleOn })
local missing = page:Text("", { height = 18 })

page:OnRefresh(function()
  moveButton:SetText(unlocked and L["LOC_HIDE"] or L["LOC_SHOW"])
  moveButton:SetEnabled(ModuleOn())
  missing:SetText(Frame() and "" or L["LOC_MISSING"])
end)

LaifUI.RegisterModule({
  key      = MODULE,
  category = "combat",
  label    = L["LOC_LABEL"],
  tooltip  = L["LOC_TOOLTIP"],
  default  = true,
  page     = page,
  Apply    = Apply,
})
