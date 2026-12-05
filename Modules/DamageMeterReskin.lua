local addonName, ns = ...
local L = ns.L

-- Blizzard Damage Meter Reskin
-- * Hides the title bar background (the "Header" texture) of every damage meter
--   window. The texture is only made invisible (alpha 0), not hidden: the bar list is
--   anchored to it, so the layout stays exactly as Blizzard builds it.
-- * Title bar on mouse-over: the title ("Damage Done"), timer and buttons are hidden
--   and fade in while the mouse is over the window (or one of its menus is open).
-- * Keeps every window at 60% opacity, on the same scale as Blizzard's own Edit Mode
--   "Transparency" setting (100 = fully visible).
-- * Bars: texture, dark background instead of Blizzard's shadow, thin black border.
-- * Spec / class icons: square (border cut off, thin black frame) or round with a
--   ring in the class color.
--   (Blizzard's Edit Mode keeps style, bar height, text size, class colors and icons.)
-- Only post-hooks (hooksecurefunc) and look changes (alpha, texture, vertex color) on
-- Blizzard's frames are used; no damage values are read. Blizzard's damage meter and
-- Edit Mode code stay untainted.

local MODULE = "damageMeterReskin"
local WINDOW_ALPHA = 0.6
local FADE_TIME = 0.2
local HEADER_KEYS = { "SessionTimer", "MinimizeButton", "SettingsDropdown", "SessionDropdown", "DamageMeterTypeDropdown" }
local MENU_KEYS = { "SettingsDropdown", "SessionDropdown", "DamageMeterTypeDropdown" }

local DEFAULTS = {
  headerHover = true,
  barTexture  = "default",
  barBackground = "dark",   -- "blizzard" | "dark"
  barBorder   = true,
  iconStyle   = "square",   -- "blizzard" | "square" | "round"
}

local enabled = false
local hooked = false
local skinned = false  -- a disabled reskin leaves Blizzard's windows alone unless it skinned them

local function DB()
  if type(LaifUIDB.damageMeterSettings) ~= "table" then LaifUIDB.damageMeterSettings = {} end
  return LaifUIDB.damageMeterSettings
end

local function Get(key)
  local v = LaifUIDB and DB()[key]
  if v == nil then return DEFAULTS[key] end
  return v
end

local function BlizzardWindowAlpha()
  return (DamageMeter.GetWindowAlpha and DamageMeter:GetWindowAlpha()) or 1
end

local function ForEachWindow(fn)
  if DamageMeter and DamageMeter.ForEachSessionWindow then DamageMeter:ForEachSessionWindow(fn) end
end

-------------------------------------------------------------------------------
-- Title bar on mouse-over
-------------------------------------------------------------------------------
local headerAlpha = {}   -- [window] = current alpha of its title bar parts

local function SetHeaderAlpha(window, alpha)
  headerAlpha[window] = alpha
  for _, key in ipairs(HEADER_KEYS) do
    local part = window[key]
    if type(part) == "table" and part.SetAlpha then part:SetAlpha(alpha) end
  end
end

local function MenuOpen(window)
  for _, key in ipairs(MENU_KEYS) do
    local dropdown = window[key]
    if type(dropdown) == "table" and dropdown.IsMenuOpen and dropdown:IsMenuOpen() then return true end
  end
  return false
end

local fader = CreateFrame("Frame")
fader:Hide()
-- Every frame only while a title bar fades; otherwise the mouse is checked 20 times a second.
local fadeStep, fading, sinceCheck = 0, false, 0
local function FadeWindow(window)
  if not window:IsVisible() then return end
  local target = (window:IsMouseOver() or MenuOpen(window)) and 1 or 0
  local alpha = headerAlpha[window] or 0
  if alpha ~= target then
    alpha = alpha < target and math.min(target, alpha + fadeStep) or math.max(target, alpha - fadeStep)
    SetHeaderAlpha(window, alpha)
    if alpha ~= target then fading = true end
  end
end
fader:SetScript("OnUpdate", function(_, elapsed)
  sinceCheck = sinceCheck + elapsed
  if not fading and sinceCheck < 0.05 then return end
  fadeStep = elapsed / FADE_TIME  -- one frame of fading (no jump after a pause)
  sinceCheck, fading = 0, false
  ForEachWindow(FadeWindow)
end)

local function UpdateHeaderMode()
  local hover = enabled and Get("headerHover")
  ForEachWindow(function(window)
    if hover then
      -- (Re)apply the current alpha: a re-set-up window may have new parts.
      SetHeaderAlpha(window, headerAlpha[window] or (window:IsMouseOver() and 1 or 0))
    elseif headerAlpha[window] ~= nil then
      SetHeaderAlpha(window, 1)
      headerAlpha[window] = nil
    end
  end)
  fader:SetShown(hover and true or false)
end

-------------------------------------------------------------------------------
-- Bars
-------------------------------------------------------------------------------
local entryState = setmetatable({}, { __mode = "k" })
local StyleIcon  -- defined below (spec / class icon)

local function StyleEntry(entry)
  if type(entry) ~= "table" or not entry.StatusBar then return end
  local s = entryState[entry]
  if not s then
    if not enabled then return end
    s = {}
    entryState[entry] = s
  end
  local bar = entry.StatusBar
  local tex = bar:GetStatusBarTexture()

  -- Texture
  local value = enabled and Get("barTexture") or "default"
  local path = value ~= "default" and LaifUI.BarTexturePath and LaifUI.BarTexturePath(value)
  if tex then
    if path then
      if s.atlas == nil then s.atlas = tex:GetAtlas() or false end
      tex:SetTexture(path)
    elseif s.atlas then
      tex:SetAtlas(s.atlas)
      s.atlas = nil
    end
  end

  -- Background: Blizzard's shadow or an even dark one.
  local dark = enabled and Get("barBackground") == "dark"
  if type(bar.Background) == "table" then bar.Background:SetAlpha(dark and 0 or 1) end
  if type(bar.BackgroundEdge) == "table" then bar.BackgroundEdge:SetAlpha(dark and 0 or 1) end
  if dark and not s.bg then
    s.bg = bar:CreateTexture(nil, "BACKGROUND", nil, -1)
    s.bg:SetAllPoints()
    s.bg:SetColorTexture(0, 0, 0, 0.5)
  end
  if s.bg then s.bg:SetShown(dark) end

  -- Thin black border around the bar.
  local border = enabled and Get("barBorder")
  if border and not s.border then
    s.border = LaifUI.CreateBorder(bar)
    s.border:SetPoint("TOPLEFT", -1, 1)
    s.border:SetPoint("BOTTOMRIGHT", 1, -1)
  end
  if s.border then s.border:SetShown(border and true or false) end

  StyleIcon(entry, s)
end

-- Spec / class icon -----------------------------------------------------------
local function Usable(v)
  return v ~= nil and not (issecretvalue and issecretvalue(v))
end

function StyleIcon(entry, s)
  local holder = entry.Icon
  local icon = type(holder) == "table" and holder.Icon
  if type(icon) ~= "table" or not icon.SetTexCoord then return end
  local style = enabled and Get("iconStyle") or "blizzard"
  if not s.iconCoords then s.iconCoords = { icon:GetTexCoord() } end

  -- Square: cut off the icon's own border, thin black frame around it.
  if style == "square" then
    icon:SetTexCoord(0.08, 0.92, 0.08, 0.92)
  elseif style == "round" then
    icon:SetTexCoord(0, 1, 0, 1)
  else
    icon:SetTexCoord(unpack(s.iconCoords))
  end
  if style == "square" and not s.iconFrame then
    s.iconFrame = LaifUI.CreateBorder(holder)
    s.iconFrame:SetAllPoints(holder)
  end
  if s.iconFrame then s.iconFrame:SetShown(style == "square") end

  -- Round: circle mask and a ring in the class color behind the icon.
  if style == "round" and not s.mask then
    s.mask = holder:CreateMaskTexture()
    s.mask:SetAtlas("CircleMask")
    s.mask:SetPoint("TOPLEFT", 1, -1)
    s.mask:SetPoint("BOTTOMRIGHT", -1, 1)
    s.ring = holder:CreateTexture(nil, "BACKGROUND")
    s.ring:SetAllPoints(holder)
    s.ring:SetAtlas("CircleMask")
  end
  if s.mask then
    if style == "round" and not s.masked then icon:AddMaskTexture(s.mask) s.masked = true
    elseif style ~= "round" and s.masked then icon:RemoveMaskTexture(s.mask) s.masked = false end
    s.ring:SetShown(style == "round")
    if style == "round" then
      local class = entry.classFilename or entry.unitClassFilename
      local c = Usable(class) and class ~= "" and RAID_CLASS_COLORS and RAID_CLASS_COLORS[class]
      if c then s.ring:SetVertexColor(c.r, c.g, c.b) else s.ring:SetVertexColor(0, 0, 0) end
    end
  end
end

local function StyleEntryIcon(entry)
  local s = entryState[entry]
  if s or enabled then
    if not s then s = {} entryState[entry] = s end
    StyleIcon(entry, s)
  end
end

local function ForEachEntry(fn)
  ForEachWindow(function(window)
    local box = window.GetScrollBox and window:GetScrollBox()
    if box and box.ForEachFrame then box:ForEachFrame(fn) end
    local own = window.GetLocalPlayerEntry and window:GetLocalPlayerEntry()
    if own then fn(own) end
  end)
end

-------------------------------------------------------------------------------
-- Windows
-------------------------------------------------------------------------------
-- The ability breakdown (click on a name): Blizzard's framed background is made
-- invisible (it stays, the list is anchored to it) and a flat dark one is shown.
local sourceBg = setmetatable({}, { __mode = "k" })  -- [source window] = our texture
local function SkinSourceWindow(window)
  local src = window.GetSourceWindow and window:GetSourceWindow()
  local blizzard = src and src.GetBackground and src:GetBackground()
  if not blizzard then return end
  local bg = sourceBg[src]
  if enabled and not bg then
    bg = src:CreateTexture(nil, "BACKGROUND", nil, -1)
    bg:SetAllPoints(blizzard)
    bg:SetColorTexture(0.05, 0.05, 0.06, 0.85)
    sourceBg[src] = bg
  end
  blizzard:SetAlpha(enabled and 0 or 1)
  if bg then bg:SetShown(enabled) end
end

local function SkinWindow(window)
  if not window or not window.Header then return end
  if enabled then
    window.Header:SetAlpha(0)
    window:SetAlpha(WINDOW_ALPHA)
  else
    window.Header:SetAlpha(1)
    window:SetAlpha(BlizzardWindowAlpha())
  end
  SkinSourceWindow(window)
end

local function ApplyAll()
  if not enabled and not skinned then return end
  ForEachWindow(SkinWindow)
  ForEachEntry(StyleEntry)
  UpdateHeaderMode()
  skinned = enabled
end

local hookedEntries = setmetatable({}, { __mode = "k" })
local function InstallHooks()
  if hooked then return true end
  if not (DamageMeter and DamageMeter.SetupSessionWindow and DamageMeter.OnWindowAlphaChanged) then
    return false
  end
  hooked = true
  -- New or re-shown windows (Blizzard sets their alpha in here).
  hooksecurefunc(DamageMeter, "SetupSessionWindow", function(_, _, windowData)
    if enabled then
      SkinWindow(windowData and windowData.sessionWindow)
      UpdateHeaderMode()
      skinned = true
    end
  end)
  -- Blizzard's transparency setting changed (Edit Mode): keep ours.
  hooksecurefunc(DamageMeter, "OnWindowAlphaChanged", function()
    if enabled then ApplyAll() end
  end)
  -- Bars: entries created from now on get the hooks through the mixins, existing
  -- ones are hooked directly. Blizzard re-applies its style (background) in UpdateStyle.
  -- UpdateIcon may set an atlas (class icon), which resets the icon's cut-out.
  for _, mixin in ipairs({ DamageMeterSourceEntryMixin, DamageMeterSpellEntryMixin }) do
    if type(mixin) == "table" then
      if mixin.UpdateStyle then hooksecurefunc(mixin, "UpdateStyle", StyleEntry) end
      if mixin.UpdateIcon then hooksecurefunc(mixin, "UpdateIcon", StyleEntryIcon) end
    end
  end
  ForEachEntry(function(entry)
    if not hookedEntries[entry] then
      hookedEntries[entry] = true
      if entry.UpdateStyle then hooksecurefunc(entry, "UpdateStyle", StyleEntry) end
      if entry.UpdateIcon then hooksecurefunc(entry, "UpdateIcon", StyleEntryIcon) end
    end
  end)
  return true
end

local waiter

local function Apply(isEnabled)
  enabled = isEnabled
  if InstallHooks() then
    ApplyAll()
    return
  end
  -- Blizzard_DamageMeter not loaded yet: wait for it (only needed when enabled).
  if enabled and not waiter then
    waiter = CreateFrame("Frame")
    waiter:RegisterEvent("ADDON_LOADED")
    waiter:SetScript("OnEvent", function(self, _, name)
      if name ~= "Blizzard_DamageMeter" then return end
      self:UnregisterEvent("ADDON_LOADED")
      if InstallHooks() then ApplyAll() end
    end)
  end
end

-------------------------------------------------------------------------------
-- Settings page
-------------------------------------------------------------------------------
local page = LaifUI.CreatePage(L["DM_PAGE_TITLE"])
local function ModuleOn() return enabled end
local function Setting(key)
  return function() return Get(key) end, function(v)
    DB()[key] = v
    if enabled then ApplyAll() end
  end
end

page:Text(L["DM_PAGE_NOTE"], { font = "GameFontDisableSmall", height = 30 })
page:Header(L["DM_PAGE_WINDOW"])
local get, set = Setting("headerHover")
page:Check(L["DM_OPT_HEADER_HOVER"], L["DM_OPT_HEADER_HOVER_TIP"], get, set, { enabledIf = ModuleOn })
page:Header(L["DM_PAGE_BARS"])
get, set = Setting("barTexture")
page:Dropdown(L["DM_OPT_TEXTURE"], nil, function() return LaifUI.BarTextureChoices and LaifUI.BarTextureChoices() or {} end,
  get, set, { enabledIf = ModuleOn })
get, set = Setting("barBackground")
page:Dropdown(L["DM_OPT_BG"], nil, {
  { value = "dark", text = L["DM_BG_DARK"] }, { value = "blizzard", text = L["DM_BG_BLIZZARD"] },
}, get, set, { enabledIf = ModuleOn })
get, set = Setting("barBorder")
page:Check(L["DM_OPT_BORDER"], L["DM_OPT_BORDER_TIP"], get, set, { enabledIf = ModuleOn })
get, set = Setting("iconStyle")
page:Dropdown(L["DM_OPT_ICONS"], L["DM_OPT_ICONS_TIP"], {
  { value = "square", text = L["DM_ICON_SQUARE"] }, { value = "round", text = L["DM_ICON_ROUND"] },
  { value = "blizzard", text = L["DM_ICON_BLIZZARD"] },
}, get, set, { enabledIf = ModuleOn })

LaifUI.RegisterModule({
  key     = MODULE,
  category = "interface",
  label   = L["DM_RESKIN_LABEL"],
  tooltip = L["DM_RESKIN_TOOLTIP"],
  default = true,
  page    = page,
  Apply   = Apply,
})
