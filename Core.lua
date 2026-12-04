local addonName, ns = ...

-- Laif UI core: account-wide settings and the "Laif UI" options page.
-- Modules register themselves with LaifUI.RegisterModule and show up there as
-- on/off switches (plus optional sub-options); modules with many settings add
-- their own page under it (Pages.lua).

LaifUI = LaifUI or {}
local LaifUI = LaifUI

LaifUI.L = ns.L
local L = ns.L

local PREFIX = "|cff00ccffLaif UI|r: "
local modules, moduleByKey = {}, {}

function LaifUI.Print(msg)
  DEFAULT_CHAT_FRAME:AddMessage(PREFIX .. msg)
end

-- Upgrade track of gear from a tooltip line ("Upgrade Level: Hero 2/6") as its first
-- letter ("H"), or nil when the line is something else.
local TRACK_PATTERN
do
  local fmt = ITEM_UPGRADE_TOOLTIP_FORMAT_STRING
  if type(fmt) == "string" and fmt:find("%%s") then
    TRACK_PATTERN = "^" .. fmt:gsub("([%(%)%.%+%-%*%?%[%]%^%$])", "%%%1")
      :gsub("%%s", "(.-)"):gsub("%%d", "(%%d+)") .. "$"
  end
end

function LaifUI.UpgradeTrackLetter(text)
  if not TRACK_PATTERN or type(text) ~= "string" or (issecretvalue and issecretvalue(text)) then return nil end
  local name = text:match(TRACK_PATTERN)
  -- First letter, UTF-8 safe.
  return name and (name:match("^[%z\1-\127\194-\244][\128-\191]*") or name)
end

-- PvP gear: its tooltip line "Equip: Increases item level to a minimum of 331 in Arenas,
-- Battlegrounds, and War Mode." (PVP_ITEM_LEVEL_TOOLTIP). Returns the PvP item level.
local PVP_PATTERN
do
  local fmt = PVP_ITEM_LEVEL_TOOLTIP
  if type(fmt) == "string" and fmt:find("%%d") then
    PVP_PATTERN = fmt:gsub("([%(%)%.%+%-%*%?%[%]%^%$])", "%%%1"):gsub("%%d", "(%%d+)")
  end
end

function LaifUI.PvPItemLevel(text)
  if not PVP_PATTERN or type(text) ~= "string" or (issecretvalue and issecretvalue(text)) then return nil end
  return tonumber(text:match(PVP_PATTERN))
end

-- Track letter -> item quality whose color it gets, lowest to highest track:
-- Explorer (de: Forscher) grey, Adventurer white, Veteran green, Champion blue,
-- Hero (de: Held) purple, Myth (de: Mythos) orange.
local TRACK_QUALITY = { E = 0, F = 0, A = 1, V = 2, C = 3, H = 4, M = 5 }

function LaifUI.UpgradeTrackColor(letter)
  local quality = letter and TRACK_QUALITY[letter]
  local color = quality and ITEM_QUALITY_COLORS and ITEM_QUALITY_COLORS[quality]
  if color then return color.r, color.g, color.b end
  return 0.85, 0.85, 0.85
end

-- Text for the track position: the track letter (colored via UpgradeTrackColor), on
-- PvP gear with a red "PvP" on a line above it (room for the item level on the right).
function LaifUI.TrackText(track, pvp)
  if not pvp then return track end
  return track and ("|cffff4040PvP|r\n" .. track) or "|cffff4040PvP|r"
end

-- Crafted gear has no upgrade track; instead its crafting rank as Blizzard's quality
-- icon (inline texture markup), or nil for items that are not crafted.
function LaifUI.CraftedQualityMarkup(link, size)
  if type(link) ~= "string" or (issecretvalue and issecretvalue(link)) then return nil end
  local GetQuality = C_TradeSkillUI and C_TradeSkillUI.GetItemCraftedQualityByItemInfo
  local ok, quality = pcall(GetQuality or nop, link)
  if not ok or type(quality) ~= "number" or quality < 1 then return nil end
  local atlas = C_Texture.GetCraftingReagentQualityChatIcon and C_Texture.GetCraftingReagentQualityChatIcon(quality)
  if not (atlas and C_Texture.GetAtlasInfo(atlas)) then
    atlas = "Professions-ChatIcon-Quality-Tier" .. quality
    if not C_Texture.GetAtlasInfo(atlas) then return nil end
  end
  size = size or 14
  return "|A:" .. atlas .. ":" .. size .. ":" .. size .. "|a"
