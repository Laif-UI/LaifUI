local addonName, ns = ...
local L = ns.L
local C = ns.Consumables
local S = ns.ConsumableSpells

-- Settings page "Laif UI -> Auto Consumables"

local page = C.page

local function Opt(key)
  return function() return C.Get(key) end, function(v) C.Set(key, v) end
end

local function Check(label, tip, key, opts)
  local get, set = Opt(key)
  return page:Check(label, tip, get, set, opts)
end

local function ModuleOn() return C.IsEnabled() end
local function Requires(...)
  local keys = { ... }
  return function()
    if not C.IsEnabled() then return false end
    for _, k in ipairs(keys) do if not C.Get(k) then return false end end
    return true
  end
end

-------------------------------------------------------------------------------
-- Preview
-------------------------------------------------------------------------------
page:Header(L["CON_PAGE_PREVIEW"])
local previewLines = {}
for _, macro in ipairs(C.MACROS) do
  previewLines[macro.key] = page:Text("", { height = 18 })
end
page:Text(L["CON_PAGE_PREVIEW_NOTE"], { font = "GameFontDisableSmall", height = 18 })

local function UpdatePreview()
  for _, macro in ipairs(C.MACROS) do
    local line = previewLines[macro.key]
    local names = C.preview[macro.key]
    local text
    if not C.IsEnabled() or not C.Get(macro.key) then
      text = "|cff888888" .. macro.name .. ": " .. L["CON_PREVIEW_OFF"] .. "|r"
    elseif not names or #names == 0 then
      text = "|cffffd200" .. macro.name .. ":|r |cffff6060" .. L["CON_PREVIEW_NOTHING"] .. "|r"
    else
      text = "|cffffd200" .. macro.name .. ":|r " .. table.concat(names, "  |cff888888>|r  ")
    end
    line:SetText(text)
  end
end
page:OnRefresh(UpdatePreview)
C.OnRebuilt = function() page:Refresh() end

-------------------------------------------------------------------------------
-- Macros
-------------------------------------------------------------------------------
page:Header(L["CON_PAGE_MACROS"])

-- The macros as icons: drag one onto an action bar (or click it, then click a slot).
page:Text(L["CON_DRAG_NOTE"], { height = 18 })
local MACRO_ICON_SIZE = 36
local dragRow = page:Frame(MACRO_ICON_SIZE + 22)
local QUESTION_MARK = 134400

-- #showtooltip macros carry the question mark as their own icon: show what the
-- action button shows instead (the spell or item the macro uses right now).
local function MacroIcon(index)
  local _, icon = GetMacroInfo(index)
  if icon and icon ~= QUESTION_MARK and icon ~= "INV_Misc_QuestionMark" then return icon end
  local spell = GetMacroSpell and GetMacroSpell(index)
  if spell then
    local tex = C_Spell.GetSpellTexture(spell)
    if tex then return tex end
  end
  local _, link = GetMacroItem(index)
  local itemID = link and tonumber(link:match("item:(%d+)"))
  return (itemID and C_Item.GetItemIconByID(itemID)) or icon or QUESTION_MARK
end

local function PickUp(self)
  if InCombatLockdown() then
    LaifUI.Print(L["CON_DRAG_COMBAT"])
    return
  end
  if GetMacroIndexByName(self.macro.name) ~= 0 then PickupMacro(self.macro.name) end
end

local function DragButtonOnEnter(self)
  GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
  GameTooltip:SetText(self.macro.name, 1, 1, 1)
  if GetMacroIndexByName(self.macro.name) ~= 0 then
    GameTooltip:AddLine(L["CON_DRAG_TIP"], nil, nil, nil, true)
  else
    GameTooltip:AddLine(C.Get(self.macro.key) and L["CON_DRAG_PENDING"] or L["CON_DRAG_OFF"], 1, 0.4, 0.4, true)
  end
  GameTooltip:Show()
end

