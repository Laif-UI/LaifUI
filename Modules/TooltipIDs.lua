local addonName, ns = ...
local L = ns.L

-- Tooltip IDs: the ID of spells, auras, items, NPCs, currencies, mounts, toys,
-- achievements, quests ... on the right of the tooltip's first line (the name),
-- small and faint, since it is rarely needed (addons, macros, WeakAuras-like setups).
-- If the first line already has something on the right (e.g. "PvP Talent"), it stays behind
-- the ID, shortened where known: "12345 | PvP".
-- Action bars: the keybind right behind the name. Macros: a red "m | " (the | written "||", a single | starts a WoW escape) and the ID of the spell / item the macro shows.
-- Uses Blizzard's tooltip data hook, so every tooltip that shows such data gets it.

local MODULE = "tooltipIDs"
local COLOR = { 0.7, 0.7, 0.7, 0.55 }

local MACRO_MARK = "|cffff4040m|r"  -- a small red m in front of a macro's ID

local enabled = false

local function Readable(v) return v ~= nil and not (issecretvalue and issecretvalue(v)) end

local T = Enum.TooltipDataType or {}
local TYPES = {}
for _, name in ipairs({ "Spell", "UnitAura", "Item", "Currency", "Mount", "Toy", "Achievement", "Quest",
  "BattlePet", "CompanionPet", "AzeriteEssence", "EnhancedConduit", "RecipeRankInfo", "Flyout" }) do
  if T[name] then TYPES[T[name]] = true end
end

-- NPC ID from a creature GUID ("Creature-0-1-2-3-<npc ID>-<spawn>").
local function NpcID(guid)
  if not (Readable(guid) and type(guid) == "string") then return nil end
  local kind, _, _, _, _, id = strsplit("-", guid)
  if kind == "Creature" or kind == "Vehicle" or kind == "Pet" then return tonumber(id) end
end

local changed = setmetatable({}, { __mode = "k" })  -- tooltip -> its TextRight1 we restyled
local extras = setmetatable({}, { __mode = "k" })   -- tooltip -> what Blizzard had there (shortened)

-- Blizzard's own text on the right of the name, kept behind the ID: "PvP Talent" -> "PvP".
local function Short(text)
  local plain = text:gsub("|c%x%x%x%x%x%x%x%x", ""):gsub("|r", "")
  if plain:lower():find("pvp", 1, true) then return "PvP" end
  return text
end

local keyTexts = setmetatable({}, { __mode = "k" })  -- tooltip -> our keybind text
local widened = setmetatable({}, { __mode = "k" })   -- tooltips we gave a minimum width

local function Restore(tooltip)
  local key = keyTexts[tooltip]
  if key then key:Hide() end
  if widened[tooltip] then
    widened[tooltip] = nil
    tooltip:SetMinimumWidth(0)
  end
  local fs = changed[tooltip]
  if fs then
    changed[tooltip] = nil
    extras[tooltip] = nil
    fs:SetFontObject(GameTooltipHeaderText)
    fs:SetTextColor(1, 1, 1, 1)
  end
end

local hookedClear = setmetatable({}, { __mode = "k" })

local function HookClear(tooltip)
  if not hookedClear[tooltip] and tooltip.HookScript then
    hookedClear[tooltip] = true
    tooltip:HookScript("OnTooltipCleared", Restore)
  end
end

local function AddID(tooltip, text)
  if tooltip.IsForbidden and tooltip:IsForbidden() then return end
  local name = tooltip.GetName and tooltip:GetName()
  local right = name and _G[name .. "TextRight1"]
  local left = name and _G[name .. "TextLeft1"]
  if not (right and left) then return end
  HookClear(tooltip)
  local extra
  if changed[tooltip] == right then
    extra = extras[tooltip]  -- set by us before (the macro hook runs after the data hook)
  else
    local busy = right:IsShown() and right:GetText()
    if Readable(busy) and type(busy) == "string" and busy ~= "" then extra = Short(busy) end
  end
  right:SetFontObject(GameTooltipTextSmall)
  if extra then text = text .. " || " .. extra end
  right:SetText(text)
  right:SetTextColor(COLOR[1], COLOR[2], COLOR[3], COLOR[4])
  right:Show()
  changed[tooltip] = right
  extras[tooltip] = extra
  tooltip:Show()  -- resize to fit
