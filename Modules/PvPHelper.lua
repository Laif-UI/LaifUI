local addonName, ns = ...
local L = ns.L

-- PvP Helper
-- * Match results: after every arena / battleground a chat line with win / loss, rating
--   change, new rating and MMR (read from the scoreboard once the match is over; during
--   the match WoW keeps these values secret).
-- * Session: wins / losses and rating change per bracket since login (/lpvp).
-- * Comp history: win / loss per enemy team composition in rated 2v2 / 3v3, saved per
--   character (/lpvp comps).
-- * Checks when a PvP queue pops and in the preparation phase: unset PvP talents, a
--   non-PvP talent loadout, no PvP trinket.
-- * Countdown until the gates open, with sounds for the last seconds.

local MODULE = "pvpHelper"
local DATA_KEY = "pvpHelperData"     -- LaifUIDB[DATA_KEY] = { session = ..., comps = { [char] = ... } }
local RED, GREEN, GREY = "|cffff4040", "|cff40ff40", "|cffaaaaaa"

local enabled = false

local function Opt(key) return enabled and LaifUI.GetOption(MODULE, key) end
local function IsSecret(v) return issecretvalue and issecretvalue(v) end
local function Num(v) if type(v) == "number" and not IsSecret(v) then return v end end
local function Str(v) if type(v) == "string" and not IsSecret(v) and v ~= "" then return v end end

local function InPvPInstance()
  local inInstance, instanceType = IsInInstance()
  return inInstance and (instanceType == "arena" or instanceType == "pvp"), instanceType
end

-------------------------------------------------------------------------------
-- Saved data
-------------------------------------------------------------------------------
local function Data()
  local d = LaifUIDB[DATA_KEY]
  if type(d) ~= "table" then d = {} LaifUIDB[DATA_KEY] = d end
  d.session = d.session or {}
  d.comps = d.comps or {}
  return d
end

local function CharKey()
  return (UnitName("player") or "?") .. "-" .. (GetNormalizedRealmName() or "")
end

local function CharComps()
  local comps = Data().comps
  local key = CharKey()
  comps[key] = comps[key] or {}
  return comps[key]
end

-------------------------------------------------------------------------------
-- Match results
-------------------------------------------------------------------------------
local function Bracket()
  if C_PvP.IsRatedSoloShuffle and C_PvP.IsRatedSoloShuffle() then return "shuffle", L["PVP_B_SHUFFLE"], true end
  if C_PvP.IsRatedSoloRBG and C_PvP.IsRatedSoloRBG() then return "blitz", L["PVP_B_BLITZ"], true end
  if C_PvP.IsRatedBattleground and C_PvP.IsRatedBattleground() then return "rbg", L["PVP_B_RBG"], true end
  local _, instanceType = IsInInstance()
  if instanceType == "arena" then
    local size = Num(GetNumGroupMembers()) or 0
    if C_PvP.IsRatedArena and C_PvP.IsRatedArena() and not IsArenaSkirmish() then
      if size <= 2 then return "2v2", "2v2", true end
      return "3v3", "3v3", true
    end
    if C_PvP.IsSoloShuffle and C_PvP.IsSoloShuffle() then return "brawl", L["PVP_B_BRAWL"], false end
    return "skirmish", L["PVP_B_SKIRMISH"], false
  end
  if C_PvP.IsInBrawl and C_PvP.IsInBrawl() then return "brawl", L["PVP_B_BRAWL"], false end
  return "bg", L["PVP_B_BG"], false
end

