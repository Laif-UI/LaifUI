local addonName, ns = ...
local L = ns.L

-- Spell History (like TrufiGCD): the spells you cast last as a row of icons. A new
-- spell slides in at the start of the row and pushes the older ones along; every icon
-- fades out after a few seconds. The row can be placed anywhere (unlock it on the
-- settings page and drag it), grows to the right, left, up or down and shows 1 - 12
-- spells.
-- Source: UNIT_SPELLCAST_SUCCEEDED of the player (the player's own casts are not
-- secret). Auto attacks and a few hidden helper spells are ignored, more can be added
-- to an own ignore list. Icons don't take mouse clicks.

local MODULE = "spellHistory"
local SLIDE_SPEED = 12      -- how fast icons move to their slot (per second, fraction of the way)
local FADE_TIME = 0.6       -- seconds an icon needs to fade out

local DEFAULTS = {
  direction = "left",    -- the side the row grows to: "right" | "left" | "up" | "down"
  count     = 5,
  size      = 32,
  spacing   = 2,
  visible   = 6,         -- seconds an icon stays before it fades
  zoom      = true,
  onlyKnown = false,
  combatOnly = false,
  point = "BOTTOMRIGHT", x = -104, y = 57,
}

-- Never shown: auto attacks, global cooldown helper and other hidden spells.
local BLACKLIST = {
  [6603] = true,    -- Auto Attack
  [75] = true,      -- Auto Shot
  [5019] = true,    -- Shoot (wands)
  [61304] = true,   -- Global Cooldown
  [836] = true,     -- LOGINEFFECT
}

local enabled = false
local unlocked = false

local function DB()
  if type(LaifUIDB.spellHistorySettings) ~= "table" then LaifUIDB.spellHistorySettings = {} end
  return LaifUIDB.spellHistorySettings
end

local function Get(key)
  local v = LaifUIDB and DB()[key]
  if v == nil then return DEFAULTS[key] end
  return v
end

local function Ignored()
  local db = DB()
  if type(db.ignore) ~= "table" then db.ignore = {} end
  return db.ignore
end

-------------------------------------------------------------------------------
-- Frames
-------------------------------------------------------------------------------
local holder = CreateFrame("Frame", "LaifUISpellHistory", UIParent, "BackdropTemplate")
holder:SetFrameStrata("MEDIUM")
holder:SetClampedToScreen(true)
holder:SetMovable(true)
holder:EnableMouse(false)
holder:RegisterForDrag("LeftButton")
holder:Hide()
holder.label = holder:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
holder.label:SetPoint("BOTTOM", holder, "TOP", 0, 2)
holder.label:Hide()

local pool, active = {}, {}   -- free icon frames, shown entries (newest first)

local function NewIcon()
  local f = CreateFrame("Frame", nil, holder, "BackdropTemplate")
  f:EnableMouse(false)
  f.tex = f:CreateTexture(nil, "ARTWORK")
  f.tex:SetPoint("TOPLEFT", 1, -1)
  f.tex:SetPoint("BOTTOMRIGHT", -1, 1)
  f:SetBackdrop({ edgeFile = "Interface\\Buttons\\WHITE8X8", edgeSize = 1 })
  f:SetBackdropBorderColor(0, 0, 0, 1)
  return f
end

local function Step() return Get("size") + Get("spacing") end

-- Anchor point and unit vector of the growth direction.
local DIRS = {
  right = { "LEFT", 1, 0 }, left = { "RIGHT", -1, 0 }, up = { "BOTTOM", 0, 1 }, down = { "TOP", 0, -1 },
}

local function PlaceIcon(entry)
  local dir = DIRS[Get("direction")] or DIRS.right
  local offset = entry.pos * Step()
  entry.frame:ClearAllPoints()
  entry.frame:SetPoint(dir[1], holder, dir[1], dir[2] * offset, dir[3] * offset)
end

local function LayoutHolder()
  local count, size = Get("count"), Get("size")
  local long = count * size + (count - 1) * Get("spacing")
  local dir = Get("direction")
  if dir == "up" or dir == "down" then holder:SetSize(size, long) else holder:SetSize(long, size) end
  holder:ClearAllPoints()
  holder:SetPoint(Get("point"), UIParent, Get("point"), Get("x"), Get("y"))
  for _, entry in ipairs(active) do entry.placed = nil end  -- direction/spacing may have changed
end

local function StyleIcon(f)
  local size = Get("size")
  f:SetSize(size, size)
  if Get("zoom") then f.tex:SetTexCoord(0.08, 0.92, 0.08, 0.92) else f.tex:SetTexCoord(0, 1, 0, 1) end
end

