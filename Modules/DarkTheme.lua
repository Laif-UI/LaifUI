local addonName, ns = ...
local L = ns.L

-- Dark Theme: Blizzard's windows with dark borders and backgrounds.
--
-- How: Blizzard's own border pieces (NineSlice corners / edges, dialog borders),
-- window backgrounds and tabs are tinted with SetVertexColor. Nothing new is drawn
-- and nothing runs afterwards; a window is (re)tinted when it is shown, because some
-- windows re-apply their border layout then. Instead of fixed lists of texture names
-- the pieces are found in each window, so renamed or new parts are still covered.
-- Only the look is changed (no Blizzard code or data), so nothing is tainted.

local MODULE = "darkTheme"

local DEFAULTS = {
  style      = "dark",   -- "dark" | "class"
  border     = 20,       -- brightness of borders in %
  background = 45,       -- brightness of window backgrounds in %
  tabs       = true,
}

-- Windows that exist from the start.
local FRAMES = {
  "CharacterFrame", "ContainerFrameCombinedBags", "BankFrame", "MerchantFrame",
  "MailFrame", "OpenMailFrame", "SendMailFrame", "GossipFrame", "QuestFrame", "QuestLogPopupDetailFrame",
  "FriendsFrame", "PVEFrame", "GameMenuFrame", "LootFrame", "DressUpFrame", "WorldMapFrame",
  "AddonList", "ItemTextFrame", "TradeFrame", "TabardFrame", "GuildRegistrarFrame", "PetitionFrame",
  "ReadyCheckFrame", "LFGDungeonReadyDialog", "LFGListInviteDialog", "HelpFrame", "ChatConfigFrame",
  "ColorPickerFrame", "StaticPopup1", "StaticPopup2", "StaticPopup3", "StaticPopup4",
  "RolePollPopup", "LFDRoleCheckPopup", "SplashFrame",
}
-- Windows of load-on-demand Blizzard addons.
local LOD_FRAMES = {
  Blizzard_PlayerSpells               = { "PlayerSpellsFrame" },
  Blizzard_Collections                = { "CollectionsJournal", "WardrobeFrame" },
  Blizzard_EncounterJournal           = { "EncounterJournal" },
  Blizzard_Communities                = { "CommunitiesFrame" },
  Blizzard_AuctionHouseUI             = { "AuctionHouseFrame" },
  Blizzard_Professions                = { "ProfessionsFrame" },
  Blizzard_ProfessionsBook            = { "ProfessionsBookFrame" },
  Blizzard_ProfessionsCustomerOrders  = { "ProfessionsCustomerOrdersFrame" },
  Blizzard_MacroUI                    = { "MacroFrame" },
  Blizzard_InspectUI                  = { "InspectFrame" },
  Blizzard_Calendar                   = { "CalendarFrame" },
  Blizzard_ItemUpgradeUI              = { "ItemUpgradeFrame" },
  Blizzard_WeeklyRewards              = { "WeeklyRewardsFrame" },
  Blizzard_AchievementUI              = { "AchievementFrame" },
  Blizzard_TimeManager                = { "TimeManagerFrame" },
  Blizzard_ItemSocketingUI            = { "ItemSocketingFrame" },
  Blizzard_TrainerUI                  = { "ClassTrainerFrame" },
  Blizzard_GuildBankUI                = { "GuildBankFrame" },
  Blizzard_FlightMap                  = { "FlightMapFrame" },
  Blizzard_GenericTraitUI             = { "GenericTraitFrame" },
  Blizzard_ItemInteractionUI          = { "ItemInteractionFrame" },
  Blizzard_ScrappingMachineUI         = { "ScrappingMachineFrame" },
  Blizzard_DelvesDashboardUI          = { "DelvesDashboardFrame" },
}
local MAX_DEPTH = 3                 -- how deep child frames are searched for borders
local BG_KEYS = { "Bg", "TitleBg", "Background" }
local TAB_KEYS = { "Left", "Middle", "Right", "LeftActive", "MiddleActive", "RightActive",
  "LeftDisabled", "MiddleDisabled", "RightDisabled" }

local enabled = false
local original = {}   -- [texture] = { r, g, b, a } before the first tint
local hooked = {}     -- [frame] = true (OnShow hook installed)
local colors = {}     -- current border / background color

