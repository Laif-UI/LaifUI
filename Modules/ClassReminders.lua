local addonName, ns = ...
local L = ns.L

-- Class Reminders: big warnings in the middle of the screen when something your class /
-- spec needs is missing:
-- * Forms: Shadow Priest without Shadowform, Balance Druid without Moonkin Form, Feral
--   without Cat Form and Guardian without Bear Form (in combat or in an instance).
-- * Buffs you can cast yourself: Power Word: Fortitude, Arcane Intellect, Battle Shout,
--   Mark of the Wild, Blessing of the Bronze, Skyfury (out of combat).
-- * Rogue poisons (lethal / non-lethal) and Shaman weapon imbues (out of combat).
-- * Pet: Hunter (Beast Mastery / Survival), Warlock (without Grimoire of Sacrifice),
--   Unholy Death Knight.
-- Nothing shows while dead, mounted, on a taxi or in a vehicle; buffs, poisons and pets
-- not while resting (cities, inns) either. WoW 12 keeps auras secret in some situations:
-- a check that can't be answered then shows nothing (never a false warning).
-- Spell IDs checked against the WoW 12.1.5 game data.

local MODULE = "classReminders"

local DEFAULTS = {
  forms = true, buffs = true, weapon = true, pet = true,
  size = 24, offset = 220, pulse = true,
}

local FORMS = {   -- spec ID -> { shapeshift form ID(s), text key, spell }
  [258] = { ids = { [28] = true }, text = "CR_SHADOWFORM", aura = 232698 },  -- Shadow
  [102] = { ids = { [31] = true }, text = "CR_MOONKIN" },                    -- Balance
  [103] = { ids = { [1] = true },  text = "CR_CAT", combatOnly = true },      -- Feral
  [104] = { ids = { [5] = true },  text = "CR_BEAR", combatOnly = true },     -- Guardian
}
local TRAVEL_FORMS = { [3] = true, [4] = true, [27] = true, [29] = true }

-- Raid buffs: reminded when you know the spell and don't have the buff.
local BUFFS = { 21562, 1459, 6673, 1126, 364342, 462854 }

local LETHAL = { 2823, 8679, 315584, 381664 }         -- Deadly, Wound, Instant, Amplifying
local NONLETHAL = { 3408, 5761, 381637 }              -- Crippling, Numbing, Atrophic
local MAINHAND_IMBUES = { 33757, 382021 }             -- Windfury, Earthliving
local OFFHAND_WEAPON_IMBUES = { 318038 }              -- Flametongue (dual wield)
local SHIELD_IMBUES = { 457481, 462757 }              -- Tidecaller's Guard, Thunderstrike Ward

local PET_SPECS = { [253] = true, [255] = true, [252] = true, [265] = true, [266] = true, [267] = true }
local GRIMOIRE_OF_SACRIFICE = 196099

local enabled = false

local function DB()
  if type(LaifUIDB.classRemindersSettings) ~= "table" then LaifUIDB.classRemindersSettings = {} end
  return LaifUIDB.classRemindersSettings
end

local function Get(key)
  local v = LaifUIDB and DB()[key]
  if v == nil then return DEFAULTS[key] end
  return v
end

local function Secret(v) return issecretvalue and issecretvalue(v) end

-- IsPlayerSpell / GetWeaponEnchantInfo are only deprecated wrappers in WoW 12 (gone when
-- the loadDeprecationFallbacks CVar is off): the C_ APIs are used directly.
local function Knows(id)
  if C_SpellBook and C_SpellBook.IsSpellKnown then
    return C_SpellBook.IsSpellKnown(id, Enum.SpellBookSpellBank.Player)
  end
  return IsPlayerSpell and IsPlayerSpell(id)
end

-- Temporary weapon enchant (poison / imbue) on main hand and off hand.
local function WeaponEnchants()
  if C_PaperDollInfo and C_PaperDollInfo.GetTemporaryEnchantmentInfo then
    return C_PaperDollInfo.GetTemporaryEnchantmentInfo(INVSLOT_MAINHAND or 16) ~= nil,
      C_PaperDollInfo.GetTemporaryEnchantmentInfo(INVSLOT_OFFHAND or 17) ~= nil
  end
  if GetWeaponEnchantInfo then
    local hasMain, _, _, _, hasOff = GetWeaponEnchantInfo()
    return hasMain, hasOff
  end
end

local function KnowsAny(list)
  for _, id in ipairs(list) do if Knows(id) then return true end end
  return false
end

