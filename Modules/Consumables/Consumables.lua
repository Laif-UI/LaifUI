local addonName, ns = ...
local L = ns.L
local D = ns.ConsumableData
local S = ns.ConsumableSpells

-- Auto Consumables (Retail)
-- Keeps general macros up to date with the best heal, potion, food, drink and bandage in
-- the bags: AutoHeal, AutoMana, AutoFood, AutoDrink, AutoBandage, AutoManaGem.
-- The macros are only edited out of combat and only when their text actually changes.

local MODULE = "consumables"
local C = {}
ns.Consumables = C

-- Names that players rarely use for their own macros. laif / short: Laif UI's earlier
-- names (before 1.25.0 / in 1.25.0); such a macro is renamed, so it stays on the action bars.
C.MACROS = {
  { key = "macroHeal",    name = "AutoHeal",    laif = "LaifHeal",    short = "Heal" },
  { key = "macroMana",    name = "AutoMana",    laif = "LaifMana",    short = "Mana" },
  { key = "macroFood",    name = "AutoFood",    laif = "LaifFood",    short = "Food" },
  { key = "macroDrink",   name = "AutoDrink",   laif = "LaifDrink",   short = "Drink" },
  { key = "macroBandage", name = "AutoBandage", laif = "LaifBandage", short = "Bandage" },
  { key = "macroGem",     name = "AutoManaGem", laif = "LaifManaGem", short = "ManaGem" },
}

C.BUFF_KINDS = { "primary", "crit", "haste", "mastery", "vers", "other" }

local DEFAULTS = {
  macroHeal = true, macroMana = false, macroFood = false, macroDrink = false,
  macroBandage = false, macroGem = false,
  -- Heal
  useSpells = true, useHealthstones = true, healthstoneLast = false,
  usePotions = true, weakestPotionFirst = false, useDelight = true,
  witheringPotion = false, witheringDreams = false, injector = false, soulburn = false,
  stopCast = false, cdReset = true,
  -- Mana
  useManaSpells = true, useManaGems = true, skipGemOnCooldown = false,
  includeRejuvenation = true, weakestManaPotionFirst = false,
  -- Food / Drink
  includeBuffFood = false, buffFoodOnlyWhenMissing = false,
  weakestFoodFirst = false, weakestDrinkFirst = false,
}

local enabled = false
local events = CreateFrame("Frame")

-- Item name in the client's language, the English name while the item isn't cached.
function ns.ItemDisplayName(item)
  return C_Item.GetItemNameByID(item.id) or item.name
end

-------------------------------------------------------------------------------
-- Settings
-------------------------------------------------------------------------------
function C.Get(key)
  local v = LaifUIDB and LaifUIDB["consumables." .. key]
  if v == nil then return DEFAULTS[key] end
  return v
end

local Get = C.Get

function C.IsSpellOn(spell)
  local key = "consumables.spell." .. (spell.id or spell.group[1])
  local v = LaifUIDB and LaifUIDB[key]
  if v == nil then return spell.default end
  return v
end

function C.SetSpellOn(spell, on)
  LaifUIDB["consumables.spell." .. (spell.id or spell.group[1])] = on
  C.RequestUpdate()
end

function C.IsBuffKindOn(kind)
  return LaifUIDB["consumables.buff." .. kind] ~= false
end

function C.SetBuffKindOn(kind, on)
  LaifUIDB["consumables.buff." .. kind] = on
  C.InvalidateLists()
  C.RequestUpdate()
end

-------------------------------------------------------------------------------
-- Spells
-------------------------------------------------------------------------------
local PLAYER_BANK = Enum.SpellBookSpellBank.Player
local PET_BANK = Enum.SpellBookSpellBank.Pet
local IsSpellInSpellBook = C_SpellBook.IsSpellInSpellBook
local IsSpellKnown = C_SpellBook.IsSpellKnown

local function Known(id)
  return IsSpellInSpellBook(id, PLAYER_BANK, false) or IsSpellInSpellBook(id, PET_BANK, false)
    or (IsSpellKnown and IsSpellKnown(id, PLAYER_BANK)) or false
