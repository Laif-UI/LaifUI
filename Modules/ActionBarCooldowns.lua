local addonName, ns = ...
local L = ns.L

-- Action bar cooldowns: in the last seconds of an ability's cooldown (3 s, adjustable)
-- the number on the action button turns into a bigger red one with one decimal place.
-- Same technique as the Cooldown Manager's "last seconds" (CooldownDisplay.lua): WoW 12
-- keeps cooldowns secret in combat, so nothing is compared in Lua. Blizzard's duration
-- object drives a text binding and color curves; below the threshold the curves show
-- the red number and make Blizzard's own number invisible (only its color is changed).
-- Spells and macros with a spell are covered; items keep Blizzard's number.

local MODULE = "actionBarCooldowns"

local DEFAULTS = {
  seconds  = 3,
  size     = 22,
  decimals = false,  -- 2.4 instead of 3
}

local BARS = {
  ActionButton = 12, MultiBarBottomLeftButton = 12, MultiBarBottomRightButton = 12,
  MultiBarRightButton = 12, MultiBarLeftButton = 12, MultiBar5Button = 12, MultiBar6Button = 12,
  MultiBar7Button = 12,
}

local enabled = false

local function DB()
  if type(LaifUIDB.actionBarCooldownSettings) ~= "table" then LaifUIDB.actionBarCooldownSettings = {} end
  return LaifUIDB.actionBarCooldownSettings
end

local function Get(key)
  local v = LaifUIDB and DB()[key]
  if v == nil then return DEFAULTS[key] end
  return v
end

local buttons = {}
local state = {}  -- button -> { text, binding, size, hid, broken }

-- The spell on a button (spells and macros that cast a spell).
local function ButtonSpell(button)
  return (LaifUI.ActionSpell(button.action))
end

local function CountdownText(button)
  local cd = button.cooldown
  return cd and cd.GetCountdownFontString and cd:GetCountdownFontString()
end

-- Whole seconds, rounded up like WoW's own numbers (2.3 -> 3).
local wholeFormatter
local function Formatter()
  if Get("decimals") then return LaifUI.LastSecondsFormatter() end
  if not wholeFormatter then
    wholeFormatter = C_StringUtil.CreateNumericRuleFormatter()
    wholeFormatter:AddBreakpoint({ threshold = 0, step = 1, rounding = Enum.NumericRuleFormatRounding.Up, format = "%.0f" })
  end
  return wholeFormatter
end

local function State(button)
  local s = state[button]
  if s then return s end
  s = {}
  local holder = CreateFrame("Frame", nil, button)
  holder:SetAllPoints()
  holder:SetFrameLevel((button.cooldown and button.cooldown:GetFrameLevel() or button:GetFrameLevel()) + 2)
  s.text = holder:CreateFontString(nil, "OVERLAY")
  s.text:SetPoint("CENTER", 0, 0)
  s.binding = C_DurationUtil.CreateDurationTextBinding()
  s.binding:SetFontString(s.text)
  s.binding:SetZeroDurationText("")
  s.binding:SetExpiredText("")
  state[button] = s
  return s
end

local function Reset(button, s)
  s.text:SetText("")
  s.binding:SetEnabled(false)
  if s.hid then
    local fs = CountdownText(button)
    if fs then fs:SetTextColor(1, 1, 1, 1) end
    s.hid = nil
  end
end

local function ApplyButton(button, s, duration)
  local curves = LaifUI.LastSecondsCurves(Get("seconds"))
  local size = Get("size")
  if s.size ~= size then
    s.size = size
    s.text:SetFont(STANDARD_TEXT_FONT, size, "OUTLINE")
  end
  local decimals = Get("decimals") and true or false
  if s.decimals ~= decimals then
    s.decimals = decimals
    s.binding:SetFormatter(Formatter())
  end
  s.binding:SetDuration(duration)
  s.binding:SetTextColorCurve(curves.show, Enum.DurationTextBindingProperty.RemainingDuration)
  s.binding:SetEnabled(true)
  local fs = CountdownText(button)
  if fs then
    local color = duration:EvaluateRemainingDuration(curves.hide)
    fs:SetTextColor(color:GetRGBA())
    s.hid = true
  end
end