-- Enemy team as "Frost Mage + Restoration Druid" (sorted), from the scoreboard.
local function EnemyComp(myFaction)
  local specs = {}
  for i = 1, (Num(GetNumBattlefieldScores()) or 0) do
    local info = C_PvP.GetScoreInfo(i)
    if info and Num(info.faction) and info.faction ~= myFaction then
      local class = Str(info.className) or "?"
      local spec = Str(info.talentSpec)
      specs[#specs + 1] = spec and (spec .. " " .. class) or class
    end
  end
  if #specs == 0 then return nil end
  table.sort(specs)
  return table.concat(specs, " + ")
end

local function SignedText(n)
  if not n then return "" end
  if n > 0 then return GREEN .. "+" .. n .. "|r" end
  if n < 0 then return RED .. n .. "|r" end
  return GREY .. "±0|r"
end

local reported = false

local function ReportMatch(winner)
  if reported then return end
  reported = true
  local key, label, rated = Bracket()
  local myFaction = Num(GetBattlefieldArenaFaction())
  local me = C_PvP.GetScoreInfoByPlayerGuid(UnitGUID("player"))
  local change = me and Num(me.ratingChange)
  local rating = me and Num(me.rating)
  local session = Data().session
  local s = session[key] or { w = 0, l = 0, change = 0, rw = 0, rl = 0 }
  session[key] = s

  local parts, result = {}, nil
  local statID = C_PvP.GetCustomVictoryStatID and Num(C_PvP.GetCustomVictoryStatID()) or 0
  if key == "shuffle" or (key == "brawl" and statID > 0) then
    -- Solo Shuffle: rounds won out of 6.
    local won
    for _, stat in ipairs(me and me.stats or {}) do
      if stat.pvpStatID == statID then won = Num(stat.pvpStatValue) end
    end
    if won then
      s.rw, s.rl = s.rw + won, s.rl + (6 - won)
      local color = won > 3 and GREEN or won < 3 and RED or GREY
      parts[#parts + 1] = color .. won .. "-" .. (6 - won) .. "|r"
    end
  else
    winner = Num(winner) or Num(C_PvP.GetActiveMatchWinner())
    if winner and myFaction then
      if winner == myFaction then
        s.w, result = s.w + 1, "w"
        parts[#parts + 1] = GREEN .. L["PVP_WIN"] .. "|r"
      elseif winner == (myFaction + 1) % 2 then
        s.l, result = s.l + 1, "l"
        parts[#parts + 1] = RED .. L["PVP_LOSS"] .. "|r"
      else
        parts[#parts + 1] = GREY .. L["PVP_DRAW"] .. "|r"
      end
    end
  end
  parts[#parts + 1] = label

  if rated and change then
    s.change = s.change + change
    parts[#parts + 1] = SignedText(change) .. (rating and (" (" .. (rating + change) .. ")") or "")
  end
  if rated then
    local pre, post = me and Num(me.prematchMMR), me and Num(me.postmatchMMR)
    if key == "shuffle" or key == "blitz" then
      if pre and post and pre > 0 then parts[#parts + 1] = string.format(L["PVP_MMR_CHANGE"], pre, post) end
    elseif myFaction then
      local mine, theirs = C_PvP.GetTeamInfo(myFaction), C_PvP.GetTeamInfo((myFaction + 1) % 2)
      local a, b = mine and Num(mine.ratingMMR), theirs and Num(theirs.ratingMMR)
      if a and b and a > 0 then parts[#parts + 1] = string.format(L["PVP_MMR_VS"], a, b) end
    end
  end

  -- Comp history (rated 2v2 / 3v3).
  local comp = (key == "2v2" or key == "3v3") and myFaction and EnemyComp(myFaction)
  if comp and result and Opt("comps") then
    local comps = CharComps()
    comps[key] = comps[key] or {}
    local c = comps[key][comp] or { w = 0, l = 0 }
    comps[key][comp] = c
    c[result] = c[result] + 1
    c.t = time()
    parts[#parts + 1] = GREY .. comp .. " " .. c.w .. "-" .. c.l .. "|r"
  end

  if Opt("results") then LaifUI.Print(table.concat(parts, "  ·  ")) end
end

-------------------------------------------------------------------------------
-- Summary (/lpvp)
-------------------------------------------------------------------------------
local ORDER = { "2v2", "3v3", "shuffle", "blitz", "rbg", "skirmish", "brawl", "bg" }
local LABELS

local function PrintSession()
  LABELS = LABELS or { ["2v2"] = "2v2", ["3v3"] = "3v3", shuffle = L["PVP_B_SHUFFLE"], blitz = L["PVP_B_BLITZ"],
    rbg = L["PVP_B_RBG"], skirmish = L["PVP_B_SKIRMISH"], brawl = L["PVP_B_BRAWL"], bg = L["PVP_B_BG"] }
  local session, any = Data().session, false
  LaifUI.Print(L["PVP_SESSION"])
  for _, key in ipairs(ORDER) do
    local s = session[key]
    if s then
      any = true
      local line = "  " .. LABELS[key] .. ": "
      if key == "shuffle" then
        line = line .. string.format(L["PVP_ROUNDS"], s.rw, s.rl)
      else
        line = line .. GREEN .. s.w .. "|r-" .. RED .. s.l .. "|r"
      end
      if s.change ~= 0 or key == "2v2" or key == "3v3" or key == "shuffle" or key == "blitz" or key == "rbg" then
        line = line .. "  " .. SignedText(s.change)
      end
      DEFAULT_CHAT_FRAME:AddMessage(line)
    end
  end
  if not any then DEFAULT_CHAT_FRAME:AddMessage("  " .. L["PVP_NO_GAMES"]) end
end

local function PrintComps(filter)
  local comps, any = CharComps(), false
  for _, bracket in ipairs({ "2v2", "3v3" }) do
    local list = {}
    for comp, c in pairs(comps[bracket] or {}) do
      if not filter or comp:lower():find(filter, 1, true) then list[#list + 1] = { comp = comp, w = c.w, l = c.l } end
    end
    if #list > 0 then
      any = true
      table.sort(list, function(a, b) return a.w + a.l > b.w + b.l end)
      LaifUI.Print(string.format(L["PVP_COMPS"], bracket))
      for i = 1, math.min(#list, 15) do
        local c = list[i]
        local pct = math.floor(c.w / math.max(c.w + c.l, 1) * 100 + 0.5)
        local color = pct >= 50 and GREEN or RED
        DEFAULT_CHAT_FRAME:AddMessage(string.format("  %s: %s%d-%d (%d%%)|r", c.comp, color, c.w, c.l, pct))
      end
    end
  end
  if not any then LaifUI.Print(L["PVP_NO_COMPS"]) end
end

SLASH_LAIFUIPVP1 = "/lpvp"
SlashCmdList["LAIFUIPVP"] = function(msg)
  msg = strtrim((msg or ""):lower())
  if msg == "reset" then
    Data().session = {}
    LaifUI.Print(L["PVP_SESSION_RESET"])
  elseif msg == "resetcomps" then
    Data().comps[CharKey()] = nil
    LaifUI.Print(L["PVP_COMPS_RESET"])
  elseif msg:find("^comps") then
    local filter = strtrim(msg:sub(6))
    PrintComps(filter ~= "" and filter or nil)
  else
    PrintSession()
  end
end

-- /gg: surrender the arena right away (2v2 / 3v3 / skirmish; not in Solo Shuffle,
-- where Blizzard doesn't allow it).
SLASH_LAIFUIGG1 = "/gg"
SlashCmdList["LAIFUIGG"] = function()
  if not (enabled and LaifUI.GetOption(MODULE, "surrender")) then return end
  local _, instanceType = IsInInstance()
  if instanceType ~= "arena" then
    LaifUI.Print(L["PVP_GG_NO_ARENA"])
  elseif (C_PvP.IsSoloShuffle and C_PvP.IsSoloShuffle()) or (C_PvP.IsInBrawl and C_PvP.IsInBrawl())
    or not (C_PvP.CanSurrenderArena and C_PvP.CanSurrenderArena()) then
    LaifUI.Print(L["PVP_GG_NOT_NOW"])
  else
    SurrenderArena()
  end
end

-------------------------------------------------------------------------------
-- Checks: PvP talents, loadout, PvP trinket
-------------------------------------------------------------------------------
local function MissingPvPTalents()
  local missing = 0
  local GetSlot = C_SpecializationInfo and C_SpecializationInfo.GetPvpTalentSlotInfo
  if not GetSlot then return 0 end
  for i = 1, 4 do
    local slot = GetSlot(i)
    if slot and slot.enabled and not slot.selectedTalentID then missing = missing + 1 end
  end
  return missing
end

-- Only when this spec has a loadout with "PvP" in its name: the active one must be one.
local function WrongLoadout()
  if not (C_ClassTalents and C_ClassTalents.GetConfigIDsBySpecID and C_Traits) then return nil end
  local specIndex = GetSpecialization()
  local specID = specIndex and GetSpecializationInfo(specIndex)
  if not specID then return nil end
  local hasPvP = false
  for _, id in ipairs(C_ClassTalents.GetConfigIDsBySpecID(specID) or {}) do
    local info = C_Traits.GetConfigInfo(id)
    if info and info.name and info.name:lower():find("pvp", 1, true) then hasPvP = true break end
  end
  if not hasPvP then return nil end
  local active = C_ClassTalents.GetLastSelectedSavedConfigID(specID)
  local info = active and C_Traits.GetConfigInfo(active)
  local name = info and info.name
  if not name then return "?" end
  if not name:lower():find("pvp", 1, true) then return name end
end

local function HasPvPTrinket()
  for _, slot in ipairs({ INVSLOT_TRINKET1 or 13, INVSLOT_TRINKET2 or 14 }) do
    local data = GetInventoryItemLink("player", slot) and C_TooltipInfo.GetInventoryItem("player", slot)
    for _, line in ipairs(data and data.lines or {}) do
      if LaifUI.PvPItemLevel(line.leftText) then return true end
    end
  end
  return false
end

local lastCheck = 0
local function RunChecks()
  -- Queue pop and arrival in the preparation area: one warning, not two.
  if not Opt("checks") or GetTime() - lastCheck < 30 then return end
  lastCheck = GetTime()
  local warnings = {}
  local missing = MissingPvPTalents()
  if missing > 0 then warnings[#warnings + 1] = string.format(L["PVP_CHECK_TALENTS"], missing) end
  local wrong = WrongLoadout()
  if wrong then warnings[#warnings + 1] = string.format(L["PVP_CHECK_LOADOUT"], wrong) end
  if not HasPvPTrinket() then warnings[#warnings + 1] = L["PVP_CHECK_TRINKET"] end
  if #warnings == 0 then return end
  for _, text in ipairs(warnings) do
    LaifUI.Print(RED .. text .. "|r")
    if RaidWarningFrame and RaidNotice_AddMessage then
      RaidNotice_AddMessage(RaidWarningFrame, text, ChatTypeInfo["RAID_WARNING"])
    end
  end
  PlaySound(SOUNDKIT.RAID_WARNING, "Master")
end

-------------------------------------------------------------------------------
-- Countdown until the gates open
-------------------------------------------------------------------------------
local countdown, countdownEnd, lastSecond

local function CountdownOnUpdate(self)
  local left = countdownEnd - GetTime()
  if left <= 0 then
    self:Hide()
    return
  end
  local second = math.ceil(left)
  if second ~= lastSecond then
    lastSecond = second
    -- Up to 11 s; from 10 on Blizzard's big numbers count down (the sounds go on).
    self.label:SetShown(second > 10)
    self.time:SetShown(second > 10)
    self.time:SetText(string.format("%d:%02d", math.floor(second / 60), second % 60))
    self.time:SetTextColor(1, second <= 5 and 0.3 or 0.82, second <= 5 and 0.3 or 0)
  end
end

-- Blizzard's timer bar of the PvP start timer: hidden (its big numbers from 10 stay).
-- Given back when Blizzard frees the timer, so other countdowns keep their bar.
local freeHooked = false
local barHidden = setmetatable({}, { __mode = "k" })  -- [timer] = true: we hid its bar
local function HideBlizzardBar()
  if not (TimerTracker and TimerTracker.timerList and Opt("countdown")) then return end
  if not freeHooked and FreeTimerTrackerTimer then
    freeHooked = true
    hooksecurefunc("FreeTimerTrackerTimer", function(timer)
      if timer and barHidden[timer] then
        barHidden[timer] = nil
        timer.bar:Show()
      end
    end)
  end
  local pvpType = Enum.StartTimerType and Enum.StartTimerType.PvPBeginTimer or 0
  for _, timer in ipairs(TimerTracker.timerList) do
    if timer.type == pvpType and not timer.isFree and timer.bar then
      timer.bar:Hide()
      barHidden[timer] = true
    end
  end
end

local function StartCountdown(seconds)
  if not Opt("countdown") or not seconds or seconds <= 0 then return end
  if not countdown then
    countdown = CreateFrame("Frame", nil, UIParent)
    countdown:SetSize(300, 70)
    countdown:SetPoint("TOP", UIParent, "TOP", 0, -160)
    countdown.label = countdown:CreateFontString(nil, "OVERLAY")
    countdown.label:SetFont(STANDARD_TEXT_FONT, 14, "OUTLINE")
    countdown.label:SetPoint("TOP")
    countdown.label:SetText(L["PVP_GATES"])
    countdown.time = countdown:CreateFontString(nil, "OVERLAY")
    countdown.time:SetFont(STANDARD_TEXT_FONT, 36, "OUTLINE")
    countdown.time:SetPoint("TOP", countdown.label, "BOTTOM", 0, -4)
    countdown:SetScript("OnUpdate", CountdownOnUpdate)
  end
  countdownEnd = GetTime() + seconds
  lastSecond = nil
  countdown:Show()
end

local function StopCountdown()
  if countdown then countdown:Hide() end
end

-------------------------------------------------------------------------------
-- Arena: objective tracker ("All Objectives") hidden
-------------------------------------------------------------------------------
-- Only made invisible (alpha 0), like the Key Timer does in Mythic+: no taint.
local trackerHidden = false
local function UpdateTracker()
  local tracker = ObjectiveTrackerFrame
  if not tracker then return end
  local _, instanceType = IsInInstance()
  local hide = (enabled and LaifUI.GetOption(MODULE, "hideTracker") and instanceType == "arena") and true or false
  if hide == trackerHidden then return end
  trackerHidden = hide
  tracker:SetAlpha(hide and 0 or 1)
end

-------------------------------------------------------------------------------
-- Events
-------------------------------------------------------------------------------
local queueState = {}
local events = CreateFrame("Frame")

local function OnEvent(_, event, ...)
  if not enabled then return end
  if event == "PLAYER_ENTERING_WORLD" then
    local isInitialLogin = ...
    if isInitialLogin then Data().session = {} end
    reported = false
    StopCountdown()
    UpdateTracker()
    if InPvPInstance() then
      C_Timer.After(3, function()
        if C_PvP.GetActiveMatchState and Enum.PvPMatchState and C_PvP.GetActiveMatchState() == Enum.PvPMatchState.Engaged then return end
        RunChecks()
      end)
    end
  elseif event == "PVP_MATCH_ACTIVE" then
    reported = false
  elseif event == "PVP_MATCH_COMPLETE" then
    local winner = ...
    StopCountdown()
    if RequestBattlefieldScoreData then RequestBattlefieldScoreData() end
    -- Scores arrive with UPDATE_BATTLEFIELD_SCORE; at the latest after 2 s.
    events.pendingWinner = winner
    events:RegisterEvent("UPDATE_BATTLEFIELD_SCORE")
    C_Timer.After(2, function() ReportMatch(events.pendingWinner) end)
  elseif event == "UPDATE_BATTLEFIELD_SCORE" then
    events:UnregisterEvent("UPDATE_BATTLEFIELD_SCORE")
    ReportMatch(events.pendingWinner)
  elseif event == "START_TIMER" then
    local timerType, timeRemaining = ...
    if timerType == (Enum.StartTimerType and Enum.StartTimerType.PvPBeginTimer or 0) and InPvPInstance() then
      StartCountdown(Num(timeRemaining))
      C_Timer.After(0, HideBlizzardBar)
    end
  elseif event == "UPDATE_BATTLEFIELD_STATUS" then
    for i = 1, (GetMaxBattlefieldID and GetMaxBattlefieldID() or 3) do
      local status = GetBattlefieldStatus(i)
      if status == "confirm" and queueState[i] ~= "confirm" then RunChecks() end
      queueState[i] = status
    end
  end
end

events:SetScript("OnEvent", OnEvent)
for _, event in ipairs({ "PLAYER_ENTERING_WORLD", "PVP_MATCH_ACTIVE", "PVP_MATCH_COMPLETE",
  "START_TIMER", "UPDATE_BATTLEFIELD_STATUS" }) do
  events:RegisterEvent(event)
end

local function Apply(isEnabled)
  enabled = isEnabled
  if not enabled then StopCountdown() end
  UpdateTracker()
end

LaifUI.RegisterModule({
  key      = MODULE,
  category = "pvp",
  label    = L["PVP_HELPER_LABEL"],
  tooltip  = L["PVP_HELPER_TOOLTIP"],
  default  = true,
  options  = {
    { key = "results",        label = L["PVP_OPT_RESULTS"],   tooltip = L["PVP_OPT_RESULTS_TIP"],   default = true },
    { key = "comps",          label = L["PVP_OPT_COMPS"],     tooltip = L["PVP_OPT_COMPS_TIP"],     default = true },
    { key = "checks",         label = L["PVP_OPT_CHECKS"],    tooltip = L["PVP_OPT_CHECKS_TIP"],    default = true },
    { key = "surrender",      label = L["PVP_OPT_GG"],        tooltip = L["PVP_OPT_GG_TIP"],        default = true },
    { key = "hideTracker",    label = L["PVP_OPT_TRACKER"],   tooltip = L["PVP_OPT_TRACKER_TIP"],   default = true },
    { key = "countdown",      label = L["PVP_OPT_COUNTDOWN"], tooltip = L["PVP_OPT_COUNTDOWN_TIP"], default = true },
  },
  OnOptionChanged = function() UpdateTracker() end,
  Apply    = Apply,
})
