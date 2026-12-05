local addonName, ns = ...
local L = ns.L

-- Cooldown Display: tweaks for Blizzard's Cooldown Manager (Essential, Utility,
-- Buff Icon and Buff Bar viewers).
-- * Centered layout: only the visible icons are placed, rows (or columns) are
--   centered on the viewer and gaps of hidden icons close up.
-- * Style: square icons with a thin border instead of the round mask, icon zoom,
--   font sizes for the cooldown timer and the charge / stack count.
-- * Keybind text of the action button that holds the spell.
-- * Bars (tracked buff bars): gaps of hidden bars close up, spacing, height, square
--   icon, bar texture, background, class color, font sizes.
-- * Last seconds: from 3 s (adjustable) the timer of abilities and buffs / DoTs turns
--   into a bigger red number with one decimal place (2.4). WoW 12 keeps cooldown and aura times secret in combat,
--   so nothing is compared in Lua: Blizzard's duration objects (C_Spell /
--   C_UnitAuras) drive a text binding and color curves; the curves switch Blizzard's
--   timer off and the big red one on below the threshold. If WoW refuses one of these
--   calls the item just keeps Blizzard's timer.
--   Buffs / DoTs use the pandemic window instead (the part of the duration that is
--   carried over when the aura is refreshed): Blizzard's exact window when WoW tells it
--   (remembered per spell, it is secret in combat), else the pandemic rule of 30 %.
-- * Visibility: fade out of combat (except with an attackable target), hide while
--   mounted or in a vehicle.
--
-- Blizzard places the icons in a fixed grid (Layout) and only re-runs it when the
-- tracked spells change; icons hidden by "hide when inactive" keep their slot.
-- We post-hook Layout and the icons' show / hide / active state and place the
-- visible icons ourselves, at most once per frame. Only widget methods (SetPoint,
-- SetAlpha, ...) are called on Blizzard's frames and no field of them is written,
-- so the viewers stay untainted. Item frames are not protected, so this also
-- works in combat; the viewers themselves are never resized.

local MODULE = "cooldownDisplay"
local VIEWERS = { "EssentialCooldownViewer", "UtilityCooldownViewer", "BuffIconCooldownViewer", "BuffBarCooldownViewer" }
local VIEWER_KEY = {
  EssentialCooldownViewer = "essential", UtilityCooldownViewer = "utility", BuffIconCooldownViewer = "buffs",
  BuffBarCooldownViewer = "bars",
}
local viewerKeys = {}  -- viewer frame -> "essential" | "utility" | "buffs"
local MASK_ATLAS    = "UI-HUD-CoolDownManager-Mask"
local OVERLAY_ATLAS = "UI-HUD-CoolDownManager-IconOverlay"

local DEFAULTS = {
  centerEssential = true, centerUtility = true, centerBuffs = true,
  spacingOverride = true, spacing = 1,
  square = true, zoom = 7, borderSize = 1,
  timerSize = 0, countSize = 0,           -- 0 = Blizzard's size
  keybinds = false, keybindSize = 12,  -- off: Laif UI hides keybind texts by default
  fadeOutOfCombat = false, fadeAlpha = 0,
  showWithTarget = true, hideMounted = false,
  -- Buff bars
  barsCollapse = true, barSpacing = 2,
  barHeight = 0,                          -- 0 = Blizzard's size
  barSquare = true, barTexture = "default",
  barBackground = "dark",                 -- "blizzard" (with its frame) | "dark" | "none"
  barHidePip = false, barClassColor = false,
  barNameSize = 0, barTimerSize = 0,      -- 0 = Blizzard's size
  -- Last seconds
  warnAbilities = true, warnBuffs = true, warnSeconds = 3, warnSize = 24, warnSizeAbilities = 18, warnPandemic = true,
}

local enabled = false

local function Get(key)
  local db = LaifUIDB and LaifUIDB.cooldownDisplaySettings
  local v = db and db[key]
  if v == nil then return DEFAULTS[key] end
  return v
end

local function Set(key, value)
  LaifUIDB.cooldownDisplaySettings = LaifUIDB.cooldownDisplaySettings or {}
  LaifUIDB.cooldownDisplaySettings[key] = value
end

local function Readable(v)
  return v ~= nil and not (issecretvalue and issecretvalue(v))
end

-- Our per-icon state, kept outside Blizzard's frames.
local state = setmetatable({}, { __mode = "k" })
local function State(item)
  local s = state[item]
  if not s then
    s = {}
    state[item] = s
  end
  return s
end

