local addonName, ns = ...
local L = ns.L

-- Character Panel
-- Adds item level, enchant, gems/sockets, durability and a "wrong stat" marker to the
-- character and inspect frames, plus the average item level on the inspect frame.

local MODULE = "characterPanel"
local enabled = false

local function Opt(key) return LaifUI.GetOption(MODULE, key) end

local GetDetailedItemLevelInfo = C_Item.GetDetailedItemLevelInfo
local GetItemInfoInstant = C_Item.GetItemInfoInstant
local GEM_SOCKET_LINE = Enum.TooltipDataLineType and Enum.TooltipDataLineType.GemSocket or 3
local PLAIN_LINE = Enum.TooltipDataLineType and Enum.TooltipDataLineType.None or 0
local NUM_SOCKETS = 4

local SPEC_PRIMARY_STAT = { -- 1 = Strength, 2 = Agility, 4 = Intellect
  [250] = 1, [251] = 1, [252] = 1,                 -- Death Knight
  [577] = 2, [581] = 2, [1480] = 4,                -- Demon Hunter
  [102] = 4, [103] = 2, [104] = 2, [105] = 4,      -- Druid
  [1467] = 4, [1468] = 4, [1473] = 4,              -- Evoker
  [253] = 2, [254] = 2, [255] = 2,                 -- Hunter
  [62] = 4, [63] = 4, [64] = 4,                    -- Mage
  [268] = 2, [269] = 2, [270] = 4,                 -- Monk
  [65] = 4, [66] = 1, [70] = 1,                    -- Paladin
  [256] = 4, [257] = 4, [258] = 4,                 -- Priest
  [259] = 2, [260] = 2, [261] = 2,                 -- Rogue
  [262] = 4, [263] = 2, [264] = 4,                 -- Shaman
  [265] = 4, [266] = 4, [267] = 4,                 -- Warlock
  [71] = 1, [72] = 1, [73] = 1,                    -- Warrior
}

local STAT_SLOTS = { -- slots whose primary stat must match the spec
  [INVSLOT_HEAD] = true, [INVSLOT_SHOULDER] = true, [INVSLOT_CHEST] = true, [INVSLOT_BACK] = true,
  [INVSLOT_WRIST] = true, [INVSLOT_HAND] = true, [INVSLOT_WAIST] = true, [INVSLOT_LEGS] = true,
  [INVSLOT_FEET] = true, [INVSLOT_MAINHAND] = true, [INVSLOT_OFFHAND] = true,
}

local CLASS_ARMOR = {
  WARRIOR = Enum.ItemArmorSubclass.Plate, PALADIN = Enum.ItemArmorSubclass.Plate,
  DEATHKNIGHT = Enum.ItemArmorSubclass.Plate,
  HUNTER = Enum.ItemArmorSubclass.Mail, SHAMAN = Enum.ItemArmorSubclass.Mail,
  EVOKER = Enum.ItemArmorSubclass.Mail,
  ROGUE = Enum.ItemArmorSubclass.Leather, DRUID = Enum.ItemArmorSubclass.Leather,
  MONK = Enum.ItemArmorSubclass.Leather, DEMONHUNTER = Enum.ItemArmorSubclass.Leather,
  MAGE = Enum.ItemArmorSubclass.Cloth, PRIEST = Enum.ItemArmorSubclass.Cloth,
  WARLOCK = Enum.ItemArmorSubclass.Cloth,
}
local NO_ARMOR_CHECK = {
  [Enum.ItemArmorSubclass.Shield] = true, [Enum.ItemArmorSubclass.Relic] = true,
  [Enum.ItemArmorSubclass.Cosmetic] = true, [Enum.ItemArmorSubclass.Generic] = true,
}

