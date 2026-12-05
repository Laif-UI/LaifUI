local addonName, ns = ...
local L = ns.L

-- Profession Knowledge module: settings, slash commands, minimap button and the
-- module switch. Data.lua holds the treasures, MapPins.lua the pins, Panel.lua
-- the collection panel.

local MODULE = "professionKnowledge"
local ICON   = "Interface\\AddOns\\" .. addonName .. "\\Media\\LaifUI"
local LDB_NAME = "LaifUI_ProfessionKnowledge"

-- Settings live in LaifUIDB.professionKnowledgeSettings (account-wide);
-- LaifUIDB.professionKnowledge itself is the module switch.
local DB_DEFAULTS = {
  worldPins = true,      -- treasure pins on the world map
  minimapPins = true,    -- treasure pins on the minimap
  pinsAllProfs = false,  -- pins for professions this character has not learned
}

local function InitDB()
  -- Settings of Laif UI 1.3 / 1.4, saved under the module's earlier key.
  if LaifUIDB.professionTrackerSettings and not LaifUIDB.professionKnowledgeSettings then
    LaifUIDB.professionKnowledgeSettings = LaifUIDB.professionTrackerSettings
  end
  LaifUIDB.professionTrackerSettings = nil
  local db = LaifUIDB.professionKnowledgeSettings
  if type(db) ~= "table" then
    db = {}
    LaifUIDB.professionKnowledgeSettings = db
  end
  for k, v in pairs(DB_DEFAULTS) do
    if db[k] == nil then db[k] = v end
  end
  if type(db.minimap) ~= "table" then db.minimap = { hide = false, minimapPos = 137 } end
  ns.PKDB = db
end

-------------------------------------------------------------------------------
-- Settings page ("Laif UI -> Profession Knowledge")
-------------------------------------------------------------------------------
local page = LaifUI.CreatePage(L["PK_LABEL"])
local function ModuleOn() return ns.pkEnabled end

local function PinOption(key)
  return function() return ns.PKDB and ns.PKDB[key] end,
    function(value)
      ns.PKDB[key] = value
      ns.InvalidatePins()
    end
end

page:Header(L["PK_PAGE_PINS"])
local get, set = PinOption("worldPins")
page:Check(L["PK_OPT_WORLDPINS"], L["PK_OPT_WORLDPINS_TIP"], get, set, { enabledIf = ModuleOn })
get, set = PinOption("minimapPins")
page:Check(L["PK_OPT_MINIMAPPINS"], L["PK_OPT_MINIMAPPINS_TIP"], get, set, { enabledIf = ModuleOn })
get, set = PinOption("pinsAllProfs")
page:Check(L["PK_OPT_PINSALL"], L["PK_OPT_PINSALL_TIP"], get, set, { enabledIf = ModuleOn })

page:Header(L["PK_PAGE_PANEL"])
page:Text(L["PK_PAGE_PANEL_NOTE"])
page:Check(L["PK_OPT_MINIMAPBUTTON"], L["PK_OPT_MINIMAPBUTTON_TIP"],
  function() return ns.PKDB and not ns.PKDB.minimap.hide end,
  function(value) ns.SetMinimapButtonShown(value) end,
  { enabledIf = ModuleOn })

local function OpenSettings()
  LaifUI.OpenPage(page)
end
ns.OpenSettings = OpenSettings  -- the "Settings" button of the collection panel

-------------------------------------------------------------------------------
-- Slash commands
-------------------------------------------------------------------------------
local function OnOff(value) return value and L["PK_ON"] or L["PK_OFF"] end

local function PrintHelp()
  local db = ns.PKDB
  LaifUI.Print(L["PK_HELP_HEADER"])
  print("|cff00ccff/lpk|r               " .. L["PK_HELP_OPEN"])
  print("|cff00ccff/lpk map|r           " .. string.format(L["PK_HELP_MAP"], OnOff(db.worldPins)))
  print("|cff00ccff/lpk minimap|r       " .. string.format(L["PK_HELP_MINIMAP"], OnOff(db.minimapPins)))
  print("|cff00ccff/lpk pins all|r      " .. string.format(L["PK_HELP_PINS_ALL"], OnOff(db.pinsAllProfs)))
  print("|cff00ccff/lpk config|r        " .. L["PK_HELP_CONFIG"])
  print("|cff00ccff/lpk help|r          " .. L["PK_HELP_HELP"])
end

