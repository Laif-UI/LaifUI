local addonName, ns = ...

-- Laif UI core: account-wide settings and the "Laif UI" options page.
-- Modules register themselves with LaifUI.RegisterModule and show up there as
-- on/off switches (plus optional sub-options); modules with many settings add
-- their own page under it (Pages.lua).

LaifUI = LaifUI or {}
local LaifUI = LaifUI

LaifUI.L = ns.L
local L = ns.L

local modules, moduleByKey = {}, {}

-- Chat messages of Laif UI, marked with its name in its blue.
function LaifUI.Print(msg)
  DEFAULT_CHAT_FRAME:AddMessage(L["ADDON_NAME_COLORED"] .. ": " .. tostring(msg))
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

-- Mark of PvP gear, shown in its own font string above the track letter.
LaifUI.PVP_MARK = "|cffff4040PvP|r"

-- Your interrupt: cast bar colors (Arena Frames, Kick Cast Bars).
-- Green = ready, grey = on cooldown, orange = no interrupt known.
LaifUI.KICK_READY = { 0.25, 0.8, 0.25 }
LaifUI.KICK_CD    = { 0.55, 0.55, 0.55 }
LaifUI.KICK_NONE  = { 1, 0.7, 0.1 }

local KICKS = {
  2139, 1766, 6552, 57994, 47528, 183752, 106839, 78675, 147362, 187707,
  116705, 96231, 15487, 351338, 19647, 132409,
}

-- The color is worked out once per cooldown change (not per cast bar); modules that
-- color bars register with LaifUI.OnKickChanged and repaint only when it changes.
local kickSpell, kickScanned, kickColor
local kickListeners = {}

local function FindKick()
  kickScanned = true
  kickSpell = nil
  for _, id in ipairs(KICKS) do
    if (IsPlayerSpell and IsPlayerSpell(id)) or (IsSpellKnown and (IsSpellKnown(id) or IsSpellKnown(id, true))) then
      kickSpell = id
      return
    end
  end
end

local function ComputeKick()
  if not kickScanned then FindKick() end
  if not kickSpell then return LaifUI.KICK_NONE end
  local info = C_Spell.GetSpellCooldown(kickSpell)
  local active, gcd = info and info.isActive, info and info.isOnGCD
  if issecretvalue and (issecretvalue(active) or issecretvalue(gcd)) then return LaifUI.KICK_READY end
  if active and not gcd then return LaifUI.KICK_CD end
  return LaifUI.KICK_READY
end

-- A cooldown running out on its own fires no event: while the interrupt is on
-- cooldown, one timer checks again when it should be ready.
local kickTimerToken, kickReadyAt = 0, nil
local UpdateKick
local function ScheduleKickReady()
  local info = kickSpell and C_Spell.GetSpellCooldown(kickSpell)
  local start, duration = info and info.startTime, info and info.duration
  if type(start) ~= "number" or type(duration) ~= "number"
    or (issecretvalue and (issecretvalue(start) or issecretvalue(duration))) then return end
  local readyAt = start + duration
  local left = readyAt - GetTime()
  if left <= 0 or readyAt == kickReadyAt then return end  -- already scheduled
  kickReadyAt = readyAt
  kickTimerToken = kickTimerToken + 1
  local token = kickTimerToken
  C_Timer.After(left + 0.05, function() if token == kickTimerToken then UpdateKick() end end)
end

function UpdateKick()
  local color = ComputeKick()
  if color == LaifUI.KICK_CD then ScheduleKickReady() end
  if color == kickColor then return end
  kickColor = color
  for _, fn in ipairs(kickListeners) do fn(color) end
end

local kickEvents = CreateFrame("Frame")
kickEvents:SetScript("OnEvent", function(_, event)
  if event == "SPELLS_CHANGED" then FindKick() end
  -- Only while something listens (registered by OnKickChanged).
  if #kickListeners > 0 then UpdateKick() end
end)
kickEvents:RegisterEvent("SPELLS_CHANGED")

-- Worked out fresh (one API call) when a bar starts a cast, so it is never stale.
function LaifUI.KickColor()
  UpdateKick()
  return kickColor
end

