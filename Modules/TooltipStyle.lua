local addonName, ns = ...
local L = ns.L

-- Tooltip style
-- * No border: the corner / edge pieces of the tooltip's border (NineSlice) are made
--   invisible, the background stays. Blizzard re-applies the border layout when a
--   tooltip is shown, so it is hidden again on every show.
-- * Flat health bar: the health bar below unit tooltips gets a flat texture instead of
--   the gradient, with a dark background.
-- * Item level of players in brackets behind their name.
-- * The faction line ("Alliance" / "Horde") in the faction's color.
-- Only the look of the tooltips is changed (alpha, texture); no tooltip code is touched.

local MODULE = "tooltipStyle"
local TOOLTIPS = { "GameTooltip", "ItemRefTooltip", "ShoppingTooltip1", "ShoppingTooltip2",
  "EmbeddedItemTooltip", "GameTooltipTooltip", "SmallTextTooltip", "LibDBIconTooltip" }
local FLAT = "Interface\\Buttons\\WHITE8X8"

local enabled = false
local hooked = {}
local barTexture        -- Blizzard's health bar texture (to restore)
local barBackground

local function Opt(key)
  return enabled and LaifUI.GetOption(MODULE, key)
end

local function Forbidden(frame)
  return frame.IsForbidden and frame:IsForbidden()
end

local function StyleBorder(tooltip)
  -- Some tooltips are forbidden to addons (e.g. shown by world map widgets): hands off.
  if type(tooltip) ~= "table" or Forbidden(tooltip) then return end
  local ns9 = tooltip.NineSlice
  if type(ns9) ~= "table" or Forbidden(ns9) or not ns9.GetRegions then return end
  local alpha = Opt("noBorder") and 0 or 1
  for _, region in ipairs({ ns9:GetRegions() }) do
    if region ~= ns9.Center and region.SetAlpha then region:SetAlpha(alpha) end
  end
end

local function StyleHealthBar()
  local bar = GameTooltipStatusBar
  if not bar or not bar.GetStatusBarTexture then return end
  local tex = bar:GetStatusBarTexture()
  if Opt("flatHealthBar") then
    if barTexture == nil and tex then barTexture = tex:GetTexture() or false end
    bar:SetStatusBarTexture(FLAT)
    if not barBackground then
      barBackground = bar:CreateTexture(nil, "BACKGROUND", nil, -1)
      barBackground:SetAllPoints()
      barBackground:SetColorTexture(0, 0, 0, 0.6)
    end
    barBackground:Show()
  elseif barTexture ~= nil then
    if barTexture then bar:SetStatusBarTexture(barTexture) end
    barTexture = nil
    if barBackground then barBackground:Hide() end
  end
end

-------------------------------------------------------------------------------
-- Item level of players behind the name: (623). Own level directly; other players
-- are inspected on mouseover (out of combat, in range, throttled). Inspected levels
-- are saved across sessions (LaifUIItemLevels), so a known player always shows their
-- last level at once; it is refreshed on mouseover when older than REFRESH_AFTER.
-------------------------------------------------------------------------------
local INSPECT_INTERVAL = 1.5      -- seconds between inspect requests
local REFRESH_AFTER = 300         -- seconds before a saved level is inspected again
local FORGET_AFTER = 60 * 86400   -- saved levels not seen for this long are dropped
local MAX_ENTRIES = 20000         -- more saved levels than this: the oldest are dropped at login,
local KEEP_ENTRIES = 18000        -- down to this many
local issecretvalue = issecretvalue or function() return false end

local ilvlCache = {}              -- [guid] = { level, time() }; the saved table after login
local inspectGUID, lastInspect = nil, 0
local inspectEvents = CreateFrame("Frame")

local function Usable(v) return v ~= nil and not issecretvalue(v) end

-- Puts " (level)" behind the tooltip's first line; replaces an earlier one.
local function AddLevel(tooltip, level)
  local line = _G[tooltip:GetName() .. "TextLeft1"]
  local text = line and line:GetText()
  if not (level and level > 0 and Usable(text)) then return end
  local base = (tooltip.laifIlvlText == text and tooltip.laifIlvlBase) or text
  local newText = string.format("%s |cffffd100(%d)|r", base, level)
  if newText == text then return end
  line:SetText(newText)
  tooltip.laifIlvlBase, tooltip.laifIlvlText = base, newText
  tooltip:Show()  -- resize to the longer line
end