end

local function OnTooltip(tooltip, data)
  if not enabled or type(data) ~= "table" then return end
  local kind = data.type
  if not Readable(kind) then return end
  local id
  if kind == T.Unit then
    id = NpcID(data.guid)
  elseif TYPES[kind] then
    id = data.id
    if not Readable(id) then id = nil end
  end
  if type(id) == "number" and id > 0 then AddID(tooltip, tostring(id)) end
end

-- The keybind of an action button right behind the name, small and faint like the ID.
local function ShowKey(tooltip, key)
  HookClear(tooltip)
  local name = tooltip:GetName()
  local left, right = _G[name .. "TextLeft1"], _G[name .. "TextRight1"]
  if not left then return end
  local fs = keyTexts[tooltip]
  if not fs then
    fs = tooltip:CreateFontString(nil, "ARTWORK", "GameTooltipTextSmall")
    keyTexts[tooltip] = fs
  end
  fs:ClearAllPoints()
  fs:SetPoint("LEFT", left, "RIGHT", 6, 0)
  fs:SetText(key)
  fs:SetTextColor(COLOR[1], COLOR[2], COLOR[3], COLOR[4])
  fs:Show()
  -- Room for name + key + ID, so the key never runs into the ID.
  local nameWidth = left:GetStringWidth()
  if Readable(nameWidth) and tooltip.SetMinimumWidth then
    local need = nameWidth + 6 + fs:GetStringWidth() + 22
    if right and right:IsShown() then need = need + right:GetStringWidth() + 16 end
    tooltip:SetMinimumWidth(math.ceil(need))
    widened[tooltip] = true
  end
  tooltip:Show()
end

-- Action buttons: the keybind behind the name, macros get a red "m | " and the ID of the spell /
-- item the macro shows: "Name T        m | 12345 | PvP".
-- Runs after the tooltip data hook, so it replaces what that one put there.
local function OnAction(tooltip, action)
  if not enabled or tooltip:NumLines() == 0 then return end  -- empty slot: no tooltip
  local spell, isMacro, item = LaifUI.ActionSpell(action)
  local id = spell or item
  local key = LaifUI.ActionSlotKey and LaifUI.ActionSlotKey(action)
  local text
  if isMacro then
    text = id and (MACRO_MARK .. " || " .. id) or MACRO_MARK
  elseif id then
    text = tostring(id)
  end
  if text then AddID(tooltip, text) end
  if key and not (tooltip.IsForbidden and tooltip:IsForbidden()) then ShowKey(tooltip, key) end
end

local hooked = false
local function Hook()
  if hooked or not (TooltipDataProcessor and TooltipDataProcessor.AddTooltipPostCall) then return end
  hooked = true
  local function PostCall(tooltip, data) pcall(OnTooltip, tooltip, data) end
  if GameTooltip and GameTooltip.SetAction then
    hooksecurefunc(GameTooltip, "SetAction", function(tooltip, action) pcall(OnAction, tooltip, action) end)
  end
  if TooltipDataProcessor.AllTypes then
    TooltipDataProcessor.AddTooltipPostCall(TooltipDataProcessor.AllTypes, PostCall)
  else
    for _, v in pairs(T) do TooltipDataProcessor.AddTooltipPostCall(v, PostCall) end
  end
end

local function Apply(isEnabled)
  enabled = isEnabled
  if enabled then Hook() end
end

LaifUI.RegisterModule({
  key      = MODULE,
  category = "interface",
  label    = L["TID_LABEL"],
  tooltip  = L["TID_TOOLTIP"],
  default  = true,
  Apply    = Apply,
})
