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
-- * Shared action bars: a check box below the talent window ("Shared action bars for all
--   loadouts", per character, off by default). Ticked, every talent loadout of every spec
--   of the character gets "Use Shared Action Bars", existing ones and new ones as soon as
--   they are created (out of combat). Unticking only stops this; loadouts stay as they are.
-- * Boss abilities (Blizzard's encounter timeline, vertical): in the last block (the
--   last 5 seconds, and abilities waiting at the end) the icons are larger and the
--   spell names show, right of the icon; the role / dispel icons move to its left.
--   Only Blizzard's own frames are re-anchored / scaled; their code is not touched.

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
-- Shared action bars for all talent loadouts
-------------------------------------------------------------------------------
local sharedPending = false
local sharedBox

local function CharKey()
  local name, realm = UnitFullName("player")
  return name and (name .. "-" .. (realm or GetNormalizedRealmName() or ""))
end

local function SharedOn()
  local chars = LaifUIDB and LaifUIDB.sharedBarsChars
  local key = CharKey()
  return enabled and chars and key and chars[key] == true or false
end

local function SetSharedOn(on)
  local key = CharKey()
  if not (LaifUIDB and key) then return end
  LaifUIDB.sharedBarsChars = LaifUIDB.sharedBarsChars or {}
  LaifUIDB.sharedBarsChars[key] = on or nil
end

-- Loadouts already set this session: setting one fires trait events itself, and its
-- info may lag behind; set each only once so that can't repeat.
local sharedDone = {}
local sharedTimer = false

local function SharedActionBars()
  sharedPending = false
  if sharedBox then sharedBox:SetShown(enabled) sharedBox:SetChecked(SharedOn()) end
  if not SharedOn() then return end
  if not (C_ClassTalents and C_ClassTalents.GetConfigIDsBySpecID and C_ClassTalents.SetUsesSharedActionBars
    and C_Traits and C_Traits.GetConfigInfo and GetNumSpecializations) then return end
  if InCombatLockdown() then sharedPending = true return end
  for i = 1, GetNumSpecializations() or 0 do
    local specID = GetSpecializationInfo(i)
    if type(specID) == "number" and not IsSecret(specID) then
      local ids = C_ClassTalents.GetConfigIDsBySpecID(specID)
      if type(ids) == "table" and not IsSecret(ids) then
        for _, configID in ipairs(ids) do
          local info = not IsSecret(configID) and C_Traits.GetConfigInfo(configID)
          if type(info) == "table" and not IsSecret(info) and info.usesSharedActionBars == false
            and not sharedDone[configID] then
            sharedDone[configID] = true
            C_ClassTalents.SetUsesSharedActionBars(configID, true)
          end
        end
      end
    end
  end
end

-- The check box, below the talent window (on the talents tab only).
local function CreateSharedBox()
  local talents = PlayerSpellsFrame and PlayerSpellsFrame.TalentsFrame
  if sharedBox or not talents then return end
  local box = CreateFrame("CheckButton", nil, talents, "UICheckButtonTemplate")
  box:SetSize(24, 24)
  box:SetPoint("TOPRIGHT", PlayerSpellsFrame, "BOTTOMRIGHT", -4, -2)
  box.label = box:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
  box.label:SetPoint("RIGHT", box, "LEFT", -2, 1)
  box.label:SetText(L["TW_SHARED_BARS"])
  box:SetHitRectInsets(-(box.label:GetStringWidth() + 4), 0, 0, 0)
  box:SetScript("OnClick", function(self)
    SetSharedOn(self:GetChecked())
    SharedActionBars()
  end)
  box:SetScript("OnEnter", function(self)
    GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
    GameTooltip:SetText(L["TW_SHARED_BARS"], 1, 1, 1)
    GameTooltip:AddLine(L["TW_SHARED_BARS_TIP"], nil, nil, nil, true)
    GameTooltip:Show()
  end)
  box:SetScript("OnLeave", GameTooltip_Hide)
  sharedBox = box
  SharedActionBars()
end

-------------------------------------------------------------------------------
-- Boss abilities: names and larger icons in the last block
-------------------------------------------------------------------------------
local IMMINENT_SCALE = 1.4   -- icon size in the last block (times Edit Mode's size)
local timelineFrames = {}    -- track event frames hooked

local function Imminent(frame)
  local track = frame:GetEventTrack()
  local tracks = Enum.EncounterTimelineTrack
  return track ~= nil and not IsSecret(track) and (track == tracks.Short or track == tracks.Queued)
end

local function TimelineActive(frame)
  if not Opt("bossTimeline") then return false end
  local orientation = frame:GetTrackOrientation()
  return orientation ~= nil and orientation:IsVertical()
end

local function TimelineIcons(frame)
  local scale = frame:GetIconScale() or 1
  if TimelineActive(frame) and Imminent(frame) then scale = scale * IMMINENT_SCALE end
  frame:GetIconContainer():SetScale(scale)
  frame:GetCountdownFrame():SetScale(scale)
end

-- Role / dispel icons on the left of the icon, growing outwards.
local function TimelineIndicators(frame)
  if not TimelineActive(frame) then return end
  local icon, indicators = frame:GetIconContainer(), frame:GetIndicatorContainer()
  indicators:ClearAllPoints()
  indicators:SetPoint("RIGHT", icon, "LEFT", 0, 0)
  indicators:ApplyLayout(AnchorUtil.CreateAnchor("TOPRIGHT", indicators, "TOPRIGHT", -2, 0),
    GridLayoutMixin.Direction.TopRightToBottomLeft, 2, 0, 16, 19)
end

-- Spell name (and status) on the right of the icon, only in the last block.
local function TimelineText(frame)
  if not TimelineActive(frame) then return end
  local name, status, icon = frame:GetNameFontString(), frame:GetStatusFontString(), frame:GetIconContainer()
  name:SetShown(Imminent(frame))
  name:ClearAllPoints()
  status:ClearAllPoints()
  if name:IsShown() and status:IsShown() then
    name:SetPoint("BOTTOMLEFT", icon, "RIGHT", 6, 2)
    status:SetPoint("TOPLEFT", icon, "RIGHT", 6, -2)
  else
    name:SetPoint("LEFT", icon, "RIGHT", 6, 0)
    status:SetPoint("LEFT", icon, "RIGHT", 6, 0)
  end
  name:SetJustifyH("LEFT")
  status:SetJustifyH("LEFT")
end

local function TimelineAll(frame)
  TimelineIcons(frame)
  TimelineIndicators(frame)
  TimelineText(frame)
end

local TIMELINE_METHODS = { "GetNameFontString", "GetStatusFontString", "GetIndicatorContainer",
  "GetIconContainer", "GetCountdownFrame", "GetIconScale", "GetTrackOrientation", "GetEventTrack",
  "ShouldShowText", "UpdateIconLayout", "UpdateIndicatorLayout", "UpdateTextLayout", "UpdateNameText",
  "OnEventTrackChanged", "Init" }

local function HookTimelineFrame(frame)
  if type(frame) ~= "table" or timelineFrames[frame] then return end
  for _, method in ipairs(TIMELINE_METHODS) do
    if type(frame[method]) ~= "function" then return end
  end
  timelineFrames[frame] = true
  hooksecurefunc(frame, "UpdateIconLayout", TimelineIcons)
  hooksecurefunc(frame, "UpdateIndicatorLayout", TimelineIndicators)
  hooksecurefunc(frame, "UpdateTextLayout", TimelineText)
  hooksecurefunc(frame, "UpdateNameText", TimelineText)
  hooksecurefunc(frame, "OnEventTrackChanged", TimelineAll)
  hooksecurefunc(frame, "Init", TimelineAll)
end

local timelineHooked = false
local function HookTimeline()
  if timelineHooked or not (EventRegistry and Enum.EncounterTimelineTrack and AnchorUtil and GridLayoutMixin) then return end
  timelineHooked = true
  EventRegistry:RegisterCallback("EncounterTimeline.OnEventFrameAcquired", function(_, _, eventFrame)
    HookTimelineFrame(eventFrame)
  end, MODULE)
end

-- Turned off: names and icons as Blizzard has them (until its next layout).
local function ResetTimeline()
  for frame in pairs(timelineFrames) do
    local scale = frame:GetIconScale() or 1
    frame:GetIconContainer():SetScale(scale)
    frame:GetCountdownFrame():SetScale(scale)
    if not frame:ShouldShowText() then frame:GetNameFontString():Hide() end
  end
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
  SharedActionBars()
  if Opt("bossTimeline") then HookTimeline() else ResetTimeline() end
end

local events = CreateFrame("Frame")
events:RegisterEvent("PLAYER_LOGIN")
events:RegisterEvent("PLAYER_ENTERING_WORLD")
events:RegisterEvent("PLAYER_REGEN_ENABLED")
events:RegisterEvent("CINEMATIC_START")
events:RegisterEvent("TRAIT_CONFIG_CREATED")
events:RegisterEvent("TRAIT_CONFIG_LIST_UPDATED")
events:RegisterEvent("ADDON_LOADED")
events:SetScript("OnEvent", function(_, event, arg1)
  if event == "ADDON_LOADED" then
    if arg1 == "Blizzard_PlayerSpells" or (arg1 == addonName and C_AddOns.IsAddOnLoaded("Blizzard_PlayerSpells")) then
      CreateSharedBox()
    end
  elseif event == "TRAIT_CONFIG_CREATED" or event == "TRAIT_CONFIG_LIST_UPDATED" then
    -- After the game has finished setting the new loadout up.
    -- One check for a burst of events.
    if IsLoggedIn() and not sharedTimer then
      sharedTimer = true
      C_Timer.After(0.5, function() sharedTimer = false SharedActionBars() end)
    end
  elseif event == "CINEMATIC_START" then
    -- After Blizzard's own handler has set the cinematic frame up.
    C_Timer.After(0, function() SkipCinematic(arg1) end)
  elseif event == "PLAYER_LOGIN" then
    Update()
  elseif event == "PLAYER_ENTERING_WORLD" then
    SmartTargeting()
  elseif event == "PLAYER_REGEN_ENABLED" then
    if targetPending then SmartTargeting() end
    if sharedPending then SharedActionBars() end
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
    SharedActionBars()
    SmartTargeting()
    ResetTimeline()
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
    { key = "bossTimeline",   label = L["TW_OPT_TIMELINE"],  tooltip = L["TW_OPT_TIMELINE_TIP"],  default = true },
  },
  OnOptionChanged = function() if enabled then Update() end end,
  Apply    = Apply,
})
