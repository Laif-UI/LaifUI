local addonName, ns = ...
local L = ns.L

-- Personal Resource Display (Blizzard_PersonalResourceDisplay, 12.x)
-- * Removes the dark background behind the health / power bars.
-- * Bar texture selectable (built-in textures, plus LibSharedMedia if another
--   addon provides it).
-- * Optional size override (width, bar heights, scale) on top of Edit Mode.
-- * Optional own bar texts (format and font size).
--
-- Taint: Blizzard's bar text code does arithmetic on secret health values, which
-- only works while its execution is untainted. So no field of Blizzard's frames is
-- ever written; we only call widget methods (SetAlpha, SetTexture, SetWidth, ...)
-- and use post-hooks. Our own texts use the secret-safe APIs
-- (AbbreviateLargeNumbers, UnitHealthPercent, FontString:SetFormattedText).

local MODULE = "personalResource"
local BG_ATLAS = "UI-HUD-CoolDownManager-Bar-BG"

local DEFAULTS = {
  hideBackground = true,
  texture        = "default",
  resize         = false,
  width          = 200,
  healthHeight   = 20,
  powerHeight    = 10,
  scale          = 100,
  customText     = false,
  healthText     = "both",
  powerText      = "current",
  fontSize       = 12,
}

local TEXTURES = {
  { value = "default", text = L["PRD_TEX_DEFAULT"] },
  { value = "Interface\\Buttons\\WHITE8X8",                         text = L["PRD_TEX_FLAT"] },
  { value = "Interface\\TargetingFrame\\UI-StatusBar",              text = L["PRD_TEX_SMOOTH"] },
  { value = "Interface\\TargetingFrame\\UI-TargetingFrame-BarFill", text = L["PRD_TEX_FILL"] },
  { value = "Interface\\RaidFrame\\Raid-Bar-Hp-Fill",               text = L["PRD_TEX_RAID"] },
  { value = "Interface\\PaperDollInfoFrame\\UI-Character-Skills-Bar", text = L["PRD_TEX_SKILL"] },
}

local TEXT_FORMATS = {
  { value = "none",       text = L["PRD_FMT_NONE"] },
  { value = "current",    text = L["PRD_FMT_CURRENT"] },
  { value = "currentMax", text = L["PRD_FMT_CURRENT_MAX"] },
  { value = "percent",    text = L["PRD_FMT_PERCENT"] },
  { value = "both",       text = L["PRD_FMT_BOTH"] },
}

local enabled = false
local frame          -- PersonalResourceDisplayFrame
local hooked = false
local touched = false

local function DB()
  local db = LaifUIDB.prdSettings
  if type(db) ~= "table" then
    db = {}
    LaifUIDB.prdSettings = db
  end
  return db
end

local function Get(key)
  local v = LaifUIDB and DB()[key]
  if v == nil then return DEFAULTS[key] end
  return v
end

-------------------------------------------------------------------------------
-- Bars
-------------------------------------------------------------------------------
local function Bars()
  if not frame then return {} end
  local health = frame.HealthBarsContainer and frame.HealthBarsContainer.healthBar
  return { health, frame.PowerBar, frame.AlternatePowerBar }
end

local backgrounds = {}  -- bar -> its background texture (found once)
local function Background(bar)
  if backgrounds[bar] == nil then
    backgrounds[bar] = false
    for _, region in ipairs({ bar:GetRegions() }) do
      if region:IsObjectType("Texture") and region:GetDrawLayer() == "BACKGROUND"
        and region:GetAtlas() == BG_ATLAS then
        backgrounds[bar] = region
        break
      end
    end
  end
  return backgrounds[bar] or nil
end

-- LibSharedMedia (optional, provided by other addons).
local function SharedMedia()
  local lsm = LibStub and LibStub("LibSharedMedia-3.0", true)
  return lsm and lsm.List and lsm.Fetch and lsm or nil
end

