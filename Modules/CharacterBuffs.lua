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
local scanned = {}   -- spell -> { spell, group, exp, dur, icon }

local function SetTimer(icon, entry)
  if entry.aura then
    local ok, duration = pcall(C_UnitAuras.GetAuraDuration, entry.unit, entry.aura)
    if ok and duration and icon.cd.SetCooldownFromDurationObject then
      icon.cd:SetCooldownFromDurationObject(duration)
      return
    end
  elseif entry.dur and entry.dur > 0 then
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
    local shown = {}
    for _, e in pairs(fromCDM) do
      if tracked[e.spell] and not shown[e.spell] then
        shown[e.spell] = true
        e.group = tracked[e.spell]
        list[#list + 1] = e
      end
    end
    local now = GetTime()
    for id, e in pairs(scanned) do
      if tracked[id] and not shown[id] and (e.exp == 0 or e.exp > now) then
        shown[id] = true
        e.group = tracked[id]
        list[#list + 1] = e
      end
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

-- Out of combat: read the listed buffs directly.
local function Scan()
  if not enabled or InCombatLockdown() then return end
  local found = {}
  local now = GetTime()
  for id in pairs(Tracked()) do
    local ok, a = pcall(C_UnitAuras.GetPlayerAuraBySpellID, id)
    if ok and a and Readable(a.expirationTime) and Readable(a.duration) then
      found[id] = { spell = id, exp = a.expirationTime, dur = a.duration, icon = a.icon }
      -- Gone at its end even if WoW doesn't let us look again (combat).
      -- One timer per end time (UNIT_AURA fires often).
      if a.expirationTime > now and not timerAt[a.expirationTime] then
        timerAt[a.expirationTime] = true
        local at = a.expirationTime
        C_Timer.After(at - now + 0.1, function()
          timerAt[at] = nil
          Render()
        end)
      end
    end
  end
  scanned = found
  Render()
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
events:SetScript("OnEvent", function(_, event)
  if event == "PLAYER_REGEN_DISABLED" then
    -- In combat nothing can be read again: entering combat breaks stealth, and a buff
    -- without an end (Burning Rush, forms ...) could be cancelled unseen. Those go; what
    -- still runs the Cooldown Manager reports. Buffs with an end stay until it.
    for id, e in pairs(scanned) do
      if e.group == "stealth" or e.exp == 0 then scanned[id] = nil end
    end
    Render()
  else
    Scan()
  end
end)

local function Apply(isEnabled)
  enabled = isEnabled
  if enabled then
    events:RegisterUnitEvent("UNIT_AURA", "player")
    events:RegisterEvent("PLAYER_ENTERING_WORLD")
    events:RegisterEvent("PLAYER_REGEN_DISABLED")
    events:RegisterEvent("PLAYER_REGEN_ENABLED")
  else
    events:UnregisterAllEvents()
    unlocked = false
    holder:EnableMouse(false)
    holder:SetBackdrop(nil)
    holder.label:Hide()
    scanned = {}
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
