local addonName, ns = ...
local L = ns.L

-- Cursor & Crosshair
-- * A ring around the mouse cursor (size, thickness, color, opacity, only in combat,
--   hidden while the mouse turns the camera).
-- * A cross at the character's position: the camera keeps the character in the middle
--   of the screen, so the cross sits fixed at the exact screen center (like EllesmereUI's
--   character crosshair; the position is deliberately not adjustable, so it always marks
--   where you stand). Only the look can be set: size, line thickness, gap, color,
--   opacity, outline, only in combat.
-- Both are own frames that don't take mouse clicks; nothing of Blizzard's is changed.

local MODULE = "cursorCrosshair"
local MEDIA = "Interface\\AddOns\\" .. addonName .. "\\Media\\"
local RINGS = { thin = MEDIA .. "RingThin", medium = MEDIA .. "RingMedium", thick = MEDIA .. "RingThick" }

local DEFAULTS = {
  ring = true, ringSize = 24, ringStyle = "thin", ringColor = "cyan", ringAlpha = 50,
  ringCombat = false, ringHideMouselook = true,
  cross = false, crossSize = 40, crossThickness = 2, crossGap = 0, crossColor = "class",
  crossAlpha = 80, crossCombat = false, crossOutline = true,
}

local COLORS = {
  white  = { 1, 1, 1 },
  red    = { 1, 0.2, 0.2 },
  green  = { 0.2, 1, 0.3 },
  cyan   = { 0, 0.8, 1 },
  yellow = { 1, 0.85, 0.1 },
  purple = { 0.7, 0.35, 1 },
}

local enabled = false

local function DB()
  if type(LaifUIDB.cursorCrosshairSettings) ~= "table" then LaifUIDB.cursorCrosshairSettings = {} end
  return LaifUIDB.cursorCrosshairSettings
end

local function Get(key)
  local v = LaifUIDB and DB()[key]
  if v == nil then return DEFAULTS[key] end
  return v
end

local function RGB(name)
  if name == "class" then
    local _, class = UnitClass("player")
    local c = C_ClassColor and class and C_ClassColor.GetClassColor(class)
    if c then return c.r, c.g, c.b end
    return 1, 1, 1
  end
  local c = COLORS[name] or COLORS.white
  return c[1], c[2], c[3]
end

local function InCombat()
  return InCombatLockdown() or UnitAffectingCombat("player")
end

-------------------------------------------------------------------------------
-- Cursor ring
-------------------------------------------------------------------------------
local ring = CreateFrame("Frame", "LaifUICursorRing", UIParent)
ring:SetFrameStrata("TOOLTIP")
ring:EnableMouse(false)
ring:Hide()
ring.tex = ring:CreateTexture(nil, "OVERLAY")
ring.tex:SetAllPoints()

local function RingWanted()
  if not (enabled and Get("ring")) then return false end
  if Get("ringCombat") and not InCombat() then return false end
  return true
end

-- Re-anchored only when the cursor (or the UI scale) moved.
local lastX, lastY, lastScale
ring:SetScript("OnUpdate", function(self)
  if Get("ringHideMouselook") and IsMouselooking and IsMouselooking() then
    self.tex:SetAlpha(0)
    return
  end
  self.tex:SetAlpha(1)
  local x, y = GetCursorPosition()
  local scale = UIParent:GetEffectiveScale()
  if x == lastX and y == lastY and scale == lastScale then return end
  lastX, lastY, lastScale = x, y, scale
  self:ClearAllPoints()
  self:SetPoint("CENTER", UIParent, "BOTTOMLEFT", x / scale, y / scale)
end)

local function StyleRing()
  local size = Get("ringSize")
  ring:SetSize(size, size)
  ring.tex:SetTexture(RINGS[Get("ringStyle")] or RINGS.medium)
  local r, g, b = RGB(Get("ringColor"))
  ring.tex:SetVertexColor(r, g, b)
  ring:SetAlpha(Get("ringAlpha") / 100)
end

-------------------------------------------------------------------------------
-- Crosshair
-------------------------------------------------------------------------------
local cross = CreateFrame("Frame", "LaifUICrosshair", UIParent)
cross:SetFrameStrata("BACKGROUND")
cross:EnableMouse(false)
cross:SetSize(1, 1)
cross:Hide()
cross.arms, cross.outlines = {}, {}
-- arm directions: x, y unit vectors
local ARMS = { { 1, 0 }, { -1, 0 }, { 0, 1 }, { 0, -1 } }
for i = 1, 4 do
  cross.outlines[i] = cross:CreateTexture(nil, "BORDER")
  cross.arms[i] = cross:CreateTexture(nil, "ARTWORK")
end

local function CrossWanted()
  if not (enabled and Get("cross")) then return false end
  if Get("crossCombat") and not InCombat() then return false end
  return true
end

local function StyleCross()
  cross:ClearAllPoints()
  cross:SetPoint("CENTER", UIParent, "CENTER", 0, 0)
  local length = Get("crossSize") / 2 - Get("crossGap")
  if length < 1 then length = 1 end
  local thick, gap = Get("crossThickness"), Get("crossGap")
  local r, g, b = RGB(Get("crossColor"))
  local outline = Get("crossOutline")
  for i, dir in ipairs(ARMS) do
    local arm, back = cross.arms[i], cross.outlines[i]
    local w, h = dir[1] ~= 0 and length or thick, dir[2] ~= 0 and length or thick
    local offset = gap + length / 2
    arm:ClearAllPoints()
    arm:SetPoint("CENTER", cross, "CENTER", dir[1] * offset, dir[2] * offset)
    arm:SetSize(w, h)
    arm:SetColorTexture(r, g, b, 1)
    back:ClearAllPoints()
    back:SetPoint("CENTER", arm, "CENTER")
    back:SetSize(w + 2, h + 2)
    back:SetColorTexture(0, 0, 0, 0.8)
    back:SetShown(outline)
  end
  cross:SetAlpha(Get("crossAlpha") / 100)
