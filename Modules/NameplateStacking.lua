local addonName, ns = ...
local L = ns.L

-- Nameplate Stacking: keeps nameplates stacked (no overlapping) through WoW's CVars.
-- * nameplateStackingTypes (bitfield): stack enemy / friendly nameplates.
-- * nameplateOverlapV / nameplateOverlapH: vertical / horizontal spacing of stacked plates.
-- * nameplateMotionSpeed: how fast plates move into their stacked position.
-- * nameplateOtherTopInset / nameplateLargeTopInset: keep plates inside the top screen edge.
-- CVars that the client doesn't have (renamed / removed by Blizzard) are skipped and their
-- settings are hidden. The values in effect before Laif UI changed them are saved and
-- restored when the module is turned off. Nameplate CVars can't be changed in combat:
-- a change made in combat is applied right after it.

local MODULE = "nameplateStacking"
local STACK_CVAR = "nameplateStackingTypes"
local STACK_ENEMY = Enum.NamePlateStackType and Enum.NamePlateStackType.Enemy or 1
local STACK_FRIENDLY = Enum.NamePlateStackType and Enum.NamePlateStackType.Friendly or 2

local DEFAULTS = {
  enemy     = true,
  friendly  = false,
  spacingV  = 110,  -- % (nameplateOverlapV 1.1 = Blizzard default)
  spacingH  = 80,   -- % (nameplateOverlapH 0.8)
  speed     = 25,   -- nameplateMotionSpeed * 1000 (0.025)
  clampTop  = true,
}

local enabled = false
local pending = false

local function DB()
  local db = LaifUIDB.nameplateStackingSettings
  if type(db) ~= "table" then
    db = {}
    LaifUIDB.nameplateStackingSettings = db
  end
  return db
end

local function Get(key)
  local v = LaifUIDB and DB()[key]
  if v == nil then return DEFAULTS[key] end
  return v
end

local function HasCVar(name)
  return C_CVar and C_CVar.GetCVar(name) ~= nil
end

-------------------------------------------------------------------------------
-- CVars
-------------------------------------------------------------------------------
-- Saves the value in effect before Laif UI changes a CVar the first time.
local function Remember(name)
  local db = DB()
  db.original = db.original or {}
  if db.original[name] == nil then db.original[name] = C_CVar.GetCVar(name) end
end

local function SetValue(name, value)
  if not HasCVar(name) then return end
  Remember(name)
  if C_CVar.GetCVar(name) ~= tostring(value) then C_CVar.SetCVar(name, value) end
end

local function SetStackBit(index, on)
  if not (HasCVar(STACK_CVAR) and C_CVar.SetCVarBitfield) then return end
  Remember(STACK_CVAR)
  if (C_CVar.GetCVarBitfield(STACK_CVAR, index) and true or false) ~= on then
    C_CVar.SetCVarBitfield(STACK_CVAR, index, on)
  end
end

local function Values()
  local top = Get("clampTop") and 0.08 or -1
  return {
    nameplateOverlapV      = Get("spacingV") / 100,
    nameplateOverlapH      = Get("spacingH") / 100,
    nameplateMotionSpeed   = Get("speed") / 1000,
    nameplateOtherTopInset = top,
    nameplateLargeTopInset = top,
  }
end

local function ApplyCVars()
  if InCombatLockdown() then pending = true return end
  pending = false
  if enabled then
    SetStackBit(STACK_ENEMY, Get("enemy"))
    SetStackBit(STACK_FRIENDLY, Get("friendly"))
    for name, value in pairs(Values()) do SetValue(name, value) end
  else
    -- Off: put back what was in effect before Laif UI changed it.
    local db = LaifUIDB and LaifUIDB.nameplateStackingSettings
    if db and db.original then
      for name, value in pairs(db.original) do
        if HasCVar(name) then C_CVar.SetCVar(name, value) end
      end
      db.original = nil
    end
  end
end

local events = CreateFrame("Frame")
events:RegisterEvent("PLAYER_REGEN_ENABLED")
events:SetScript("OnEvent", function()
  if pending then ApplyCVars() end
end)

-------------------------------------------------------------------------------
-- Settings page
-------------------------------------------------------------------------------
local page = LaifUI.CreatePage(L["NPS_LABEL"])
local function ModuleOn() return enabled end
local function Setting(key)
  return function() return Get(key) end, function(v)
    DB()[key] = v
    if enabled then ApplyCVars() end
  end
end
local function OnIf(cvar) return function() return enabled and HasCVar(cvar) end end

page:Header(L["NPS_PAGE_STACK"])
page:Text(L["NPS_PAGE_NOTE"], { font = "GameFontDisableSmall", height = 30 })
local get, set = Setting("enemy")
page:Check(L["NPS_OPT_ENEMY"], L["NPS_OPT_ENEMY_TIP"], get, set, { enabledIf = OnIf(STACK_CVAR) })
get, set = Setting("friendly")
page:Check(L["NPS_OPT_FRIENDLY"], L["NPS_OPT_FRIENDLY_TIP"], get, set, { enabledIf = OnIf(STACK_CVAR) })
get, set = Setting("clampTop")
page:Check(L["NPS_OPT_CLAMP"], L["NPS_OPT_CLAMP_TIP"], get, set, { enabledIf = OnIf("nameplateOtherTopInset") })

page:Header(L["NPS_PAGE_SPACING"])
get, set = Setting("spacingV")
page:Slider(L["NPS_OPT_SPACING_V"], L["NPS_OPT_SPACING_V_TIP"], 50, 250, 5, get, set,
  { format = "%d %%", enabledIf = OnIf("nameplateOverlapV") })
get, set = Setting("spacingH")
page:Slider(L["NPS_OPT_SPACING_H"], L["NPS_OPT_SPACING_H_TIP"], 30, 200, 5, get, set,
  { format = "%d %%", enabledIf = OnIf("nameplateOverlapH") })
get, set = Setting("speed")
page:Slider(L["NPS_OPT_SPEED"], L["NPS_OPT_SPEED_TIP"], 5, 100, 5, get, set,
  { format = "%d", enabledIf = OnIf("nameplateMotionSpeed") })

local function Apply(isEnabled)
  enabled = isEnabled
  ApplyCVars()
end

LaifUI.RegisterModule({
  key      = MODULE,
  category = "interface",
  label    = L["NPS_LABEL"],
  tooltip  = L["NPS_TOOLTIP"],
  default  = true,
  page     = page,
  Apply    = Apply,
})
