local addonName, ns = ...
local L = ns.L

-- Recommended game settings: WoW CVars with a PvE and a PvP profile.
-- * Profile: PvP in arenas and battlegrounds and in the open world with War Mode on,
--   PvE everywhere else (dungeons, raids, delves, open world without War Mode). Each
--   time a profile is loaded a chat line says so. Values that differ between the
--   profiles are set when the profile changes (loading screen, War Mode switched); the
--   others once per character, so own later changes stay.
-- * Backup: before the first change on a character its values are saved: character CVars
--   per character, account CVars once. Turning the module off only stops it; "Reset"
--   restores the saved values (other characters at their next login) and turns it off.
-- * The settings page shows every value (now / PvE / PvP) and the key used by smart
--   targeting (Tweaks).
-- CVars can't all be changed in combat: changes wait for the end of combat. CVars or
-- flags the client doesn't have are skipped.

local MODULE = "cvarProfiles"

local enabled = false
local pending, pendingFull = false, false
local applied           -- profile set in this session
local OnChanged         -- refreshes the settings page

local function DB()
  local db = LaifUIDB.cvarProfileSettings
  if type(db) ~= "table" then
    db = {}
    LaifUIDB.cvarProfileSettings = db
  end
  return db
end

-------------------------------------------------------------------------------
-- Values
-------------------------------------------------------------------------------
-- kind: bool ("1" = on), invert ("0" = on), percent (0.4 = 40 %), queue (ms over ping).
-- bit: { enum table, field } of a bitfield CVar (value true / false).
-- both: same value in both profiles; else pve / pvp.
local ENTRIES = {
  { cvar = "SpellQueueWindow", kind = "queue", pve = 150, pvp = 100, key = "SQW" },
  { cvar = "deselectOnClick", kind = "invert", both = "0", key = "STICKY" },
  { cvar = "nameplateOccludedAlphaMult", kind = "percent", both = "0.4", key = "OCCLUDED" },
  { cvar = "nameplateShowEnemyGuardians", kind = "bool", pve = "1", pvp = "0", key = "GUARDIANS" },
  { cvar = "nameplateShowEnemyMinus", kind = "bool", pve = "1", pvp = "0", key = "MINUS" },
  { cvar = "nameplateShowEnemyMinions", kind = "bool", both = "1", key = "MINIONS" },
  { cvar = "nameplateShowEnemyPets", kind = "bool", both = "1", key = "PETS" },
  { cvar = "nameplateShowEnemyTotems", kind = "bool", both = "1", key = "TOTEMS" },
  { cvar = "nameplateThreatDisplay", bit = { "NamePlateThreatDisplay", "HealthBarColor" }, pve = true, pvp = false, key = "THREAT" },
  { cvar = "nameplateCastBarDisplay", bit = { "NamePlateCastBarDisplay", "SpellTarget" }, pve = true, pvp = false, key = "CASTTARGET" },
  { cvar = "nameplateCastBarDisplay", bit = { "NamePlateCastBarDisplay", "HighlightImportantCasts" }, both = true, key = "IMPORTANT" },
  { cvar = "nameplateEnemyPlayerAuraDisplay", bit = { "NamePlateEnemyPlayerAuraDisplay", "LossOfControl" }, both = true, key = "PLAYER_CC" },
  { cvar = "nameplateEnemyNpcAuraDisplay", bit = { "NamePlateEnemyNpcAuraDisplay", "Buffs" }, pve = true, pvp = false, key = "NPC_BUFFS" },
  { cvar = "spellDiminishPVPEnemiesEnabled", kind = "bool", both = "1", key = "DR" },
  { cvar = "Sound_EnableErrorSpeech", kind = "bool", both = "0", key = "ERRSPEECH" },
  { cvar = "doNotFlashLowHealthWarning", kind = "invert", both = "1", key = "LOWHP" },
  { cvar = "ShakeStrengthCamera", kind = "percent", both = "0.25", key = "SHAKE_CAM" },
  { cvar = "ShakeStrengthUI", kind = "percent", both = "0.25", key = "SHAKE_UI" },
  { cvar = "autoDismountFlying", kind = "bool", both = "1", key = "DISMOUNT" },
  -- Loss of control alert (big icon while stunned, feared ...): 0 off, 1 short alert, 2 whole duration.
  { cvar = "lossOfControl", kind = "bool", both = "1", key = "LOC" },
  { cvar = "lossOfControlFull", kind = "loc", both = "2", key = "LOC_FULL" },
  { cvar = "lossOfControlSilence", kind = "loc", pve = "1", pvp = "2", key = "LOC_SILENCE" },
  { cvar = "lossOfControlInterrupt", kind = "loc", pve = "1", pvp = "2", key = "LOC_INTERRUPT" },
  { cvar = "lossOfControlDisarm", kind = "loc", pve = "1", pvp = "2", key = "LOC_DISARM" },
  { cvar = "lossOfControlRoot", kind = "loc", pve = "1", pvp = "2", key = "LOC_ROOT" },
}