local function Release(index)
  local entry = table.remove(active, index)
  entry.frame:Hide()
  pool[#pool + 1] = entry.frame
end

local function ClearAll()
  for i = #active, 1, -1 do Release(i) end
end

-------------------------------------------------------------------------------
-- Adding spells and the animation
-------------------------------------------------------------------------------
local function Push(texture, permanent)
  local f = table.remove(pool) or NewIcon()
  StyleIcon(f)
  f.tex:SetTexture(texture)
  f:SetAlpha(0)
  f:Show()
  -- Starts one slot before the row and slides in.
  table.insert(active, 1, { frame = f, pos = -1, born = GetTime(), permanent = permanent })
  for i, entry in ipairs(active) do entry.target = i - 1 end
  holder:Show()
end

holder:SetScript("OnUpdate", function(self, elapsed)
  local now, count, visible = GetTime(), Get("count"), Get("visible")
  local t = math.min(1, elapsed * SLIDE_SPEED)
  for i = #active, 1, -1 do
    local entry = active[i]
    entry.pos = entry.pos + (entry.target - entry.pos) * t
    if math.abs(entry.target - entry.pos) < 0.01 then entry.pos = entry.target end
    -- Re-anchor only while moving (settled icons stay where they are).
    if entry.placed ~= entry.pos then
      PlaceIcon(entry)
      entry.placed = entry.pos
    end
    local age = now - entry.born
    local alpha
    if entry.target >= count then
      alpha = (entry.alpha or 1) - elapsed / 0.2          -- pushed out of the row: quick fade
    elseif entry.permanent then
      alpha = 1
    elseif age < visible then
      alpha = math.max(0.01, math.min(1, age / 0.15))         -- quick fade in (never released here)
    else
      alpha = 1 - (age - visible) / FADE_TIME
    end
    if alpha <= 0 then
      Release(i)
    elseif alpha ~= entry.alpha then  -- settled icons: nothing to set
      entry.alpha = alpha
      entry.frame:SetAlpha(alpha)
    end
  end
  if #active == 0 and not unlocked then self:Hide() end
end)

local QUESTION_MARK = 134400   -- INV_Misc_QuestionMark: hidden helper spells have no real icon

local function Wanted(spellID)
  if BLACKLIST[spellID] or Ignored()[spellID] then return false end
  if Get("combatOnly") and not (InCombatLockdown() or UnitAffectingCombat("player")) then return false end
  if Get("onlyKnown") then
    local known
    if C_SpellBook and C_SpellBook.IsSpellKnown then
      known = C_SpellBook.IsSpellKnown(spellID, Enum.SpellBookSpellBank.Player)
    else
      known = IsPlayerSpell and IsPlayerSpell(spellID)
    end
    if not known then return false end
  end
  return true
end

local events = CreateFrame("Frame")
local lastGUID
events:SetScript("OnEvent", function(_, event, unit, castGUID, spellID)
  if event ~= "UNIT_SPELLCAST_SUCCEEDED" or unlocked then return end
  if type(spellID) ~= "number" or (issecretvalue and issecretvalue(spellID)) then return end
  if castGUID and castGUID == lastGUID then return end   -- the same cast reported twice
  lastGUID = castGUID
  if not Wanted(spellID) then return end
  -- Triggered helper spells (procs, passives, server-side effects) also fire
  -- UNIT_SPELLCAST_SUCCEEDED: skip passives and spells without name or real icon.
  local info = C_Spell.GetSpellInfo(spellID)
  if not (info and info.name and info.iconID) or info.iconID == QUESTION_MARK then return end
  if C_Spell.IsSpellPassive(spellID) then return end
  Push(info.iconID)
end)

-------------------------------------------------------------------------------
-- Unlock (move the row)
-------------------------------------------------------------------------------
local function SavePosition()
  local point, _, _, x, y = holder:GetPoint(1)
  local db = DB()
  db.point, db.x, db.y = point, math.floor(x + 0.5), math.floor(y + 0.5)
end

holder:SetScript("OnDragStart", function(self) if unlocked then self:StartMoving() end end)
holder:SetScript("OnDragStop", function(self) self:StopMovingOrSizing() SavePosition() LayoutHolder() end)

local SAMPLE_ICONS = { 136048, 135808, 136197, 132369, 135735, 136116, 132090, 135812, 136075, 132242, 135894, 136145 }

local function SetUnlocked(on)
  unlocked = on and enabled
  ClearAll()
  holder:EnableMouse(unlocked)
  if unlocked then
    holder:SetBackdrop({ bgFile = "Interface\\Buttons\\WHITE8X8", edgeFile = "Interface\\Buttons\\WHITE8X8", edgeSize = 1 })
    holder:SetBackdropColor(0, 0.6, 1, 0.15)
    holder:SetBackdropBorderColor(0, 0.8, 1, 0.8)
    holder.label:SetText(L["SH_DRAG"])
    holder.label:Show()
    for i = Get("count"), 1, -1 do Push(SAMPLE_ICONS[i] or QUESTION_MARK, true) end
    for _, entry in ipairs(active) do entry.pos, entry.born = entry.target, GetTime() end
    holder:Show()
  else
    holder:SetBackdrop(nil)
    holder.label:Hide()
  end
end

-------------------------------------------------------------------------------
-- Module
-------------------------------------------------------------------------------
local function Refresh()
  LayoutHolder()
  for _, entry in ipairs(active) do StyleIcon(entry.frame) end
  if unlocked then SetUnlocked(true) end
end

local function Apply(isEnabled)
  enabled = isEnabled
  events:UnregisterAllEvents()
  if enabled then
    events:RegisterUnitEvent("UNIT_SPELLCAST_SUCCEEDED", "player")
    Refresh()
  else
    SetUnlocked(false)
    ClearAll()
    holder:Hide()
  end
end

-------------------------------------------------------------------------------
-- Settings page
-------------------------------------------------------------------------------
local page = LaifUI.CreatePage(L["SH_LABEL"])
local function ModuleOn() return enabled end
local function Setting(key)
  return function() return Get(key) end, function(v)
    DB()[key] = v
    if enabled then Refresh() end
  end
end

page:Header(L["SH_PAGE_POSITION"])
local moveRow = page:Frame(30)
local moveButton = LaifUI.CreateButton(moveRow)
moveButton:SetSize(180, 24)
moveButton:SetPoint("LEFT", 0, 0)
local resetButton = LaifUI.CreateButton(moveRow)
resetButton:SetSize(140, 24)
resetButton:SetPoint("LEFT", moveButton, "RIGHT", 8, 0)
resetButton:SetText(L["SH_RESET"])
moveButton:SetScript("OnClick", function()
  SetUnlocked(not unlocked)
  page:Refresh()
end)
resetButton:SetScript("OnClick", function()
  local db = DB()
  db.point, db.x, db.y = nil, nil, nil
  if enabled then Refresh() end
end)
page:OnRefresh(function()
  moveButton:SetText(unlocked and L["SH_LOCK"] or L["SH_UNLOCK"])
  moveButton:SetEnabled(enabled)
  resetButton:SetEnabled(enabled)
end)
page:Text(L["SH_PAGE_POSITION_NOTE"], { font = "GameFontDisableSmall", height = 20 })

page:Header(L["SH_PAGE_LAYOUT"])
local get, set = Setting("direction")
page:Dropdown(L["SH_OPT_DIRECTION"], L["SH_OPT_DIRECTION_TIP"], {
  { value = "right", text = L["SH_DIR_RIGHT"] }, { value = "left", text = L["SH_DIR_LEFT"] },
  { value = "up", text = L["SH_DIR_UP"] }, { value = "down", text = L["SH_DIR_DOWN"] },
}, get, set, { enabledIf = ModuleOn })
get, set = Setting("count")
page:Slider(L["SH_OPT_COUNT"], nil, 1, 12, 1, get, set, { enabledIf = ModuleOn })
get, set = Setting("size")
page:Slider(L["SH_OPT_SIZE"], nil, 16, 64, 2, get, set, { format = "%d px", enabledIf = ModuleOn })
get, set = Setting("spacing")
page:Slider(L["SH_OPT_SPACING"], nil, 0, 12, 1, get, set, { format = "%d px", enabledIf = ModuleOn })
get, set = Setting("visible")
page:Slider(L["SH_OPT_VISIBLE"], L["SH_OPT_VISIBLE_TIP"], 1, 30, 1, get, set, { format = "%d s", enabledIf = ModuleOn })
get, set = Setting("zoom")
page:Check(L["SH_OPT_ZOOM"], nil, get, set, { enabledIf = ModuleOn })

page:Header(L["SH_PAGE_FILTER"])
get, set = Setting("combatOnly")
page:Check(L["SH_OPT_COMBAT"], nil, get, set, { enabledIf = ModuleOn })
get, set = Setting("onlyKnown")
page:Check(L["SH_OPT_KNOWN"], L["SH_OPT_KNOWN_TIP"], get, set, { enabledIf = ModuleOn })
page:Input(L["SH_OPT_IGNORE"], L["SH_OPT_IGNORE_TIP"], L["SH_ADD"], function(value)
  local id = tonumber(value)
  if not id then
    local info = C_Spell.GetSpellInfo(value)
    id = info and info.spellID
  end
  if not id then
    LaifUI.Print(string.format(L["SH_UNKNOWN_SPELL"], value))
    return false
  end
  Ignored()[id] = true
  return true
end, { enabledIf = ModuleOn })
local ignoreText = page:Text("", { height = 30 })
local clearRow = page:Frame(28)
local clearButton = LaifUI.CreateButton(clearRow)
clearButton:SetSize(180, 22)
clearButton:SetPoint("LEFT", 0, 0)
clearButton:SetText(L["SH_CLEAR_IGNORE"])
clearButton:SetScript("OnClick", function()
  DB().ignore = {}
  page:Refresh()
end)
page:OnRefresh(function()
  local names = {}
  for id in pairs(Ignored()) do
    local name = C_Spell.GetSpellName and C_Spell.GetSpellName(id)
    names[#names + 1] = (name or "?") .. " (" .. id .. ")"
  end
  table.sort(names)
  ignoreText:SetText(#names > 0 and (L["SH_IGNORED"] .. " " .. table.concat(names, ", ")) or L["SH_IGNORED_NONE"])
  clearButton:SetEnabled(enabled and #names > 0)
end)

LaifUI.RegisterModule({
  key      = MODULE,
  category = "combat",
  label    = L["SH_LABEL"],
  tooltip  = L["SH_TOOLTIP"],
  default  = true,
  page     = page,
  Apply    = Apply,
})