-- true = has it, false = missing, nil = can't tell right now (secret / error)
local function HasAuraNamed(spellID)
  local name = C_Spell.GetSpellName(spellID)
  if not name then return nil end
  local ok, aura = pcall(C_UnitAuras.GetAuraDataBySpellName, "player", name, "HELPFUL")
  if not ok or Secret(aura) then return nil end
  return aura ~= nil
end

local function HasAnyAura(list)
  local unknown = false
  for _, id in ipairs(list) do
    local has = HasAuraNamed(id)
    if has then return true end
    if has == nil then unknown = true end
  end
  if unknown then return nil end
  return false
end

local function Spec()
  local index = GetSpecialization and GetSpecialization()
  return index and GetSpecializationInfo(index)
end

local function InCombat() return InCombatLockdown() or UnitAffectingCombat("player") end

local function Busy()
  return UnitIsDeadOrGhost("player") or IsMounted() or UnitOnTaxi("player") or UnitInVehicle("player")
    or (UnitHasVehicleUI and UnitHasVehicleUI("player"))
end

-------------------------------------------------------------------------------
-- Checks -> list of warning texts
-------------------------------------------------------------------------------
local function Warnings()
  local out = {}
  if Busy() then return out end
  local spec = Spec()
  local combat = InCombat()
  local inInstance = IsInInstance()
  local resting = IsResting()

  -- Forms
  local form = FORMS[spec]
  if Get("forms") and form and (combat or (inInstance and not form.combatOnly)) then
    local id = GetShapeshiftFormID()
    if not (id and form.ids[id]) and not (id and TRAVEL_FORMS[id] and not combat) then
      local inForm = false
      if form.aura then
        local ok, aura = pcall(C_UnitAuras.GetPlayerAuraBySpellID, form.aura)
        if not ok or Secret(aura) then inForm = nil else inForm = aura ~= nil end
      end
      if inForm == false then out[#out + 1] = L[form.text] end
    end
  end

  if combat or resting then return out end

  -- Raid buffs you can cast
  if Get("buffs") then
    for _, id in ipairs(BUFFS) do
      if Knows(id) and HasAuraNamed(id) == false then
        out[#out + 1] = string.format(L["CR_MISSING"], C_Spell.GetSpellName(id) or "?")
      end
    end
  end

  -- Poisons / weapon imbues
  if Get("weapon") then
    if KnowsAny(LETHAL) and HasAnyAura(LETHAL) == false then out[#out + 1] = L["CR_LETHAL"] end
    if KnowsAny(NONLETHAL) and HasAnyAura(NONLETHAL) == false then out[#out + 1] = L["CR_NONLETHAL"] end
    local hasMain, hasOff = WeaponEnchants()
    if hasMain ~= nil and not Secret(hasMain) and not Secret(hasOff) then
      if KnowsAny(MAINHAND_IMBUES) and not hasMain then out[#out + 1] = L["CR_IMBUE_MAIN"] end
      local offhand = GetInventoryItemID("player", 17)
      if offhand then
        local _, _, _, _, _, classID = C_Item.GetItemInfoInstant(offhand)
        local isShield = classID == Enum.ItemClass.Armor
        local list = isShield and SHIELD_IMBUES or OFFHAND_WEAPON_IMBUES
        if KnowsAny(list) and not hasOff then out[#out + 1] = L["CR_IMBUE_OFF"] end
      end
    end
  end

  -- Pet
  if Get("pet") and PET_SPECS[spec] then
    local needsPet = true
    if spec == 252 then needsPet = Knows(46584) end   -- Unholy: Raise Dead (permanent ghoul)
    if spec >= 265 and spec <= 267 then
      local sacrificed = HasAuraNamed(GRIMOIRE_OF_SACRIFICE)
      if sacrificed ~= false then needsPet = false end
    end
    if needsPet and not (UnitExists("pet") and not UnitIsDead("pet")) then out[#out + 1] = L["CR_PET"] end
  end
  return out
end

-------------------------------------------------------------------------------
-- Display
-------------------------------------------------------------------------------
local frame = CreateFrame("Frame", "LaifUIClassReminders", UIParent)
frame:SetSize(600, 200)
frame:SetFrameStrata("HIGH")
frame:EnableMouse(false)
frame:Hide()
local lines = {}

local function Line(i)
  local fs = lines[i]
  if not fs then
    fs = frame:CreateFontString(nil, "OVERLAY")
    lines[i] = fs
  end
  fs:SetFont(STANDARD_TEXT_FONT, Get("size"), "OUTLINE")
  fs:ClearAllPoints()
  fs:SetPoint("TOP", frame, "TOP", 0, -(i - 1) * (Get("size") + 6))
  fs:SetTextColor(1, 0.25, 0.2)
  return fs
end

local pulseTime = 0
frame:SetScript("OnUpdate", function(self, elapsed)
  if not Get("pulse") then self:SetAlpha(1) return end
  pulseTime = pulseTime + elapsed
  self:SetAlpha(0.65 + 0.35 * math.abs(math.sin(pulseTime * 2.5)))
end)

local function Update()
  if not enabled then frame:Hide() return end
  local warnings = Warnings()
  for i, text in ipairs(warnings) do
    local fs = Line(i)
    fs:SetText(text)
    fs:Show()
  end
  for i = #warnings + 1, #lines do lines[i]:Hide() end
  frame:ClearAllPoints()
  frame:SetPoint("TOP", UIParent, "CENTER", 0, Get("offset"))
  frame:SetShown(#warnings > 0)
end

-- Checked on the relevant events, at most every 0.2 s, plus a slow ticker as a fallback.
local queued = false
local function Queue()
  if queued then return end
  queued = true
  C_Timer.After(0.2, function()
    queued = false
    Update()
  end)
end

local events = CreateFrame("Frame")
events:SetScript("OnEvent", function(_, event, unit)
  if event == "UNIT_AURA" and unit ~= "player" then return end
  Queue()
end)
local ticker

local EVENTS = {
  "PLAYER_ENTERING_WORLD", "UPDATE_SHAPESHIFT_FORM", "PLAYER_REGEN_DISABLED", "PLAYER_REGEN_ENABLED",
  "PLAYER_SPECIALIZATION_CHANGED", "UNIT_PET", "PLAYER_MOUNT_DISPLAY_CHANGED", "PLAYER_UPDATE_RESTING",
  "ZONE_CHANGED_NEW_AREA", "UNIT_INVENTORY_CHANGED", "PLAYER_EQUIPMENT_CHANGED", "TRAIT_CONFIG_UPDATED",
}

local function Apply(isEnabled)
  enabled = isEnabled
  events:UnregisterAllEvents()
  if ticker then ticker:Cancel() ticker = nil end
  if enabled then
    for _, e in ipairs(EVENTS) do events:RegisterEvent(e) end
    events:RegisterUnitEvent("UNIT_AURA", "player")
    ticker = C_Timer.NewTicker(2, Update)
    if IsLoggedIn() then Update() end
  else
    frame:Hide()
  end
end

-------------------------------------------------------------------------------
-- Settings page
-------------------------------------------------------------------------------
local page = LaifUI.CreatePage(L["CR_LABEL"])
local function ModuleOn() return enabled end
local function Setting(key)
  return function() return Get(key) end, function(v)
    DB()[key] = v
    if enabled then Update() end
  end
end

page:Text(L["CR_PAGE_NOTE"], { font = "GameFontDisableSmall", height = 30 })
page:Header(L["CR_PAGE_CHECKS"])
local get, set = Setting("forms")
page:Check(L["CR_OPT_FORMS"], L["CR_OPT_FORMS_TIP"], get, set, { enabledIf = ModuleOn })
get, set = Setting("buffs")
page:Check(L["CR_OPT_BUFFS"], L["CR_OPT_BUFFS_TIP"], get, set, { enabledIf = ModuleOn })
get, set = Setting("weapon")
page:Check(L["CR_OPT_WEAPON"], L["CR_OPT_WEAPON_TIP"], get, set, { enabledIf = ModuleOn })
get, set = Setting("pet")
page:Check(L["CR_OPT_PET"], L["CR_OPT_PET_TIP"], get, set, { enabledIf = ModuleOn })
page:Header(L["CR_PAGE_LOOK"])
get, set = Setting("size")
page:Slider(L["CR_OPT_SIZE"], nil, 12, 48, 1, get, set, { enabledIf = ModuleOn })
get, set = Setting("offset")
page:Slider(L["CR_OPT_OFFSET"], L["CR_OPT_OFFSET_TIP"], -400, 400, 10, get, set, { format = "%d px", enabledIf = ModuleOn })
get, set = Setting("pulse")
page:Check(L["CR_OPT_PULSE"], nil, get, set, { enabledIf = ModuleOn })

LaifUI.RegisterModule({
  key      = MODULE,
  category = "combat",
  label    = L["CR_LABEL"],
  tooltip  = L["CR_TOOLTIP"],
  default  = true,
  page     = page,
  Apply    = Apply,
})