local QUEUE_MIN, QUEUE_MAX = 100, 400  -- WoW caps the queue window at 400 ms

local function HasCVar(name)
  return C_CVar and C_CVar.GetCVar(name) ~= nil
end

local function BitIndex(e)
  local enum = Enum and Enum[e.bit[1]]
  return enum and enum[e.bit[2]]
end

-- Entries this client knows.
local function Available(e)
  if not HasCVar(e.cvar) then return false end
  if e.bit then return C_CVar.SetCVarBitfield ~= nil and BitIndex(e) ~= nil end
  return true
end

local function Latency()
  local _, _, home, world = GetNetStats()
  local ms = math.max(tonumber(home) or 0, tonumber(world) or 0)
  if ms <= 0 then return nil end
  return ms
end

-- Target value of an entry in a profile (nil: latency not known yet).
local function Target(e, profile)
  local v = e.both
  if v == nil then v = e[profile] end
  if e.kind == "queue" then
    local ms = Latency()
    if not ms then return nil end
    return tostring(math.min(QUEUE_MAX, math.max(QUEUE_MIN, math.floor(ms + v + 0.5))))
  end
  return v
end

local function Current(e)
  if e.bit then return C_CVar.GetCVarBitfield(e.cvar, BitIndex(e)) and true or false end
  return C_CVar.GetCVar(e.cvar)
end

local function Same(a, b)
  local x, y = tonumber(a), tonumber(b)
  if x and y then return math.abs(x - y) < 0.0001 end
  return a == b
end

local function Set(e, value)
  if e.bit then
    if Current(e) ~= value then C_CVar.SetCVarBitfield(e.cvar, BitIndex(e), value) end
  elseif not Same(Current(e), value) then
    pcall(C_CVar.SetCVar, e.cvar, value)
  end
end

-- PvP in PvP instances and in the open world with War Mode on; PvE everywhere else.
local PVP_INSTANCES = { arena = true, pvp = true }

local function Profile()
  local inInstance, instanceType = IsInInstance()
  if PVP_INSTANCES[instanceType] then return "pvp" end
  if not inInstance and C_PvP and C_PvP.IsWarModeActive and C_PvP.IsWarModeActive() then return "pvp" end
  return "pve"
end

-------------------------------------------------------------------------------
-- Backup / restore
-------------------------------------------------------------------------------
local function IsCharacterCVar(name)
  if C_CVar.GetCVarInfo then
    local _, _, _, perCharacter = C_CVar.GetCVarInfo(name)
    if perCharacter ~= nil then return perCharacter and true or false end
  end
  return true
end

local function CharKey() return UnitGUID("player") end

-- Saves the values of this character (and the account ones once). Returns whether the
-- character is seen for the first time, and its entry (nil without a GUID yet).
local function Backup()
  local db = DB()
  db.chars = db.chars or {}
  db.account = db.account or {}
  local key = CharKey()
  if not key then return false, nil end
  local char = db.chars[key]
  local new = not char
  if new then
    char = { name = UnitName("player"), date = date("%Y-%m-%d"), values = {} }
    db.chars[key] = char
  end
  for _, e in ipairs(ENTRIES) do
    if HasCVar(e.cvar) then
      local store = IsCharacterCVar(e.cvar) and char.values or db.account
      if store[e.cvar] == nil then store[e.cvar] = C_CVar.GetCVar(e.cvar) end
    end
  end
  return new, char
end