local function DB()
  if type(LaifUIDB.darkThemeSettings) ~= "table" then LaifUIDB.darkThemeSettings = {} end
  return LaifUIDB.darkThemeSettings
end

local function Get(key)
  local v = LaifUIDB and DB()[key]
  if v == nil then return DEFAULTS[key] end
  return v
end

local function UpdateColors()
  local r, g, b = 1, 1, 1
  if Get("style") == "class" then
    local _, class = UnitClass("player")
    local c = C_ClassColor and class and C_ClassColor.GetClassColor(class)
    if c then r, g, b = c.r, c.g, c.b end
  end
  local border, bg = Get("border") / 100, Get("background") / 100
  colors.border = { r * border, g * border, b * border }
  colors.bg = { r * bg, g * bg, b * bg }
end

-------------------------------------------------------------------------------
-- Tinting
-------------------------------------------------------------------------------
-- Parchment behind dark text (NPC dialogs, quests, books): stays light, or the text
-- can't be read.
local function IsParchment(tex)
  if tex == (GossipFrame and GossipFrame.Background) then return true end
  local atlas = tex.GetAtlas and tex:GetAtlas()
  if type(atlas) == "string" and (atlas:find("[Pp]archment") or atlas:find("^QuestBG")) then return true end
  local file = tex.GetTexture and tex:GetTexture()
  return type(file) == "string" and file:lower():find("parchment") ~= nil
end

local function Tint(tex, color)
  if type(tex) ~= "table" or not (tex.SetVertexColor and tex.IsObjectType and tex:IsObjectType("Texture")) then return end
  if IsParchment(tex) then
    local c = original[tex]
    if c then tex:SetVertexColor(c[1], c[2], c[3], c[4]) original[tex] = nil end
    return
  end
  if not original[tex] then original[tex] = { tex:GetVertexColor() } end
  tex:SetVertexColor(color[1], color[2], color[3])
end

local function TintRegions(frame, color)
  for _, region in ipairs({ frame:GetRegions() }) do Tint(region, color) end
end