end
C.Known = Known

-- The spell ID to cast for a list entry (a group casts its first known member).
local function KnownID(spell)
  if spell.id then return Known(spell.id) and spell.id or nil end
  for _, id in ipairs(spell.group) do
    if Known(id) then return id end
  end
end

local function BaseCooldown(spellID)
  local ms = spellID and GetSpellBaseCooldown(spellID)
  if ms and ms > 0 then return ms / 1000 end
end

-- Cooldown with the player's cooldown talents.
local function TalentedCooldown(spellID)
  local cd = BaseCooldown(spellID)
  if not cd then return nil end
  for talentID, t in pairs(S.COOLDOWN_TALENTS) do
    if t.spell == spellID and Known(talentID) then cd = cd - t.seconds end
  end
  return cd
end

local function ItemCooldown(itemID)
  local _, spellID = C_Item.GetItemSpell(itemID)
  return BaseCooldown(spellID)
end

-------------------------------------------------------------------------------
-- Items
-------------------------------------------------------------------------------
local GetItemCount = C_Item.GetItemCount
local playerLevel = 0
local requiredLevel = {}  -- [itemID] = level (known once the item is cached)
local waitingForInfo = {} -- items whose required level is not known yet

local function Usable(id)
  local req = requiredLevel[id]
  if req == nil then
    local _, _, _, _, minLevel = C_Item.GetItemInfo(id)
    if minLevel then
      requiredLevel[id] = minLevel
      req = minLevel
    else
      waitingForInfo[id] = true
    end
  end
  return not req or req <= playerLevel
end

local function Count(item)
  local n = GetItemCount(item.id, false, false)
  if n > 0 and not Usable(item.id) then return 0 end
  return n
end

local function FirstAvailable(list)
  for _, item in ipairs(list) do
    if Count(item) > 0 then return item end
  end
end