-- Puts back the saved values of this character (and the account ones with account).
local function Restore(account)
  local db = DB()
  local key = CharKey()
  local char = key and db.chars and db.chars[key]
  local any = false
  if char then
    for name, value in pairs(char.values or {}) do
      if HasCVar(name) then pcall(C_CVar.SetCVar, name, value) end
    end
    db.chars[key] = nil
    any = true
  end
  if account then
    for name, value in pairs(db.account or {}) do
      if HasCVar(name) then pcall(C_CVar.SetCVar, name, value) end
      any = true
    end
    db.account = nil
  end
  return any
end

-------------------------------------------------------------------------------
-- Apply
-------------------------------------------------------------------------------
local queueRetry = false
local function RetryQueue()
  queueRetry = false
  if not enabled or not applied then return end
  if InCombatLockdown() then
    queueRetry = true
    C_Timer.After(15, RetryQueue)
    return
  end
  for _, e in ipairs(ENTRIES) do
    if e.kind == "queue" and Available(e) then
      local v = Target(e, applied)
      if v then
        Set(e, v)
      elseif not queueRetry then
        queueRetry = true
        C_Timer.After(15, RetryQueue)
      end
    end
  end
  if OnChanged then OnChanged() end
end

-- all: every value. Else: the PvE / PvP values when the profile changed, and values
-- shared by both profiles that this character hasn't got yet (added in a later version).
local function ApplyProfile(profile, all, changed, char)
  char.done = char.done or {}
  for _, e in ipairs(ENTRIES) do
    local shared = e.both ~= nil
    if Available(e) and (all or (shared and not char.done[e.key]) or (not shared and changed)) then
      local v = Target(e, profile)
      if v ~= nil then
        Set(e, v)
        if shared then char.done[e.key] = true end
      elseif e.kind == "queue" and not queueRetry then
        queueRetry = true  -- ping is 0 right after login
        C_Timer.After(15, RetryQueue)
      end
    end
  end
end

local function Update(full)
  if not IsLoggedIn() then return end
  if InCombatLockdown() then
    pending = true
    pendingFull = pendingFull or full
    return
  end
  full = full or pendingFull
  pending, pendingFull = false, false
  if enabled then
    local newChar, char = Backup()
    if not char then return end
    local profile = Profile()
    local changed = newChar or full or profile ~= applied
    ApplyProfile(profile, newChar or full, changed, char)
    -- Only say so when the profile really switched, not on every login / reload.
    if changed and char.lastProfile ~= profile then
      LaifUI.Print(L[profile == "pvp" and "CVP_MSG_PVP" or "CVP_MSG_PVE"])
    end
    char.lastProfile = profile
    applied = profile
  else
    applied = nil
    -- After "Reset" on another character: this one gets its saved values back too.
    if DB().restoreOthers and Restore(false) then LaifUI.Print(L["CVP_MSG_RESTORED"]) end
  end
  if OnChanged then OnChanged() end
end

-- "Reset": saved values back (this character and the account), module off.
local function Reset()
  if InCombatLockdown() then
    LaifUI.Print(L["CVP_MSG_COMBAT"])
    return
  end
  LaifUIDB[MODULE] = false
  enabled = false
  applied = nil
  DB().restoreOthers = true
  Restore(true)
  LaifUI.Print(L["CVP_MSG_RESTORED"])
  if OnChanged then OnChanged() end
end

-------------------------------------------------------------------------------
-- Value table (settings page and setup window)
-------------------------------------------------------------------------------
local ROW_H = 20
local COL_W = 86

local function Show(e, v)
  if v == nil then return "|cff888888-|r" end
  if e.bit then return v and L["CVP_ON"] or L["CVP_OFF"] end
  local n = tonumber(v)
  if not n then return tostring(v) end
  if e.kind == "queue" then return string.format("%d ms", n) end
  if e.kind == "percent" then return string.format("%d %%", math.floor(n * 100 + 0.5)) end
  if e.kind == "invert" then return n == 0 and L["CVP_ON"] or L["CVP_OFF"] end
  if e.kind == "loc" then return n == 2 and L["CVP_LOC_ALL"] or n == 1 and L["CVP_LOC_ALERT"] or L["CVP_OFF"] end
  return n == 1 and L["CVP_ON"] or L["CVP_OFF"]
end