local dragButtons = {}
for i, macro in ipairs(C.MACROS) do
  local b = CreateFrame("Button", nil, dragRow)
  b:SetSize(MACRO_ICON_SIZE, MACRO_ICON_SIZE)
  b:SetPoint("TOPLEFT", (i - 1) * (MACRO_ICON_SIZE + 52) + 4, 0)
  b.macro = macro
  b.icon = b:CreateTexture(nil, "ARTWORK")
  b.icon:SetAllPoints()
  b.icon:SetTexCoord(0.07, 0.93, 0.07, 0.93)
  b:SetHighlightTexture("Interface\\Buttons\\ButtonHilight-Square", "ADD")
  b.label = dragRow:CreateFontString(nil, "ARTWORK", "GameFontHighlightSmall")
  b.label:SetPoint("TOP", b, "BOTTOM", 0, -3)
  b.label:SetText(macro.name)
  b:RegisterForDrag("LeftButton")
  b:RegisterForClicks("LeftButtonUp")
  b:SetScript("OnDragStart", PickUp)
  b:SetScript("OnClick", PickUp)
  b:SetScript("OnEnter", DragButtonOnEnter)
  b:SetScript("OnLeave", GameTooltip_Hide)
  dragButtons[i] = b
end

page:OnRefresh(function()
  for _, b in ipairs(dragButtons) do
    local index = GetMacroIndexByName(b.macro.name)
    local exists = index ~= 0
    b.icon:SetTexture(exists and MacroIcon(index) or QUESTION_MARK)
    b.icon:SetDesaturated(not exists)
    b:SetAlpha(exists and 1 or 0.5)
  end
end)

page:Space(6)
page:Text(L["CON_PAGE_MACROS_NOTE"], { height = 30 })
for _, macro in ipairs(C.MACROS) do
  page:Check(macro.name, L["CON_MACRO_TIP_" .. macro.key],
    function() return C.Get(macro.key) end,
    function(v) C.SetMacroEnabled(macro, v) end,
    { enabledIf = ModuleOn })
end

-------------------------------------------------------------------------------
-- LaifHeal
-------------------------------------------------------------------------------
page:Header("LaifHeal")
local healOn = Requires("macroHeal")
Check(L["CON_USE_SPELLS"], L["CON_USE_SPELLS_TIP"], "useSpells", { enabledIf = healOn })

-- The player's class spells and the racials, with their icons.
local spellsOn = Requires("macroHeal", "useSpells")
local function SpellRow(spell, enabledIf)
  local id = spell.id or spell.group[1]
  local name = C_Spell.GetSpellName(id) or ("#" .. id)
  page:Check(name, nil,
    function() return C.IsSpellOn(spell) end,
    function(v) C.SetSpellOn(spell, v) end,
    { indent = 1, icon = C_Spell.GetSpellTexture(id), enabledIf = enabledIf })
end
local _, playerClass = UnitClass("player")
for _, spell in ipairs(S.HEAL) do
  if spell.class == playerClass then SpellRow(spell, spellsOn) end
end
for _, spell in ipairs(S.RACIAL) do SpellRow(spell, spellsOn) end
SpellRow(S.QUIET_CONTEMPLATION, spellsOn)
SpellRow(S.RECUPERATE, spellsOn)

Check(L["CON_HEALTHSTONES"], L["CON_HEALTHSTONES_TIP"], "useHealthstones", { enabledIf = healOn })
Check(L["CON_HEALTHSTONE_LAST"], L["CON_HEALTHSTONE_LAST_TIP"], "healthstoneLast",
  { indent = 1, enabledIf = Requires("macroHeal", "useHealthstones") })
if playerClass == "WARLOCK" then
  Check(L["CON_SOULBURN"], L["CON_SOULBURN_TIP"], "soulburn",
    { indent = 1, enabledIf = Requires("macroHeal", "useHealthstones") })