local function UpdateButton(button)
  local s = state[button]
  if s and s.broken then return end
  local spell = button:IsVisible() and ButtonSpell(button)
  local duration
  if spell then
    local ok, d = pcall(C_Spell.GetSpellCooldownDuration, spell, true)
    duration = ok and d or nil
  end
  if not duration then
    if s then Reset(button, s) end
    return
  end
  s = s or State(button)
  local ok, err = pcall(ApplyButton, button, s, duration)
  if not ok then
    -- WoW refused (e.g. a secret value where it isn't allowed): Blizzard's number stays.
    s.broken = true
    s.err = err
    Reset(button, s)
  end
end

local function Supported() return LaifUI.LastSecondsSupported and LaifUI.LastSecondsSupported() end

local ticker = CreateFrame("Frame")
ticker:Hide()
local elapsedSum = 0
ticker:SetScript("OnUpdate", function(_, elapsed)
  elapsedSum = elapsedSum + elapsed
  if elapsedSum < 0.1 then return end
  elapsedSum = 0
  for _, button in ipairs(buttons) do UpdateButton(button) end
end)

local function CollectButtons()
  wipe(buttons)
  for prefix, count in pairs(BARS) do
    for i = 1, count do
      local button = _G[prefix .. i]
      if button and button.cooldown then buttons[#buttons + 1] = button end
    end
  end
end

-- A changed button gets another chance after WoW refused its old spell.
local events = CreateFrame("Frame")
events:SetScript("OnEvent", function(_, event)
  if event == "PLAYER_LOGIN" then CollectButtons() end
  for _, s in pairs(state) do s.broken, s.err = nil, nil end
end)

-- /labcdebug: what the red numbers see on every visible button with a spell (for bug reports).
SLASH_LAIFUIABCDEBUG1 = "/labcdebug"
SlashCmdList["LAIFUIABCDEBUG"] = function()
  LaifUI.Print(string.format("action bar cooldowns: %s, supported %s, %d buttons",
    ticker:IsShown() and "running" or "off", tostring(Supported()), #buttons))
  for _, button in ipairs(buttons) do
    if button:IsVisible() then
      local spell, isMacro, item = LaifUI.ActionSpell(button.action)
      if spell or item then
        local ok, d = false, nil
        if spell then ok, d = pcall(C_Spell.GetSpellCooldownDuration, spell, true) end
        local s = state[button]
        local fs = CountdownText(button)
        LaifUI.Print(string.format("%s: %s%s %s, duration %s, text %s%s", button:GetName() or "?",
          isMacro and "macro " or "", tostring(C_Spell.GetSpellName(spell or 0) or item), tostring(spell or ""),
          ok and d and "yes" or (ok and "none" or "error"), fs and "yes" or "none",
          s and s.broken and (" BROKEN: " .. tostring(s.err)) or ""))
      end
    end
  end
end
events:RegisterEvent("PLAYER_LOGIN")
events:RegisterEvent("ACTIONBAR_SLOT_CHANGED")
events:RegisterEvent("ACTIONBAR_PAGE_CHANGED")
events:RegisterEvent("UPDATE_BONUS_ACTIONBAR")

local function Apply(isEnabled)
  enabled = isEnabled
  local on = enabled and Supported()
  ticker:SetShown(on and true or false)
  if not on then
    for button, s in pairs(state) do Reset(button, s) end
  end
end

-------------------------------------------------------------------------------
-- Settings page
-------------------------------------------------------------------------------
local page = LaifUI.CreatePage(L["ABC_LABEL"])
local function ModuleOn() return enabled end
local function Setting(key)
  return function() return Get(key) end, function(v) DB()[key] = v end
end

page:Header(L["ABC_HEADER"])
page:Text(L["ABC_NOTE"], { font = "GameFontDisableSmall", height = 44 })
local get, set = Setting("seconds")
page:Slider(L["ABC_OPT_SECONDS"], L["ABC_OPT_SECONDS_TIP"], 1, 10, 0.5, get, set, { format = "%.1f s", enabledIf = ModuleOn })
get, set = Setting("size")
page:Slider(L["ABC_OPT_SIZE"], nil, 10, 36, 1, get, set, { format = "%d", enabledIf = ModuleOn })
get, set = Setting("decimals")
page:Check(L["ABC_OPT_DECIMALS"], L["ABC_OPT_DECIMALS_TIP"], get, set, { enabledIf = ModuleOn })
local missing = page:Text("", { height = 18 })
page:OnRefresh(function() missing:SetText(Supported() and "" or L["ABC_MISSING"]) end)

LaifUI.RegisterModule({
  key      = MODULE,
  category = "interface",
  label    = L["ABC_LABEL"],
  tooltip  = L["ABC_TOOLTIP"],
  default  = true,
  page     = page,
  Apply    = Apply,
})
