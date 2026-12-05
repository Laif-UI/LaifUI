local addonName, ns = ...
local L = ns.L

-- Queue Timer
-- * Big countdown on the dungeon finder and PvP invite dialogs.
-- * Chat message with the time waited when a queue pops (+ optional sound).
-- * Optional warning sound a few seconds before the invite expires.
-- * Optionally hides other addons' timer bars on the dungeon invite (BigWigs, DBM).

local MODULE = "queueTimer"
local SOUND_FILE_ID   = 567458
local LFG_INVITE_TIME = 40    -- seconds a dungeon finder invite stays open
local WARNING_AT      = 6     -- warning sound at this many seconds left
local TICK            = 0.1   -- countdown check interval

local enabled = false
local pvpIndex        -- battlefield index with an open invite
local pveExpires      -- GetTime() at which the dungeon invite expires
local warned = { pvp = false, pve = false }  -- warning sound played for this invite
local battlefieldQueuedAt = {}
local lfgQueuedAt

local function Opt(key)
  return LaifUI.GetOption(MODULE, key)
end

local function PlayAlert()
  PlaySoundFile(SOUND_FILE_ID, "Master")
end

local function PlayWarning()
  PlayAlert()
  C_Timer.After(0.1, PlayAlert)
  C_Timer.After(0.2, PlayAlert)
end

-- Game in the background / minimized: flash the taskbar icon and let the sound play
-- (WoW mutes everything in the background unless "Sound in Background" is on; it is
-- switched on for a few seconds only, then back to your setting).
local BG_CVAR = "Sound_EnableSoundWhenGameIsInBG"
local bgRestore
local function BackgroundAlert()
  if not Opt("background") then return end
  if FlashClientIcon then FlashClientIcon() end
  if GetCVar(BG_CVAR) == "0" and not bgRestore then
    SetCVar(BG_CVAR, "1")
    bgRestore = C_Timer.NewTimer(8, function()
      bgRestore = nil
      SetCVar(BG_CVAR, "0")
    end)
  end
end

local function Announce(msg)
  BackgroundAlert()
  LaifUI.Print(msg)
  if Opt("sound") then PlayAlert() end
end

-------------------------------------------------------------------------------
-- Dialog labels
-------------------------------------------------------------------------------
local function CreateLabel(dialog, anchor, offsetY, size)
  local fs = dialog:CreateFontString(nil, "OVERLAY", "GameFontNormal")
  fs:SetPoint("TOP", anchor, anchor == dialog.label and "TOP" or "BOTTOM", 0, offsetY)
  fs:SetFont(fs:GetFont(), size, "OUTLINE")
  fs:SetWidth(dialog:GetWidth())
  return fs
end

