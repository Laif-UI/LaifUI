local addonName, ns = ...
local L = ns.L

-- Tweaks: small things that don't need a module of their own.
-- * Smart targeting: the key(s) bound to "Target Nearest Enemy" (Tab, T, ...) target
--   only enemy players in arenas and battlegrounds and every enemy elsewhere. The
--   binding is switched out of combat when you enter / leave a PvP instance.
-- * Error filter: the red error spam ("Not enough rage", "Out of range", "Spell is not
--   ready yet" ...) and its voice line are gone; errors that matter stay (bags full,
--   quest log full, you are dead ...).
-- * Hit indicator: no damage / healing numbers on the player and pet portraits.
-- * Class icon portraits: class icons instead of faces on the unit frames.
-- * Skip cutscenes in dungeons and raids (in-game cinematics, scenes and movies), as if
--   Escape and "Yes" were pressed. Only ones the game lets you skip.
-- * Status bars on hover: the XP / honor / reputation bars are invisible until the mouse
--   is over one of them (only their alpha changes; they keep their tooltips and clicks).

local MODULE = "tweaks"
local PVE_ACTION = "TARGETNEARESTENEMY"
local PVP_ACTION = "TARGETNEARESTENEMYPLAYER"

local enabled = false
local function Opt(key) return enabled and LaifUI.GetOption(MODULE, key) end
local function IsSecret(v) return issecretvalue and issecretvalue(v) end

-------------------------------------------------------------------------------
-- Smart targeting
-------------------------------------------------------------------------------
local targetPending = false
local targetTouched = false  -- bindings switched by us: back to "all enemies" when turned off

local function InPvP()
  local _, instanceType = IsInInstance()
  return instanceType == "arena" or instanceType == "pvp"
end