-- Name line and the class line (Name - Guild - Level - Class - Faction) in class color.
local function ColorName(tooltip, unit)
  if not Opt("classColor") then return end
  local className, class = UnitClass(unit)
  local color = Usable(class) and RAID_CLASS_COLORS and RAID_CLASS_COLORS[class]
  if not color then return end
  local prefix = tooltip:GetName() .. "TextLeft"
  local nameLine = _G[prefix .. "1"]
  if nameLine then nameLine:SetTextColor(color.r, color.g, color.b) end
  if not (Usable(className) and className ~= "") then return end
  local hex = color.colorStr or string.format("ff%02x%02x%02x", color.r * 255, color.g * 255, color.b * 255)
  local guild = GetGuildInfo(unit)
  if not Usable(guild) or guild == "" then guild = nil end
  for i = 2, tooltip:NumLines() do
    local line = _G[prefix .. i]
    local text = line and line:GetText()
    -- The class line, not the guild line (a guild name may contain the class word).
    if Usable(text) and not text:find("|c", 1, true) and not (guild and text:find(guild, 1, true)) then
      local s, e
      repeat  -- last occurrence: the class comes after the race
        local ns, ne = text:find(className, (e or 0) + 1, true)
        if ns then s, e = ns, ne end
      until not ns
      if s and LEVEL and text:find(LEVEL, 1, true) then
        -- Level and class in one line: only the class word.
        line:SetText(text:sub(1, s - 1) .. "|c" .. hex .. className .. "|r" .. text:sub(e + 1))
        return
      elseif s then
        -- Own class line (e.g. "Frost Mage"): the whole line.
        line:SetTextColor(color.r, color.g, color.b)
        return
      end
    end
  end
end

local function TooltipUnit(tooltip)
  local ok, _, unit = pcall(tooltip.GetUnit, tooltip)
  if ok and Usable(unit) then return unit end
end

local function RequestInspect(unit, guid)
  if InCombatLockdown() or GetTime() - lastInspect < INSPECT_INTERVAL then return end
  if InspectFrame and InspectFrame:IsShown() then return end  -- don't disturb Blizzard's inspect
  if not CanInspect(unit) then return end  -- too far: no INSPECT_READY, the next mouseover retries
  lastInspect = GetTime()
  inspectGUID = guid
  inspectEvents:RegisterEvent("INSPECT_READY")
  NotifyInspect(unit)
end

local function OnUnitTooltip(tooltip)
  if tooltip ~= GameTooltip then return end
  tooltip.laifIlvlText, tooltip.laifIlvlBase = nil, nil
  local unit = TooltipUnit(tooltip)
  local isPlayer = unit and UnitIsPlayer(unit)
  if not (Usable(isPlayer) and isPlayer) then return end
  ColorName(tooltip, unit)
  if not Opt("itemLevel") then return end
  if UnitIsUnit(unit, "player") then
    local _, equipped = GetAverageItemLevel()
    return AddLevel(tooltip, equipped and math.floor(equipped))
  end
  local guid = UnitGUID(unit)
  if not Usable(guid) then return end
  local cached = ilvlCache[guid]
  if cached then AddLevel(tooltip, cached[1]) end
  if not cached or time() - cached[2] > REFRESH_AFTER then RequestInspect(unit, guid) end
end

inspectEvents:SetScript("OnEvent", function(self, _, guid)
  if not Usable(guid) or guid ~= inspectGUID then return end
  self:UnregisterEvent("INSPECT_READY")
  inspectGUID = nil
  local unit = TooltipUnit(GameTooltip)
  local function Is(u)
    local g = u and UnitGUID(u)
    return Usable(g) and g == guid
  end
  local found = (Is(unit) and unit) or (Is("mouseover") and "mouseover") or nil
  local level = found and C_PaperDollInfo.GetInspectItemLevel(found)
  if Usable(level) and level > 0 then
    ilvlCache[guid] = { math.floor(level), time() }
    if unit == found and enabled and Opt("itemLevel") then AddLevel(GameTooltip, ilvlCache[guid][1]) end
  end
  if not (InspectFrame and InspectFrame:IsShown()) then ClearInspectPlayer() end
end)

-- "Alliance" / "Horde" line of unit tooltips in the faction's color.
local FACTION_COLORS = {}
local function AddFactionColor(text, index)
  local color = PLAYER_FACTION_COLORS and PLAYER_FACTION_COLORS[index]
  if type(text) == "string" and color then FACTION_COLORS[text] = color end
end
AddFactionColor(FACTION_HORDE, 0)
AddFactionColor(FACTION_ALLIANCE, 1)