end

-------------------------------------------------------------------------------
-- Visibility
-------------------------------------------------------------------------------
local function UpdateVisibility()
  ring:SetShown(RingWanted())
  cross:SetShown(CrossWanted())
end

local function Refresh()
  StyleRing()
  StyleCross()
  UpdateVisibility()
end

local events = CreateFrame("Frame")
events:SetScript("OnEvent", function(_, event)
  if event == "PLAYER_LOGIN" or event == "UI_SCALE_CHANGED" or event == "DISPLAY_SIZE_CHANGED" then
    if enabled then Refresh() end
  else
    UpdateVisibility()
  end
end)

local function UpdateEvents()
  events:UnregisterAllEvents()
  events:RegisterEvent("PLAYER_LOGIN")
  if not enabled then return end
  events:RegisterEvent("UI_SCALE_CHANGED")
  events:RegisterEvent("DISPLAY_SIZE_CHANGED")
  events:RegisterEvent("PLAYER_REGEN_DISABLED")
  events:RegisterEvent("PLAYER_REGEN_ENABLED")
end
events:RegisterEvent("PLAYER_LOGIN")

local function Apply(isEnabled)
  enabled = isEnabled
  UpdateEvents()
  if IsLoggedIn() then Refresh() else UpdateVisibility() end
end

-------------------------------------------------------------------------------
-- Settings page
-------------------------------------------------------------------------------
local page = LaifUI.CreatePage(L["CUR_LABEL"])
local function ModuleOn() return enabled end
local function Requires(key) return function() return enabled and Get(key) end end
local function Setting(key)
  return function() return Get(key) end, function(v)
    DB()[key] = v
    if enabled then Refresh() end
  end
end
local COLOR_CHOICES = {
  { value = "class",  text = L["CUR_COLOR_CLASS"] },
  { value = "white",  text = L["CUR_COLOR_WHITE"] },
  { value = "red",    text = L["CUR_COLOR_RED"] },
  { value = "green",  text = L["CUR_COLOR_GREEN"] },
  { value = "cyan",   text = L["CUR_COLOR_CYAN"] },
  { value = "yellow", text = L["CUR_COLOR_YELLOW"] },
  { value = "purple", text = L["CUR_COLOR_PURPLE"] },
}

page:Header(L["CUR_PAGE_RING"])
local get, set = Setting("ring")
page:Check(L["CUR_OPT_RING"], L["CUR_OPT_RING_TIP"], get, set, { enabledIf = ModuleOn })
get, set = Setting("ringSize")
page:Slider(L["CUR_OPT_SIZE"], nil, 16, 128, 2, get, set, { format = "%d px", enabledIf = Requires("ring") })
get, set = Setting("ringStyle")
page:Dropdown(L["CUR_OPT_RING_STYLE"], nil, {
  { value = "thin", text = L["CUR_RING_THIN"] }, { value = "medium", text = L["CUR_RING_MEDIUM"] },
  { value = "thick", text = L["CUR_RING_THICK"] },
}, get, set, { enabledIf = Requires("ring") })
get, set = Setting("ringColor")
page:Dropdown(L["CUR_OPT_COLOR"], nil, COLOR_CHOICES, get, set, { enabledIf = Requires("ring") })
get, set = Setting("ringAlpha")
page:Slider(L["CUR_OPT_ALPHA"], nil, 10, 100, 5, get, set, { format = "%d %%", enabledIf = Requires("ring") })
get, set = Setting("ringCombat")
page:Check(L["CUR_OPT_COMBAT"], nil, get, set, { enabledIf = Requires("ring") })
get, set = Setting("ringHideMouselook")
page:Check(L["CUR_OPT_MOUSELOOK"], L["CUR_OPT_MOUSELOOK_TIP"], get, set, { enabledIf = Requires("ring") })

page:Header(L["CUR_PAGE_CROSS"])
get, set = Setting("cross")
page:Check(L["CUR_OPT_CROSS"], L["CUR_OPT_CROSS_TIP"], get, set, { enabledIf = ModuleOn })
get, set = Setting("crossSize")
page:Slider(L["CUR_OPT_SIZE"], nil, 8, 100, 2, get, set, { format = "%d px", enabledIf = Requires("cross") })
get, set = Setting("crossThickness")
page:Slider(L["CUR_OPT_THICKNESS"], nil, 1, 8, 1, get, set, { format = "%d px", enabledIf = Requires("cross") })
get, set = Setting("crossGap")
page:Slider(L["CUR_OPT_GAP"], L["CUR_OPT_GAP_TIP"], 0, 20, 1, get, set, { format = "%d px", enabledIf = Requires("cross") })
get, set = Setting("crossColor")
page:Dropdown(L["CUR_OPT_COLOR"], nil, COLOR_CHOICES, get, set, { enabledIf = Requires("cross") })
get, set = Setting("crossAlpha")
page:Slider(L["CUR_OPT_ALPHA"], nil, 10, 100, 5, get, set, { format = "%d %%", enabledIf = Requires("cross") })
get, set = Setting("crossOutline")
page:Check(L["CUR_OPT_OUTLINE"], nil, get, set, { enabledIf = Requires("cross") })
get, set = Setting("crossCombat")
page:Check(L["CUR_OPT_COMBAT"], nil, get, set, { enabledIf = Requires("cross") })

LaifUI.RegisterModule({
  key      = MODULE,
  category = "combat",
  label    = L["CUR_LABEL"],
  tooltip  = L["CUR_TOOLTIP"],
  default  = true,
  page     = page,
  Apply    = Apply,
})