-- What an item restores (Retail values win over the item's base values).
local RESTORE_KEYS = { "hp", "mp", "hpPct", "mpPct", "scaled" }
local function Restores(item)
  if not item.restores then
    local src = item.tags
    local own = type(src.retail) == "table" and src.retail
    if own then
      for _, k in ipairs(RESTORE_KEYS) do
        if own[k] ~= nil then src = own break end
      end
    end
    item.restores = {}
    for _, k in ipairs(RESTORE_KEYS) do item.restores[k] = src[k] end
  end
  return item.restores
end

-- Flattens a best-first list with groups; weakestFirst reverses the strength order
-- (each group keeps its own order). filter(item) may drop items.
local function Flatten(list, weakestFirst, filter)
  local groups = {}
  for _, e in ipairs(list) do groups[#groups + 1] = e.id and { e } or e end
  local out = {}
  local from, to, step = 1, #groups, 1
  if weakestFirst then from, to, step = #groups, 1, -1 end
  for i = from, to, step do
    for _, item in ipairs(groups[i]) do
      if not filter or filter(item) then out[#out + 1] = item end
    end
  end
  return out
end

-- Weakest food / drink first: items that are not buff food sorted by what they restore of
-- stat ("hp" / "mp"), conjured first; buff food keeps its place (placed later).
local function WeakestFirst(list, stat)
  local key = stat .. "Pct"
  for _, item in ipairs(list) do
    local r = Restores(item)
    if not r.scaled and r[stat] then key = stat break end
  end
  local slots, ranked = {}, {}
  for i, item in ipairs(list) do
    if not item.tags.buffFood then
      local r = Restores(item)
      local amount = not r.scaled and r[key] or nil
      local group = item.tags.conjured and 0 or 2
      if amount == nil then group = group + 1 end
      slots[#slots + 1] = i
      ranked[#ranked + 1] = { item = item, group = group, amount = amount or 0, index = i }
    end
  end
  table.sort(ranked, function(a, b)
    if a.group ~= b.group then return a.group < b.group end
    if a.amount ~= b.amount then return a.amount < b.amount end
    return a.index < b.index
  end)
  local result = {}
  for i, item in ipairs(list) do result[i] = item end
  for n, slot in ipairs(slots) do result[slot] = ranked[n].item end
  return result
end

local function IsWantedBuffFood(item)
  local kinds = item.tags.buff or { other = true }
  for kind in pairs(kinds) do
    if C.IsBuffKindOn(kind) then return true end
  end
  return false
end

-- Buff food only with "include buff food" and a wanted stat. With "only when missing" it
-- goes first while the buff is missing and last while the player has it.
local function OrderBuffFood(list, hasBuff)
  local includeBuff = Get("includeBuffFood")
  local kept, buffFood, other = {}, {}, {}
  for _, item in ipairs(list) do
    if not item.tags.buffFood then
      kept[#kept + 1] = item
      other[#other + 1] = item
    elseif includeBuff and IsWantedBuffFood(item) then
      kept[#kept + 1] = item
      buffFood[#buffFood + 1] = item
    end
  end
  if not (includeBuff and Get("buffFoodOnlyWhenMissing")) then return kept end
  local first, last = buffFood, other
  if hasBuff then first, last = other, buffFood end
  for _, item in ipairs(last) do first[#first + 1] = item end
  return first
end

-- Priority lists depend only on settings: built once, rebuilt when a setting changes.
local lists = {}
function C.InvalidateLists() wipe(lists) end

local WITHERING = {
  [191369] = "witheringPotion", [191370] = "witheringPotion", [191371] = "witheringPotion",
  [207039] = "witheringDreams", [207040] = "witheringDreams", [207041] = "witheringDreams",
}
local THIRD_WIND = 138486  -- only usable in unrated battlegrounds

local function HealthPotions()
  if not lists.health then
    lists.health = Flatten(D.HEALTH_POTIONS, Get("weakestPotionFirst"), function(item)
      local opt = WITHERING[item.id]
      return not opt or Get(opt)
    end)
  end
  return lists.health
end

local function DelightPotions()
  lists.delight = lists.delight or Flatten(D.DELIGHT_POTIONS, Get("weakestPotionFirst"))
  return lists.delight
end

local function ManaPotions()
  if not lists.mana then
    local rejuv = Get("includeRejuvenation")
    lists.mana = Flatten(D.MANA_POTIONS, Get("weakestManaPotionFirst"), function(item)
      return rejuv or not item.tags.rejuvenation
    end)
  end
  return lists.mana
end

local function FoodBase()
  if not lists.food then
    local base = Flatten(D.FOOD, false)
    lists.food = Get("weakestFoodFirst") and WeakestFirst(base, "hp") or base
  end
  return lists.food
end

local function DrinkBase()
  if not lists.drink then
    local base = Flatten(D.DRINK, false)
    lists.drink = Get("weakestDrinkFirst") and WeakestFirst(base, "mp") or base
  end
  return lists.drink
end


local function Bandages()
  lists.bandage = lists.bandage or Flatten(D.BANDAGES, false)
  return lists.bandage
end

-------------------------------------------------------------------------------
-- Player state
-------------------------------------------------------------------------------
local function InInstancedPvP()
  local inInstance, instanceType = IsInInstance()
  return inInstance and (instanceType == "pvp" or instanceType == "arena")
end

local function InUnratedBattleground()
  return C_PvP.IsBattleground() and not C_PvP.IsRatedBattleground()
end

local function TinkerSlot()
  for _, slot in ipairs(S.TINKER_SLOTS) do
    local itemID = GetInventoryItemID("player", slot)
    if itemID then
      local spellName, spellID = C_Item.GetItemSpell(itemID)
      if spellID == S.HEARTSEEKING_INJECTOR or (spellName and spellName:find("Heartseeking")) then
        return slot
      end
    end
  end
end

-- Food buff ("Well Fed") and the buff drinks' "Relaxed", found by their translated names.
-- Auras are secret in restricted states (encounters, M+, PvP): then the last known state
-- is kept, and combat updates are skipped entirely (macros can't change in combat).
local issecretvalue = issecretvalue or function() return false end
local buffNames = {}
local buffState = { food = false, relaxed = false }

local function BuffNamesFor(which)
  if not buffNames[which] then
    local ids = which == "food" and { 19705, 454188 } or { 1269152 }
    local names = {}
    for _, id in ipairs(ids) do
      local name = C_Spell.GetSpellName(id)
      if name then names[#names + 1] = name end
    end
    buffNames[which] = names
  end
  return buffNames[which]
end

local function AurasHidden()
  return C_Secrets and C_Secrets.ShouldAurasBeSecret and C_Secrets.ShouldAurasBeSecret()
end

-- Rereads one buff; returns true if it changed.
local function RecheckBuff(which)
  if AurasHidden() then return false end
  local found = false
  for _, name in ipairs(BuffNamesFor(which)) do
    -- A secret aura raises an error for addons: treat a refused query as "unknown".
    local ok, aura = pcall(C_UnitAuras.GetAuraDataBySpellName, "player", name, "HELPFUL")
    if not ok or issecretvalue(aura) then return false end
    if aura then found = true break end
  end
  if found == buffState[which] then return false end
  buffState[which] = found
  return true
end

local function WatchingBuffs()
  return Get("includeBuffFood") and Get("buffFoodOnlyWhenMissing")
end

-------------------------------------------------------------------------------
-- Macro texts
-------------------------------------------------------------------------------
local MAX_MACRO_LENGTH = 255

local function ResetArg(seconds)
  return seconds and ("combat/" .. math.floor(seconds)) or "combat"
end

local function IsHealthstone(id)
  return id == D.items.healthstone.id or id == D.items.demonicHealthstone.id
end

-- Returns the macro text and a preview list of what it uses.
function C.BuildHealMacro()
  local preview = {}
  local spells, ooc = {}, nil
  if Get("useSpells") then
    local _, class = UnitClass("player")
    for _, spell in ipairs(S.HEAL) do
      if spell.class == class and C.IsSpellOn(spell) and Known(spell.id) then spells[#spells + 1] = spell end
    end
    for _, spell in ipairs(S.RACIAL) do
      local id = C.IsSpellOn(spell) and KnownID(spell)
      if id then spells[#spells + 1] = { id = id } end
    end
    if C.IsSpellOn(S.QUIET_CONTEMPLATION) and Known(S.QUIET_CONTEMPLATION.id) then
      ooc = S.QUIET_CONTEMPLATION.id
    elseif C.IsSpellOn(S.RECUPERATE) and Known(S.RECUPERATE.id) and not InInstancedPvP() then
      ooc = S.RECUPERATE.id
    end
  end

  local items = {}
  local tinker = Get("injector") and TinkerSlot()
  if tinker then
    items[#items + 1] = tostring(tinker)
    preview[#preview + 1] = L["CON_INJECTOR"]
  end
  local function AddHealthstones()
    for _, hs in ipairs(D.HEALTHSTONES) do
      if Count(hs) > 0 then
        items[#items + 1] = "item:" .. hs.id
        preview[#preview + 1] = ns.ItemDisplayName(hs)
      end
    end
  end
  if Get("useHealthstones") and not Get("healthstoneLast") then AddHealthstones() end
  if not InInstancedPvP() then
    if Get("usePotions") and not tinker then
      local unratedBG = InUnratedBattleground()
      for _, pot in ipairs(HealthPotions()) do
        if (pot.id ~= THIRD_WIND or unratedBG) and Count(pot) > 0 then
          items[#items + 1] = "item:" .. pot.id
          preview[#preview + 1] = ns.ItemDisplayName(pot)
          break
        end
      end
    end
    if Get("useDelight") then
      local pot = FirstAvailable(DelightPotions())
      if pot then
        items[#items + 1] = "item:" .. pot.id
        preview[#preview + 1] = ns.ItemDisplayName(pot)
      end
    end
  end
  if Get("useHealthstones") and Get("healthstoneLast") then AddHealthstones() end

  -- castsequence entries: spells first, then items
  local seq = {}
  for _, spell in ipairs(spells) do
    local name = C_Spell.GetSpellName(spell.id)
    if name then
      seq[#seq + 1] = spell.twice and (name .. ", " .. name) or name
      table.insert(preview, #seq, name)
    end
  end
  for _, entry in ipairs(items) do seq[#seq + 1] = entry end

  local text = "#showtooltip"
  if Get("stopCast") then text = text .. "\n/stopcasting" end
  if ooc then
    local name = C_Spell.GetSpellName(ooc)
    if name then
      text = text .. "\n/cast [nocombat] " .. name
      preview[#preview + 1] = name .. " " .. L["CON_OUT_OF_COMBAT"]
    end
  end
  if #seq == 0 then return text, preview end

  -- Reset timer: the first entry's cooldown (a spell with its talents, or a Healthstone).
  local resetSeconds
  if Get("cdReset") then
    if spells[1] then
      resetSeconds = TalentedCooldown(spells[1].id)
    elseif items[1] and IsHealthstone(tonumber(items[1]:match("^item:(%d+)$") or 0)) then
      resetSeconds = ItemCooldown(tonumber(items[1]:match("^item:(%d+)$")))
    end
  end
  local head = "\n/castsequence [@player" .. (ooc and ",combat" or "") .. "] reset=" .. ResetArg(resetSeconds) .. " "
  -- Macros hold 255 characters; WoW would cut the text mid-entry. Drop entries from the
  -- end (the least important) until it fits.
  while #seq > 1 and #(text .. head .. table.concat(seq, ", ")) > MAX_MACRO_LENGTH do
    table.remove(seq)
    table.remove(preview, #seq + 1)
  end
  local sequence = head .. table.concat(seq, ", ")

  -- Soulburn (Warlock) before a Healthstone; dropped rather than overflowing the macro.
  if Get("soulburn") and select(2, UnitClass("player")) == "WARLOCK" and Known(S.SOULBURN) then
    local hasStone = false
    for _, entry in ipairs(seq) do  -- after trimming: only if the Healthstone is still in
      local id = tonumber(entry:match("^item:(%d+)$") or 0)
      if IsHealthstone(id) then hasStone = true end
    end
    local name = C_Spell.GetSpellName(S.SOULBURN)
    local line = name and ("\n/cast [combat] " .. name) or ""
    if hasStone and #(text .. line .. sequence) <= MAX_MACRO_LENGTH then text = text .. line end
  end
  return text .. sequence, preview
end

-- Mana gem on cooldown and the potion ready sooner: use the potion first.
local gemTimer
local function CooldownRemaining(itemID)
  local start, duration = C_Container.GetItemCooldown(itemID)
  if issecretvalue(start) or issecretvalue(duration) then return 0 end
  if not start or start <= 0 or duration <= 1.5 then return 0 end
  return math.max(0, start + duration - GetTime())
end

local function ScheduleGemRefresh(delay)
  if gemTimer then gemTimer:Cancel() end
  gemTimer = C_Timer.NewTimer(delay + 0.1, function()
    gemTimer = nil
    C.RequestUpdate()
  end)
end

function C.BuildManaMacro()
  local preview = {}
  local spellIDs = {}
  if Get("useManaSpells") then
    local _, class = UnitClass("player")
    for _, spell in ipairs(S.MANA) do
      if spell.class == class and C.IsSpellOn(spell) and Known(spell.id) then spellIDs[#spellIDs + 1] = spell.id end
    end
  end
  local gem = Get("useManaGems") and not Get("macroGem") and FirstAvailable(D.MANA_GEMS) or nil
  local pot = not InInstancedPvP() and FirstAvailable(ManaPotions()) or nil
  if gem and pot and Get("skipGemOnCooldown") then
    local gemLeft = CooldownRemaining(gem.id)
    if gemLeft > 0 then
      if CooldownRemaining(pot.id) < gemLeft then gem = nil end
      ScheduleGemRefresh(gemLeft)
    end
  end

  local seq = {}
  for _, id in ipairs(spellIDs) do
    local name = C_Spell.GetSpellName(id)
    if name then seq[#seq + 1] = name; preview[#preview + 1] = name end
  end
  local items = {}
  if gem then items[#items + 1] = gem end
  if pot then items[#items + 1] = pot end
  for _, item in ipairs(items) do
    seq[#seq + 1] = "item:" .. item.id
    preview[#preview + 1] = ns.ItemDisplayName(item)
  end
  if #seq == 0 then return "#showtooltip", preview end

  local command, target, firstCD
  if #spellIDs > 0 then
    command, target, firstCD = "/cast ", "[@player] ", TalentedCooldown(spellIDs[1])
  else
    command, target, firstCD = "/use ", "", ItemCooldown(items[1].id)
  end
  if #seq == 1 then return "#showtooltip\n" .. command .. target .. seq[1], preview end
  return "#showtooltip\n/castsequence " .. target .. "reset=" .. ResetArg(firstCD) .. " "
    .. table.concat(seq, ", "), preview
end

function C.BuildGemMacro()
  local gem = FirstAvailable(D.MANA_GEMS)
  if not gem then return "#showtooltip", {} end
  return "#showtooltip\n/use item:" .. gem.id, { ns.ItemDisplayName(gem) }
end

local function UseFirst(list)
  local item = FirstAvailable(list)
  if not item then return "#showtooltip", {} end
  return "#showtooltip\n/use [@player] item:" .. item.id, { ns.ItemDisplayName(item) }
end

function C.BuildFoodMacro()
  return UseFirst(OrderBuffFood(FoodBase(), buffState.food))
end

function C.BuildDrinkMacro()
  return UseFirst(OrderBuffFood(DrinkBase(), buffState.relaxed))
end

function C.BuildBandageMacro()
  return UseFirst(Bandages())
end

local BUILDERS = {
  macroHeal = C.BuildHealMacro, macroMana = C.BuildManaMacro, macroFood = C.BuildFoodMacro,
  macroDrink = C.BuildDrinkMacro, macroBandage = C.BuildBandageMacro, macroGem = C.BuildGemMacro,
}

-------------------------------------------------------------------------------
-- Writing macros
-------------------------------------------------------------------------------
C.preview = {}  -- [macro key] = { names... } of the last build, for the options page
local reportedFull = {}
local pendingDeletes = {}

local function MaxAccountMacros()
  return (Constants and Constants.MacroConsts and Constants.MacroConsts.MAX_ACCOUNT_MACROS) or MAX_ACCOUNT_MACROS or 120
end

-- Creates or edits the macro; only touches it when the text differs (editing a macro makes
-- every action bar refresh). A macro is only ever edited, renamed or deleted when Laif UI
-- made it: the body it wrote is saved (LaifUIDB["consumables.owned"]), and a macro of the
-- same name that the player made is left alone.
local written = {}  -- [macro name] = text written this session (in case WoW normalizes the body)

local function Owned()
  local owned = LaifUIDB["consumables.owned"]
  if type(owned) ~= "table" then
    owned = {}
    LaifUIDB["consumables.owned"] = owned
  end
  return owned
end

-- Lines Laif UI writes into its macros (see the Build* functions above).
local OWN_LINES = {
  "^/stopcasting$", "^/cast %[nocombat%] ", "^/cast %[combat%] ", "^/cast %[@player%] ",
  "^/castsequence ", "^/use %[@player%] item:%d+$", "^/use item:%d+$",
}
local function LooksLikeOurs(body)
  if type(body) ~= "string" or not body:find("^#showtooltip") then return false end
  for line in body:gmatch("[^\n]+") do
    if line ~= "#showtooltip" then
      local known = false
      for _, pattern in ipairs(OWN_LINES) do
        if line:find(pattern) then known = true break end
      end
      if not known then return false end
    end
  end
  return true
end

-- WoW may hand the body back with other line ends or a trailing line break.
local function Same(a, b)
  if type(a) ~= "string" or type(b) ~= "string" then return false end
  local function Norm(s) return (s:gsub("\r",""):gsub("%s+$", "")) end
  return Norm(a) == Norm(b)
end

-- Index of the macro called name if Laif UI made it (its saved body), else 0. A macro
-- Laif UI made under this name before that holds nothing but Laif UI's lines (e.g. an
-- older item in it) is still ours.
local function OwnIndex(name)
  local index = GetMacroIndexByName(name)
  if index == 0 then return 0 end
  local body = GetMacroBody(index)
  local saved = Owned()[name]
  if Same(body, saved) or Same(body, written[name]) then return index end
  if saved and LooksLikeOurs(body) then return index end
  return 0
end

-- Remembers what WoW actually stored, so the macro is recognized after a relog.
local function MarkOwned(name, text)
  local index = GetMacroIndexByName(name)
  Owned()[name] = index ~= 0 and GetMacroBody(index) or text
  written[name] = text
end

-- Laif UI's macro under an earlier name: "Laif..." (before 1.25.0) is always Laif UI's;
-- the short names of 1.25.0 (Heal, Food ...) only with nothing but Laif UI's lines in them.
local function OldIndex(macro)
  local index = macro.laif and GetMacroIndexByName(macro.laif) or 0
  if index ~= 0 then return index, macro.laif end
  index = macro.short and GetMacroIndexByName(macro.short) or 0
  if index ~= 0 and LooksLikeOurs(GetMacroBody(index)) then return index, macro.short end
  return 0
end

local reportedTaken = {}

local function WriteMacro(macro, text)
  local name = macro.name
  local index = GetMacroIndexByName(name)
  if index ~= 0 and OwnIndex(name) == 0 then
    -- A macro of the player has this name: never touched.
    if not reportedTaken[name] then
      reportedTaken[name] = true
      LaifUI.Print(string.format(L["CON_MACRO_TAKEN"], name))
    end
    return
  end
  if index == 0 then
    local oldIndex, oldName = OldIndex(macro)
    if oldIndex ~= 0 then
      EditMacro(oldIndex, name, nil, text)  -- renamed: stays on the action bars
      Owned()[oldName] = nil
    elseif GetNumMacros() >= MaxAccountMacros() then
      if not reportedFull[name] then
        reportedFull[name] = true
        LaifUI.Print(string.format(L["CON_MACROS_FULL"], name))
      end
      return
    else
      CreateMacro(name, "INV_Misc_QuestionMark", text)
    end
  elseif written[name] ~= text and GetMacroBody(index) ~= text then
    EditMacro(index, name, nil, text)
  elseif written[name] == text then
    return
  end
  MarkOwned(name, text)
end

-- Turned off: only Laif UI's own macro is deleted.
local function DeleteMacroNow(macro)
  local index = OwnIndex(macro.name)
  if index ~= 0 then DeleteMacro(index) end
  Owned()[macro.name], written[macro.name] = nil, nil
end

local function RebuildAll()
  playerLevel = UnitLevel("player")
  for macro in pairs(pendingDeletes) do DeleteMacroNow(macro) end
  wipe(pendingDeletes)
  for _, macro in ipairs(C.MACROS) do
    if Get(macro.key) then
      local text, preview = BUILDERS[macro.key]()
      C.preview[macro.key] = preview
      WriteMacro(macro, text)
    else
      C.preview[macro.key] = nil
    end
  end
  if C.OnRebuilt then C.OnRebuilt() end
end

-- All requests in one frame lead to one rebuild on the next frame; in combat the rebuild
-- waits for PLAYER_REGEN_ENABLED.
local updatePending, flushArmed = false, false

local function Flush()
  flushArmed = false
  if not enabled or not updatePending or InCombatLockdown() then return end
  updatePending = false
  RebuildAll()
end

function C.RequestUpdate()
  if not enabled then return end
  updatePending = true
  if flushArmed or InCombatLockdown() then return end
  flushArmed = true
  C_Timer.After(0, Flush)
end

-- A macro turned off in the settings is deleted (after combat if necessary).
function C.SetMacroEnabled(macro, on)
  LaifUIDB["consumables." .. macro.key] = on
  if on then pendingDeletes[macro] = nil else pendingDeletes[macro] = true end
  C.UpdateEventRegistration()  -- the gem cooldown watch depends on macroGem
  C.RequestUpdate()
end

function C.Set(key, value)
  LaifUIDB["consumables." .. key] = value
  C.InvalidateLists()
  C.UpdateEventRegistration()
  if WatchingBuffs() then RecheckBuff("food"); RecheckBuff("relaxed") end
  C.RequestUpdate()
end

-------------------------------------------------------------------------------
-- Events
-------------------------------------------------------------------------------
local function OnEquipmentChanged(slot)
  for _, s in ipairs(S.TINKER_SLOTS) do
    if s == slot then C.RequestUpdate() return end
  end
end

local function OnBuffEvent()
  -- Macros can't change in combat; the buffs are reread when it ends.
  if InCombatLockdown() then
    updatePending = true
    return
  end
  local changed = RecheckBuff("food")
  if RecheckBuff("relaxed") or changed then C.RequestUpdate() end
end

local HANDLERS = {
  BAG_UPDATE_DELAYED          = C.RequestUpdate,
  PLAYER_ENTERING_WORLD       = C.RequestUpdate,
  ZONE_CHANGED_NEW_AREA       = C.RequestUpdate,
  TRAIT_CONFIG_UPDATED        = C.RequestUpdate,
  LEARNED_SPELL_IN_SKILL_LINE = C.RequestUpdate,
  PLAYER_LEVEL_UP             = C.RequestUpdate,
  PLAYER_LEVEL_CHANGED        = C.RequestUpdate,
  UNIT_PET                    = C.RequestUpdate,
  PLAYER_EQUIPMENT_CHANGED    = OnEquipmentChanged,
  BAG_UPDATE_COOLDOWN         = C.RequestUpdate,
  UNIT_AURA                   = OnBuffEvent,
  ADDON_RESTRICTION_STATE_CHANGED = OnBuffEvent,
  GET_ITEM_INFO_RECEIVED = function(itemID)
    if waitingForInfo[itemID] then
      waitingForInfo[itemID] = nil
      C.RequestUpdate()
    end
  end,
  PLAYER_REGEN_ENABLED = function()
    if WatchingBuffs() then RecheckBuff("food"); RecheckBuff("relaxed") end
    if updatePending then C.RequestUpdate() end
  end,
}

local ALWAYS = {
  "BAG_UPDATE_DELAYED", "PLAYER_ENTERING_WORLD", "ZONE_CHANGED_NEW_AREA", "TRAIT_CONFIG_UPDATED",
  "LEARNED_SPELL_IN_SKILL_LINE", "PLAYER_LEVEL_UP", "PLAYER_LEVEL_CHANGED",
  "PLAYER_EQUIPMENT_CHANGED", "GET_ITEM_INFO_RECEIVED", "PLAYER_REGEN_ENABLED",
}

local function SafeRegister(event, unit)
  if C_EventUtils and C_EventUtils.IsEventValid and not C_EventUtils.IsEventValid(event) then return end
  if unit then events:RegisterUnitEvent(event, unit) else events:RegisterEvent(event) end
end

-- Optional features only listen while they are on.
function C.UpdateEventRegistration()
  events:UnregisterAllEvents()
  if not enabled then return end
  for _, event in ipairs(ALWAYS) do SafeRegister(event) end
  SafeRegister("UNIT_PET", "player")
  if WatchingBuffs() then
    SafeRegister("UNIT_AURA", "player")
    SafeRegister("ADDON_RESTRICTION_STATE_CHANGED")
  end
  if Get("skipGemOnCooldown") and Get("useManaGems") and not Get("macroGem") then
    SafeRegister("BAG_UPDATE_COOLDOWN")
  end
end

events:SetScript("OnEvent", function(_, event, ...) HANDLERS[event](...) end)

local function Apply(isEnabled)
  enabled = isEnabled
  C.UpdateEventRegistration()
  if enabled then
    if WatchingBuffs() then RecheckBuff("food"); RecheckBuff("relaxed") end
    C.RequestUpdate()
  elseif gemTimer then
    gemTimer:Cancel()
    gemTimer = nil
  end
end

function C.IsEnabled() return enabled end

C.page = LaifUI.CreatePage(L["CON_LABEL"])

LaifUI.RegisterModule({
  key       = MODULE,
  category  = "combat",
  label     = L["CON_LABEL"],
  tooltip   = L["CON_TOOLTIP"],
  default   = true,
  page      = C.page,
  Apply     = Apply,
})