function LaifUI.OnKickChanged(fn)
  kickListeners[#kickListeners + 1] = fn
  kickEvents:RegisterEvent("SPELL_UPDATE_COOLDOWN")
end

-- What an action slot casts: spell ID (or nil), whether it is a macro, item ID (or nil).
-- For a macro: the spell / item it shows (#showtooltip) and casts right now.
local function ReadableValue(v) return v ~= nil and not (issecretvalue and issecretvalue(v)) end
function LaifUI.ActionSpell(action)
  if not ReadableValue(action) or not action or action == 0 then return nil end
  local ok, kind, id, subType = pcall(GetActionInfo, action)
  if not ok or not ReadableValue(id) or not ReadableValue(kind) then return nil end
  if kind == "spell" then return id, false end
  if kind == "item" then return nil, false, id end
  if kind ~= "macro" then return nil end
  -- Newer clients give what the macro shows directly: (macro, spell ID, "spell") or
  -- (macro, item ID, "item"); otherwise id is the macro index.
  if subType == "spell" then return id, true end
  if subType == "item" then return nil, true, id end
  local spell, item
  local ok2, s = pcall(GetMacroSpell, id)
  if ok2 and ReadableValue(s) then spell = s end
  if not spell then
    local ok3, _, link = pcall(GetMacroItem, id)
    if ok3 and ReadableValue(link) and link and C_Item and C_Item.GetItemInfoInstant then
      item = C_Item.GetItemInfoInstant(link)
    end
  end
  return spell, true, item
end

-- Alpha from a boolean that may be secret (WoW 12) or nil: secret values go to the
-- widget (it may read them), plain ones are tested here.
function LaifUI.AlphaIf(region, value)
  if issecretvalue and issecretvalue(value) then
    region:SetAlphaFromBoolean(value, 1, 0)
  else
    region:SetAlpha(value and 1 or 0)
  end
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
  { key = "frames",    label = "CAT_FRAMES" },
  { key = "combat",    label = "CAT_COMBAT" },
  { key = "dungeons",  label = "CAT_DUNGEONS" },
  { key = "pvp",       label = "CAT_PVP" },
  { key = "character", label = "CAT_CHARACTER" },
}

LaifUI.CATEGORIES = CATEGORIES
LaifUI.categoryPages = {}  -- category key -> its page

-- Registered modules in registration order (read by the documentation page).
function LaifUI.GetModules() return modules end

-- A module that errors must not stop the others: the error is reported, the rest runs.
local function ApplyModule(def, enabled)
  local ok, err = pcall(def.Apply, enabled)
  if not ok then geterrorhandler()(err) end
end

local mainPage = LaifUI.CreateMainPage(L["ADDON_NAME_COLORED"])  -- blue in Esc > Options > AddOns
LaifUI.mainPage = mainPage
mainPage.navTitle = L["CAT_GENERAL"]  -- navigation: "General" below the "Laif UI" heading
mainPage.heading:SetText(L["CAT_GENERAL"])

-- One card per module: its switch (name) with a "?" (its entry in the documentation)
-- and a link to its own page if it has one, a short description below, then its
-- options. Buttons of one module sit side by side in one row.
local function AddModuleRows(page, def)
  page:BeginCard()
  local row = page:Check(def.label, def.tooltip,
    function() return LaifUI.IsEnabled(def.key) end,
    function(value)
      LaifUIDB[def.key] = value
      ApplyModule(def, value)
      if def.page then def.page:Refresh() end
    end,
    { title = true, tipTitle = def.label })
  local help = LaifUI.CreateButton(row, "?", 22, 20, L["DOC_OPEN_TIP"])
  help.tipTitle = L["DOC_TITLE"]
  help:SetScript("OnClick", function() LaifUI.OpenDocs(def.key) end)
  if def.page then
    local link = LaifUI.CreateButton(row, L["SETTINGS_LINK"], nil, 20)
    link:SetPoint("RIGHT", 0, 0)
    link:SetScript("OnClick", function() LaifUI.OpenPage(def.page) end)
    help:SetPoint("RIGHT", link, "LEFT", -6, 0)
  else
    help:SetPoint("RIGHT", 0, 0)
  end
  if def.tooltip then
    page:Text(def.tooltip, { font = LaifUI.FONTS.desc, indent = 0, maxLines = 2, height = "auto" })
  end
  local function ModuleOn() return LaifUI.IsEnabled(def.key) end
  local function Changed(opt)
    if def.OnOptionChanged then def.OnOptionChanged(opt.key) end
  end
  local buttons = {}
  for _, opt in ipairs(def.options or {}) do
    local optKey = def.key .. "." .. opt.key
    if opt.type == "slider" then
      page:Slider(opt.label, opt.tooltip, opt.min, opt.max, opt.step or 1,
        function() return LaifUI.GetOption(def.key, opt.key) end,
        function(value) LaifUIDB[optKey] = value Changed(opt) end,
        { indent = 1, format = opt.format, enabledIf = ModuleOn })
    elseif opt.type == "button" then
      buttons[#buttons + 1] = { text = opt.label, tooltip = opt.tooltip, width = opt.width,
        onClick = function() if ModuleOn() then opt.onClick() end end }
    else
      page:Check(opt.label, opt.tooltip,
        function() return LaifUI.GetOption(def.key, opt.key) end,
        function(value) LaifUIDB[optKey] = value Changed(opt) end,
        { indent = 1, small = true, enabledIf = ModuleOn })
    end
  end
  if #buttons > 0 then
    page:Space(4)
    local made = { page:Buttons(buttons, { indent = 1 }) }
    page:OnRefresh(function()
      for _, b in ipairs(made) do b:SetEnabled(ModuleOn()) end
    end)
  end
  page:EndCard()
end

local function BuildOptions()
  LaifUI.version = C_AddOns.GetAddOnMetadata(addonName, "Version") or "?"
  mainPage.subtitle:SetText("v" .. LaifUI.version)

  -- Welcome line with the way to the documentation, above the modules of "General".
  mainPage:Text(L["MAIN_INTRO"], { font = LaifUI.FONTS.normal, height = "auto" })
  mainPage:Buttons({ { text = L["DOC_OPEN"], onClick = function() LaifUI.OpenDocs() end } })
  mainPage:Space(8)

  local byCategory = {}
  local known = {}
  for _, cat in ipairs(CATEGORIES) do known[cat.key] = true end
  for _, def in ipairs(modules) do
    local cat = known[def.category] and def.category or "general"
    byCategory[cat] = byCategory[cat] or {}
    table.insert(byCategory[cat], def)
  end
  -- One page per category ("General" is the main page); module pages below it.
  local order = {}
  for _, cat in ipairs(CATEGORIES) do
    local list = byCategory[cat.key]
    if list then
      local page = cat.key == "general" and mainPage or LaifUI.CreatePage(L[cat.label])
      page.navGroup, page.navIndent = cat.key, 0
      LaifUI.categoryPages[cat.key] = page
      order[#order + 1] = cat.key
      for _, def in ipairs(list) do
        AddModuleRows(page, def)
        if def.page then def.page.navGroup, def.page.navIndent = cat.key, 1 end
      end
    end
  end
  LaifUI.BuildDocs()
  order[#order + 1] = "help"  -- documentation last
  LaifUI.SortPages(order)

  -- The settings live in an own window (Pages.lua). Esc > Options > AddOns only shows
  -- an entry with a button that opens it.
  local stub = CreateFrame("Frame")
  stub.name = mainPage.title
  local heading = stub:CreateFontString(nil, "ARTWORK", LaifUI.FONTS.title)
  heading:SetPoint("TOPLEFT", 16, -16)
  heading:SetText(mainPage.title)
  local note = stub:CreateFontString(nil, "ARTWORK", LaifUI.FONTS.normal)
  note:SetPoint("TOPLEFT", heading, "BOTTOMLEFT", 0, -12)
  note:SetWidth(520)
  note:SetJustifyH("LEFT")
  note:SetText(L["SETTINGS_STUB_NOTE"])
  local button = LaifUI.CreateButton(stub, L["SETTINGS_OPEN_WINDOW"], 240, 26)
  button:SetPoint("TOPLEFT", note, "BOTTOMLEFT", 0, -12)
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
    LaifUIDB.diagLog = nil  -- left by a test version (1.26.0 development)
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