local lists = {}  -- reused per viewer
local function Items(viewer)
  local list = lists[viewer]
  if list then
    wipe(list)
  else
    list = {}
    lists[viewer] = list
  end
  local pool = viewer.itemFramePool
  if pool and pool.EnumerateActive then
    for item in pool:EnumerateActive() do list[#list + 1] = item end
  end
  return list
end

-------------------------------------------------------------------------------
-- Centered layout
-------------------------------------------------------------------------------
local function ByLayoutIndex(a, b) return (a.layoutIndex or 0) < (b.layoutIndex or 0) end

local visible = {}

-- Our layout (or the module) just turned off: Blizzard's last positions back.
local function RestoreLayout(viewer)
  for _, item in ipairs(Items(viewer)) do
    local st = state[item]
    if st and st.point then
      if st.blizzard and st.blizzard[1] then
        item:ClearAllPoints()
        item:SetPoint(unpack(st.blizzard))
      end
      st.point, st.anchor = nil, nil
    end
  end
end

local function CollectVisible(viewer)
  wipe(visible)
  for _, item in ipairs(Items(viewer)) do
    if item:IsShown() and item.layoutIndex then visible[#visible + 1] = item end
  end
  table.sort(visible, ByLayoutIndex)
  return #visible
end

local function Place(item, viewer, point, x, y)
  local s = State(item)
  if s.point ~= point or s.x ~= x or s.y ~= y or s.anchor ~= viewer then
    s.point, s.x, s.y, s.anchor = point, x, y, viewer
    item:ClearAllPoints()
    item:SetPoint(point, viewer, point, x, y)
  end
end

-- Buff bars: one line from the viewer's start, hidden bars leave no gap.
local function LayoutBars(viewer)
  if not (enabled and Get("barsCollapse")) then return RestoreLayout(viewer) end
  local count = CollectVisible(viewer)
  if count == 0 then return end
  local first = visible[1]
  local w, h = first:GetWidth(), first:GetHeight()
  if not w or w <= 0 or not h or h <= 0 then return end
  local scale = first:GetScale()
  if not scale or scale <= 0 then scale = 1 end
  local step = Get("barSpacing") / scale
  local horizontal = viewer.isHorizontal == true
  local goingUp = viewer.layoutFramesGoingUp == true
  local goingRight = viewer.layoutFramesGoingRight ~= false
  for i, item in ipairs(visible) do
    local offset = (i - 1) * ((horizontal and w or h) + step)
    if horizontal then
      if goingRight then Place(item, viewer, "LEFT", offset, 0) else Place(item, viewer, "RIGHT", -offset, 0) end
    elseif goingUp then
      Place(item, viewer, "BOTTOM", 0, offset)
    else
      Place(item, viewer, "TOP", 0, -offset)
    end
  end
end

local function LayoutViewer(viewer)
  local key = viewerKeys[viewer]
  if key == "bars" then return LayoutBars(viewer) end
  local center = enabled and (key == "essential" and Get("centerEssential")
    or key == "utility" and Get("centerUtility") or key == "buffs" and Get("centerBuffs"))
  if not center then return RestoreLayout(viewer) end

  local count = CollectVisible(viewer)
  if count == 0 then return end

  local first = visible[1]
  local w, h = first:GetWidth(), first:GetHeight()
  if not w or w <= 0 or not h or h <= 0 then return end
  local scale = first:GetScale()
  if not scale or scale <= 0 then scale = 1 end

  -- Offsets are in the icons' own (scaled) coordinates.
  local padding = Get("spacingOverride") and Get("spacing") or (viewer.childXPadding or 0)
  local step = padding / scale
  local stride = viewer.stride or viewer.iconLimit or count
  if not stride or stride < 1 then stride = count end
  if key == "buffs" then stride = count end  -- Buff icons are always one row / column

  local horizontal = viewer.isHorizontal ~= false
  local goingUp = viewer.layoutFramesGoingUp == true
  local goingRight = viewer.layoutFramesGoingRight ~= false

  for i, item in ipairs(visible) do
    local line = math.floor((i - 1) / stride)          -- row (horizontal) / column
    local pos = (i - 1) % stride                        -- index in that line
    local inLine = math.min(stride, count - line * stride)
    local point, x, y
    if horizontal then
      if not goingRight then pos = inLine - 1 - pos end
      local total = inLine * w + (inLine - 1) * step
      x = -total / 2 + w / 2 + pos * (w + step)
      if goingUp then
        point, y = "BOTTOM", line * (h + step)
      else
        point, y = "TOP", -line * (h + step)
      end
    else
      if goingUp then pos = inLine - 1 - pos end
      local total = inLine * h + (inLine - 1) * step
      y = total / 2 - h / 2 - pos * (h + step)
      point, x = "LEFT", line * (w + step)
    end
    Place(item, viewer, point, x, y)
  end
end

-------------------------------------------------------------------------------
-- Style
-------------------------------------------------------------------------------
local fonts = {}
local function FontObject(base, size)
  local name = "LaifUICooldownFont" .. base .. size
  if not fonts[name] then
    local font = CreateFont(name)
    font:CopyFontObject(base)
    local file, _, flags = font:GetFont()
    font:SetFont(file, size, flags)
    fonts[name] = font
  end
  return name
end

local function FindRegions(frame, s)
  if s.scanned then return end
  s.scanned = true
  for _, region in ipairs({ frame:GetRegions() }) do
    if region:IsObjectType("MaskTexture") and region:GetAtlas() == MASK_ATLAS then
      s.mask = region
    elseif region:IsObjectType("Texture") and region:GetAtlas() == OVERLAY_ATLAS then
      s.overlay = region
    end
  end
end

local function Border(frame, s)
  if s.border then return s.border end
  local b = LaifUI.CreateBorder(frame)
  b:SetAllPoints()
  b:SetFrameLevel(frame:GetFrameLevel() + 1)
  s.border = b
  return b
end

-- Square icon with zoom and border (icon viewers and the icon of a buff bar).
local function StyleIcon(frame, icon, s, square)
  FindRegions(frame, s)
  if square ~= s.square then
    s.square = square
    if s.mask then
      if square then icon:RemoveMaskTexture(s.mask) else icon:AddMaskTexture(s.mask) end
    end
    if s.overlay then s.overlay:SetAlpha(square and 0 or 1) end
  end
  if square then
    local z = Get("zoom") / 100
    icon:SetTexCoord(z, 1 - z, z, 1 - z)
    local size = Get("borderSize")
    local b = Border(frame, s)
    b:SetBorderSize(size)
    b:SetShown(size > 0)
  else
    if s.border then s.border:Hide() end
    if s.zoomed then icon:SetTexCoord(0, 1, 0, 1) end
  end
  s.zoomed = square
end

-- Font size of a font string (0 = Blizzard's); Blizzard's font is remembered once.
local function SetFontSize(fontString, s, key, size)
  if not (fontString and fontString.GetFont) or (size == 0 and not s[key]) then return end
  s[key .. "Default"] = s[key .. "Default"] or { fontString:GetFont() }
  local file, default, flags = unpack(s[key .. "Default"])
  fontString:SetFont(file, size > 0 and size or default, flags)
  s[key] = size > 0
end

local function StyleItem(item, key)
  local s = State(item)
  local icon = item.Icon
  if not icon then return end
  StyleIcon(item, icon, s, enabled and Get("square"))

  -- Font sizes (0 = keep Blizzard's).
  local timer = enabled and Get("timerSize") or 0
  if item.Cooldown and item.Cooldown.SetCountdownFont and (timer > 0 or s.timerFont) then
    local base = item.cooldownFont or "GameFontHighlightOutline"
    item.Cooldown:SetCountdownFont(timer > 0 and FontObject(base, timer) or base)
    s.timerFont = timer > 0
  end
  local countSize = enabled and Get("countSize") or 0
  local count = (item.ChargeCount and item.ChargeCount.Current) or (item.Applications and item.Applications.Applications)
  if count and count.GetFont and (countSize > 0 or s.countFont) then
    s.countDefault = s.countDefault or { count:GetFont() }
    local file, size, flags = unpack(s.countDefault)
    count:SetFont(file, countSize > 0 and countSize or size, flags)
    s.countFont = countSize > 0
  end
end

-- Buff bars ------------------------------------------------------------------
local function BarBackground(bar, s)
  if not s.darkBG then
    s.darkBG = bar:CreateTexture(nil, "BACKGROUND", nil, -1)
    s.darkBG:SetAllPoints()
    s.darkBG:SetColorTexture(0, 0, 0, 0.6)
  end
  return s.darkBG
end

local function StyleBar(item)
  local s = State(item)
  local iconFrame, bar = item.Icon, item.Bar
  if not (iconFrame and iconFrame.Icon and bar) then return end
  s.icon = s.icon or {}
  StyleIcon(iconFrame, iconFrame.Icon, s.icon, enabled and Get("barSquare"))

  -- Height: bar, icon and item get the same height (flat, even look).
  local h = enabled and Get("barHeight") or 0
  if h > 0 then
    s.size = s.size or { item:GetHeight(), iconFrame:GetWidth(), iconFrame:GetHeight(), bar:GetHeight() }
    item:SetHeight(h)
    iconFrame:SetSize(h, h)
    bar:SetHeight(h)
  elseif s.size then
    item:SetHeight(s.size[1])
    iconFrame:SetSize(s.size[2], s.size[3])
    bar:SetHeight(s.size[4])
    s.size = nil
  end

  -- Texture and color.
  local tex = bar:GetStatusBarTexture()
  if tex then
    local value = enabled and Get("barTexture") or "default"
    local path = value ~= "default" and LaifUI.BarTexturePath and LaifUI.BarTexturePath(value)
    if path then
      if s.atlas == nil then s.atlas = tex:GetAtlas() or false end
      tex:SetTexture(path)
    elseif s.atlas then
      tex:SetAtlas(s.atlas)
      s.atlas = nil
    end
    if enabled and Get("barClassColor") then
      s.color = s.color or { tex:GetVertexColor() }
      local _, class = UnitClass("player")
      local c = C_ClassColor and C_ClassColor.GetClassColor(class)
      if c then tex:SetVertexColor(c.r, c.g, c.b) end
    elseif s.color then
      tex:SetVertexColor(unpack(s.color))
      s.color = nil
    end
  end

  -- Background: Blizzard's, a dark one or none.
  local bg = enabled and Get("barBackground") or "blizzard"
  if bar.BarBG then bar.BarBG:SetAlpha(bg == "blizzard" and 1 or 0) end
  if bg == "dark" then BarBackground(bar, s):Show() elseif s.darkBG then s.darkBG:Hide() end
  if bar.Pip then bar.Pip:SetAlpha(enabled and Get("barHidePip") and 0 or 1) end

  SetFontSize(bar.Name, s, "nameFont", enabled and Get("barNameSize") or 0)
  SetFontSize(bar.Duration, s, "timerFont", enabled and Get("barTimerSize") or 0)
  SetFontSize(iconFrame.Applications, s, "countFont", enabled and Get("countSize") or 0)
end

-------------------------------------------------------------------------------
-- Keybinds
-------------------------------------------------------------------------------
-- Action slot ranges and their binding commands.
local SLOT_BINDINGS = {
  { first = 1,   last = 12,  command = "ACTIONBUTTON" },
  { first = 25,  last = 36,  command = "MULTIACTIONBAR3BUTTON" },
  { first = 37,  last = 48,  command = "MULTIACTIONBAR4BUTTON" },
  { first = 49,  last = 60,  command = "MULTIACTIONBAR2BUTTON" },
  { first = 61,  last = 72,  command = "MULTIACTIONBAR1BUTTON" },
  { first = 73,  last = 120, command = "ACTIONBUTTON" },          -- stance / form bars
  { first = 145, last = 156, command = "MULTIACTIONBAR5BUTTON" },
  { first = 157, last = 168, command = "MULTIACTIONBAR6BUTTON" },
  { first = 169, last = 180, command = "MULTIACTIONBAR7BUTTON" },
}

local SHORT = {
  { "SHIFT%-", "S" }, { "CTRL%-", "C" }, { "ALT%-", "A" }, { "META%-", "M" },
  { "MOUSEWHEELUP", "WU" }, { "MOUSEWHEELDOWN", "WD" }, { "BUTTON(%d+)", "M%1" },
  { "NUMPAD", "N" }, { "PAGEUP", "PU" }, { "PAGEDOWN", "PD" }, { "SPACE", "Spc" },
  { "INSERT", "Ins" }, { "DELETE", "Del" }, { "HOME", "Hm" }, { "END", "End" },
}

local function ShortKey(key)
  for _, r in ipairs(SHORT) do key = key:gsub(r[1], r[2]) end
  return key
end

local spellKeys = {}   -- spellID -> key text
local keysDirty = true

local function SlotKey(slot)
  for _, r in ipairs(SLOT_BINDINGS) do
    if slot >= r.first and slot <= r.last then
      local key = GetBindingKey(r.command .. ((slot - r.first) % 12 + 1))
      return key and ShortKey(key)
    end
  end
end

-- Key text of an action slot (also used by the tooltip IDs).
function LaifUI.ActionSlotKey(slot)
  if type(slot) ~= "number" or (issecretvalue and issecretvalue(slot)) then return nil end
  -- 13-24: second page; 121-144: skyriding, override and vehicle bars.
  if (slot >= 13 and slot <= 24) or (slot >= 121 and slot <= 144) then
    local key = GetBindingKey("ACTIONBUTTON" .. ((slot - 1) % 12 + 1))
    return key and ShortKey(key)
  end
  return SlotKey(slot)
end

local function RebuildKeys()
  keysDirty = false
  wipe(spellKeys)
  local bonusOffset = GetBonusBarOffset and GetBonusBarOffset() or 0
  for _, r in ipairs(SLOT_BINDINGS) do
    for slot = r.first, r.last do
      -- Stance bars only count while that stance is active.
      local stanceBar = r.first == 73
      local active = not stanceBar or (bonusOffset > 0 and math.floor((slot - 73) / 12) == bonusOffset - 1)
      if active and HasAction(slot) then
        local kind, id = GetActionInfo(slot)
        if kind == "macro" then
          id = GetMacroSpell(id)
          kind = id and "spell"
        end
        if kind == "spell" and Readable(id) and not spellKeys[id] then
          local key = SlotKey(slot)
          if key then spellKeys[id] = key end
        end
      end
    end
  end
end

local function ItemSpell(item)
  local id = item.cooldownID
  if not Readable(id) then return end
  local info = C_CooldownViewer and C_CooldownViewer.GetCooldownViewerCooldownInfo(id)
  if not info then return end
  return info.overrideSpellID, info.spellID
end

local function KeybindItem(item, key)
  local s = State(item)
  local show = enabled and Get("keybinds") and key ~= "buffs" and key ~= "bars"
  if not show then
    if s.keyText then s.keyText:SetText("") end
    return
  end
  if keysDirty then RebuildKeys() end
  local override, base = ItemSpell(item)
  local text = (override and spellKeys[override]) or (base and spellKeys[base]) or ""
  if not s.keyText then
    local holder = CreateFrame("Frame", nil, item)
    holder:SetAllPoints()
    holder:SetFrameLevel(item:GetFrameLevel() + 3)
    s.keyText = holder:CreateFontString(nil, "OVERLAY", "NumberFontNormal")
    s.keyText:SetPoint("TOPRIGHT", -2, -2)
  end
  local size = Get("keybindSize")
  if s.keySize ~= size then
    s.keySize = size
    local file, _, flags = s.keyText:GetFont()
    s.keyText:SetFont(file, size, flags or "OUTLINE")
  end
  if s.keyLabel ~= text then
    s.keyLabel = text
    s.keyText:SetText(text)
  end
end

-------------------------------------------------------------------------------
-- Visibility
-------------------------------------------------------------------------------
local function TargetAttackable()
  return UnitExists("target") and UnitCanAttack("player", "target") and not UnitIsDead("target")
end

local function DesiredAlpha()
  if not enabled then return 1 end
  if Get("hideMounted") and (IsMounted() or UnitInVehicle("player")) then return 0 end
  if Get("fadeOutOfCombat") and not InCombatLockdown() and not UnitAffectingCombat("player")
    and not (Get("showWithTarget") and TargetAttackable()) then
    return Get("fadeAlpha") / 100
  end
  return 1
end

local currentAlpha = 1
local function ApplyAlpha(item, alpha)
  local s = State(item)
  if s.alpha ~= alpha then
    s.alpha = alpha
    item:SetAlpha(alpha)
  end
end

-------------------------------------------------------------------------------
-- Last seconds: bigger, red timer
-------------------------------------------------------------------------------
local warnCurves = {}        -- [threshold] = { show = curve, hide = curve }
local pandemicWindow = {}    -- [spell ID] = seconds carried over on refresh (when WoW told us)
local PANDEMIC_SHARE = 0.3   -- pandemic rule: the last 30 % of the duration
local secondsFormatter

local function Curves(threshold)
  threshold = math.floor(threshold * 10 + 0.5) / 10
  local c = warnCurves[threshold]
  if c then return c end
  -- Step curves over the remaining seconds: up to the threshold the big red number is
  -- visible and Blizzard's timer invisible, above it the other way round.
  -- At exactly 0 (nothing running / expired) Blizzard's timer stays visible, so a
  -- wrong or empty duration can never hide it.
  local edge = threshold + 0.001
  local show = C_CurveUtil.CreateColorCurve()
  show:SetType(Enum.LuaCurveType.Step)
  show:AddPoint(0, CreateColor(1, 0.15, 0.15, 0))
  show:AddPoint(0.001, CreateColor(1, 0.15, 0.15, 1))
  show:AddPoint(edge, CreateColor(1, 0.15, 0.15, 0))
  local hide = C_CurveUtil.CreateColorCurve()
  hide:SetType(Enum.LuaCurveType.Step)
  hide:AddPoint(0, CreateColor(1, 1, 1, 1))
  hide:AddPoint(0.001, CreateColor(1, 1, 1, 0))
  hide:AddPoint(edge, CreateColor(1, 1, 1, 1))
  c = { show = show, hide = hide }
  warnCurves[threshold] = c
  return c
end

-- Seconds with one decimal place, rounded up: 2.43 -> "2.5".
local function Formatter()
  if not secondsFormatter then
    secondsFormatter = C_StringUtil.CreateNumericRuleFormatter()
    secondsFormatter:AddBreakpoint({ threshold = 0, step = 0.1, rounding = Enum.NumericRuleFormatRounding.Up, format = "%.1f" })
  end
  return secondsFormatter
end

local function WarnSupported()
  return C_DurationUtil and C_DurationUtil.CreateDurationTextBinding and C_CurveUtil
    and C_CurveUtil.CreateColorCurve and C_StringUtil and C_StringUtil.CreateNumericRuleFormatter and true or false
end

-- Shared with the action bar cooldowns (ActionBarCooldowns.lua).
LaifUI.LastSecondsCurves = Curves
LaifUI.LastSecondsFormatter = Formatter
LaifUI.LastSecondsSupported = WarnSupported

local function ReadableNumber(v) return type(v) == "number" and not (issecretvalue and issecretvalue(v)) end

-- Threshold for a buff / DoT: "seconds", n or "percent", share of the duration.
local function BuffThreshold(item, s)
  if not Get("warnPandemic") then return "seconds", Get("warnSeconds") end
  local _, spell = ItemSpell(item)
  local ok, carry = pcall(C_UnitAuras.GetRefreshCarryOverDuration, s.auraUnit, s.auraInstanceID)
  if ok and ReadableNumber(carry) and carry > 0 then
    -- WoW reports what a refresh would carry over right now: late in the aura that is
    -- the remaining time, so keep the largest value seen as the window.
    if spell then pandemicWindow[spell] = math.max(pandemicWindow[spell] or 0, carry) end
    return "seconds", pandemicWindow[spell] or carry
  end
  if spell and pandemicWindow[spell] then return "seconds", pandemicWindow[spell] end
  return "percent", PANDEMIC_SHARE
end

local function Flag(v) return v == true and not (issecretvalue and issecretvalue(v)) end

local function AuraDuration(s)
  if not (s.auraInstanceID and s.auraUnit) then return nil end
  local ok, duration = pcall(C_UnitAuras.GetAuraDuration, s.auraUnit, s.auraInstanceID)
  return ok and duration or nil
end

-- The duration object of what the icon shows right now (nil = nothing to watch) and
-- whether it is an aura ("aura": pandemic rules) or a cooldown.
-- Essential / Utility icons show their spell's cooldown, a charge recharge, or the
-- duration of the aura the spell applied; Blizzard marks which one it uses.
local function ItemDuration(item, key, s)
  if key == "buffs" then
    if not Get("warnBuffs") then return nil end
    return AuraDuration(s), "aura"
  end
  if Flag(item.wasSetFromAura) then
    if not Get("warnBuffs") then return nil end
    return AuraDuration(s), "aura"
  end
  if not Get("warnAbilities") then return nil end
  local spell = item.GetSpellID and item:GetSpellID()
  if not ReadableNumber(spell) then
    local override, base = ItemSpell(item)
    spell = override or base
  end
  if not spell then return nil end
  if Flag(item.wasSetFromCharges) and C_Spell.GetSpellChargeDuration then
    local ok, duration = pcall(C_Spell.GetSpellChargeDuration, spell)
    return ok and duration or nil, "cooldown"
  end
  if Flag(item.wasSetFromCooldown) then
    local ok, duration = pcall(C_Spell.GetSpellCooldownDuration, spell, true)
    return ok and duration or nil, "cooldown"
  end
  return nil
end

local function WarnText(item, s)
  if s.warnText then return s.warnText end
  local holder = CreateFrame("Frame", nil, item)
  holder:SetAllPoints()
  holder:SetFrameLevel(item:GetFrameLevel() + 4)
  s.warnText = holder:CreateFontString(nil, "OVERLAY")
  s.warnText:SetPoint("CENTER", 0, 0)
  s.warnBinding = C_DurationUtil.CreateDurationTextBinding()
  s.warnBinding:SetFontString(s.warnText)
  s.warnBinding:SetFormatter(Formatter())
  s.warnBinding:SetZeroDurationText("")
  s.warnBinding:SetExpiredText("")
  return s.warnText
end

local function ResetWarn(item, s)
  if s.warnText then
    s.warnText:SetText("")
    if s.warnBinding then s.warnBinding:SetEnabled(false) end
  end
  if s.warnHidBlizzard then
    local cd = item.Cooldown
    local fs = cd and cd.GetCountdownFontString and cd:GetCountdownFontString()
    if fs then fs:SetTextColor(1, 1, 1, 1) end
    s.warnHidBlizzard = nil
  end
end

-- A named function (not a closure per item and tick) so the 0.1 s loop makes no garbage.
local function ApplyWarn(item, s, duration, kind)
  local mode, threshold = "seconds", Get("warnSeconds")
  if kind == "aura" then mode, threshold = BuffThreshold(item, s) end
  local curves = Curves(threshold)
  local property = Enum.DurationTextBindingProperty.RemainingDuration
  if mode == "percent" then property = Enum.DurationTextBindingProperty.RemainingPercent end
  local text = WarnText(item, s)
  local size = Get(kind == "aura" and "warnSize" or "warnSizeAbilities")
  if s.warnSize ~= size then
    s.warnSize = size
    text:SetFont(STANDARD_TEXT_FONT, size, "OUTLINE")
  end
  s.warnBinding:SetDuration(duration)
  s.warnBinding:SetTextColorCurve(curves.show, property)
  s.warnBinding:SetEnabled(true)
  -- Blizzard's own timer: invisible below the threshold.
  local cd = item.Cooldown
  local fs = cd and cd.GetCountdownFontString and cd:GetCountdownFontString()
  if fs then
    local color
    if mode == "percent" then color = duration:EvaluateRemainingPercent(curves.hide)
    else color = duration:EvaluateRemainingDuration(curves.hide) end
    fs:SetTextColor(color:GetRGBA())
    s.warnHidBlizzard = true
  end
end

local function UpdateWarnItem(item, key)
  local s = State(item)
  if s.warnBroken then return end
  local duration, kind
  if item:IsVisible() then duration, kind = ItemDuration(item, key, s) end
  if not duration then return ResetWarn(item, s) end
  if not pcall(ApplyWarn, item, s, duration, kind) then
    -- WoW refused (e.g. a secret value where it isn't allowed): keep Blizzard's timer.
    s.warnBroken = true
    ResetWarn(item, s)
  end
end

local WARN_VIEWERS = { "EssentialCooldownViewer", "UtilityCooldownViewer", "BuffIconCooldownViewer" }
local warnFrame = CreateFrame("Frame")
warnFrame:Hide()
local warnElapsed = 0
warnFrame:SetScript("OnUpdate", function(_, elapsed)
  warnElapsed = warnElapsed + elapsed
  if warnElapsed < 0.1 then return end
  warnElapsed = 0
  for _, name in ipairs(WARN_VIEWERS) do
    local viewer = _G[name]
    if viewer and viewer:IsVisible() then
      local key = viewerKeys[viewer]
      for _, item in ipairs(Items(viewer)) do UpdateWarnItem(item, key) end
    end
  end
end)

-- /lcdwarn: what the "last seconds" code sees on the visible Essential icons (for bug reports).
SLASH_LAIFUICDWARN1 = "/lcdwarn"
SlashCmdList["LAIFUICDWARN"] = function()
  local viewer = _G["EssentialCooldownViewer"]
  if not viewer then return LaifUI.Print("no EssentialCooldownViewer") end
  LaifUI.Print("last seconds: " .. (warnFrame:IsShown() and "on" or "off") .. ", supported: " .. tostring(WarnSupported()))
  for i, item in ipairs(Items(viewer)) do
    if item:IsVisible() then
      local s = State(item)
      local duration, kind = ItemDuration(item, "essential", s)
      local secret = duration and duration.HasSecretValues and duration:HasSecretValues()
      LaifUI.Print(string.format("#%d spell %s cd=%s charges=%s aura=%s -> %s %s%s%s", i,
        tostring(item.GetSpellID and item:GetSpellID()), tostring(item.wasSetFromCooldown),
        tostring(item.wasSetFromCharges), tostring(item.wasSetFromAura),
        duration and "duration" or "none", tostring(kind or ""), secret and " (secret)" or "",
        s.warnBroken and " BROKEN" or ""))
    end
  end
end

local function UpdateWarnMode()
  local on = enabled and WarnSupported() and (Get("warnAbilities") or Get("warnBuffs"))
  warnFrame:SetShown(on and true or false)
  if not on then
    for item, s in pairs(state) do ResetWarn(item, s) end
  end
end

-------------------------------------------------------------------------------
-- Refresh (coalesced to once per frame)
-------------------------------------------------------------------------------
local dirty = {}   -- viewer -> "layout" | "full"
local queued = false

local function Flush()
  queued = false
  for viewer, what in pairs(dirty) do
    local key = viewerKeys[viewer]
    if what == "full" then
      for _, item in ipairs(Items(viewer)) do
        if key == "bars" then StyleBar(item) else StyleItem(item, key) end
        KeybindItem(item, key)
        ApplyAlpha(item, currentAlpha)
      end
    end
    LayoutViewer(viewer)
  end
  wipe(dirty)
end

local function Request(viewer, what)
  if not viewer then return end
  if dirty[viewer] ~= "full" then dirty[viewer] = what or "layout" end
  if not queued then
    queued = true
    RunNextFrame(Flush)
  end
end

local function RequestAll(what)
  for _, name in ipairs(VIEWERS) do Request(_G[name], what) end
end

-- Icon frames come from a pool: hook each one once.
local hookedItems = setmetatable({}, { __mode = "k" })
local function HookItems(viewer)
  for _, item in ipairs(Items(viewer)) do
    if not hookedItems[item] then
      hookedItems[item] = true
      item:HookScript("OnShow", function() if enabled then Request(viewer) end end)
      item:HookScript("OnHide", function() if enabled then Request(viewer) end end)
      if item.OnActiveStateChanged then
        hooksecurefunc(item, "OnActiveStateChanged", function() if enabled then Request(viewer) end end)
      end
      -- A new cooldown on a reused frame: new spell, so new keybind / alpha.
      if item.OnCooldownIDSet then
        hooksecurefunc(item, "OnCooldownIDSet", function()
          State(item).warnBroken = nil
          if enabled then Request(viewer, "full") end
        end)
      end
      -- Buff / DoT items: remember the aura (for its duration object).
      if item.OnAuraInstanceInfoSet then
        hooksecurefunc(item, "OnAuraInstanceInfoSet", function(self, _, auraInstanceID)
          local s = State(self)
          s.auraInstanceID = auraInstanceID
          s.auraUnit = self.GetAuraDataUnit and self:GetAuraDataUnit() or "player"
          s.warnBroken = nil
        end)
      end
      if item.OnAuraInstanceInfoCleared then
        hooksecurefunc(item, "OnAuraInstanceInfoCleared", function(self)
          local s = State(self)
          s.auraInstanceID, s.auraUnit = nil, nil
        end)
      end
    end
  end
end

local hooked = false
local function InstallHooks()
  if hooked then return true end
  -- The viewers come with Blizzard_CooldownViewer; one that a WoW version doesn't
  -- have (renamed, removed) is skipped.
  if not _G[VIEWERS[1]] then return false end
  hooked = true
  for _, name in ipairs(VIEWERS) do
    local viewer = _G[name]
    if viewer then
      viewerKeys[viewer] = VIEWER_KEY[name]
      hooksecurefunc(viewer, "Layout", function()
        -- Blizzard just placed the icons: remember its positions (to give them back
        -- when the module is turned off) and forget ours, they are no longer set.
        for _, item in ipairs(Items(viewer)) do
          local st = State(item)
          st.blizzard = { item:GetPoint(1) }
          st.point = nil
        end
        if not enabled then return end
        HookItems(viewer)
        Request(viewer, "full")
      end)
      HookItems(viewer)
    end
  end
  return true
end

local events = CreateFrame("Frame")
local KEY_EVENTS = {
  ACTIONBAR_SLOT_CHANGED = true, UPDATE_BINDINGS = true, UPDATE_BONUS_ACTIONBAR = true,
  PLAYER_SPECIALIZATION_CHANGED = true, UPDATE_MACROS = true,
}
local VISIBILITY_EVENTS = {
  PLAYER_REGEN_DISABLED = true, PLAYER_REGEN_ENABLED = true, PLAYER_TARGET_CHANGED = true,
  PLAYER_MOUNT_DISPLAY_CHANGED = true, UNIT_ENTERED_VEHICLE = true, UNIT_EXITED_VEHICLE = true,
}

local keyTimer
local function KeysChanged()
  keyTimer = nil
  keysDirty = true
  RequestAll("full")
end

local function UpdateVisibility()
  local alpha = DesiredAlpha()
  if alpha == currentAlpha then return end
  currentAlpha = alpha
  for _, name in ipairs(VIEWERS) do
    local viewer = _G[name]
    if viewer then
      for _, item in ipairs(Items(viewer)) do ApplyAlpha(item, alpha) end
    end
  end
end

events:SetScript("OnEvent", function(_, event, unit)
  if KEY_EVENTS[event] then
    -- Action bar events come in bursts: rebuild once after they settle.
    if not keyTimer then keyTimer = C_Timer.NewTimer(0.3, KeysChanged) end
  elseif event == "PLAYER_ENTERING_WORLD" then
    keysDirty = true
    UpdateVisibility()
    RequestAll("full")
  elseif (event == "UNIT_ENTERED_VEHICLE" or event == "UNIT_EXITED_VEHICLE") and unit ~= "player" then
    return
  else
    UpdateVisibility()
  end
end)

local function UpdateEvents()
  events:UnregisterAllEvents()
  if not enabled then return end
  events:RegisterEvent("PLAYER_ENTERING_WORLD")
  if Get("keybinds") then
    for e in pairs(KEY_EVENTS) do events:RegisterEvent(e) end
  end
  if Get("fadeOutOfCombat") or Get("hideMounted") then
    for e in pairs(VISIBILITY_EVENTS) do
      if e == "UNIT_ENTERED_VEHICLE" or e == "UNIT_EXITED_VEHICLE" then
        events:RegisterUnitEvent(e, "player")
      elseif e ~= "PLAYER_TARGET_CHANGED" or Get("showWithTarget") then
        events:RegisterEvent(e)
      end
    end
  end
end

local function Refresh()
  UpdateEvents()
  UpdateWarnMode()
  keysDirty = true
  currentAlpha = nil
  UpdateVisibility()
  RequestAll("full")
end

local waiter
local function Apply(isEnabled)
  enabled = isEnabled
  if not InstallHooks() then
    if enabled and not waiter then
      waiter = CreateFrame("Frame")
      waiter:RegisterEvent("ADDON_LOADED")
      waiter:SetScript("OnEvent", function(self, _, name)
        if name ~= "Blizzard_CooldownViewer" then return end
        self:UnregisterEvent("ADDON_LOADED")
        if InstallHooks() then Refresh() end
      end)
    end
    return
  end
  Refresh()
  if not enabled then
    -- Give the icons back to Blizzard's grid (the positions of its last layout;
    -- Blizzard's layout code is not called from here, so it stays untainted).
    for item, st in pairs(state) do
      if st.point and st.blizzard and st.blizzard[1] then
        item:ClearAllPoints()
        item:SetPoint(unpack(st.blizzard))
      end
      st.point, st.anchor = nil, nil
    end
  end
end

-------------------------------------------------------------------------------
-- Settings page
-------------------------------------------------------------------------------
local page = LaifUI.CreatePage(L["CD_LABEL"])
local function ModuleOn() return enabled end
local function Requires(key) return function() return enabled and Get(key) end end
local function Setting(key, what)
  return function() return Get(key) end, function(v)
    Set(key, v)
    if enabled then
      if what == "events" then Refresh() else RequestAll("full") end
    end
  end
end

page:Text(L["CD_PAGE_NOTE"], { font = "GameFontDisableSmall", height = 30 })
page:Header(L["CD_PAGE_LAYOUT"])
local get, set = Setting("centerEssential")
page:Check(L["CD_OPT_ESSENTIAL"], L["CD_OPT_CENTER_TIP"], get, set, { enabledIf = ModuleOn })
get, set = Setting("centerUtility")
page:Check(L["CD_OPT_UTILITY"], L["CD_OPT_CENTER_TIP"], get, set, { enabledIf = ModuleOn })
get, set = Setting("centerBuffs")
page:Check(L["CD_OPT_BUFFS"], L["CD_OPT_CENTER_TIP"], get, set, { enabledIf = ModuleOn })
get, set = Setting("spacingOverride")
page:Check(L["CD_OPT_SPACING_OVERRIDE"], L["CD_OPT_SPACING_OVERRIDE_TIP"], get, set, { enabledIf = ModuleOn })
get, set = Setting("spacing")
page:Slider(L["CD_OPT_SPACING"], nil, -4, 20, 1, get, set, { format = "%d px", enabledIf = Requires("spacingOverride") })

page:Header(L["CD_PAGE_STYLE"])
get, set = Setting("square")
page:Check(L["CD_OPT_SQUARE"], L["CD_OPT_SQUARE_TIP"], get, set, { enabledIf = ModuleOn })
get, set = Setting("zoom")
page:Slider(L["CD_OPT_ZOOM"], nil, 0, 15, 1, get, set, { format = "%d %%", enabledIf = Requires("square") })
get, set = Setting("borderSize")
page:Slider(L["CD_OPT_BORDER"], nil, 0, 4, 1, get, set, { format = "%d px", enabledIf = Requires("square") })
local function SizeFormat(v) return v == 0 and L["CD_BLIZZARD"] or tostring(v) end
get, set = Setting("timerSize")
page:Slider(L["CD_OPT_TIMER_SIZE"], L["CD_OPT_SIZE_TIP"], 0, 32, 1, get, set, { format = SizeFormat, enabledIf = ModuleOn })
get, set = Setting("countSize")
page:Slider(L["CD_OPT_COUNT_SIZE"], L["CD_OPT_SIZE_TIP"], 0, 32, 1, get, set, { format = SizeFormat, enabledIf = ModuleOn })

page:Header(L["CD_PAGE_BARS"])
page:Text(L["CD_PAGE_BARS_NOTE"], { font = "GameFontDisableSmall", height = 30 })
get, set = Setting("barsCollapse")
page:Check(L["CD_OPT_BARS_COLLAPSE"], L["CD_OPT_BARS_COLLAPSE_TIP"], get, set, { enabledIf = ModuleOn })
get, set = Setting("barSpacing")
page:Slider(L["CD_OPT_BARS_SPACING"], nil, -2, 20, 1, get, set, { format = "%d px", enabledIf = Requires("barsCollapse") })
get, set = Setting("barHeight")
page:Slider(L["CD_OPT_BARS_HEIGHT"], L["CD_OPT_BARS_HEIGHT_TIP"], 0, 40, 1, get, set, { format = SizeFormat, enabledIf = ModuleOn })
get, set = Setting("barSquare")
page:Check(L["CD_OPT_BARS_SQUARE"], L["CD_OPT_BARS_SQUARE_TIP"], get, set, { enabledIf = ModuleOn })
get, set = Setting("barTexture")
page:Dropdown(L["CD_OPT_BARS_TEXTURE"], nil, function() return LaifUI.BarTextureChoices and LaifUI.BarTextureChoices() or {} end,
  get, set, { enabledIf = ModuleOn })
get, set = Setting("barBackground")
page:Dropdown(L["CD_OPT_BARS_BG"], nil, {
  { value = "blizzard", text = L["CD_BG_BLIZZARD"] }, { value = "dark", text = L["CD_BG_DARK"] }, { value = "none", text = L["CD_BG_NONE"] },
}, get, set, { enabledIf = ModuleOn })
get, set = Setting("barClassColor")
page:Check(L["CD_OPT_BARS_CLASS"], nil, get, set, { enabledIf = ModuleOn })
get, set = Setting("barHidePip")
page:Check(L["CD_OPT_BARS_PIP"], L["CD_OPT_BARS_PIP_TIP"], get, set, { enabledIf = ModuleOn })
get, set = Setting("barNameSize")
page:Slider(L["CD_OPT_BARS_NAME_SIZE"], L["CD_OPT_SIZE_TIP"], 0, 24, 1, get, set, { format = SizeFormat, enabledIf = ModuleOn })
get, set = Setting("barTimerSize")
page:Slider(L["CD_OPT_BARS_TIMER_SIZE"], L["CD_OPT_SIZE_TIP"], 0, 24, 1, get, set, { format = SizeFormat, enabledIf = ModuleOn })

page:Header(L["CD_PAGE_WARN"])
page:Text(L["CD_PAGE_WARN_NOTE"], { font = "GameFontDisableSmall", height = 30 })
get, set = Setting("warnAbilities", "events")
page:Check(L["CD_OPT_WARN_ABILITIES"], L["CD_OPT_WARN_ABILITIES_TIP"], get, set, { enabledIf = ModuleOn })
get, set = Setting("warnBuffs", "events")
page:Check(L["CD_OPT_WARN_BUFFS"], L["CD_OPT_WARN_BUFFS_TIP"], get, set, { enabledIf = ModuleOn })
get, set = Setting("warnPandemic", "events")
page:Check(L["CD_OPT_WARN_PANDEMIC"], L["CD_OPT_WARN_PANDEMIC_TIP"], get, set,
  { indent = 1, enabledIf = function() return enabled and Get("warnBuffs") end })
local function WarnOn() return enabled and (Get("warnAbilities") or Get("warnBuffs")) end
get, set = Setting("warnSeconds", "events")
page:Slider(L["CD_OPT_WARN_SECONDS"], nil, 1, 10, 1, get, set, { format = "%d s", enabledIf = WarnOn })
get, set = Setting("warnSizeAbilities", "events")
page:Slider(L["CD_OPT_WARN_SIZE_ABILITIES"], nil, 10, 48, 1, get, set,
  { format = "%d", enabledIf = function() return enabled and Get("warnAbilities") end })
get, set = Setting("warnSize", "events")
page:Slider(L["CD_OPT_WARN_SIZE"], nil, 10, 48, 1, get, set,
  { format = "%d", enabledIf = function() return enabled and Get("warnBuffs") end })

page:Header(L["CD_PAGE_KEYBINDS"])
get, set = Setting("keybinds", "events")
page:Check(L["CD_OPT_KEYBINDS"], L["CD_OPT_KEYBINDS_TIP"], get, set, { enabledIf = ModuleOn })
get, set = Setting("keybindSize")
page:Slider(L["CD_OPT_KEYBIND_SIZE"], nil, 8, 24, 1, get, set, { format = "%d", enabledIf = Requires("keybinds") })

page:Header(L["CD_PAGE_VISIBILITY"])
get, set = Setting("fadeOutOfCombat", "events")
page:Check(L["CD_OPT_FADE"], L["CD_OPT_FADE_TIP"], get, set, { enabledIf = ModuleOn })
get, set = Setting("fadeAlpha", "events")
page:Slider(L["CD_OPT_FADE_ALPHA"], nil, 0, 100, 5, get, set, { format = "%d %%", enabledIf = Requires("fadeOutOfCombat") })
get, set = Setting("showWithTarget", "events")
page:Check(L["CD_OPT_TARGET"], L["CD_OPT_TARGET_TIP"], get, set, { indent = 1, enabledIf = Requires("fadeOutOfCombat") })
get, set = Setting("hideMounted", "events")
page:Check(L["CD_OPT_MOUNTED"], L["CD_OPT_MOUNTED_TIP"], get, set, { enabledIf = ModuleOn })

LaifUI.RegisterModule({
  key      = MODULE,
  category = "combat",
  label    = L["CD_LABEL"],
  tooltip  = L["CD_TOOLTIP"],
  default  = true,
  page     = page,
  Apply    = Apply,
})
