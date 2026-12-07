local addonName, ns = ...
local L = ns.L

-- Buffs on the character: a small row of icons with the remaining time for the buffs you
-- want to see at a glance, placed near your character: stealth / invisibility
-- (Camouflage, Stealth, Prowl, Shadowmeld ...), movement speed (Posthaste, Sprint,
-- Stampeding Roar, Blessing of Freedom ...) and spells you add yourself.
-- Two sources:
-- * the Cooldown Manager (works in combat): your own buffs that are tracked there;
-- * reading your auras directly (only out of combat, WoW blocks it in combat): every
--   listed buff, also ones from other players (Stampeding Roar, Angelic Feather ...).
-- A buff that is in both shows once.

local MODULE = "characterBuffs"

local DEFAULTS = {
  size      = 36,
  border    = true,
  countdown = true,
  alpha     = 100,  -- %
  stealth   = true,
  speed     = true,
  x         = 0,
  y         = -200,
}
local SPACING = 4

local STEALTH = {
  199483,  -- Camouflage
  1784,    -- Stealth
  115191,  -- Stealth (Subterfuge)
  11327,   -- Vanish
  5215,    -- Prowl
  58984,   -- Shadowmeld
  66,      -- Invisibility
  32612,   -- Invisibility (buff)
  110960,  -- Greater Invisibility
  414664,  -- Mass Invisibility
  114018,  -- Shroud of Concealment
}

local SPEED = {
  186257,  -- Aspect of the Cheetah
  186258,  -- Aspect of the Cheetah (second part)
  118922,  -- Posthaste
  2983,    -- Sprint
  1850,    -- Dash
  252216,  -- Tiger Dash
  106898,  -- Stampeding Roar
  77764,   -- Stampeding Roar (buff)
  77761,   -- Stampeding Roar (buff)
  108843,  -- Blazing Speed
  111400,  -- Burning Rush
  121557,  -- Angelic Feather
  65081,   -- Body and Soul
  190784,  -- Divine Steed
  221883,  -- Divine Steed (buff)
  1044,    -- Blessing of Freedom
  192082,  -- Wind Rush
  58875,   -- Spirit Walk
  116841,  -- Tiger's Lust
  119085,  -- Chi Torpedo
  358267,  -- Hover
  202164,  -- Bounding Stride
  212552,  -- Wraith Walk
  48265,   -- Death's Advance
  68992,   -- Darkflight
}

-- Buffs that come from casting another spell (a talent): cast -> buff. In combat the cast
-- is all Laif UI sees, so it watches for the buff after these casts too. Without the
-- talent no buff comes, and nothing shows (these only show with a buff found).
local TRIGGERS = {
  [781] = 118922,  -- Disengage -> Posthaste
  [17]  = 65081,   -- Power Word: Shield -> Body and Soul
}

local SAMPLES = { 199483, 118922 }
local QUESTION_MARK = 134400
local GROUP_ORDER = { stealth = 1, speed = 2, custom = 3 }

local enabled = false
local unlocked = false

local function DB()
  if type(LaifUIDB.characterBuffSettings) ~= "table" then LaifUIDB.characterBuffSettings = {} end
  return LaifUIDB.characterBuffSettings
end

local function Get(key)
  local v = LaifUIDB and DB()[key]
  if v == nil then return DEFAULTS[key] end
  return v
end

local function Custom()
  local db = DB()
  if type(db.custom) ~= "table" then db.custom = {} end
  return db.custom
end

local function Readable(v) return v ~= nil and not (issecretvalue and issecretvalue(v)) end

-- spell ID -> group of every buff shown with the current settings.
local function Tracked()
  local t = {}
  if Get("stealth") then for _, id in ipairs(STEALTH) do t[id] = "stealth" end end
  if Get("speed") then for _, id in ipairs(SPEED) do t[id] = "speed" end end
  for id in pairs(Custom()) do t[id] = "custom" end
  return t
end

-------------------------------------------------------------------------------
-- Frames
-------------------------------------------------------------------------------
local holder = CreateFrame("Frame", "LaifUICharacterBuffs", UIParent, "BackdropTemplate")
holder:SetFrameStrata("MEDIUM")
holder:SetClampedToScreen(true)
holder:SetMovable(true)
holder:EnableMouse(false)
holder:RegisterForDrag("LeftButton")
holder:Hide()
holder.label = holder:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
holder.label:SetPoint("BOTTOM", holder, "TOP", 0, 4)
holder.label:Hide()