-- By expansion (GetExpansionForLevel): sockets that should be filled, slots worth enchanting.
local REQUIRED_SOCKETS = {
  [11] = { [INVSLOT_NECK] = 1, [INVSLOT_FINGER1] = 1, [INVSLOT_FINGER2] = 1 },
  [10] = { [INVSLOT_NECK] = 2, [INVSLOT_FINGER1] = 2, [INVSLOT_FINGER2] = 2 },
  [9]  = { [INVSLOT_NECK] = 3 },
}
local ENCHANT_SLOTS = {
  [11] = { [INVSLOT_MAINHAND] = true, [INVSLOT_HEAD] = true, [INVSLOT_SHOULDER] = true,
           [INVSLOT_CHEST] = true, [INVSLOT_LEGS] = true, [INVSLOT_FEET] = true,
           [INVSLOT_FINGER1] = true, [INVSLOT_FINGER2] = true },
  [10] = { [INVSLOT_BACK] = true, [INVSLOT_CHEST] = true, [INVSLOT_WRIST] = true,
           [INVSLOT_LEGS] = true, [INVSLOT_FEET] = true, [INVSLOT_MAINHAND] = true,
           [INVSLOT_FINGER1] = true, [INVSLOT_FINGER2] = true },
  [9]  = { [INVSLOT_HEAD] = true, [INVSLOT_BACK] = true, [INVSLOT_CHEST] = true,
           [INVSLOT_WRIST] = true, [INVSLOT_WAIST] = true, [INVSLOT_LEGS] = true,
           [INVSLOT_FEET] = true, [INVSLOT_MAINHAND] = true, [INVSLOT_FINGER1] = true,
           [INVSLOT_FINGER2] = true },
}

local LAYOUT = {
  [INVSLOT_HEAD] = "left", [INVSLOT_NECK] = "left", [INVSLOT_SHOULDER] = "left",
  [INVSLOT_BACK] = "left", [INVSLOT_CHEST] = "left", [INVSLOT_WRIST] = "left",
  [INVSLOT_HAND] = "right", [INVSLOT_WAIST] = "right", [INVSLOT_LEGS] = "right",
  [INVSLOT_FEET] = "right", [INVSLOT_FINGER1] = "right", [INVSLOT_FINGER2] = "right",
  [INVSLOT_TRINKET1] = "right", [INVSLOT_TRINKET2] = "right",
  [INVSLOT_MAINHAND] = "center", [INVSLOT_OFFHAND] = "center",
}

local CHARACTER_SLOTS = {
  "CharacterHeadSlot", "CharacterNeckSlot", "CharacterShoulderSlot", "CharacterBackSlot",
  "CharacterChestSlot", "CharacterWristSlot", "CharacterHandsSlot", "CharacterWaistSlot",
  "CharacterLegsSlot", "CharacterFeetSlot", "CharacterFinger0Slot", "CharacterFinger1Slot",
  "CharacterTrinket0Slot", "CharacterTrinket1Slot", "CharacterMainHandSlot",
  "CharacterSecondaryHandSlot",
}