end

-- Thin border of four edge textures. Use this instead of BackdropTemplate on
-- frames attached to Blizzard frames: Backdrop does arithmetic with the frame's
-- size in Lua on every resize, which errors when that size is a secret value.
-- Textures anchored to the frame's edges need no size in Lua at all.
LaifUIBorderMixin = {}

function LaifUIBorderMixin:SetBorderSize(size)
  self.edges.top:SetHeight(size)
  self.edges.bottom:SetHeight(size)
  self.edges.left:SetWidth(size)
  self.edges.right:SetWidth(size)
end
function LaifUIBorderMixin:SetBorderColor(r, g, b, a)
  for _, tex in pairs(self.edges) do tex:SetColorTexture(r, g, b, a or 1) end
end

local function Edge(f, p1, p2)
  local t = f:CreateTexture(nil, "BORDER")
  t:SetPoint(p1)
  t:SetPoint(p2)
  return t
end

function LaifUI.CreateBorder(parent, size)
  local f = Mixin(CreateFrame("Frame", nil, parent), LaifUIBorderMixin)
  f.edges = {
    top = Edge(f, "TOPLEFT", "TOPRIGHT"),
    bottom = Edge(f, "BOTTOMLEFT", "BOTTOMRIGHT"),
    left = Edge(f, "TOPLEFT", "BOTTOMLEFT"),
    right = Edge(f, "TOPRIGHT", "BOTTOMRIGHT"),
  }
  f:SetBorderSize(size or 1)
  f:SetBorderColor(0, 0, 0, 1)
  return f
end