local function ShowTarget(e, profile)
  local v = Target(e, profile)
  if v == nil and e.kind == "queue" then
    return string.format(L["CVP_PING"], e[profile])
  end
  return Show(e, v)
end

local function RowEnter(self) LaifUI.ShowTip(self, self.tipTitle, self.tipText) end
local function RowLeave() LaifUI.HideTip() end

-- Builds the table in parent; returns its height and a function that fills in the values.
local function BuildTable(parent, width)
  local F = LaifUI.FONTS
  local list = {}
  for _, e in ipairs(ENTRIES) do
    if Available(e) then list[#list + 1] = e end
  end
  local function Cell(row, font, x, w, justify)
    local fs = row:CreateFontString(nil, "ARTWORK", font)
    fs:SetPoint("LEFT", x, 0)
    fs:SetWidth(w)
    fs:SetJustifyH(justify)
    fs:SetWordWrap(false)
    return fs
  end
  local labelW = width - 3 * COL_W
  local head = CreateFrame("Frame", nil, parent)
  head:SetPoint("TOPLEFT", 0, 0)
  head:SetSize(width, ROW_H)
  Cell(head, F.note, 4, labelW - 8, "LEFT"):SetText(L["CVP_COL_SETTING"])
  Cell(head, F.note, labelW, COL_W, "CENTER"):SetText(L["CVP_COL_NOW"])
  Cell(head, F.note, labelW + COL_W, COL_W, "CENTER"):SetText("PvE")
  Cell(head, F.note, labelW + 2 * COL_W, COL_W, "CENTER"):SetText("PvP")

  local rows = {}
  for i, e in ipairs(list) do
    local row = CreateFrame("Frame", nil, parent)
    row:SetPoint("TOPLEFT", 0, -i * ROW_H)
    row:SetSize(width, ROW_H)
    if i % 2 == 1 then
      local bg = row:CreateTexture(nil, "BACKGROUND")
      bg:SetAllPoints()
      bg:SetColorTexture(1, 1, 1, 0.03)
    end
    row:EnableMouse(true)
    row.tipTitle = L["CVP_" .. e.key]
    row.tipText = L["CVP_" .. e.key .. "_TIP"] .. "\n\n|cff888888CVar: " .. e.cvar .. "|r"
    row:SetScript("OnEnter", RowEnter)
    row:SetScript("OnLeave", RowLeave)
    Cell(row, F.normal, 4, labelW - 8, "LEFT"):SetText(L["CVP_" .. e.key])
    row.now = Cell(row, F.note, labelW, COL_W, "CENTER")
    row.pve = Cell(row, F.white, labelW + COL_W, COL_W, "CENTER")
    row.pvp = Cell(row, F.white, labelW + 2 * COL_W, COL_W, "CENTER")
    row.entry = e
    rows[i] = row
  end

  local function Fill()
    for _, row in ipairs(rows) do
      local e = row.entry
      row.now:SetText(Show(e, Current(e)))
      row.pve:SetText(ShowTarget(e, "pve"))
      row.pvp:SetText(ShowTarget(e, "pvp"))
    end
  end
  return (#rows + 1) * ROW_H, Fill
end

-------------------------------------------------------------------------------
-- Smart targeting info (the feature lives in Tweaks)
-------------------------------------------------------------------------------
local function TargetKeys()
  local seen, keys = {}, {}
  for _, action in ipairs({ "TARGETNEARESTENEMY", "TARGETNEARESTENEMYPLAYER" }) do
    for _, key in ipairs({ GetBindingKey(action) }) do
      if not seen[key] then
        seen[key] = true
        keys[#keys + 1] = GetBindingText(key) or key
      end
    end
  end
  return keys
end

local function TabKeyText()
  local keys = TargetKeys()
  if #keys == 0 then return L["CVP_TAB_NONE"] end
  return string.format(L["CVP_TAB_KEYS"], table.concat(keys, ", "))
end

local function TweaksOn() return LaifUI.IsEnabled("tweaks") end
local function SmartOn() return TweaksOn() and LaifUI.GetOption("tweaks", "smartTarget") end

local function ToggleSmart()
  if not TweaksOn() then return end
  LaifUIDB["tweaks.smartTarget"] = not LaifUI.GetOption("tweaks", "smartTarget")
  if LaifUI.UpdateSmartTargeting then LaifUI.UpdateSmartTargeting() end
  if OnChanged then OnChanged() end
end

local function SmartButtonText()
  return string.format(L["CVP_TOGGLE_FMT"], L["TW_OPT_TARGET"], SmartOn() and L["CVP_ON"] or L["CVP_OFF"])
end

-------------------------------------------------------------------------------
-- Settings page
-------------------------------------------------------------------------------
local page = LaifUI.CreatePage(L["CVP_LABEL"])

local function SetEnabled(on)
  LaifUIDB[MODULE] = on
  local was = enabled
  enabled = on
  if on then DB().restoreOthers = nil end
  if was ~= on then Update(on) end
end

page:Header(L["CVP_HEADER_PROFILE"])
page:Check(L["CVP_OPT_ON"], L["CVP_OPT_ON_TIP"], function() return enabled end, SetEnabled)
local status = page:Text("", { height = 18 })
page:Space(4)
local applyButton = page:Buttons({
  { text = L["CVP_BTN_APPLY"], tooltip = L["CVP_BTN_APPLY_TIP"], onClick = function()
    if enabled then Update(true) end
  end },
  { text = L["CVP_BTN_RESET"], tooltip = L["CVP_BTN_RESET_TIP"], onClick = Reset },
})

page:Header(L["CVP_HEADER_VALUES"])
page:Text(L["CVP_VALUES_NOTE"], { font = "GameFontDisableSmall", height = 44 })
local tableFrame = page:Frame(1)
local tableHeight, fillTable = BuildTable(tableFrame, tableFrame:GetWidth())
page:Space(tableHeight)

page:Header(L["TW_OPT_TARGET"])
page:Text(L["CVP_TAB_TEXT"], { font = "GameFontDisableSmall", height = 44 })
local tabLine = page:Text("", { height = 18 })
local tabButton = page:Buttons({ { text = "", width = 220, onClick = ToggleSmart } })

page:OnRefresh(function()
  if enabled then
    local char = DB().chars and DB().chars[CharKey() or ""]
    status:SetText(string.format(L["CVP_STATUS_ON"], (applied or Profile()) == "pvp" and "PvP" or "PvE",
      char and char.date or "-"))
  else
    status:SetText(L["CVP_STATUS_OFF"])
  end
  applyButton:SetEnabled(enabled)
  fillTable()
  tabLine:SetText(TweaksOn() and TabKeyText() or L["CVP_TAB_TWEAKS_OFF"])
  tabButton:SetText(SmartButtonText())
  tabButton:SetEnabled(TweaksOn())
end)

OnChanged = function() page:Refresh() end

-------------------------------------------------------------------------------
-- Events
-------------------------------------------------------------------------------
local events = CreateFrame("Frame")
events:RegisterEvent("PLAYER_ENTERING_WORLD")
events:RegisterEvent("PLAYER_REGEN_ENABLED")
events:RegisterEvent("UPDATE_BINDINGS")
events:RegisterEvent("WAR_MODE_STATUS_UPDATE")
events:RegisterUnitEvent("PLAYER_FLAGS_CHANGED", "player")
events:SetScript("OnEvent", function(_, event)
  if event == "PLAYER_ENTERING_WORLD" then
    Update()
  elseif event == "WAR_MODE_STATUS_UPDATE" or event == "PLAYER_FLAGS_CHANGED" then
    -- War Mode switched (in a city): the profile can change without a loading screen.
    if IsLoggedIn() and enabled and Profile() ~= applied then Update() end
  elseif event == "PLAYER_REGEN_ENABLED" then
    if pending then Update() end
  elseif event == "UPDATE_BINDINGS" then
    OnChanged()
  end
end)

local function Apply(isEnabled)
  local was = enabled
  enabled = isEnabled
  if isEnabled and LaifUIDB then DB().restoreOthers = nil end
  if IsLoggedIn() and was ~= isEnabled then Update(isEnabled) end
end

LaifUI.RegisterModule({
  key      = MODULE,
  category = "general",
  label    = L["CVP_LABEL"],
  tooltip  = L["CVP_TOOLTIP"],
  default  = true,
  page     = page,
  Apply    = Apply,
})