-------------------------------------------------------------------------------
-- Enchant names: shortened with plain text replacements in a fixed order
-------------------------------------------------------------------------------
local ENCHANT_NAMES = { -- full name (or part) -> short text; longest entries are applied first
  { "Empowered Blessing of Speed", "Speed+Vigor" }, { "Empowered Rune of Avoidance", "Avoid+MS" },
  { "Empowered Hex of Leeching", "Leech" }, { "Chant of Burrowing Rapidity", "Speed & HScd" },
  { "Chant of Armored Avoidance", "Avoid" }, { "Chant of Leeching Fangs", "Leech & Recup" },
  { "Chant of Armored Leech", "Leech" }, { "Chant of Armored Speed", "Speed" },
  { "Chant of Winged Grace", "Avoid & FallDmg" }, { "Blessing of Speed", "Speed" },
  { "Rune of Avoidance", "Avoid" }, { "Hex of Leeching", "Leech" },
  { "Minor Speed Increase", "Speed" }, { "Homebound Speed", "Speed & HS Red." },
  { "Plainsrunner's Breeze", "Speed" }, { "Graceful Avoidance", "Avoid" },
  { "Regenerative Leech", "Leech" }, { "Watcher's Loam", "Stam" },
  { "Rider's Reassurance", "Mount Speed" }, { "Accelerated Agility", "Speed & Agi" },
  { "Reserve of Intellect", "Mana & Int" }, { "Sustained Strength", "Stam & Str" },
  { "Waking Stats", "Primary Stat" }, { "Cavalry's March", "Mount Speed" },
  { "Scout's March", "Speed" }, { "Defender's March", "Stam" },
  { "Stormrider's Agility", "Agi & Speed" }, { "Council's Intellect", "Int & Mana" },
  { "Crystalline Radiance", "Primary Stat" }, { "Oathsworn's Strength", "Str & Stam" },
  { "Cursed Haste", "Haste & |cffcc0000-Vers|r" }, { "Cursed Critical Strike", "Crit & |cffcc0000-Haste|r" },
  { "Cursed Mastery", "Mast & |cffcc0000-Crit|r" }, { "Cursed Versatility", "Vers & |cffcc0000-Mast|r" },
  { "Shadowed Belt Clasp", "Stam" }, { "Incandescent Essence", "Essence" },
  { "Acuity of the Ren'dorei", "Proc Prim" }, { "Arcane Mastery", "Proc Mast" },
  { "Berserker's Rage", "Proc Haste" }, { "Flames of the Sin'dorei", "Dot->AoE" },
  { "Jan'alai's Precision", "Proc Crit" }, { "Strength of Halazzi", "Bleed" },
  { "Worldsoul Aegis", "Shield->AoE" }, { "Worldsoul Tenacity", "Proc Vers" },
  { "Akil'zon's Swiftness", "Speed" }, { "Flight of the Eagle", "Speed" },
  { "Amirdrassil's Grace", "Avoid" }, { "Nature's Grace", "Avoid" },
  { "Thalassian Recovery", "Leech" }, { "Mark of Nalorakk", "Str & Stam" },
  { "Mark of the Magister", "Int & Mana" }, { "Mark of the Rootwarden", "Agi & Speed" },
  { "Mark of the Worldsoul", "Primary Stat" }, { "Arcanoweave Spellthread", "Int & Mana" },
  { "Blood Knight's Armor Kit", "Agi/Str & Armor" }, { "Forest Hunter's Armor Kit", "Agi/Str & Stam" },
  { "Thalassian Scout Armor Kit", "Agi/Str" }, { "Bright Linen Spellthread", "Int" },
  { "Shaladrassil's Roots", "Leech & Stam" }, { "Silvermoon's Mending", "Leech" },
  { "Farstrider's Hunt", "Speed & Stam" }, { "Lynx's Dexterity", "Avoid & Stam" },
  { "Eyes of the Eagle", "Crit+" }, { "Nature's Fury", "Crit" }, { "Nature's Wrath", "Crit" },
  { "Silvermoon's Alacrity", "Haste+" }, { "Thalassian Haste", "Haste" },
  { "Zul'jin's Mastery", "Mast" }, { "Amani Mastery", "Mast" },
  { "Silvermoon's Tenacity", "Vers" }, { "Thalassian Versatility", "Vers" },
}
table.sort(ENCHANT_NAMES, function(a, b) return #a[1] > #b[1] end)

local ENCHANT_PREFIXES = { "Enchant ", "Weapon - ", "Shoulders - ", "Chest - ", "Ring - ", "Boots - ", "Helm - ", "+" }
local STAT_NAMES = {
  { "Critical Strike", "Crit" }, { "Versatility", "Vers" }, { "Intellect", "Int" },
  { "Avoidance", "Avoid" }, { "Strength", "Str" }, { "Agility", "Agi" },
  { "Stamina", "Stam" }, { "Mastery", "Mast" },
}
-- German client: the enchant names above stay long (only stats and prefixes are shortened).
if GetLocale() == "deDE" then
  for _, p in ipairs({ "Verzauberung ", "Waffe - ", "Schultern - ", "Brust - ", "Stiefel - ", "Kopf - ", "Helm - " }) do
    table.insert(ENCHANT_PREFIXES, #ENCHANT_PREFIXES, p)
  end
  for _, r in ipairs({ { "Kritische Trefferwertung", "Krit" }, { "Kritischer Trefferwert", "Krit" },
    { "Vielseitigkeit", "Viels" }, { "Intelligenz", "Int" }, { "Intellekt", "Int" }, { "Vermeidung", "Verm" },
    { "Stärke", "Stä" }, { "Beweglichkeit", "Bew" }, { "Ausdauer", "Ausd" }, { "Meisterschaft", "Meist" },
    { "Tempo", "Tempo" } }) do
    STAT_NAMES[#STAT_NAMES + 1] = r
  end
end

local function PlainReplace(text, find, repl)
  local s, e = text:find(find, 1, true)
  while s do
    text = text:sub(1, s - 1) .. repl .. text:sub(e + 1)
    s, e = text:find(find, s + #repl, true)
  end
  return text
end

local shortCache = {}
local function ShortEnchant(text)
  local short = shortCache[text]
  if short then return short end
  -- Prefixes ("Enchant Helm - ", "+") first, so short names like "Avoid+MS" keep their "+".
  short = text
  for _, p in ipairs(ENCHANT_PREFIXES) do short = PlainReplace(short, p, "") end
  for _, r in ipairs(ENCHANT_NAMES) do short = PlainReplace(short, r[1], r[2]) end
  for _, r in ipairs(STAT_NAMES) do short = PlainReplace(short, r[1], r[2]) end
  shortCache[text] = short
  return short
end

-------------------------------------------------------------------------------
-- Item scan: one tooltip pass per item link (cached)
-------------------------------------------------------------------------------
local ENCHANT_PATTERN = ENCHANTED_TOOLTIP_LINE:gsub("%%s", "(.*)")
local STAT_IDS = { [ITEM_MOD_STRENGTH_SHORT] = 1, [ITEM_MOD_AGILITY_SHORT] = 2, [ITEM_MOD_INTELLECT_SHORT] = 4 }

local scanCache, scanCacheSize = {}, 0

local function ScanItem(unit, slot, link)
  local data = scanCache[link]
  if data then return data end
  local tip = C_TooltipInfo.GetInventoryItem(unit, slot)
  if not tip then return nil end
  data = { sockets = {}, stats = {} }
  for _, line in ipairs(tip.lines) do
    local text = line.leftText
    if line.type == GEM_SOCKET_LINE then
      data.sockets[#data.sockets + 1] = line.gemIcon
        or ("Interface\\ItemSocketingFrame\\UI-EmptySocket-" .. (line.socketType or "Prismatic"))
    elseif text then
      local track = not data.track and LaifUI.UpgradeTrackLetter(text)
      if track then data.track = track end
      if not data.pvp and LaifUI.PvPItemLevel(text) then data.pvp = true end
      local enchant = not track and not data.enchant and text:match(ENCHANT_PATTERN)
      if enchant then
        local _, colored = enchant:match("|cn(.-):(.*)|r")
        local plain, atlas = enchant:match("(.*)%s*|A:(.-):20:20|a")
        data.enchant = ShortEnchant(strtrim(colored or plain or enchant))
        data.enchantAtlas = atlas
      elseif line.type == PLAIN_LINE then
        local value, stat = text:match("^%+([%d,%.]+) (.+)$")
        local id = stat and STAT_IDS[stat]
        if id then data.stats[id] = true end
      end
    end
  end
  local _, _, _, _, _, classID, subclassID = GetItemInfoInstant(link)
  data.armorClass = classID == Enum.ItemClass.Armor and subclassID or nil

  if scanCacheSize > 200 then wipe(scanCache); scanCacheSize = 0 end
  scanCache[link] = data
  scanCacheSize = scanCacheSize + 1
  return data
end

-------------------------------------------------------------------------------
-- Slot displays
-------------------------------------------------------------------------------
local displays = {}  -- [slot button] = display frame

local function CreateDisplay(button)
  local d = CreateFrame("Frame", nil, button:GetParent())
  d:SetWidth(100)
  d.ilvl = d:CreateFontString(nil, "OVERLAY", "GameFontHighlightOutline")
  d.enchant = d:CreateFontString(nil, "OVERLAY", "GameFontHighlightOutline")
  d.enchant:SetTextColor(0, 1, 0)
  d.invalid = button:CreateTexture(nil, "OVERLAY")
  d.invalid:SetPoint("CENTER")
  d.invalid:SetAtlas("common-icon-redx")
  d.invalid:SetSize(button:GetWidth() * 0.8, button:GetHeight() * 0.8)
  d.invalid:Hide()
  -- Upgrade track letter on the item icon, bottom left (as in the bags).
  d.track = button:CreateFontString(nil, "OVERLAY", nil, 7)
  d.track:SetFont(STANDARD_TEXT_FONT, 10, "OUTLINE")
  d.track:SetPoint("BOTTOMLEFT", button, "BOTTOMLEFT", 2, 2)
  -- PvP gear: "PvP" at the bottom left, the track letter moves up a line.
  d.pvp = button:CreateFontString(nil, "OVERLAY", nil, 7)
  d.pvp:SetFont(STANDARD_TEXT_FONT, 10, "OUTLINE")
  d.pvp:SetPoint("BOTTOMLEFT", button, "BOTTOMLEFT", 2, 2)
  d.pvp:SetText(LaifUI.PVP_MARK)
  d.pvp:Hide()

  d.durability = CreateFrame("StatusBar", nil, d)
  d.durability:SetMinMaxValues(0, 1)
  d.durability:SetStatusBarTexture("Interface\\TARGETINGFRAME\\UI-StatusBar")
  d.durability:Hide()

  d.sockets = {}
  for i = 1, NUM_SOCKETS do
    d.sockets[i] = d:CreateTexture(nil, "OVERLAY")
    d.sockets[i]:SetSize(14, 14)
    d.sockets[i]:Hide()
  end

  local layout = LAYOUT[button:GetID()]
  local function ChainSockets(from, point, rel, x)
    d.sockets[1]:SetPoint(point, from, rel, x, 1)
    for i = 2, NUM_SOCKETS do d.sockets[i]:SetPoint(point, d.sockets[i - 1], rel, x > 0 and 2 or -2, 0) end
  end
  if layout == "left" then
    d:SetPoint("TOPLEFT", button, "TOPRIGHT")
    d:SetPoint("BOTTOMLEFT", button, "BOTTOMRIGHT")
    d.ilvl:SetPoint("BOTTOMLEFT", d, "BOTTOMLEFT", 10, 2)
    d.enchant:SetPoint("TOPLEFT", d, "TOPLEFT", 10, -7)
    d.durability:SetOrientation("VERTICAL")
    d.durability:SetWidth(2)
    d.durability:SetPoint("TOPLEFT", button, "TOPLEFT", -6, 0)
    d.durability:SetPoint("BOTTOMLEFT", button, "BOTTOMLEFT", -6, 0)
    ChainSockets(d.ilvl, "LEFT", "RIGHT", 3)
  elseif layout == "right" then
    d:SetPoint("TOPRIGHT", button, "TOPLEFT")
    d:SetPoint("BOTTOMRIGHT", button, "BOTTOMLEFT")
    d.ilvl:SetPoint("BOTTOMRIGHT", d, "BOTTOMRIGHT", -10, 2)
    d.enchant:SetPoint("TOPRIGHT", d, "TOPRIGHT", -10, -7)
    d.durability:SetOrientation("VERTICAL")
    d.durability:SetWidth(2)
    d.durability:SetPoint("TOPRIGHT", button, "TOPRIGHT", 4, 0)
    d.durability:SetPoint("BOTTOMRIGHT", button, "BOTTOMRIGHT", 4, 0)
    ChainSockets(d.ilvl, "RIGHT", "LEFT", -3)
  else -- weapons
    d:SetPoint("BOTTOMLEFT", button, "BOTTOMLEFT", -100, 0)
    d:SetPoint("TOPRIGHT", button, "TOPRIGHT", 0, -100)
    d.ilvl:SetPoint("BOTTOM", button, "TOP", 0, 7)
    d.durability:SetOrientation("HORIZONTAL")
    d.durability:SetHeight(2)
    d.durability:SetPoint("BOTTOMLEFT", button, "BOTTOMLEFT", 0, -2)
    d.durability:SetPoint("BOTTOMRIGHT", button, "BOTTOMRIGHT", 0, -2)
    if button:GetID() == INVSLOT_MAINHAND then
      d.enchant:SetPoint("BOTTOMRIGHT", button, "BOTTOMLEFT", -5, 0)
      ChainSockets(d.ilvl, "RIGHT", "LEFT", -3)
    else
      d.enchant:SetPoint("BOTTOMLEFT", button, "BOTTOMRIGHT", 5, 0)
      ChainSockets(d.ilvl, "LEFT", "RIGHT", 3)
    end
  end
  displays[button] = d
  return d
end

local function ClearDisplay(button, d)
  d.ilvl:SetText("")
  d.enchant:SetText("")
  d.track:SetText("")
  d.pvp:Hide()
  for i = 1, NUM_SOCKETS do d.sockets[i]:Hide() end
  d.invalid:Hide()
  d.durability:Hide()
  if button.icon then button.icon:SetDesaturated(false) end
end

local function UpdateDurability(button, d, unit)
  if not Opt("durability") or not UnitIsUnit(unit, "player") then
    d.durability:Hide()
    return
  end
  local cur, max = GetInventoryItemDurability(button:GetID())
  local pct = cur and max and max > 0 and cur / max
  if pct and pct < 1 then
    d.durability:SetValue(pct)
    -- red -> yellow -> green
    if pct < 0.5 then d.durability:SetStatusBarColor(1, pct * 2, 0)
    else d.durability:SetStatusBarColor(2 - pct * 2, 1, 0) end
    d.durability:Show()
  else
    d.durability:Hide()
  end
end

local function PrimaryStatFor(unit)
  local specID
  if UnitIsUnit(unit, "player") then
    local index = GetSpecialization()
    specID = index and GetSpecializationInfo(index)
  else
    specID = GetInspectSpecialization(unit)
  end
  return specID and SPEC_PRIMARY_STAT[specID]
end

local function UpdateSlot(button, unit)
  local d = displays[button]
  if not d then return end
  local slot = button:GetID()
  local link = GetInventoryItemLink(unit, slot)
  if not enabled or not link then
    ClearDisplay(button, d)
    if enabled then UpdateDurability(button, d, unit) end
    return
  end
  local data = ScanItem(unit, slot, link)
  if not data then return end

  -- Item level in quality color
  if Opt("itemLevel") then
    local ilvl = GetDetailedItemLevelInfo(link)
    local quality = GetInventoryItemQuality(unit, slot)
    local color = quality and ITEM_QUALITY_COLORS[quality]
    d.ilvl:SetText(ilvl and (color and color.hex or "") .. ilvl .. (color and "|r" or "") or "")
  else
    d.ilvl:SetText("")
  end
  d.track:SetText(Opt("upgradeTrack") and (data.track or LaifUI.CraftedQualityMarkup(link, 16)) or "")
  d.track:SetTextColor(LaifUI.UpgradeTrackColor(data.track))
  local pvp = Opt("upgradeTrack") and data.pvp and true or false
  d.pvp:SetShown(pvp)
  d.track:SetPoint("BOTTOMLEFT", button, "BOTTOMLEFT", 2, pvp and 13 or 2)

  local level = UnitLevel(unit)
  local expansion = GetExpansionForLevel(level)
  local atMaxLevel = level >= GameRulesUtil.GetEffectiveMaxLevelForPlayer()

  -- Enchant, or a warning where an enchant is expected
  if Opt("enchants") then
    if data.enchant then
      local text = data.enchant
      if #text > 18 and not text:find("|c", 1, true) then
        -- Cut at 18 bytes, but never inside a UTF-8 character (German umlauts).
        local cut = 18
        while cut > 1 and text:byte(cut + 1) and text:byte(cut + 1) >= 128 and text:byte(cut + 1) < 192 do cut = cut - 1 end
        text = text:sub(1, cut)
      end
      local quality = data.enchantAtlas and ("|A:" .. data.enchantAtlas .. ":12:12|a") or ""
      d.enchant:SetText(slot == INVSLOT_OFFHAND and (quality .. text) or (text .. quality))
    else
      local slots = expansion and ENCHANT_SLOTS[expansion] or {}
      local canEnchant = slots[slot]
      if slot == INVSLOT_OFFHAND then
        local equipLoc = select(4, GetItemInfoInstant(link))
        canEnchant = equipLoc ~= "INVTYPE_HOLDABLE" and equipLoc ~= "INVTYPE_SHIELD"
      end
      d.enchant:SetText(canEnchant and atMaxLevel and ("|cffff0000" .. L["CP_NO_ENCHANT"] .. "|r") or "")
    end
  else
    d.enchant:SetText("")
  end

  -- Gems and empty sockets; missing required sockets in red
  local required = Opt("sockets") and expansion and REQUIRED_SOCKETS[expansion]
  for i = 1, NUM_SOCKETS do
    local tex = d.sockets[i]
    if Opt("sockets") and data.sockets[i] then
      tex:SetTexture(data.sockets[i])
      tex:SetVertexColor(1, 1, 1)
      tex:Show()
    elseif required and required[slot] and i <= required[slot] then
      tex:SetTexture("Interface\\ItemSocketingFrame\\UI-EmptySocket-Red")
      tex:SetVertexColor(1, 0, 0)
      tex:Show()
    else
      tex:Hide()
    end
  end

  -- Wrong primary stat or armor type
  local wrong = false
  if Opt("wrongStat") and STAT_SLOTS[slot] then
    local skip = not UnitIsUnit(unit, "player")
      and C_Map.GetBestMapForUnit("player") ~= C_Map.GetBestMapForUnit(unit) -- inspect data unreliable far away
    local primary = not skip and PrimaryStatFor(unit)
    if primary then
      wrong = not data.stats[primary]
      local armor = data.armorClass
      if not wrong and armor and slot ~= INVSLOT_BACK and not NO_ARMOR_CHECK[armor] then
        wrong = armor ~= CLASS_ARMOR[UnitClassBase(unit)]
      end
    end
  end
  d.invalid:SetShown(wrong)
  if button.icon then button.icon:SetDesaturated(wrong) end

  UpdateDurability(button, d, unit)
end

-- Items not in the cache yet: updated when their data arrives (per slot button, so two
-- identical rings both update).
local waiting = {}  -- [button] = { itemID = id, unit = unit }
local events = CreateFrame("Frame")

local function Update(button, unit)
  if not LAYOUT[button:GetID()] then return end
  local d = displays[button] or CreateDisplay(button)
  local link = enabled and GetInventoryItemLink(unit, button:GetID())
  local itemID = link and GetItemInfoInstant(link)
  if itemID and not C_Item.IsItemDataCachedByID(itemID) then
    waiting[button] = { itemID = itemID, unit = unit }
    events:RegisterEvent("ITEM_DATA_LOAD_RESULT")
    C_Item.RequestLoadItemDataByID(itemID)
    return
  end
  waiting[button] = nil
  UpdateSlot(button, unit)
end

local function UpdateAllCharacterSlots()
  for _, name in ipairs(CHARACTER_SLOTS) do
    local button = _G[name]
    if button then Update(button, "player") end
  end
end

local updateScheduled = false
local function ScheduleCharacterUpdate()
  if updateScheduled or not (CharacterFrame and CharacterFrame:IsShown()) then return end
  updateScheduled = true
  C_Timer.After(0, function()
    updateScheduled = false
    UpdateAllCharacterSlots()
  end)
end

-------------------------------------------------------------------------------
-- Inspect frame
-------------------------------------------------------------------------------
local ILVL_TIERS = { -- average item level -> color
  { 287, "ff8000" }, { 270, "a335ee" }, { 253, "0070dd" }, { 236, "1eff00" }, { 0, "fafafa" },
}

local inspectLevel   -- our font string on the inspect frame
local function UpdateInspectItemLevel()
  local frame = InspectPaperDollItemsFrame
  if not (frame and InspectFrame and InspectFrame.unit) then return end
  if not inspectLevel then
    inspectLevel = frame:CreateFontString(nil, "OVERLAY", "GameFontHighlightOutline22")
    inspectLevel:SetPoint("TOPRIGHT", frame, "TOPRIGHT", 0, -20)
    inspectLevel:SetPoint("BOTTOMLEFT", frame, "TOPRIGHT", -80, -67)
  end
  if not (enabled and Opt("inspect")) then
    inspectLevel:SetText("")
    return
  end
  local ilvl = C_PaperDollInfo.GetInspectItemLevel(InspectFrame.unit) or 0
  local color = "fafafa"
  for _, tier in ipairs(ILVL_TIERS) do
    if ilvl >= tier[1] then color = tier[2] break end
  end
  inspectLevel:SetFormattedText("|cff%s%d|r", color, ilvl)
end

local inspectLevelScheduled = false
local function ScheduleInspectItemLevel()
  if inspectLevelScheduled then return end
  inspectLevelScheduled = true
  C_Timer.After(0, function()
    inspectLevelScheduled = false
    UpdateInspectItemLevel()
  end)
end

local inspectHooked = false
local function HookInspect()
  if inspectHooked or not InspectPaperDollItemSlotButton_Update then return end
  inspectHooked = true
  hooksecurefunc("InspectPaperDollItemSlotButton_Update", function(button)
    if enabled and Opt("inspect") and InspectFrame and InspectFrame.unit then
      Update(button, InspectFrame.unit)
    elseif displays[button] then
      ClearDisplay(button, displays[button])
    end
    -- InspectPaperDollFrame_SetLevel no longer exists in 12.x: refresh the
    -- item level once after the inspect slots refresh instead.
    ScheduleInspectItemLevel()
  end)
end

-------------------------------------------------------------------------------
-- Events / setup
-------------------------------------------------------------------------------
events:SetScript("OnEvent", function(self, event, arg1)
  if event == "ITEM_DATA_LOAD_RESULT" then
    local any = false
    for button, w in pairs(waiting) do
      if w.itemID == arg1 then
        waiting[button] = nil
        UpdateSlot(button, w.unit)
      else
        any = true
      end
    end
    if not any then self:UnregisterEvent("ITEM_DATA_LOAD_RESULT") end
  elseif event == "UPDATE_INVENTORY_DURABILITY" then
    -- Only the character window's slots: inspect slots must not show our durability.
    if CharacterFrame and CharacterFrame:IsShown() then
      for _, name in ipairs(CHARACTER_SLOTS) do
        local button = _G[name]
        local d = button and displays[button]
        if d then UpdateDurability(button, d, "player") end
      end
    end
  elseif event == "UNIT_INVENTORY_CHANGED" or event == "SOCKET_INFO_UPDATE" then
    ScheduleCharacterUpdate()
  elseif event == "ADDON_LOADED" and arg1 == "Blizzard_InspectUI" then
    self:UnregisterEvent("ADDON_LOADED")
    HookInspect()
  end
end)

local characterHooked = false
local function Apply(isEnabled)
  enabled = isEnabled
  if not characterHooked then
    characterHooked = true
    hooksecurefunc("PaperDollItemSlotButton_Update", function(button)
      if enabled then Update(button, "player") end
    end)
    if C_AddOns.IsAddOnLoaded("Blizzard_InspectUI") then HookInspect() else events:RegisterEvent("ADDON_LOADED") end
  end
  if enabled then
    events:RegisterUnitEvent("UNIT_INVENTORY_CHANGED", "player")
    events:RegisterEvent("SOCKET_INFO_UPDATE")
    events:RegisterEvent("UPDATE_INVENTORY_DURABILITY")
    ScheduleCharacterUpdate()
  else
    events:UnregisterEvent("UNIT_INVENTORY_CHANGED")
    events:UnregisterEvent("SOCKET_INFO_UPDATE")
    events:UnregisterEvent("UPDATE_INVENTORY_DURABILITY")
    wipe(waiting)
    for button, d in pairs(displays) do ClearDisplay(button, d) end
    UpdateInspectItemLevel()
  end
end

LaifUI.RegisterModule({
  key       = MODULE,
  category  = "character",
  label     = L["CP_LABEL"],
  tooltip   = L["CP_TOOLTIP"],
  default   = true,
  options   = {
    { key = "itemLevel",  label = L["CP_OPT_ILVL"],      tooltip = L["CP_OPT_ILVL_TIP"],      default = true },
    { key = "upgradeTrack", label = L["CP_OPT_TRACK"],   tooltip = L["CP_OPT_TRACK_TIP"],     default = true },
    { key = "enchants",   label = L["CP_OPT_ENCHANTS"],  tooltip = L["CP_OPT_ENCHANTS_TIP"],  default = true },
    { key = "sockets",    label = L["CP_OPT_SOCKETS"],   tooltip = L["CP_OPT_SOCKETS_TIP"],   default = true },
    { key = "durability", label = L["CP_OPT_DURABILITY"], tooltip = L["CP_OPT_DURABILITY_TIP"], default = true },
    { key = "wrongStat",  label = L["CP_OPT_WRONGSTAT"], tooltip = L["CP_OPT_WRONGSTAT_TIP"], default = true },
    { key = "inspect",    label = L["CP_OPT_INSPECT"],   tooltip = L["CP_OPT_INSPECT_TIP"],   default = true },
  },
  OnOptionChanged = function()
    ScheduleCharacterUpdate()
    UpdateInspectItemLevel()
  end,
  Apply     = Apply,
})