-------------------------------------------------------------------------------
-- Module API
-------------------------------------------------------------------------------
-- def = {
--   key       = "queueTimer",          -- saved in LaifUIDB
--   label     = "Queue Timer",
--   category  = "dungeons",            -- section on the main page (see CATEGORIES)
--   tooltip   = "...",
--   default   = true,
--   page      = page,                  -- optional own settings page (LaifUI.CreatePage)
--   options   = { { key = "sound", label = "...", tooltip = "...", default = true }, ... },
--   Apply     = function(enabled) end,  -- called at load and on every toggle
-- }
function LaifUI.RegisterModule(def)
  modules[#modules + 1] = def
  moduleByKey[def.key] = def
  if def.options then
    def.optionByKey = {}
    for _, opt in ipairs(def.options) do def.optionByKey[opt.key] = opt end
  end
end

function LaifUI.IsEnabled(key)
  local def = moduleByKey[key]
  if not def then return false end
  local value = LaifUIDB and LaifUIDB[key]
  if value == nil then return def.default end
  return value
end

-- Sub-option of a module, saved as LaifUIDB["<module>.<option>"].
function LaifUI.GetOption(moduleKey, optionKey)
  local value = LaifUIDB and LaifUIDB[moduleKey .. "." .. optionKey]
  if value ~= nil then return value end
  local def = moduleByKey[moduleKey]
  local opt = def and def.optionByKey and def.optionByKey[optionKey]
  return opt and opt.default
end

-------------------------------------------------------------------------------
-- Options page
-------------------------------------------------------------------------------
-- Categories on the main page, in this order. Modules name theirs with def.category.
local CATEGORIES = {
  { key = "general",   label = "CAT_GENERAL" },
  { key = "interface", label = "CAT_INTERFACE" },
  { key = "combat",    label = "CAT_COMBAT" },
  { key = "dungeons",  label = "CAT_DUNGEONS" },
  { key = "character", label = "CAT_CHARACTER" },
}

-- A module that errors must not stop the others: the error is reported, the rest runs.
local function ApplyModule(def, enabled)
  local ok, err = pcall(def.Apply, enabled)
  if not ok then geterrorhandler()(err) end
end

local mainPage = LaifUI.CreateMainPage(L["ADDON_NAME_COLORED"])  -- blue in Esc > Options > AddOns
LaifUI.mainPage = mainPage

local function AddModuleRows(def)
  local label = def.label
  if def.page then
    -- Modules with many settings have their own page under "Laif UI".
    label = label .. "  |cff888888(" .. string.format(L["MORE_SETTINGS"], def.page.title) .. ")|r"
  end
  mainPage:Check(label, def.tooltip,
    function() return LaifUI.IsEnabled(def.key) end,
    function(value)
      LaifUIDB[def.key] = value
      ApplyModule(def, value)
      if def.page then def.page:Refresh() end
    end,
    { tipTitle = def.label })
  for _, opt in ipairs(def.options or {}) do
    mainPage:Check(opt.label, opt.tooltip,
      function() return LaifUI.GetOption(def.key, opt.key) end,
      function(value)
        LaifUIDB[def.key .. "." .. opt.key] = value
        if def.OnOptionChanged then def.OnOptionChanged(opt.key) end
      end,
      { indent = 1, small = true, enabledIf = function() return LaifUI.IsEnabled(def.key) end })
  end
end

local function BuildOptions()
  LaifUI.version = C_AddOns.GetAddOnMetadata(addonName, "Version") or "?"
  mainPage.subtitle:SetText("v" .. LaifUI.version)

  local byCategory, done = {}, {}
  for _, def in ipairs(modules) do
    local cat = def.category or "interface"
    byCategory[cat] = byCategory[cat] or {}
    table.insert(byCategory[cat], def)
  end
  for _, cat in ipairs(CATEGORIES) do
    done[cat.key] = true
    if byCategory[cat.key] then
      mainPage:Header(L[cat.label])
      for _, def in ipairs(byCategory[cat.key]) do AddModuleRows(def) end
    end
  end
  -- A module with an unknown category still shows up.
  for _, def in ipairs(modules) do
    if not done[def.category or "interface"] then
      if not done.other then
        done.other = true
        mainPage:Header(L["SECTION_MODULES"])
      end
      AddModuleRows(def)
    end
  end

  -- The settings live in an own window (Pages.lua). Esc > Options > AddOns only shows
  -- an entry with a button that opens it.
  local stub = CreateFrame("Frame")
  stub.name = mainPage.title
  local heading = stub:CreateFontString(nil, "ARTWORK", "GameFontNormalLarge")
  heading:SetPoint("TOPLEFT", 16, -16)
  heading:SetText(mainPage.title)
  local note = stub:CreateFontString(nil, "ARTWORK", "GameFontHighlight")
  note:SetPoint("TOPLEFT", heading, "BOTTOMLEFT", 0, -12)
  note:SetWidth(520)
  note:SetJustifyH("LEFT")
  note:SetText(L["SETTINGS_STUB_NOTE"])
  local button = CreateFrame("Button", nil, stub, "UIPanelButtonTemplate")
  button:SetSize(220, 26)
  button:SetPoint("TOPLEFT", note, "BOTTOMLEFT", 0, -12)
  button:SetText(L["SETTINGS_OPEN_WINDOW"])
  button:SetScript("OnClick", function() LaifUI.OpenSettings() end)
  local category = Settings.RegisterCanvasLayoutCategory(stub, mainPage.title)
  Settings.RegisterAddOnCategory(category)
  LaifUI.optionsCategory = category
end

function LaifUI.OpenSettings()
  LaifUI.OpenPage(mainPage)
end

-------------------------------------------------------------------------------
-- Init
-------------------------------------------------------------------------------
SLASH_LAIFUI1 = "/laifui"
SlashCmdList["LAIFUI"] = function() LaifUI.ToggleSettings() end

local events = CreateFrame("Frame")
-- Module keys renamed in later versions: old key -> new key.
local RENAMED_KEYS = {
  professionTracker = "professionKnowledge",
  disintegrateTicks = "channelTicks",
  ["disintegrateTicks.classColor"] = "channelTicks.classColor",
}

events:RegisterEvent("ADDON_LOADED")
events:SetScript("OnEvent", function(self, _, name)
  if name == addonName then
    self:UnregisterEvent("ADDON_LOADED")
    -- An older, unrelated "LaifUI" addon left AceDB profiles under the same name.
    if type(LaifUIDB) ~= "table" or LaifUIDB.profileKeys or LaifUIDB.profiles then LaifUIDB = {} end
    for old, new in pairs(RENAMED_KEYS) do
      if LaifUIDB[old] ~= nil and LaifUIDB[new] == nil then LaifUIDB[new] = LaifUIDB[old] end
      LaifUIDB[old] = nil
    end
    BuildOptions()
    for _, def in ipairs(modules) do
      ApplyModule(def, LaifUI.IsEnabled(def.key))
    end
  end
end)