local icons = {}

local function Icon(i)
  local icon = icons[i]
  if icon then return icon end
  icon = CreateFrame("Frame", nil, holder)
  icon.tex = icon:CreateTexture(nil, "ARTWORK")
  icon.tex:SetAllPoints()
  icon.tex:SetTexCoord(0.08, 0.92, 0.08, 0.92)
  icon.cd = CreateFrame("Cooldown", nil, icon, "CooldownFrameTemplate")
  icon.cd:SetAllPoints()
  icon.cd:SetDrawEdge(false)
  icon.cd:SetReverse(true)
  icon.border = LaifUI.CreateBorder(icon, 1)
  icon.border:SetPoint("TOPLEFT", -1, 1)
  icon.border:SetPoint("BOTTOMRIGHT", 1, -1)
  icon.border:SetBorderColor(0, 0, 0, 1)
  icons[i] = icon
  return icon
end

-------------------------------------------------------------------------------
-- Active buffs
-------------------------------------------------------------------------------
local fromCDM = {}   -- CDM item -> { spell, unit, aura }
local scanned = {}   -- spell -> { spell, group, exp, dur, icon, unit, aura, exact }
local fromCast = {}  -- spell -> { spell, unit, aura, t, exp, dur }: your own casts (also in combat)

local function SetTimer(icon, entry)
  if entry.exact and entry.dur and entry.dur > 0 then
    icon.cd:SetCooldown(entry.exp - entry.dur, entry.dur)
    return
  end
  if entry.aura then
    local ok, duration = pcall(C_UnitAuras.GetAuraDuration, entry.unit or "player", entry.aura)
    if ok and duration and icon.cd.SetCooldownFromDurationObject then
      icon.cd:SetCooldownFromDurationObject(duration)
      return
    end
  end
  if entry.dur and entry.dur > 0 then
    icon.cd:SetCooldown(entry.exp - entry.dur, entry.dur)
    return
  end
  icon.cd:Clear()
end

