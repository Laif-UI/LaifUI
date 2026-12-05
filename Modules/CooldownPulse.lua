local addonName, ns = ...
local L = ns.L

-- Cooldown Pulse: when one of your abilities is ready again, its icon flashes briefly
-- near your character (fades in, grows and fades out).
-- Out of combat the cooldown is read directly. In combat WoW doesn't let addons read
-- cooldowns, so the end of WoW's own cooldown swipe tells it: on the action bars and on
-- the Cooldown Manager (Essential and Utility bars). Details below ("When is an ability
-- ready again?"). Short cooldowns (the global cooldown) are ignored.
-- Only abilities on a whitelist pulse: by default your class's movement abilities
-- (Disengage, Aspect of the Cheetah ...); more can be added by spell ID or name, and
-- defaults can be removed.

local MODULE = "cooldownPulse"

local DEFAULTS = {
  size    = 64,
  alpha   = 70,   -- %
  hold    = 0.3,  -- seconds fully visible
  minimum = 3,    -- seconds: shorter cooldowns don't pulse
  name    = false,
  x       = 0,
  y       = 0,
}

local VIEWERS = { EssentialCooldownViewer = true, UtilityCooldownViewer = true }
local SAMPLE_SPELL = 186265  -- Aspect of the Turtle
local QUESTION_MARK = 134400
local FADE_IN, FADE_OUT = 0.15, 0.5

local enabled = false
local unlocked = false

local function DB()
  if type(LaifUIDB.cooldownPulseSettings) ~= "table" then LaifUIDB.cooldownPulseSettings = {} end
  return LaifUIDB.cooldownPulseSettings
end

local function Get(key)
  local v = LaifUIDB and DB()[key]
  if v == nil then return DEFAULTS[key] end
  return v
end

-- Movement abilities per class: the default whitelist.
local CLASS_DEFAULTS = {
  HUNTER      = { 781, 186257, 190925 },                 -- Disengage, Aspect of the Cheetah, Harpoon
  WARRIOR     = { 6544, 100, 3411 },                     -- Heroic Leap, Charge, Intervene
  PALADIN     = { 190784, 1044 },                        -- Divine Steed, Blessing of Freedom
  ROGUE       = { 2983, 36554, 195457 },                 -- Sprint, Shadowstep, Grappling Hook
  PRIEST      = { 121536 },                              -- Angelic Feather
  DEATHKNIGHT = { 48265, 212552 },                       -- Death's Advance, Wraith Walk
  SHAMAN      = { 58875, 192063 },                       -- Spirit Walk, Gust of Wind
  MAGE        = { 1953, 212653 },                        -- Blink, Shimmer
  WARLOCK     = { 48020 },                               -- Demonic Circle: Teleport
  MONK        = { 109132, 115008, 119996, 116841, 101545 }, -- Roll, Chi Torpedo, Transcendence: Transfer, Tiger's Lust, Flying Serpent Kick
  DRUID       = { 1850, 252216, 102401, 106898 },        -- Dash, Tiger Dash, Wild Charge, Stampeding Roar
  DEMONHUNTER = { 195072, 198793, 189110 },              -- Fel Rush, Vengeful Retreat, Infernal Strike
  EVOKER      = { 358267 },                              -- Hover
}

local function ClassDefaults()
  local _, class = UnitClass("player")
  return CLASS_DEFAULTS[class] or {}
end

-- Own entries: spell ID (number) or spell name (lower case).
local function Own()
  local db = DB()
  if type(db.whitelist) ~= "table" then db.whitelist = {} end
  return db.whitelist
end

-- Defaults the player took off the list.
local function Removed()
  local db = DB()
  if type(db.removed) ~= "table" then db.removed = {} end
  return db.removed
end

-- The whitelist: entry -> true (defaults not removed + own entries).
local function Whitelist()
  local list = {}
  local removed = Removed()
  for _, id in ipairs(ClassDefaults()) do
    if not removed[id] then list[id] = true end
  end
  for entry in pairs(Own()) do list[entry] = true end
  return list
end

local function IsDefault(id)
  for _, d in ipairs(ClassDefaults()) do if d == id then return true end end
  return false
end

local function Wanted(spell, key)
  local list = Whitelist()
  if list[spell] or (key and list[key]) then return true end
  local name = C_Spell.GetSpellName(spell)
  return name and list[name:lower()] or false
end

-------------------------------------------------------------------------------
-- The pulse
-------------------------------------------------------------------------------
local pulse = CreateFrame("Frame", "LaifUICooldownPulse", UIParent, "BackdropTemplate")
pulse:SetFrameStrata("HIGH")
pulse:SetClampedToScreen(true)
pulse:SetMovable(true)
pulse:EnableMouse(false)
pulse:RegisterForDrag("LeftButton")
pulse:Hide()
pulse.tex = pulse:CreateTexture(nil, "ARTWORK")
pulse.tex:SetAllPoints()
pulse.tex:SetTexCoord(0.08, 0.92, 0.08, 0.92)
pulse.text = pulse:CreateFontString(nil, "OVERLAY", "GameFontNormalLarge")
pulse.text:SetPoint("TOP", pulse, "BOTTOM", 0, -4)
pulse.label = pulse:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
pulse.label:SetPoint("BOTTOM", pulse, "TOP", 0, 4)

local queue = {}
local playing = false
local Next

local anim = pulse:CreateAnimationGroup()
local fadeIn = anim:CreateAnimation("Alpha")
fadeIn:SetFromAlpha(0)
fadeIn:SetToAlpha(1)
fadeIn:SetDuration(FADE_IN)
fadeIn:SetOrder(1)
local fadeOut = anim:CreateAnimation("Alpha")
fadeOut:SetFromAlpha(1)
fadeOut:SetToAlpha(0)
fadeOut:SetDuration(FADE_OUT)
fadeOut:SetOrder(2)
-- Order 2 starts after the fade in; the start delay keeps the icon still for `hold`.
local grow = anim:CreateAnimation("Scale")
grow:SetScaleFrom(1, 1)
grow:SetScaleTo(1.5, 1.5)
grow:SetDuration(FADE_OUT)
grow:SetOrder(2)
anim:SetScript("OnFinished", function()
  pulse:Hide()
  playing = false
  Next()
end)

local function Play(spell)
  pulse.tex:SetTexture(C_Spell.GetSpellTexture(spell) or QUESTION_MARK)
  pulse.text:SetText(Get("name") and (C_Spell.GetSpellName(spell) or "") or "")
  local alpha = Get("alpha") / 100  -- the fades set the alpha themselves
  fadeIn:SetToAlpha(alpha)
  fadeOut:SetFromAlpha(alpha)
  fadeOut:SetStartDelay(Get("hold"))
  grow:SetStartDelay(Get("hold"))
  playing = true
  pulse:Show()
  anim:Play()
end

Next = function()
  if playing or unlocked then return end
  local spell = table.remove(queue, 1)
  if spell then Play(spell) end
end

local function Pulse(spell)
  if not enabled or unlocked or not spell then return end
  for _, s in ipairs(queue) do if s == spell then return end end
  queue[#queue + 1] = spell
  if #queue > 5 then table.remove(queue, 1) end
  Next()
end

-------------------------------------------------------------------------------
-- When is an ability ready again?
-------------------------------------------------------------------------------
-- Your casts are remembered (castAt). An ability pulses when it was cast and its
-- cooldown has run out, found in one of three ways (whichever comes first, once):
-- * out of combat WoW tells the cooldown: a timer runs to its end;
-- * the swipe on an action button ends (WoW's own cooldown animation, also in combat);
-- * the swipe on a Cooldown Manager icon ends (also in combat).
-- Swipes that end sooner than `minimum` after the cast (the global cooldown) only
-- forget the cast. Cooldown Manager icons that show a buff's duration are skipped.
local castAt = {}   -- base spell -> GetTime() of your last cast
local timers = {}   -- base spell -> ready time the out-of-combat timer waits for
local debug = false

local function Readable(v) return v ~= nil and not (issecretvalue and issecretvalue(v)) end

local function Debug(...)
  if debug then LaifUI.Print("|cff00ccffpulse|r " .. string.format(...)) end
end

local function Key(spell)
  if FindBaseSpellByID then
    local ok, base = pcall(FindBaseSpellByID, spell)
    if ok and Readable(base) and base then return base end
  end
  return spell
end

local function Ready(spell, source)
  if not Readable(spell) or not spell then return end
  local key = Key(spell)
  local t = castAt[key]
  if not t then return end
  local ran = GetTime() - t
  Debug("%s ready via %s after %.1f s", C_Spell.GetSpellName(spell) or spell, source, ran)
  castAt[key] = nil
  timers[key] = nil
  if ran >= Get("minimum") - 0.05 and Wanted(spell, key) then Pulse(spell) end
end

-- Out of combat: the cooldown is readable, wait for its end.
local function Schedule(spell)
  local key = Key(spell)
  local ok, info = pcall(C_Spell.GetSpellCooldown, spell)
  if not (ok and info) then return end
  local start, duration, gcd = info.startTime, info.duration, info.isOnGCD
  if not (Readable(start) and Readable(duration) and Readable(gcd)) then
    Debug("%s: cooldown secret, waiting for a swipe", C_Spell.GetSpellName(spell) or spell)
    return
  end
  if gcd or duration < Get("minimum") then return end
  local readyAt = start + duration
  timers[key] = readyAt
  C_Timer.After(math.max(readyAt - GetTime(), 0) + 0.05, function()
    if timers[key] ~= readyAt then return end
    -- Changed meanwhile (cooldown reduced / extended)? Then wait again.
    local ok2, again = pcall(C_Spell.GetSpellCooldown, spell)
    if ok2 and again and Readable(again.startTime) and Readable(again.duration)
      and not again.isOnGCD and again.duration > 0 and again.startTime + again.duration > GetTime() + 0.1 then
      Schedule(spell)
      return
    end
    Ready(spell, "timer")
  end)
end

local castEvents = CreateFrame("Frame")
castEvents:SetScript("OnEvent", function(_, _, _, _, spell)
  if not Readable(spell) or not spell then return end
  local key = Key(spell)
  if not Wanted(spell, key) then return end  -- only whitelisted abilities are followed
  castAt[key] = GetTime()
  Debug("cast %s (%d)", C_Spell.GetSpellName(spell) or "?", spell)
  -- The cooldown starts with the cast; read it a moment later.
  C_Timer.After(0.2, function() Schedule(spell) end)
end)

-- Action buttons (spells and macros that cast a spell).
local BARS = {
  ActionButton = 12, MultiBarBottomLeftButton = 12, MultiBarBottomRightButton = 12,
  MultiBarRightButton = 12, MultiBarLeftButton = 12, MultiBar5Button = 12, MultiBar6Button = 12,
  MultiBar7Button = 12,
}

local function ButtonSpell(button)
  return (LaifUI.ActionSpell(button.action))
end

local function HookButtons()
  for prefix, count in pairs(BARS) do
    for i = 1, count do
      local button = _G[prefix .. i]
      local cd = button and button.cooldown
      if cd then
        cd:HookScript("OnCooldownDone", function()
          if enabled then Ready(ButtonSpell(button), "action button") end
        end)
      end
    end
  end
end

-- Cooldown Manager icons (Essential and Utility bars).
local auraActive, auraEnded = {}, {}
local function Flag(v) return v == true and not (issecretvalue and issecretvalue(v)) end

LaifUI.OnCooldownManagerItem(function(item, viewer)
  if not VIEWERS[viewer] then return end
  local cd = (item.GetCooldownFrame and item:GetCooldownFrame()) or item.Cooldown
  if not cd then return end
  cd:HookScript("OnCooldownDone", function()
    if not enabled then return end
    -- The swipe showed a buff's duration, not the cooldown.
    if auraActive[item] or Flag(item.wasSetFromAura) or GetTime() - (auraEnded[item] or 0) < 0.3 then return end
    local override, base = LaifUI.CooldownManagerItemSpells(item)
    Ready(override or base, "Cooldown Manager")
  end)
  if item.OnAuraInstanceInfoSet then
    hooksecurefunc(item, "OnAuraInstanceInfoSet", function(self, _, auraInstanceID)
      auraActive[self] = auraInstanceID ~= nil or nil
    end)
  end
  if item.OnAuraInstanceInfoCleared then
    hooksecurefunc(item, "OnAuraInstanceInfoCleared", function(self)
      if auraActive[self] then
        auraActive[self] = nil
        auraEnded[self] = GetTime()
      end
    end)
  end
end)

-- /lcpdebug: tells in the chat what the pulse sees (for bug reports).
SLASH_LAIFUICPDEBUG1 = "/lcpdebug"
SlashCmdList["LAIFUICPDEBUG"] = function()
  debug = not debug
  LaifUI.Print("cooldown pulse debug: " .. (debug and "on" or "off") .. ", module " .. (enabled and "on" or "off"))
end

-------------------------------------------------------------------------------
-- Layout and moving
-------------------------------------------------------------------------------
local function Layout()
  local size = Get("size")
  pulse:SetSize(size, size)
  pulse:ClearAllPoints()
  pulse:SetPoint("CENTER", UIParent, "CENTER", Get("x"), Get("y"))
  pulse:SetAlpha(Get("alpha") / 100)
  if unlocked then
    anim:Stop()
    playing = false
    pulse.tex:SetTexture(C_Spell.GetSpellTexture(SAMPLE_SPELL) or QUESTION_MARK)
    pulse.text:SetText(Get("name") and (C_Spell.GetSpellName(SAMPLE_SPELL) or "") or "")
    pulse.label:SetText(L["PULSE_DRAG"])
    pulse.label:Show()
    pulse:Show()
  else
    pulse.label:Hide()
    if not playing then pulse:Hide() end
  end
end

local OnMoved
pulse:SetScript("OnDragStart", function(self) if unlocked then self:StartMoving() end end)
pulse:SetScript("OnDragStop", function(self)
  self:StopMovingOrSizing()
  local px, py = self:GetCenter()
  local ux, uy = UIParent:GetCenter()
  if px and ux then
    local db = DB()
    db.x, db.y = math.floor(px - ux + 0.5), math.floor(py - uy + 0.5)
  end
  Layout()
  if OnMoved then OnMoved() end
end)

local function SetUnlocked(on)
  unlocked = on and enabled
  pulse:EnableMouse(unlocked)
  if unlocked then
    pulse:SetBackdrop({ bgFile = "Interface\\Buttons\\WHITE8X8", edgeFile = "Interface\\Buttons\\WHITE8X8", edgeSize = 1 })
    pulse:SetBackdropColor(0, 0.6, 1, 0.15)
    pulse:SetBackdropBorderColor(0, 0.8, 1, 0.8)
  else
    pulse:SetBackdrop(nil)
  end
  Layout()
  if not unlocked then Next() end
end

local buttonsHooked = false
local function Apply(isEnabled)
  enabled = isEnabled
  if enabled then
    castEvents:RegisterUnitEvent("UNIT_SPELLCAST_SUCCEEDED", "player")
    if not buttonsHooked and IsLoggedIn() then
      buttonsHooked = true
      HookButtons()
    end
  else
    castEvents:UnregisterAllEvents()
    wipe(castAt)
    wipe(timers)
  end
  if not enabled then
    queue = {}
    if unlocked then SetUnlocked(false) end
    anim:Stop()
    playing = false
    pulse:Hide()
  end
  Layout()
end

local loginEvents = CreateFrame("Frame")
loginEvents:RegisterEvent("PLAYER_LOGIN")
loginEvents:SetScript("OnEvent", function()
  if enabled and not buttonsHooked then
    buttonsHooked = true
    HookButtons()
  end
end)

-------------------------------------------------------------------------------
-- Settings page
-------------------------------------------------------------------------------
local page = LaifUI.CreatePage(L["PULSE_LABEL"])
local function ModuleOn() return enabled end
local function Setting(key)
  return function() return Get(key) end, function(v)
    DB()[key] = v
    if enabled then Layout() end
  end
end

page:Text(L["PULSE_PAGE_NOTE"], { font = "GameFontDisableSmall", height = 70 })

page:Header(L["DD_PAGE_POSITION"])
local moveButton, centerButton, testButton = page:Buttons({
  { text = L["DD_UNLOCK"], width = 180, onClick = function()
    SetUnlocked(not unlocked)
    page:Refresh()
  end },
  { text = L["DD_CENTER_X"], tooltip = L["DD_CENTER_X_TIP"], width = 160, onClick = function()
    DB().x = 0
    if enabled then Layout() end
    page:Refresh()
  end },
  { text = L["PULSE_TEST"], width = 140, onClick = function()
    Pulse(SAMPLE_SPELL)
  end },
})
local halfW = math.floor((UIParent:GetWidth() or 2000) / 2)
local halfH = math.floor((UIParent:GetHeight() or 1200) / 2)
local get, set = Setting("x")
page:Slider(L["DD_OPT_X"], L["PULSE_OPT_XY_TIP"], -halfW, halfW, 1, get, set, { format = "%d", enabledIf = ModuleOn })
get, set = Setting("y")
page:Slider(L["DD_OPT_Y"], L["PULSE_OPT_XY_TIP"], -halfH, halfH, 1, get, set, { format = "%d", enabledIf = ModuleOn })
OnMoved = function() page:Refresh() end

page:Header(L["DD_PAGE_LOOK"])
get, set = Setting("size")
page:Slider(L["DD_OPT_SIZE"], nil, 32, 128, 4, get, set, { format = "%d px", enabledIf = ModuleOn })
get, set = Setting("alpha")
page:Slider(L["DD_OPT_ALPHA"], L["DD_OPT_ALPHA_TIP"], 10, 100, 5, get, set, { format = "%d %%", enabledIf = ModuleOn })
get, set = Setting("hold")
page:Slider(L["PULSE_OPT_HOLD"], L["PULSE_OPT_HOLD_TIP"], 0, 2, 0.1, get, set, { format = "%.1f s", enabledIf = ModuleOn })
get, set = Setting("name")
page:Check(L["PULSE_OPT_NAME"], nil, get, set, { enabledIf = ModuleOn })

page:Header(L["PULSE_PAGE_FILTER"])
get, set = Setting("minimum")
page:Slider(L["PULSE_OPT_MINIMUM"], L["PULSE_OPT_MINIMUM_TIP"], 2, 60, 1, get, set, { format = "%d s", enabledIf = ModuleOn })
page:Input(L["PULSE_ADD"], L["PULSE_ADD_TIP"], L["DD_ADD"], function(value)
  local id = tonumber(value)
  if id then
    if not C_Spell.GetSpellName(id) then
      LaifUI.Print(string.format(L["DD_UNKNOWN_SPELL"], value))
      return false
    end
    if IsDefault(id) then Removed()[id] = nil else Own()[id] = true end
  else
    -- By name: the spell ID if WoW knows the name (your spells), else the name itself.
    local info = C_Spell.GetSpellInfo(value)
    if info and info.spellID and IsDefault(info.spellID) then
      Removed()[info.spellID] = nil
    elseif info and info.spellID then
      Own()[info.spellID] = true
    else
      Own()[value:lower()] = true
    end
  end
  page:Refresh()
  return true
end, { enabledIf = ModuleOn })

local restoreButton = page:Buttons({ { text = L["PULSE_RESTORE"], tooltip = L["PULSE_RESTORE_TIP"], width = 260,
  onClick = function()
    DB().removed = {}
    page:Refresh()
  end } })

local area = page:Area()
local rows = {}
local ROW_HEIGHT = 24

local function RemoveEntry(self)
  local entry = self.entry
  if Own()[entry] then Own()[entry] = nil end
  if type(entry) == "number" and IsDefault(entry) then Removed()[entry] = true end
  page:Refresh()
end

local function Row(i)
  local row = rows[i]
  if row then return row end
  row = CreateFrame("Frame", nil, area)
  row:SetSize(500, ROW_HEIGHT)
  row:SetPoint("TOPLEFT", 0, -(i - 1) * ROW_HEIGHT)
  row.icon = row:CreateTexture(nil, "ARTWORK")
  row.icon:SetSize(20, 20)
  row.icon:SetPoint("LEFT", 0, 0)
  row.icon:SetTexCoord(0.08, 0.92, 0.08, 0.92)
  row.text = row:CreateFontString(nil, "ARTWORK", LaifUI.FONTS.normal)
  row.text:SetPoint("LEFT", row.icon, "RIGHT", 6, 0)
  row.remove = LaifUI.CreateButton(row, L["DB_REMOVE"], 80, 20)
  row.remove:SetPoint("LEFT", row, "LEFT", 380, 0)
  row.remove:SetScript("OnClick", RemoveEntry)
  rows[i] = row
  return row
end

local empty = area:CreateFontString(nil, "ARTWORK", LaifUI.FONTS.note)
empty:SetPoint("TOPLEFT", 0, -4)
empty:SetText(L["PULSE_EMPTY"])

page:OnRefresh(function()
  moveButton:SetText(unlocked and L["DD_LOCK"] or L["DD_UNLOCK"])
  moveButton:SetEnabled(enabled)
  centerButton:SetEnabled(enabled)
  testButton:SetEnabled(enabled and not unlocked)
  local entries = {}
  for entry in pairs(Whitelist()) do
    local name = type(entry) == "number" and (C_Spell.GetSpellName(entry) or "?") or entry
    entries[#entries + 1] = { entry = entry, name = name }
  end
  table.sort(entries, function(a, b) return a.name:lower() < b.name:lower() end)
  for i, e in ipairs(entries) do
    local row = Row(i)
    row.remove.entry = e.entry
    if type(e.entry) == "number" then
      row.icon:SetTexture(C_Spell.GetSpellTexture(e.entry) or QUESTION_MARK)
      local note = IsDefault(e.entry) and (e.entry .. ", " .. L["PULSE_DEFAULT"]) or tostring(e.entry)
      row.text:SetText(e.name .. "  |cff888888(" .. note .. ")|r")
    else
      row.icon:SetTexture(QUESTION_MARK)
      row.text:SetText(e.name .. "  |cff888888(" .. L["DB_BY_NAME"] .. ")|r")
    end
    row.remove:SetEnabled(enabled)
    row:Show()
  end
  for i = #entries + 1, #rows do rows[i]:Hide() end
  empty:SetShown(#entries == 0)
  page.extraHeight = math.max(#entries, 1) * ROW_HEIGHT
  restoreButton:SetEnabled(enabled and next(Removed()) ~= nil)
end)

LaifUI.RegisterModule({
  key      = MODULE,
  category = "combat",
  label    = L["PULSE_LABEL"],
  tooltip  = L["PULSE_TOOLTIP"],
  default  = true,
  page     = page,
  Apply    = Apply,
})