local function SmartTargeting()
  targetPending = false
  local on = Opt("smartTarget")
  if not on and not targetTouched then return end
  if InCombatLockdown() then
    targetPending = true
    return
  end
  local set = GetCurrentBindingSet()
  if set ~= 1 and set ~= 2 then return end
  local wanted = (on and InPvP()) and PVP_ACTION or PVE_ACTION
  targetTouched = on
  local keys = {}
  for _, action in ipairs({ PVE_ACTION, PVP_ACTION }) do
    for _, key in ipairs({ GetBindingKey(action) }) do keys[#keys + 1] = key end
  end
  local changed = false
  for _, key in ipairs(keys) do
    if GetBindingAction(key) ~= wanted and SetBinding(key, wanted) then changed = true end
  end
  if changed then SaveBindings(set) end
end
LaifUI.UpdateSmartTargeting = SmartTargeting  -- the game settings setup toggles it

-------------------------------------------------------------------------------
-- Error filter
-------------------------------------------------------------------------------
-- Errors that still show (everything else from UI_ERROR_MESSAGE is dropped).
local KEEP = {}
for _, name in ipairs({
  "ERR_INV_FULL", "ERR_BAG_FULL", "ERR_QUEST_LOG_FULL", "ERR_ITEM_MAX_COUNT", "ERR_LOOT_GONE",
  "ERR_RAID_GROUP_ONLY", "ERR_PLAYER_DEAD", "ERR_PET_SPELL_DEAD", "ERR_NOT_ENOUGH_MONEY",
  "ERR_PARTY_LFG_BOOT_LIMIT", "ERR_PARTY_LFG_BOOT_DUNGEON_COMPLETE", "ERR_PARTY_LFG_BOOT_IN_COMBAT",
  "ERR_PARTY_LFG_BOOT_IN_PROGRESS", "ERR_PARTY_LFG_BOOT_LOOT_ROLLS", "ERR_PARTY_LFG_TELEPORT_IN_COMBAT",
}) do
  if _G[name] then KEEP[_G[name]] = true end
end

local errorHooked = false
local function HookErrors()
  if errorHooked or not UIErrorsFrame then return end
  errorHooked = true
  local original = UIErrorsFrame:GetScript("OnEvent")
  UIErrorsFrame:SetScript("OnEvent", function(self, event, messageType, message, ...)
    if event == "UI_ERROR_MESSAGE" and Opt("errors")
      and type(message) == "string" and not IsSecret(message) and not KEEP[message] then
      return
    end
    return original(self, event, messageType, message, ...)
  end)
end

-------------------------------------------------------------------------------
-- Hit indicator
-------------------------------------------------------------------------------
local function HitIndicators()
  local main = PlayerFrame and PlayerFrame.PlayerFrameContent and PlayerFrame.PlayerFrameContent.PlayerFrameContentMain
  return main and main.HitIndicator, PetHitIndicator
end

local hitTouched = false
local function UpdateHitIndicator()
  local hide = Opt("hitIndicator")
  if not hide and not hitTouched then return end
  hitTouched = hide
  for _, frame in ipairs({ HitIndicators() }) do
    if frame then frame:SetAlpha(hide and 0 or 1) end
  end
end

-------------------------------------------------------------------------------
-- Class icon portraits
-------------------------------------------------------------------------------
local PORTRAIT_CVARS = { "ReplaceOtherPlayerPortraits", "ReplaceMyPlayerPortrait" }
local portraitsTouched = false
local function UpdatePortraits()
  local on = Opt("classPortraits")
  if not on and not portraitsTouched then return end
  portraitsTouched = on
  for _, cvar in ipairs(PORTRAIT_CVARS) do pcall(SetCVar, cvar, on and "1" or "0") end
end

-------------------------------------------------------------------------------
-- Status bars on hover
-------------------------------------------------------------------------------
local FADE_SPEED = 5  -- alpha per second
local barsTouched = false
local barsFader

local function StatusBars()
  return MainStatusTrackingBarContainer, SecondaryStatusTrackingBarContainer
end

local function BarsHovered()
  for _, bar in ipairs({ StatusBars() }) do
    if bar and bar:IsVisible() and bar:IsMouseOver() then return true end
  end
  return false
end

local function UpdateStatusBars()
  local on = Opt("statusBarHover")
  if not on and not barsTouched then return end
  barsTouched = on
  if not barsFader then
    barsFader = CreateFrame("Frame")
    barsFader:SetScript("OnUpdate", function(_, elapsed)
      local target = BarsHovered() and 1 or 0
      for _, bar in ipairs({ StatusBars() }) do
        if bar then
          local a = bar:GetAlpha()
          if a ~= target then
            local step = elapsed * FADE_SPEED
            bar:SetAlpha(a < target and math.min(target, a + step) or math.max(target, a - step))
          end
        end
      end
    end)
  end
  if on then
    barsFader:Show()
  else
    barsFader:Hide()
    for _, bar in ipairs({ StatusBars() }) do if bar then bar:SetAlpha(1) end end
  end
end

-------------------------------------------------------------------------------
-- Skip cutscenes in dungeons and raids
-------------------------------------------------------------------------------
local function InGroupInstance()
  local _, instanceType = IsInInstance()
  return instanceType == "party" or instanceType == "raid"
end

local function SkipCinematic(canBeCancelled)
  if not (Opt("skipCutscenes") and InGroupInstance()) then return end
  if canBeCancelled then
    StopCinematic()
  elseif IsInCinematicScene and IsInCinematicScene() and CanCancelScene and CanCancelScene() then
    CancelScene()
  end
end

local movieHooked = false
local function HookMovies()
  if movieHooked or not (MovieFrame and MovieFrame.PlayMovie) then return end
  movieHooked = true
  hooksecurefunc(MovieFrame, "PlayMovie", function(self)
    if not (Opt("skipCutscenes") and InGroupInstance()) or not self.movieID then return end
    C_Timer.After(0, function()
      if self:IsShown() and self.FinishMovie then self:FinishMovie() end
    end)
  end)
end

-------------------------------------------------------------------------------
-- Module
-------------------------------------------------------------------------------
local function Update()
  if not IsLoggedIn() then return end
  if Opt("errors") then HookErrors() end
  UpdateHitIndicator()
  UpdatePortraits()
  UpdateStatusBars()
  if Opt("skipCutscenes") then HookMovies() end
  SmartTargeting()
end

local events = CreateFrame("Frame")
events:RegisterEvent("PLAYER_LOGIN")
events:RegisterEvent("PLAYER_ENTERING_WORLD")
events:RegisterEvent("PLAYER_REGEN_ENABLED")
events:RegisterEvent("CINEMATIC_START")
events:SetScript("OnEvent", function(_, event, arg1)
  if event == "CINEMATIC_START" then
    -- After Blizzard's own handler has set the cinematic frame up.
    C_Timer.After(0, function() SkipCinematic(arg1) end)
  elseif event == "PLAYER_LOGIN" then
    Update()
  elseif event == "PLAYER_ENTERING_WORLD" then
    SmartTargeting()
  elseif event == "PLAYER_REGEN_ENABLED" and targetPending then
    SmartTargeting()
  end
end)

local function Apply(isEnabled)
  local was = enabled
  enabled = isEnabled
  if not IsLoggedIn() then return end
  if enabled then
    Update()
  elseif was then
    UpdateHitIndicator()
    UpdatePortraits()
    UpdateStatusBars()
    SmartTargeting()
  end
end

LaifUI.RegisterModule({
  key      = MODULE,
  category = "general",
  label    = L["TW_LABEL"],
  tooltip  = L["TW_TOOLTIP"],
  default  = true,
  options  = {
    { key = "smartTarget",    label = L["TW_OPT_TARGET"],    tooltip = L["TW_OPT_TARGET_TIP"],    default = true },
    { key = "errors",         label = L["TW_OPT_ERRORS"],    tooltip = L["TW_OPT_ERRORS_TIP"],    default = true },
    { key = "hitIndicator",   label = L["TW_OPT_HIT"],       tooltip = L["TW_OPT_HIT_TIP"],       default = true },
    { key = "classPortraits", label = L["TW_OPT_PORTRAITS"], tooltip = L["TW_OPT_PORTRAITS_TIP"], default = true },
    { key = "statusBarHover", label = L["TW_OPT_BARS"],      tooltip = L["TW_OPT_BARS_TIP"],      default = true },
    { key = "skipCutscenes",  label = L["TW_OPT_CUTSCENES"], tooltip = L["TW_OPT_CUTSCENES_TIP"], default = true },
  },
  OnOptionChanged = function() if enabled then Update() end end,
  Apply    = Apply,
})