local function ColorFaction(tooltip)
  if tooltip ~= GameTooltip or not Opt("factionColor") then return end
  for i = 2, tooltip:NumLines() do
    local line = _G["GameTooltipTextLeft" .. i]
    local text = line and line:GetText()
    local color = Usable(text) and FACTION_COLORS[text]
    if color then
      line:SetTextColor(color.r, color.g, color.b)
      return
    end
  end
end

local tooltipHooked = false
local function HookUnitTooltip()
  if tooltipHooked or not (TooltipDataProcessor and Enum.TooltipDataType) then return end
  tooltipHooked = true
  TooltipDataProcessor.AddTooltipPostCall(Enum.TooltipDataType.Unit, function(tooltip)
    if not enabled then return end
    ColorFaction(tooltip)
    OnUnitTooltip(tooltip)
  end)
end

-- Every other tooltip (addons, minimap buttons, ...): all GameTooltips share one
-- method table, so a post-hook on its Show reaches them all; Blizzard's style
-- function re-applies the border, so it is hooked too.
local globalHooked = false
local function HookAllTooltips()
  if globalHooked then return end
  globalHooked = true
  local function OnShown(tooltip) if enabled then StyleBorder(tooltip) end end
  local methods = GameTooltip and getmetatable(GameTooltip)
  methods = methods and methods.__index
  if type(methods) == "table" and methods.Show then hooksecurefunc(methods, "Show", OnShown) end
  if SharedTooltip_SetBackdropStyle then hooksecurefunc("SharedTooltip_SetBackdropStyle", OnShown) end
end

local function ApplyAll()
  HookUnitTooltip()
  HookAllTooltips()
  for _, name in ipairs(TOOLTIPS) do
    local tooltip = _G[name]
    if tooltip and tooltip.HookScript then
      if not hooked[tooltip] then
        hooked[tooltip] = true
        tooltip:HookScript("OnShow", function(self) if enabled then StyleBorder(self) end end)
      end
      StyleBorder(tooltip)
    end
  end
  StyleHealthBar()
end

local loginFrame = CreateFrame("Frame")
loginFrame:RegisterEvent("PLAYER_LOGIN")
loginFrame:SetScript("OnEvent", function(self)
  self:UnregisterAllEvents()
  -- Saved item levels (SavedVariables are loaded by now); old entries are dropped.
  if type(LaifUIItemLevels) ~= "table" then LaifUIItemLevels = {} end
  local now, count = time(), 0
  for guid, entry in pairs(LaifUIItemLevels) do
    if type(entry) ~= "table" or not entry[2] or now - entry[2] > FORGET_AFTER then
      LaifUIItemLevels[guid] = nil
    else
      count = count + 1
    end
  end
  -- Above MAX_ENTRIES the oldest go, down to KEEP_ENTRIES (so not every login sorts).
  if count > MAX_ENTRIES then
    local guids = {}
    for guid in pairs(LaifUIItemLevels) do guids[#guids + 1] = guid end
    table.sort(guids, function(a, b) return LaifUIItemLevels[a][2] > LaifUIItemLevels[b][2] end)
    for i = KEEP_ENTRIES + 1, #guids do LaifUIItemLevels[guids[i]] = nil end
  end
  for guid, entry in pairs(ilvlCache) do LaifUIItemLevels[guid] = entry end
  ilvlCache = LaifUIItemLevels
  if enabled then ApplyAll() end
end)

local touched = false
local function Apply(isEnabled)
  enabled = isEnabled
  if not enabled and not touched then return end
  touched = true
  if IsLoggedIn() then ApplyAll() end
end

LaifUI.RegisterModule({
  key      = MODULE,
  category = "interface",
  label    = L["TT_LABEL"],
  tooltip  = L["TT_TOOLTIP"],
  default  = true,
  options  = {
    { key = "noBorder",      label = L["TT_OPT_BORDER"], tooltip = L["TT_OPT_BORDER_TIP"], default = true },
    { key = "flatHealthBar", label = L["TT_OPT_BAR"],    tooltip = L["TT_OPT_BAR_TIP"],    default = true },
    { key = "itemLevel",     label = L["TT_OPT_ILVL"],   tooltip = L["TT_OPT_ILVL_TIP"],   default = true },
    { key = "classColor",    label = L["TT_OPT_CLASS"],  tooltip = L["TT_OPT_CLASS_TIP"],  default = true },
    { key = "factionColor",  label = L["TT_OPT_FACTION"], tooltip = L["TT_OPT_FACTION_TIP"], default = true },
  },
  OnOptionChanged = function() if enabled then ApplyAll() end end,
  Apply    = Apply,
})