local function SkinTabs(frame)
  local name = frame:GetName()
  local tabs = {}
  if type(frame.Tabs) == "table" then for _, t in ipairs(frame.Tabs) do tabs[#tabs + 1] = t end end
  if name then
    for i = 1, 12 do
      local tab = _G[name .. "Tab" .. i]
      if not tab then break end
      tabs[#tabs + 1] = tab
    end
  end
  for _, tab in ipairs(tabs) do
    if type(tab) == "table" then
      for _, key in ipairs(TAB_KEYS) do Tint(tab[key], colors.bg) end
    end
  end
end

local function SkinTree(frame, depth)
  if type(frame) ~= "table" or not frame.GetRegions or (frame.IsForbidden and frame:IsForbidden()) then return end
  if type(frame.NineSlice) == "table" and frame.NineSlice.GetRegions then TintRegions(frame.NineSlice, colors.border) end
  -- Dialog borders (popups, game menu): a "Border" frame with the corner / edge pieces.
  local border = frame.Border
  if type(border) == "table" and border.GetRegions and border.TopEdge then TintRegions(border, colors.border) end
  if depth == 0 then
    for _, key in ipairs(BG_KEYS) do Tint(frame[key], colors.bg) end
  end
  if depth < MAX_DEPTH then
    for _, child in ipairs({ frame:GetChildren() }) do
      if type(child) == "table" then
        if child == frame.Inset then
          for _, key in ipairs(BG_KEYS) do Tint(child[key], colors.bg) end
        end
        SkinTree(child, depth + 1)
      end
    end
  end
end

local function SkinFrame(frame)
  if not enabled then return end
  -- A window can load before PLAYER_LOGIN (Blizzard loads some addons during login).
  if not colors.border then UpdateColors() end
  local ok, err = pcall(function()
    SkinTree(frame, 0)
    if Get("tabs") then SkinTabs(frame) end
  end)
  if not ok then geterrorhandler()(err) end
end

local function Restore()
  for tex, c in pairs(original) do tex:SetVertexColor(c[1], c[2], c[3], c[4]) end
  wipe(original)
end

-------------------------------------------------------------------------------
-- Windows
-------------------------------------------------------------------------------
local function Watch(frame)
  if type(frame) ~= "table" or not frame.HookScript then return end
  if not hooked[frame] then
    hooked[frame] = true
    frame:HookScript("OnShow", SkinFrame)
  end
  SkinFrame(frame)
end

local function WatchNames(names)
  for _, name in ipairs(names) do Watch(_G[name]) end
end

-- Bag buttons (bag bar): the slot rings get the border color, the backpack (its
-- whole picture is one texture) the background color.
local BAG_SLOTS = { "CharacterBag0Slot", "CharacterBag1Slot", "CharacterBag2Slot", "CharacterBag3Slot",
  "CharacterReagentBag0Slot" }

local function SkinBagBar()
  if not enabled then return end
  if not colors.border then UpdateColors() end
  local function Button(button, color)
    if type(button) ~= "table" or not button.GetNormalTexture then return end
    Tint(button:GetNormalTexture(), color)
    if button.GetPushedTexture then Tint(button:GetPushedTexture(), color) end
  end
  for _, name in ipairs(BAG_SLOTS) do Button(_G[name], colors.border) end
  Button(_G["MainMenuBarBackpackButton"], colors.bg)
  Button(_G["BagBarExpandToggle"], colors.bg)
end

local bagBarHooked = false
local function WatchBagBar()
  local bar = _G["BagsBar"]
  if bar and not bagBarHooked then
    bagBarHooked = true
    bar:HookScript("OnShow", SkinBagBar)
  end
  SkinBagBar()
end

local function WatchAll()
  WatchBagBar()
  WatchNames(FRAMES)
  for i = 1, (NUM_CONTAINER_FRAMES or 13) do Watch(_G["ContainerFrame" .. i]) end
  for addon, names in pairs(LOD_FRAMES) do
    if C_AddOns.IsAddOnLoaded(addon) then WatchNames(names) end
  end
end

local events = CreateFrame("Frame")
events:SetScript("OnEvent", function(_, event, name)
  if event == "ADDON_LOADED" then
    if enabled and LOD_FRAMES[name] then WatchNames(LOD_FRAMES[name]) end
  elseif event == "PLAYER_LOGIN" then
    if enabled then
      UpdateColors()
      WatchAll()
    end
  end
end)
events:RegisterEvent("ADDON_LOADED")
events:RegisterEvent("PLAYER_LOGIN")

local function Refresh()
  if enabled then
    UpdateColors()
    -- New colors: back to Blizzard's, then tint the windows again.
    Restore()
    WatchAll()
  else
    Restore()
  end
end

local function Apply(isEnabled)
  enabled = isEnabled
  if IsLoggedIn() then Refresh() end
end

-------------------------------------------------------------------------------
-- Settings page
-------------------------------------------------------------------------------
local page = LaifUI.CreatePage(L["DARK_LABEL"])
local function ModuleOn() return enabled end
local function Setting(key)
  return function() return Get(key) end, function(v)
    DB()[key] = v
    if enabled then Refresh() end
  end
end

page:Text(L["DARK_PAGE_NOTE"], { font = "GameFontDisableSmall", height = 30 })
page:Header(L["DARK_PAGE_COLORS"])
local get, set = Setting("style")
page:Dropdown(L["DARK_OPT_STYLE"], nil, {
  { value = "dark", text = L["DARK_STYLE_DARK"] }, { value = "class", text = L["DARK_STYLE_CLASS"] },
}, get, set, { enabledIf = ModuleOn })
get, set = Setting("border")
page:Slider(L["DARK_OPT_BORDER"], L["DARK_OPT_BORDER_TIP"], 0, 100, 5, get, set, { format = "%d %%", enabledIf = ModuleOn })
get, set = Setting("background")
page:Slider(L["DARK_OPT_BG"], L["DARK_OPT_BG_TIP"], 0, 100, 5, get, set, { format = "%d %%", enabledIf = ModuleOn })
get, set = Setting("tabs")
page:Check(L["DARK_OPT_TABS"], L["DARK_OPT_TABS_TIP"], get, set, { enabledIf = ModuleOn })

LaifUI.RegisterModule({
  key      = MODULE,
  category = "interface",
  label    = L["DARK_LABEL"],
  tooltip  = L["DARK_TOOLTIP"],
  default  = true,
  page     = page,
  Apply    = Apply,
})