end
Check(L["CON_POTIONS"], L["CON_POTIONS_TIP"], "usePotions", { enabledIf = healOn })
local potsOn = Requires("macroHeal", "usePotions")
Check(L["CON_WEAKEST_POTION"], L["CON_WEAKEST_POTION_TIP"], "weakestPotionFirst", { indent = 1, enabledIf = potsOn })
Check(L["CON_WITHERING"], L["CON_WITHERING_TIP"], "witheringPotion", { indent = 1, enabledIf = potsOn })
Check(L["CON_WITHERING_DREAMS"], L["CON_WITHERING_TIP"], "witheringDreams", { indent = 1, enabledIf = potsOn })
Check(L["CON_DELIGHT"], L["CON_DELIGHT_TIP"], "useDelight", { enabledIf = healOn })
Check(L["CON_INJECTOR_OPT"], L["CON_INJECTOR_TIP"], "injector", { enabledIf = healOn })
Check(L["CON_STOPCAST"], L["CON_STOPCAST_TIP"], "stopCast", { enabledIf = healOn })
Check(L["CON_CDRESET"], L["CON_CDRESET_TIP"], "cdReset", { enabledIf = healOn })

-------------------------------------------------------------------------------
-- LaifMana
-------------------------------------------------------------------------------
page:Header("LaifMana")
local manaOn = Requires("macroMana")
local hasManaSpell = false
for _, spell in ipairs(S.MANA) do
  if spell.class == playerClass then hasManaSpell = true end
end
if hasManaSpell then
  Check(L["CON_MANA_SPELLS"], L["CON_MANA_SPELLS_TIP"], "useManaSpells", { enabledIf = manaOn })
  for _, spell in ipairs(S.MANA) do
    if spell.class == playerClass then SpellRow(spell, Requires("macroMana", "useManaSpells")) end
  end
end
Check(L["CON_MANA_GEMS"], L["CON_MANA_GEMS_TIP"], "useManaGems", { enabledIf = manaOn })
Check(L["CON_SKIP_GEM"], L["CON_SKIP_GEM_TIP"], "skipGemOnCooldown",
  { indent = 1, enabledIf = function() return manaOn() and C.Get("useManaGems") and not C.Get("macroGem") end })
Check(L["CON_REJUV"], L["CON_REJUV_TIP"], "includeRejuvenation", { enabledIf = manaOn })
Check(L["CON_WEAKEST_MANA"], L["CON_WEAKEST_MANA_TIP"], "weakestManaPotionFirst", { enabledIf = manaOn })

-------------------------------------------------------------------------------
-- LaifFood / LaifDrink
-------------------------------------------------------------------------------
page:Header("LaifFood / LaifDrink")
local foodOn = function() return C.IsEnabled() and (C.Get("macroFood") or C.Get("macroDrink")) end
Check(L["CON_BUFF_FOOD"], L["CON_BUFF_FOOD_TIP"], "includeBuffFood", { enabledIf = foodOn })
local buffOn = function() return foodOn() and C.Get("includeBuffFood") end
Check(L["CON_BUFF_MISSING"], L["CON_BUFF_MISSING_TIP"], "buffFoodOnlyWhenMissing", { indent = 1, enabledIf = buffOn })
page:Text(L["CON_BUFF_KINDS"], { indent = 1, height = 20 })
for _, kind in ipairs(C.BUFF_KINDS) do
  page:Check(L["CON_BUFF_" .. kind], nil,
    function() return C.IsBuffKindOn(kind) end,
    function(v) C.SetBuffKindOn(kind, v) end,
    { indent = 2, enabledIf = buffOn })
end
Check(L["CON_WEAKEST_FOOD"], L["CON_WEAKEST_FOOD_TIP"], "weakestFoodFirst", { enabledIf = Requires("macroFood") })
Check(L["CON_WEAKEST_DRINK"], L["CON_WEAKEST_DRINK_TIP"], "weakestDrinkFirst", { enabledIf = Requires("macroDrink") })
