local addonName, ns = ...
local L = ns.L

-- Action Bar Text: hides the keybind text and the macro names on the action buttons
-- (all action bars, pet bar and stance bar).
-- The texts are only made invisible (alpha 0); Blizzard keeps updating them (and the
-- out-of-range color), so turning an option off shows them again right away.
-- The buttons are secure, so their texts are only touched out of combat; a change in
-- combat is applied right after it.

local MODULE = "actionBarText"
-- Button name prefix -> number of buttons.
local BARS = {
  ActionButton = 12, MultiBarBottomLeftButton = 12, MultiBarBottomRightButton = 12,
  MultiBarRightButton = 12, MultiBarLeftButton = 12, MultiBar5Button = 12, MultiBar6Button = 12,
  MultiBar7Button = 12, PetActionButton = 10, StanceButton = 10,
}

local enabled = false
local touched = false
local pending = false

local function Opt(key)
  return enabled and LaifUI.GetOption(MODULE, key)
end

local function ApplyAll()
  if not enabled and not touched then return end
  if InCombatLockdown() then pending = true return end
  pending = false
  local hotkeyAlpha = Opt("keybinds") and 0 or 1
  local nameAlpha = Opt("macroNames") and 0 or 1
  for prefix, count in pairs(BARS) do
    for i = 1, count do
      local button = _G[prefix .. i]
      if button then
        if type(button.HotKey) == "table" then button.HotKey:SetAlpha(hotkeyAlpha) end
        if type(button.Name) == "table" then button.Name:SetAlpha(nameAlpha) end
      end
    end
  end
  touched = enabled
end

local events = CreateFrame("Frame")
events:RegisterEvent("PLAYER_LOGIN")
events:RegisterEvent("PLAYER_REGEN_ENABLED")
events:SetScript("OnEvent", function(_, event)
  if event == "PLAYER_LOGIN" or pending then ApplyAll() end
end)

local function Apply(isEnabled)
  enabled = isEnabled
  if enabled then touched = true end
  if IsLoggedIn() then ApplyAll() end
end

LaifUI.RegisterModule({
  key      = MODULE,
  category = "interface",
  label    = L["ABT_LABEL"],
  tooltip  = L["ABT_TOOLTIP"],
  default  = true,
  options  = {
    { key = "keybinds",   label = L["ABT_OPT_KEYBINDS"], tooltip = L["ABT_OPT_KEYBINDS_TIP"], default = true },
    { key = "macroNames", label = L["ABT_OPT_MACROS"],   tooltip = L["ABT_OPT_MACROS_TIP"],   default = true },
  },
  OnOptionChanged = function() ApplyAll() end,
  Apply    = Apply,
})