local labels = {}  -- [dialog] = our texts (kept outside Blizzard's frames)
local function GetLabels(dialog)
  local t = labels[dialog]
  if not t then
    t = {}
    t.header = CreateLabel(dialog, dialog.label, 0, 15)
    t.header:SetText(L["QT_EXPIRES_IN"])
    t.timer  = CreateLabel(dialog, t.header, -5, 24)
    t.name   = CreateLabel(dialog, t.timer, -4, 15)
    t.status = CreateLabel(dialog, t.name, -3, 11)
    labels[dialog] = t
  end
  return t
end

-- Shows the countdown; texts only change when the displayed second changes.
local function ShowCountdown(dialog, remaining, isPvP)
  local secs = math.max(1, math.ceil(remaining))
  local t = GetLabels(dialog)
  if t.shown and t.secs == secs then return end

  if not t.shown then
    t.shown = true
    dialog.label:SetAlpha(0)
    local info = dialog.instanceInfo
    if info then info:SetAlpha(0) end
    local showInfo = info and info.name and (info:IsShown() or isPvP)
    t.name:SetText(showInfo and info.name:GetText() or "")
    t.status:SetText(showInfo and info.statusText and info.statusText:GetText() or "")
    t.header:Show(); t.timer:Show(); t.name:Show(); t.status:Show()
  end

  t.secs = secs
  local color = secs > 20 and "20ff20" or secs > 10 and "ffff00" or "ff0000"
  t.timer:SetFormattedText("|cff%s%s|r", color, SecondsToTime(secs))
end

-- Give Blizzard its dialog back.
local function RestoreDialog(dialog)
  local t = dialog and labels[dialog]
  if not t or not t.shown then return end
  t.shown, t.secs = false, nil
  t.header:Hide(); t.timer:Hide(); t.name:Hide(); t.status:Hide()
  dialog.label:SetAlpha(1)
  if dialog.instanceInfo then dialog.instanceInfo:SetAlpha(1) end
end

-------------------------------------------------------------------------------
-- Countdown driver (only runs while an invite is open)
-------------------------------------------------------------------------------
local ticker = CreateFrame("Frame")
ticker:Hide()
local elapsedSinceTick = 0

local function StopCountdown()
  ticker:Hide()
  pvpIndex, pveExpires = nil, nil
  RestoreDialog(LFGDungeonReadyDialog)
  RestoreDialog(PVPReadyDialog)
end

local function Tick(kind, dialog, remaining, isPvP)
  if not warned[kind] and remaining <= WARNING_AT and Opt("warning") then
    warned[kind] = true
    PlayWarning()
  end
  ShowCountdown(dialog, remaining, isPvP)
end

-- A dungeon and a PvP invite can be open at the same time: both get their countdown.
ticker:SetScript("OnUpdate", function(_, elapsed)
  elapsedSinceTick = elapsedSinceTick + elapsed
  if elapsedSinceTick < TICK then return end
  elapsedSinceTick = 0

  if pvpIndex and GetBattlefieldStatus(pvpIndex) ~= "confirm" then
    pvpIndex = nil
    RestoreDialog(PVPReadyDialog)
  end
  if not pvpIndex and not pveExpires then
    StopCountdown()
    return
  end
  if pvpIndex then Tick("pvp", PVPReadyDialog, GetBattlefieldPortExpiration(pvpIndex), true) end
  if pveExpires then Tick("pve", LFGDungeonReadyDialog, pveExpires - GetTime(), false) end
end)

local function StartCountdown(kind)
  warned[kind] = false
  elapsedSinceTick = TICK  -- draw on the next frame
  ticker:Show()
end

-------------------------------------------------------------------------------
-- Queue handling
-------------------------------------------------------------------------------
-- Other addons' timer bars on the dungeon invite (BigWigs, DBM, ...).
local function HideOtherTimers()
  if not Opt("hideOthers") or not LFGDungeonReadyPopup then return end
  for _, child in ipairs({ LFGDungeonReadyPopup:GetChildren() }) do
    if child:GetObjectType() == "StatusBar" then child:Hide() end
  end
end

local function OnProposalShow()
  local exists, _, _, _, _, _, _, hasResponded = GetLFGProposal()
  if not exists or hasResponded then return end

  -- Survives a /reload during the invite (GetTime keeps running).
  local now = GetTime()
  local poppedAt = LaifUIDB.queueTimerPoppedAt
  if not poppedAt or now - poppedAt > LFG_INVITE_TIME or poppedAt > now then
    poppedAt = now
    LaifUIDB.queueTimerPoppedAt = now
  end
  pveExpires = poppedAt + LFG_INVITE_TIME
  StartCountdown("pve")

  if lfgQueuedAt then
    local waited = now - lfgQueuedAt
    Announce(waited < 1 and L["QT_DUNGEON_INSTANT"] or string.format(L["QT_DUNGEON_POPPED"], SecondsToTime(waited)))
  else
    Announce(L["QT_DUNGEON_UNKNOWN"])
  end
  lfgQueuedAt = nil

  HideOtherTimers()
  C_Timer.After(0.1, HideOtherTimers)  -- bars created after us in the same event
end

local function OnProposalEnd()
  LaifUIDB.queueTimerPoppedAt = nil
  pveExpires = nil
  RestoreDialog(LFGDungeonReadyDialog)
  if not pvpIndex then StopCountdown() end
end

local function OnLFGQueueStatus()
  local hasData, _, _, _, _, _, _, _, _, _, _, _, _, _, _, _, queuedTime = GetLFGQueueStats(LE_LFG_CATEGORY_LFD)
  if hasData and queuedTime and queuedTime > 0 then lfgQueuedAt = queuedTime end
end

local function OnBattlefieldStatus()
  local anyConfirm = false
  for i = 1, GetMaxBattlefieldID() do
    local status = GetBattlefieldStatus(i)
    if status == "queued" then
      battlefieldQueuedAt[i] = battlefieldQueuedAt[i] or (GetTime() - GetBattlefieldTimeWaited(i) / 1000)
    elseif status == "confirm" then
      if battlefieldQueuedAt[i] then
        local waited = GetTime() - battlefieldQueuedAt[i]
        Announce(waited < 1 and L["QT_PVP_INSTANT"] or string.format(L["QT_PVP_POPPED"], SecondsToTime(waited)))
        battlefieldQueuedAt[i] = nil
      end
      anyConfirm = true
    else
      battlefieldQueuedAt[i] = nil
    end
  end
  if not anyConfirm and pvpIndex then
    pvpIndex = nil
    RestoreDialog(PVPReadyDialog)
    if not pveExpires then StopCountdown() end
  end
end

local HANDLERS = {
  LFG_PROPOSAL_SHOW         = OnProposalShow,
  LFG_PROPOSAL_SUCCEEDED    = OnProposalEnd,
  LFG_PROPOSAL_FAILED       = OnProposalEnd,
  LFG_PROPOSAL_DONE         = OnProposalEnd,
  LFG_QUEUE_STATUS_UPDATE   = OnLFGQueueStatus,
  UPDATE_BATTLEFIELD_STATUS = OnBattlefieldStatus,
}

local events = CreateFrame("Frame")
events:SetScript("OnEvent", function(_, event) HANDLERS[event]() end)

local hooked = false
local function InstallPvPHook()
  if hooked or not PVPReadyDialog_Display then return end
  hooked = true
  hooksecurefunc("PVPReadyDialog_Display", function(_, index)
    if not enabled then return end
    pvpIndex = index
    StartCountdown("pvp")
  end)
end

local function Apply(isEnabled)
  enabled = isEnabled
  if enabled then
    InstallPvPHook()
    for event in pairs(HANDLERS) do events:RegisterEvent(event) end
    OnLFGQueueStatus()
  else
    events:UnregisterAllEvents()
    StopCountdown()
    wipe(battlefieldQueuedAt)
    lfgQueuedAt = nil
  end
end

LaifUI.RegisterModule({
  key       = MODULE,
  category  = "dungeons",
  label     = L["QT_LABEL"],
  tooltip   = L["QT_TOOLTIP"],
  default   = true,
  options   = {
    { key = "sound",      label = L["QT_OPT_SOUND"],      tooltip = L["QT_OPT_SOUND_TIP"],      default = true },
    { key = "background", label = L["QT_OPT_BACKGROUND"], tooltip = L["QT_OPT_BACKGROUND_TIP"], default = true },
    { key = "warning",   label = L["QT_OPT_WARNING"],    tooltip = L["QT_OPT_WARNING_TIP"],    default = true },
    { key = "hideOthers", label = L["QT_OPT_HIDEOTHERS"], tooltip = L["QT_OPT_HIDEOTHERS_TIP"], default = true },
  },
  Apply     = Apply,
})