local TOGGLES = {
  ["map"]      = { key = "worldPins",    msg = "PK_PINS_WORLD_TOGGLE" },
  ["minimap"]  = { key = "minimapPins",  msg = "PK_PINS_MINIMAP_TOGGLE" },
  ["pins all"] = { key = "pinsAllProfs", msg = "PK_PINS_ALL_TOGGLE" },
}

SLASH_LAIFUIPK1 = "/lpk"
SLASH_LAIFUIPK2 = "/laifprof"
SlashCmdList["LAIFUIPK"] = function(msg)
  local arg = msg and msg:lower():match("^%s*(.-)%s*$") or ""
  if not ns.pkEnabled then
    LaifUI.Print(L["PK_DISABLED"])
    LaifUI.OpenSettings()
    return
  end
  local toggle = TOGGLES[arg]
  if arg == "" then
    ns.TogglePanel()
  elseif toggle then
    ns.PKDB[toggle.key] = not ns.PKDB[toggle.key]
    ns.InvalidatePins()
    page:Refresh()
    LaifUI.Print(string.format(L[toggle.msg], OnOff(ns.PKDB[toggle.key])))
  elseif arg == "config" then
    OpenSettings()
  else
    PrintHelp()
  end
end

-------------------------------------------------------------------------------
-- Minimap button (LibDataBroker + LibDBIcon) and addon compartment
-------------------------------------------------------------------------------
-- Left click: the Laif UI settings; right click: the collection panel.
local function OnButtonClick(button)
  if button == "RightButton" and ns.pkEnabled then
    ns.TogglePanel()
  else
    LaifUI.ToggleSettings()
  end
end

local LibDBIcon = LibStub("LibDBIcon-1.0")
local registered = false

-- Created on the first enable: with the module off from the start there is no
-- button and no compartment entry at all.
local function RegisterButtons()
  if registered then return end
  registered = true
  local ldb = LibStub("LibDataBroker-1.1"):NewDataObject(LDB_NAME, {
    type  = "data source",
    label = L["ADDON_NAME"],
    icon  = ICON,
    OnClick = function(_, button) OnButtonClick(button) end,
    OnTooltipShow = function(tt)
      tt:AddLine(L["PK_MINIMAP_TOOLTIP_TITLE"], 1, 0.82, 0)
      tt:AddLine(L["PK_MINIMAP_TOOLTIP_LEFT"],  1, 1, 1)
      tt:AddLine(L["PK_MINIMAP_TOOLTIP_RIGHT"], 1, 1, 1)
      tt:AddLine(L["PK_MINIMAP_TOOLTIP_DRAG"],  0.6, 0.6, 0.6)
    end,
  })
  LibDBIcon:Register(LDB_NAME, ldb, ns.PKDB.minimap)
  -- The compartment has no way to remove an entry: while the module is off a
  -- click opens the Laif UI settings instead.
  if AddonCompartmentFrame and AddonCompartmentFrame.RegisterAddon then
    AddonCompartmentFrame:RegisterAddon({
      text                = L["ADDON_NAME"],
      icon                = ICON,
      notCheckable        = true,
      registerForAnyClick = true,
      func = function(_, menuInputData)
        OnButtonClick(menuInputData and menuInputData.buttonName)
      end,
    })
  end
end

local function UpdateButton()
  if not registered then return end
  if ns.pkEnabled and not ns.PKDB.minimap.hide then
    LibDBIcon:Show(LDB_NAME)
  else
    LibDBIcon:Hide(LDB_NAME)
  end
end

-- LibDBIcon keeps the state in minimap.hide.
function ns.SetMinimapButtonShown(shown)
  ns.PKDB.minimap.hide = not shown
  UpdateButton()
end

-------------------------------------------------------------------------------
-- Module
-------------------------------------------------------------------------------
local precached = false

local function Apply(enabled)
  if not ns.PKDB then InitDB() end
  ns.pkEnabled = enabled
  if enabled then
    if not precached then
      precached = true
      ns.PrecacheTrackerItems()
    end
    RegisterButtons()
  else
    ns.HidePanel()
  end
  UpdateButton()
  ns.SetPinsActive(enabled)
  page:Refresh()
end

LaifUI.RegisterModule({
  key       = MODULE,
  category  = "character",
  label     = L["PK_LABEL"],
  tooltip   = L["PK_TOOLTIP"],
  default   = true,
  page      = page,
  Apply     = Apply,
})