local function Render()
  local list = {}
  if unlocked then
    for _, id in ipairs(SAMPLES) do list[#list + 1] = { spell = id, group = "stealth" } end
  elseif enabled then
    local tracked = Tracked()
    local shown, shownAura = {}, {}
    local function Add(e)
      shown[e.spell] = true
      -- The Cooldown Manager's aura instance can be secret (PvP): still fine for its timer.
      if Readable(e.aura) then shownAura[e.aura] = true end
      e.group = tracked[e.spell]
      list[#list + 1] = e
    end
    for _, e in pairs(fromCDM) do
      if tracked[e.spell] and not shown[e.spell] then Add(e) end
    end
    local now = GetTime()
    for id, e in pairs(scanned) do
      if tracked[id] and not shown[id] and not (e.aura and shownAura[e.aura])
        and (e.exp == 0 or e.exp > now) then Add(e) end
    end
    -- Own casts: only once the buff is known (its aura) or its length (learned out of combat).
    for id, e in pairs(fromCast) do
      if tracked[id] and not shown[id] and not (e.aura and shownAura[e.aura])
        and (e.aura or (e.exp and e.exp > now)) then Add(e) end
    end
    table.sort(list, function(a, b)
      local ga, gb = GROUP_ORDER[a.group] or 9, GROUP_ORDER[b.group] or 9
      if ga ~= gb then return ga < gb end
      return a.spell < b.spell
    end)
  end

  local size = Get("size")
  local width = math.max(#list * (size + SPACING) - SPACING, size)
  holder:SetSize(width, size)
  for i, e in ipairs(list) do
    local icon = Icon(i)
    icon:SetSize(size, size)
    icon:ClearAllPoints()
    icon:SetPoint("LEFT", holder, "LEFT", (i - 1) * (size + SPACING), 0)
    icon.tex:SetTexture(e.icon or C_Spell.GetSpellTexture(e.spell) or QUESTION_MARK)
    icon.border:SetShown(Get("border"))
    icon.cd:SetHideCountdownNumbers(not Get("countdown"))
    if unlocked then icon.cd:Clear() else SetTimer(icon, e) end
    icon:Show()
  end
  for i = #list + 1, #icons do icons[i]:Hide() end
  holder:SetShown(enabled and (#list > 0 or unlocked))
end

local timerAt = {}  -- end times a Render timer waits for

-- Gone at its end even if WoW doesn't let us look again (combat).
-- One timer per end time (UNIT_AURA fires often).
local function RenderAt(at)
  local now = GetTime()
  if not at or at <= now or timerAt[at] then return end
  timerAt[at] = true
  C_Timer.After(at - now + 0.1, function()
    timerAt[at] = nil
    Render()
  end)
end

-- Buff lengths seen out of combat, for casts in combat whose buff can't be read.
local function Durations()
  local db = DB()
  if type(db.durations) ~= "table" then db.durations = {} end
  return db.durations
end

-- Out of combat: read the listed buffs directly.
local function Scan()
  if not enabled or InCombatLockdown() then return end
  local found = {}
  local byAura = {}
  for id in pairs(Tracked()) do
    local ok, a = pcall(C_UnitAuras.GetPlayerAuraBySpellID, id)
    if ok and a and Readable(a.expirationTime) and Readable(a.duration) then
      local aura = Readable(a.auraInstanceID) and a.auraInstanceID or nil
      found[id] = { spell = id, exp = a.expirationTime, dur = a.duration, icon = a.icon,
        unit = "player", aura = aura, exact = true }
      if aura then byAura[aura] = a.duration end
      if a.duration > 0 then Durations()[id] = a.duration end
      RenderAt(a.expirationTime)
    end
  end
  -- A cast whose buff has another spell ID (Divine Steed ...): learn its length too.
  for id, e in pairs(fromCast) do
    if e.aura and byAura[e.aura] and byAura[e.aura] > 0 then Durations()[id] = byAura[e.aura] end
  end
  scanned = found
  Render()
end

-------------------------------------------------------------------------------
-- Own casts (also in combat): the cast's spell ID is readable, the buff it puts on you is
-- recognized as the helpful aura added at the same moment. Its aura instance gives the
-- timer and tells when it is gone (cancelled, broken by damage ...).
-------------------------------------------------------------------------------
local WINDOW = 0.5        -- seconds between cast and buff that still belong together
local pending = {}        -- casts still waiting for their buff
local recent = {}         -- buffs added a moment ago, waiting for their cast: { id, t, spell }

local function Helpful(auraID)
  if not C_UnitAuras.IsAuraFilteredOutByInstanceID then return true end
  local ok, out = pcall(C_UnitAuras.IsAuraFilteredOutByInstanceID, "player", auraID, "HELPFUL")
  if ok and Readable(out) then return not out end
  return true
end

local debug = false
local function Debug(...) if debug then print("|cff00ccffCB|r", ...) end end

local function Follow(id, tracked, needAura)
  local now = GetTime()
  local old = fromCast[id]
  -- Cast again while the buff still runs: WoW refreshes the same aura.
  local e = { spell = id, unit = "player", t = now, aura = old and old.aura, needAura = needAura }
  local dur = Durations()[id]
  if dur and not needAura then
    e.exp, e.dur = now + dur, dur
    RenderAt(e.exp)
  end
  -- Its buff may have come a moment before the cast event. A readable buff must be this
  -- spell (another listed buff, e.g. Posthaste after Disengage, is not ours).
  for i = #recent, 1, -1 do
    local r = recent[i]
    if now - r.t <= WINDOW and (not r.spell or r.spell == id) then
      e.aura = r.id
      table.remove(recent, i)
      break
    end
  end
  fromCast[id] = e
  Debug("cast", id, "aura", e.aura or "-", "learned", dur or "-")
  if not e.aura then pending[#pending + 1] = e end
  Render()
end

local function OnCast(spellID)
  if not Readable(spellID) then Debug("cast: spell ID secret") return end
  local tracked = Tracked()
  local id = tracked[spellID] and spellID
  if not id and FindBaseSpellByID then
    local base = FindBaseSpellByID(spellID)
    if base and tracked[base] then id = base end
  end
  if id then Follow(id, tracked, false) end
  local buff = TRIGGERS[spellID]
  if buff and tracked[buff] and buff ~= id then Follow(buff, tracked, true) end
end

local function Forget(auraID)
  for id, e in pairs(fromCast) do if e.aura == auraID then fromCast[id] = nil end end
  for id, e in pairs(scanned) do if e.aura == auraID then scanned[id] = nil end end
end

-- In PvP combat whole parts of the update can be secret.
local function List(t) if Readable(t) and type(t) == "table" then return t end end

local function OnAura(info)
  local now = GetTime()
  for i = #pending, 1, -1 do if now - pending[i].t > WINDOW then table.remove(pending, i) end end
  for i = #recent, 1, -1 do if now - recent[i].t > WINDOW then table.remove(recent, i) end end
  if not List(info) then return end
  local added, removed = List(info.addedAuras), List(info.removedAuraInstanceIDs)
  if added then
    local tracked = Tracked()
    for _, aura in ipairs(added) do
      if not List(aura) then break end
      local id = aura.auraInstanceID
      local spell = aura.spellId
      if not Readable(spell) then spell = nil end
      -- A readable spell that isn't listed is some other buff.
      if Readable(id) and (not spell or tracked[spell]) and Helpful(id) then
        -- The cast it belongs to: a readable buff only its own spell's cast.
        local e
        for i, p in ipairs(pending) do
          if not spell or spell == p.spell then
            e = table.remove(pending, i)
            break
          end
        end
        Debug("aura added", id, "spell", spell or "secret", "for cast", e and e.spell or "-")
        if e then
          e.aura = id
        else
          recent[#recent + 1] = { id = id, t = now, spell = spell }
        end
      end
    end
  end
  if removed then
    for _, id in ipairs(removed) do
      if Readable(id) then Forget(id) end
    end
  end
  local function Secret(v) return issecretvalue and issecretvalue(v) or false end
  local full = Secret(info.isFullUpdate) or info.isFullUpdate == true
  if full or Secret(info.removedAuraInstanceIDs) then
    -- Everything changed, or what went is secret: keep only buffs still there.
    for _, list in ipairs({ fromCast, scanned }) do
      for id, e in pairs(list) do
        if e.aura and (e.unit or "player") == "player" then
          local ok, data = pcall(C_UnitAuras.GetAuraDataByAuraInstanceID, "player", e.aura)
          if ok and data == nil then list[id] = nil end
        end
      end
    end
  end
  -- Casts with a learned length but no buff seen: gone at that end.
  for id, e in pairs(fromCast) do
    if not e.aura and not (e.exp and e.exp > now) and now - e.t > WINDOW then fromCast[id] = nil end
  end
end

-- Cooldown Manager items (also in combat).
LaifUI.OnCooldownManagerItem(function(item)
  local function MatchSpell()
    local override, base = LaifUI.CooldownManagerItemSpells(item)
    local tracked = Tracked()
    if override and tracked[override] then return override end
    if base and tracked[base] then return base end
  end
  if item.OnAuraInstanceInfoSet then
    hooksecurefunc(item, "OnAuraInstanceInfoSet", function(self, _, auraInstanceID)
      local spell = MatchSpell()
      if spell and auraInstanceID then
        local unit = self.GetAuraDataUnit and self:GetAuraDataUnit() or "player"
        fromCDM[self] = { spell = spell, unit = unit, aura = auraInstanceID }
      else
        fromCDM[self] = nil
      end
      if enabled then Render() end
    end)
  end
  local function Clear(self)
    if fromCDM[self] then
      local spell = fromCDM[self].spell
      fromCDM[self] = nil
      scanned[spell] = nil  -- the Cooldown Manager knows better than an old reading
      if enabled then Render() end
    end
  end
  if item.OnAuraInstanceInfoCleared then hooksecurefunc(item, "OnAuraInstanceInfoCleared", Clear) end
  if item.OnCooldownIDSet then hooksecurefunc(item, "OnCooldownIDSet", Clear) end
end)

SLASH_LAIFUICBDEBUG1 = "/lcbdebug"
SlashCmdList.LAIFUICBDEBUG = function()
  debug = not debug
  print("|cff00ccffCB|r debug", debug and "on" or "off")
end

-------------------------------------------------------------------------------
-- Layout and moving
-------------------------------------------------------------------------------
local function Layout()
  holder:ClearAllPoints()
  holder:SetPoint("CENTER", UIParent, "CENTER", Get("x"), Get("y"))
  holder:SetAlpha(Get("alpha") / 100)
  Render()
end

local OnMoved
holder:SetScript("OnDragStart", function(self) if unlocked then self:StartMoving() end end)
holder:SetScript("OnDragStop", function(self)
  self:StopMovingOrSizing()
  local hx, hy = self:GetCenter()
  local ux, uy = UIParent:GetCenter()
  if hx and ux then
    local db = DB()
    db.x, db.y = math.floor(hx - ux + 0.5), math.floor(hy - uy + 0.5)
  end
  Layout()
  if OnMoved then OnMoved() end
end)

local function SetUnlocked(on)
  unlocked = on and enabled
  holder:EnableMouse(unlocked)
  if unlocked then
    holder:SetBackdrop({ bgFile = "Interface\\Buttons\\WHITE8X8", edgeFile = "Interface\\Buttons\\WHITE8X8", edgeSize = 1 })
    holder:SetBackdropColor(0, 0.6, 1, 0.15)
    holder:SetBackdropBorderColor(0, 0.8, 1, 0.8)
    holder.label:SetText(L["CB_DRAG"])
    holder.label:Show()
  else
    holder:SetBackdrop(nil)
    holder.label:Hide()
  end
  Layout()
end

-------------------------------------------------------------------------------
-- Module
-------------------------------------------------------------------------------
local events = CreateFrame("Frame")
events:SetScript("OnEvent", function(_, event, unit, info, spellID)
  if event == "UNIT_SPELLCAST_SUCCEEDED" then
    OnCast(spellID)
  elseif event == "PLAYER_REGEN_DISABLED" then
    -- In combat buffs can't be read again. Those whose aura instance is known stay: its
    -- removal is still reported (Camouflage broken by damage ...). Others go if they have
    -- no end (Burning Rush ...) or are stealth (could break unseen).
    for id, e in pairs(scanned) do
      if not e.aura and (e.group == "stealth" or e.exp == 0) then scanned[id] = nil end
    end
    Render()
  elseif event == "UNIT_AURA" then
    OnAura(info)
    if InCombatLockdown() then Render() else Scan() end
  else
    Scan()
  end
end)

local function Apply(isEnabled)
  enabled = isEnabled
  if enabled then
    events:RegisterUnitEvent("UNIT_AURA", "player")
    events:RegisterUnitEvent("UNIT_SPELLCAST_SUCCEEDED", "player")
    events:RegisterEvent("PLAYER_ENTERING_WORLD")
    events:RegisterEvent("PLAYER_REGEN_DISABLED")
    events:RegisterEvent("PLAYER_REGEN_ENABLED")
  else
    events:UnregisterAllEvents()
    unlocked = false
    holder:EnableMouse(false)
    holder:SetBackdrop(nil)
    holder.label:Hide()
    scanned, fromCast, pending, recent = {}, {}, {}, {}
  end
  Layout()
  if enabled and IsLoggedIn() then Scan() end
end

-------------------------------------------------------------------------------
-- Settings page
-------------------------------------------------------------------------------
local page = LaifUI.CreatePage(L["CB_LABEL"])
local function ModuleOn() return enabled end
local function Setting(key)
  return function() return Get(key) end, function(v)
    DB()[key] = v
    if enabled then
      Layout()
      Scan()
    end
  end
end

page:Header(L["CB_PAGE_POSITION"])
local moveButton, centerButton, resetButton = page:Buttons({
  { text = L["DD_UNLOCK"], width = 180, onClick = function()
    SetUnlocked(not unlocked)
    page:Refresh()
  end },
  { text = L["DD_CENTER_X"], tooltip = L["DD_CENTER_X_TIP"], width = 160, onClick = function()
    DB().x = 0
    if enabled then Layout() end
    page:Refresh()
  end },
  { text = L["DD_RESET"], width = 140, onClick = function()
    local db = DB()
    db.x, db.y = nil, nil
    if enabled then Layout() end
    page:Refresh()
  end },
})
page:Text(L["CB_PAGE_POSITION_NOTE"], { font = "GameFontDisableSmall", height = 20 })
local halfW = math.floor((UIParent:GetWidth() or 2000) / 2)
local halfH = math.floor((UIParent:GetHeight() or 1200) / 2)
local get, set = Setting("x")
page:Slider(L["DD_OPT_X"], L["CB_OPT_XY_TIP"], -halfW, halfW, 1, get, set, { format = "%d", enabledIf = ModuleOn })
get, set = Setting("y")
page:Slider(L["DD_OPT_Y"], L["CB_OPT_XY_TIP"], -halfH, halfH, 1, get, set, { format = "%d", enabledIf = ModuleOn })
OnMoved = function() page:Refresh() end

page:Header(L["DD_PAGE_LOOK"])
get, set = Setting("size")
page:Slider(L["DD_OPT_SIZE"], nil, 20, 72, 2, get, set, { format = "%d px", enabledIf = ModuleOn })
get, set = Setting("alpha")
page:Slider(L["DD_OPT_ALPHA"], L["DD_OPT_ALPHA_TIP"], 10, 100, 5, get, set, { format = "%d %%", enabledIf = ModuleOn })
get, set = Setting("border")
page:Check(L["DD_OPT_BORDER"], nil, get, set, { enabledIf = ModuleOn })
get, set = Setting("countdown")
page:Check(L["DD_OPT_COUNTDOWN"], L["DD_OPT_COUNTDOWN_TIP"], get, set, { enabledIf = ModuleOn })

local function SpellList(ids)
  local names, seenName = {}, {}
  for _, id in ipairs(ids) do
    local name = C_Spell.GetSpellName(id)
    if name and not seenName[name] then
      seenName[name] = true
      names[#names + 1] = name
    end
  end
  table.sort(names)
  return table.concat(names, ", ")
end

page:Header(L["CB_PAGE_BUFFS"])
page:Text(L["CB_PAGE_BUFFS_NOTE"], { font = "GameFontDisableSmall", height = 56 })
get, set = Setting("stealth")
page:Check(L["CB_OPT_STEALTH"], nil, get, set, { enabledIf = ModuleOn })
local stealthText = page:Text("", { font = "GameFontDisableSmall", height = 30 })
get, set = Setting("speed")
page:Check(L["CB_OPT_SPEED"], nil, get, set, { enabledIf = ModuleOn })
local speedText = page:Text("", { font = "GameFontDisableSmall", height = 44 })

page:Header(L["CB_PAGE_OWN"])
local ownText = page:Text("", { height = 30 })
page:Input(L["CB_OPT_ADD"], L["DD_OPT_ADD_TIP"], L["DD_ADD"], function(value)
  local id = tonumber(value)
  if not id then
    local info = C_Spell.GetSpellInfo(value)
    id = info and info.spellID
  end
  if not id or not C_Spell.GetSpellName(id) then
    LaifUI.Print(string.format(L["DD_UNKNOWN_SPELL"], value))
    return false
  end
  Custom()[id] = true
  if enabled then Scan() end
  return true
end, { enabledIf = ModuleOn })
local clearButton = page:Buttons({ { text = L["DD_CLEAR"], width = 220, onClick = function()
  DB().custom = {}
  if enabled then Scan() end
  page:Refresh()
end } })

page:OnRefresh(function()
  moveButton:SetText(unlocked and L["DD_LOCK"] or L["DD_UNLOCK"])
  moveButton:SetEnabled(enabled)
  centerButton:SetEnabled(enabled)
  resetButton:SetEnabled(enabled)
  stealthText:SetText(SpellList(STEALTH))
  speedText:SetText(SpellList(SPEED))
  local own = {}
  for id in pairs(Custom()) do own[#own + 1] = id end
  ownText:SetText(#own > 0 and (SpellList(own)) or L["CB_NONE"])
  clearButton:SetEnabled(enabled and #own > 0)
end)

LaifUI.RegisterModule({
  key      = MODULE,
  category = "combat",
  label    = L["CB_LABEL"],
  tooltip  = L["CB_TOOLTIP"],
  default  = true,
  page     = page,
  Apply    = Apply,
})