local function TextureChoices()
  local list = {}
  for _, t in ipairs(TEXTURES) do list[#list + 1] = t end
  local lsm = SharedMedia()
  if lsm then
    for _, name in ipairs(lsm:List("statusbar")) do
      list[#list + 1] = { value = "lsm:" .. name, text = name .. " |cff888888(SharedMedia)|r" }
    end
  end
  return list
end

local function TexturePath(value)
  if value:sub(1, 4) == "lsm:" then
    local lsm = SharedMedia()
    return lsm and lsm:Fetch("statusbar", value:sub(5), true)
  end
  return value
end

-- Shared with other modules (Cooldown Display bars).
LaifUI.BarTextureChoices, LaifUI.BarTexturePath = TextureChoices, TexturePath

local originalAtlas = {}  -- bar -> Blizzard's atlas, to restore "default"
local function ApplyTexture(bar)
  local tex = bar:GetStatusBarTexture()
  if not tex then return end
  local value = enabled and Get("texture") or "default"
  local path = value ~= "default" and TexturePath(value)
  if path then
    if originalAtlas[bar] == nil then originalAtlas[bar] = tex:GetAtlas() or false end
    tex:SetTexture(path)
  elseif originalAtlas[bar] then
    tex:SetAtlas(originalAtlas[bar])
  end
end

local function ApplyBars()
  for _, bar in ipairs(Bars()) do
    if bar then
      local bg = Background(bar)
      if bg then bg:SetAlpha(enabled and Get("hideBackground") and 0 or 1) end
      ApplyTexture(bar)
    end
  end
end

-------------------------------------------------------------------------------
-- Size override (Edit Mode values are remembered from its calls)
-------------------------------------------------------------------------------
local blizzard = {}       -- last values Edit Mode set: healthHeight, powerHeight, scale
local sizeTouched = false
local pendingSize = false

local function ApplySize()
  if not frame then return end
  if InCombatLockdown() then
    pendingSize = true
    return
  end
  local override = enabled and Get("resize")
  if not override and not sizeTouched then return end
  local w, hh, ph, scale
  if override then
    w, hh, ph, scale = Get("width"), Get("healthHeight"), Get("powerHeight"), Get("scale") / 100
  else
    hh, ph, scale = blizzard.healthHeight, blizzard.powerHeight, blizzard.scale
  end
  if w then
    frame:SetWidth(w)
    frame.HealthBarsContainer:SetWidth(w)
    frame.PowerBar:SetWidth(w)
    frame.AlternatePowerBar:SetWidth(w)
    frame.ClassFrameContainer:SetWidth(w)
  else
    frame:UpdateBarWidth()  -- Blizzard recomputes its own width
  end
  if hh then frame.HealthBarsContainer:SetHeight(hh) end
  if ph then
    frame.PowerBar:SetHeight(ph)
    frame.AlternatePowerBar:SetHeight(ph)
  end
  if scale then frame:SetScale(scale) end
  frame:UpdateFrameHeight()
  sizeTouched = override
end

-------------------------------------------------------------------------------
-- Own texts
-------------------------------------------------------------------------------
local texts = {}        -- bar -> FontString
local textEvents = CreateFrame("Frame")
local textsOn = false

local BLIZZARD_TEXTS = { "TextString", "LeftText", "RightText" }

local function Percent(isHealth, powerType)
  if not CurveConstants or not CurveConstants.ScaleTo100 then return nil end
  if isHealth then
    return UnitHealthPercent and UnitHealthPercent("player", true, CurveConstants.ScaleTo100)
  end
  return UnitPowerPercent and UnitPowerPercent("player", powerType, false, CurveConstants.ScaleTo100)
end

local function SetBarText(fs, format, value, maxValue, percent)
  if format == "none" then
    fs:SetText("")
  elseif format == "current" then
    fs:SetText(AbbreviateLargeNumbers(value))
  elseif format == "currentMax" then
    fs:SetFormattedText("%s / %s", AbbreviateLargeNumbers(value), AbbreviateLargeNumbers(maxValue))
  elseif format == "percent" then
    if percent then fs:SetFormattedText("%.0f%%", percent) else fs:SetText(AbbreviateLargeNumbers(value)) end
  else
    if percent then
      fs:SetFormattedText("%s  |  %.0f%%", AbbreviateLargeNumbers(value), percent)
    else
      fs:SetText(AbbreviateLargeNumbers(value))
    end
  end
end

local function UpdateHealthText()
  local health = frame.HealthBarsContainer.healthBar
  local fs = texts[health]
  if fs then
    SetBarText(fs, Get("healthText"), UnitHealth("player"), UnitHealthMax("player"), Percent(true))
  end
end

local function UpdatePowerText()
  local fs = texts[frame.PowerBar]
  if fs then
    local powerType = UnitPowerType("player")
    SetBarText(fs, Get("powerText"), UnitPower("player", powerType), UnitPowerMax("player", powerType),
      Percent(false, powerType))
  end
end

textEvents:SetScript("OnEvent", function(_, event)
  if event == "UNIT_HEALTH" or event == "UNIT_MAXHEALTH" then
    UpdateHealthText()
  else
    UpdatePowerText()
  end
end)

local function CreateText(bar)
  if texts[bar] then return texts[bar] end
  local holder = CreateFrame("Frame", nil, bar)
  holder:SetAllPoints()
  holder:SetFrameLevel(bar:GetFrameLevel() + 5)
  local fs = holder:CreateFontString(nil, "OVERLAY", "TextStatusBarText")
  fs:SetPoint("CENTER")
  texts[bar] = fs
  return fs
end

local function SetTextEvents(on)
  if on == textsOn then return end
  textsOn = on
  if on then
    textEvents:RegisterUnitEvent("UNIT_HEALTH", "player")
    textEvents:RegisterUnitEvent("UNIT_MAXHEALTH", "player")
    textEvents:RegisterUnitEvent("UNIT_POWER_FREQUENT", "player")
    textEvents:RegisterUnitEvent("UNIT_MAXPOWER", "player")
    textEvents:RegisterUnitEvent("UNIT_DISPLAYPOWER", "player")
  else
    textEvents:UnregisterAllEvents()
  end
end

local function ApplyTexts()
  if not frame then return end
  local custom = enabled and Get("customText")
  local health = frame.HealthBarsContainer.healthBar
  for _, bar in ipairs({ health, frame.PowerBar }) do
    for _, key in ipairs(BLIZZARD_TEXTS) do
      if bar[key] then bar[key]:SetAlpha(custom and 0 or 1) end
    end
    if custom then
      local fs = CreateText(bar)
      local file, _, flags = fs:GetFont()
      if file then fs:SetFont(file, Get("fontSize"), flags) end
      fs:GetParent():Show()
    elseif texts[bar] then
      texts[bar]:GetParent():Hide()
    end
  end
  -- Events only while our texts are on and the display is visible.
  SetTextEvents(custom and frame:IsShown())
  if custom and frame:IsShown() then
    UpdateHealthText()
    UpdatePowerText()
  end
end

-------------------------------------------------------------------------------
-- Hooks
-------------------------------------------------------------------------------
local function ApplyAll()
  if not frame then return end
  if not enabled and not touched then return end
  ApplyBars()
  ApplySize()
  ApplyTexts()
  touched = enabled
end

local combatFrame = CreateFrame("Frame")
combatFrame:SetScript("OnEvent", function()
  if pendingSize then
    pendingSize = false
    ApplySize()
  end
end)

local function InstallHooks()
  if hooked or not frame then return end
  hooked = true
  blizzard.healthHeight = frame.HealthBarsContainer:GetHeight()
  blizzard.powerHeight = frame.PowerBar:GetHeight()
  blizzard.scale = frame:GetScale()

  -- Edit Mode applies its settings through these; remember them, keep ours.
  hooksecurefunc(frame, "SetHealthBarHeight", function(_, h)
    blizzard.healthHeight = h
    if enabled and Get("resize") then ApplySize() end
  end)
  hooksecurefunc(frame, "SetPowerBarHeight", function(_, h)
    blizzard.powerHeight = h
    if enabled and Get("resize") then ApplySize() end
  end)
  hooksecurefunc(frame, "SetSize", function(_, size)
    blizzard.scale = size / 100
    if enabled and Get("resize") then ApplySize() end
  end)
  hooksecurefunc(frame, "UpdateBarWidth", function()
    if enabled and Get("resize") and not InCombatLockdown() then ApplySize() end
  end)
  -- First setup and spec / power type changes may set Blizzard's atlas again.
  hooksecurefunc(frame, "Setup", function() if enabled then ApplyBars() end end)
  hooksecurefunc(frame, "UpdateAlternatePowerBar", function() if enabled then ApplyBars() end end)
  hooksecurefunc(frame, "UpdatePowerBar", function()
    if enabled and Get("customText") then UpdatePowerText() end
  end)
  frame:HookScript("OnShow", function() if enabled then ApplyTexts() end end)
  frame:HookScript("OnHide", function() SetTextEvents(false) end)
  combatFrame:RegisterEvent("PLAYER_REGEN_ENABLED")
end

local waiter
local function FindFrame()
  frame = PersonalResourceDisplayFrame
  if frame then
    InstallHooks()
    return true
  end
  return false
end

local function Apply(isEnabled)
  enabled = isEnabled
  if not frame and not FindFrame() then
    if enabled and not waiter then
      waiter = CreateFrame("Frame")
      waiter:RegisterEvent("ADDON_LOADED")
      waiter:SetScript("OnEvent", function(self, _, name)
        if name ~= "Blizzard_PersonalResourceDisplay" then return end
        self:UnregisterEvent("ADDON_LOADED")
        if FindFrame() then ApplyAll() end
      end)
    end
    return
  end
  if enabled then touched = true end
  ApplyAll()
end

-------------------------------------------------------------------------------
-- Settings page
-------------------------------------------------------------------------------
local page = LaifUI.CreatePage(L["PRD_LABEL"])
local function ModuleOn() return enabled end
local function Setting(key, apply)
  return function() return Get(key) end, function(v)
    DB()[key] = v
    if enabled and apply then apply() end
  end
end
local function Requires(key)
  return function() return enabled and Get(key) end
end

page:Header(L["PRD_PAGE_LOOK"])
local get, set = Setting("hideBackground", ApplyBars)
page:Check(L["PRD_OPT_BG"], L["PRD_OPT_BG_TIP"], get, set, { enabledIf = ModuleOn })
get, set = Setting("texture", ApplyBars)
page:Dropdown(L["PRD_OPT_TEXTURE"], L["PRD_OPT_TEXTURE_TIP"], TextureChoices, get, set, { enabledIf = ModuleOn })

page:Header(L["PRD_PAGE_SIZE"])
page:Text(L["PRD_PAGE_SIZE_NOTE"], { font = "GameFontDisableSmall", height = 30 })
get, set = Setting("resize", ApplySize)
page:Check(L["PRD_OPT_RESIZE"], L["PRD_OPT_RESIZE_TIP"], get, set, { enabledIf = ModuleOn })
get, set = Setting("width", ApplySize)
page:Slider(L["PRD_OPT_WIDTH"], nil, 80, 500, 5, get, set, { format = "%d px", enabledIf = Requires("resize") })
get, set = Setting("healthHeight", ApplySize)
page:Slider(L["PRD_OPT_HEALTH_HEIGHT"], nil, 4, 60, 1, get, set, { format = "%d px", enabledIf = Requires("resize") })
get, set = Setting("powerHeight", ApplySize)
page:Slider(L["PRD_OPT_POWER_HEIGHT"], nil, 2, 40, 1, get, set, { format = "%d px", enabledIf = Requires("resize") })
get, set = Setting("scale", ApplySize)
page:Slider(L["PRD_OPT_SCALE"], nil, 50, 200, 5, get, set, { format = "%d %%", enabledIf = Requires("resize") })

page:Header(L["PRD_PAGE_TEXT"])
get, set = Setting("customText", ApplyTexts)
page:Check(L["PRD_OPT_TEXT"], L["PRD_OPT_TEXT_TIP"], get, set, { enabledIf = ModuleOn })
get, set = Setting("healthText", ApplyTexts)
page:Dropdown(L["PRD_OPT_HEALTH_TEXT"], nil, TEXT_FORMATS, get, set, { enabledIf = Requires("customText") })
get, set = Setting("powerText", ApplyTexts)
page:Dropdown(L["PRD_OPT_POWER_TEXT"], nil, TEXT_FORMATS, get, set, { enabledIf = Requires("customText") })
get, set = Setting("fontSize", ApplyTexts)
page:Slider(L["PRD_OPT_FONT_SIZE"], nil, 8, 24, 1, get, set, { format = "%d", enabledIf = Requires("customText") })

LaifUI.RegisterModule({
  key      = MODULE,
  category = "interface",
  label    = L["PRD_LABEL"],
  tooltip  = L["PRD_TOOLTIP"],
  default  = true,
  page     = page,
  Apply    = Apply,
})
