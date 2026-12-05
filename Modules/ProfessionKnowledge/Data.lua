local _, ns = ...

-------------------------------------------------------------------------------
-- Shared helpers (used by MapPins.lua and Panel.lua)
-------------------------------------------------------------------------------
local GetItemNameByID = C_Item.GetItemNameByID
local RequestLoadItemDataByID = C_Item.RequestLoadItemDataByID

-- Item name, or the English fallback while the item is not cached yet.
function ns.ItemName(itemId, fallback)
  return GetItemNameByID(itemId) or fallback
end

-- Zone names never change during a session: look each one up only once.
local zoneNames = {}
function ns.ZoneName(mapID)
  local name = zoneNames[mapID]
  if not name then
    local info = C_Map.GetMapInfo(mapID)
    name = info and info.name or "?"
    zoneNames[mapID] = name
  end
  return name
end

local ProfData = {}

-- ALCHEMY
ProfData["Alchemy"] = {
  {name="Freshly Plucked Peacebloom",         id=89115, itemId=238536, map=2393, x=49.10, y=75.60, vignette=6844},
  {name="Pristine Potion",                    id=89117, itemId=238538, map=2393, x=47.80, y=51.60, vignette=6842},
  {name="Vial of Zul'Aman Oddities",          id=89114, itemId=238535, map=2437, x=40.38, y=51.08, vignette=6845},
  {name="Measured Ladle",                     id=89116, itemId=238537, map=2536, x=49.10, y=23.10, vignette=6843},
  {name="Vial of Rootlands Oddities",         id=89113, itemId=238534, map=2413, x=34.70, y=24.70, vignette=6846},
  {name="Vial of Voidstorm Oddities",         id=89112, itemId=238533, map=2444, x=41.80, y=40.50, vignette=6847},
  {name="Vial of Eversong Oddities",          id=89111, itemId=238532, map=2393, x=45.07, y=44.89, vignette=6848},
  {name="Failed Experiment",                  id=89118, itemId=238539, map=2405, x=32.80, y=43.30, vignette=6841},
}

-- BLACKSMITHING
ProfData["Blacksmithing"] = {
  {name="Sin'dorei Master's Forgemace",       id=89183, itemId=238546, map=2393, x=49.30, y=61.30, vignette=6834},
  {name="Silvermoon Blacksmith's Hammer",     id=89184, itemId=238547, map=2393, x=48.50, y=74.80, vignette=6833},
  {name="Deconstructed Forge Techniques",     id=89177, itemId=238540, map=2393, x=26.90, y=60.30, vignette=6840},
  {name="Metalworking Cheat Sheet",           id=89180, itemId=238543, map=2395, x=56.80, y=40.70, vignette=6837},
  {name="Silvermoon Smithing Kit",            id=89178, itemId=238541, map=2395, x=48.30, y=75.70, vignette=6839},
  {name="Carefully Racked Spear",             id=89179, itemId=238542, map=2536, x=33.20, y=65.80, vignette=6838},
  {name="Rutaani Floratender's Sword",        id=89182, itemId=238545, map=2413, x=66.30, y=50.80, vignette=6835},
  {name="Voidstorm Defense Spear",            id=89181, itemId=238544, map=2444, x=30.60, y=68.90, vignette=6836},
}

-- ENCHANTING
ProfData["Enchanting"] = {
  {name="Sin'dorei Enchanting Rod",           id=89107, itemId=238555, map=2395, x=63.40, y=32.60, vignette=6825},
  {name="Loa-Blessed Dust",                   id=89106, itemId=238554, map=2437, x=40.40, y=51.20, vignette=6826},
  {name="Entropic Shard",                     id=89104, itemId=238552, map=2413, x=37.70, y=65.30, vignette=6828},
  {name="Pure Void Crystal",                  id=89102, itemId=238550, map=2405, x=35.50, y=58.80, vignette=6830},
  {name="Enchanted Amani Mask",               id=89100, itemId=238548, map=2536, x=49.10, y=22.70, vignette=6832},
  {name="Primal Essence Orb",                 id=89105, itemId=238553, map=2413, x=65.80, y=50.20, vignette=6827},
  {name="Everblazing Sunmote",                id=89103, itemId=238551, map=2395, x=60.80, y=53.10, vignette=6829},
  {name="Enchanted Sunfire Silk",             id=89101, itemId=238549, map=2395, x=40.19, y=61.21, vignette=6831},
}

-- ENGINEERING
ProfData["Engineering"] = {
  {name="What To Do When Nothing Works",      id=89139, itemId=238562, map=2393, x=51.20, y=57.10, vignette=6818},
  {name="One Engineer's Junk",                id=89133, itemId=238556, map=2393, x=51.40, y=74.60, vignette=6824},
  {name="Manual of Mistakes and Mishaps",     id=89135, itemId=238558, map=2395, x=39.50, y=45.80, vignette=6822},
  {name="Offline Helper Bot",                 id=89138, itemId=238561, map=2536, x=65.10, y=34.50, vignette=6819},
  {name="Handy Wrench",                       id=89140, itemId=238563, map=2437, x=34.20, y=87.90, vignette=6817},
  {name="Expeditious Pylon",                  id=89136, itemId=238559, map=2413, x=67.90, y=49.80, vignette=6821},
  {name="Ethereal Stormwrench",               id=89137, itemId=238560, map=2444, x=54.00, y=51.00, vignette=6820},
  {name="Miniaturized Transport Skiff",       id=89134, itemId=238557, map=2444, x=29.00, y=39.20, vignette=6823},
}

-- HERBALISM
ProfData["Herbalism"] = {
  {name="Simple Leaf Pruners",                id=89160, itemId=238470, map=2393, x=49.02, y=75.93, vignette=6851},
  {name="A Spade",                            id=89158, itemId=238472, map=2395, x=64.25, y=30.46, vignette=6853},
  {name="Sweeping Harvester's Scythe",        id=89161, itemId=238469, map=2437, x=41.91, y=45.91, vignette=6850},
  {name="Harvester's Sickle",                 id=89157, itemId=238473, map=2413, x=76.10, y=51.10, vignette=6854},
  {name="Bloomed Bud",                        id=89162, itemId=238468, map=2413, x=38.32, y=67.04, vignette=6849},
  {name="Lightbloom Root",                    id=89159, itemId=238471, map=2413, x=36.66, y=25.06, vignette=6852},
  {name="Planting Shovel",                    id=89155, itemId=238475, map=2413, x=51.11, y=55.71, vignette=6856},
  {name="Peculiar Lotus",                     id=89156, itemId=238474, map=2405, x=34.68, y=56.97, vignette=6855},
}

-- INSCRIPTION
ProfData["Inscription"] = {
  {name="Songwriter's Pen",                   id=89073, itemId=238578, map=2393, x=47.59, y=50.40, vignette=6870},
  {name="Songwriter's Quill",                 id=89074, itemId=238579, map=2395, x=40.35, y=61.23, vignette=6869},
  {name="Spare Ink",                          id=89069, itemId=238574, map=2395, x=48.30, y=75.60, vignette=6814},
  {name="Leather-Bound Techniques",           id=89068, itemId=238573, map=2437, x=40.48, y=49.35, vignette=6815},
  {name="Leftover Sanguithorn Pigment",       id=89071, itemId=238576, map=2413, x=52.75, y=49.98, vignette=6872},
  {name="Intrepid Explorer's Marker",         id=89070, itemId=238575, map=2413, x=52.43, y=52.61, vignette=6813},
  {name="Void-Touched Quill",                 id=89067, itemId=238572, map=2444, x=60.70, y=84.10, vignette=6816},
  {name="Half-Baked Techniques",              id=89072, itemId=238577, map=2395, x=39.28, y=45.43, vignette=6871},
}

-- JEWELCRAFTING
ProfData["Jewelcrafting"] = {
  {name="Sin'dorei Masterwork Chisel",        id=89122, itemId=238580, map=2393, x=50.60, y=56.50, vignette=6868},
  {name="Vintage Soul Gem",                   id=89127, itemId=238585, map=2393, x=55.50, y=48.00, vignette=6811},
  {name="Poorly Rounded Vial",                id=89125, itemId=238583, map=2395, x=56.70, y=40.90, vignette=6865},
  {name="Sin'dorei Gem Faceters",             id=89129, itemId=238587, map=2395, x=39.70, y=38.80, vignette=6809},
  {name="Speculative Voidstorm Crystal",      id=89123, itemId=238581, map=2444, x=30.60, y=69.00, vignette=6867},
  {name="Ethereal Gem Pliers",                id=89128, itemId=238586, map=2444, x=54.20, y=51.20, vignette=6810},
  {name="Shattered Glass",                    id=89126, itemId=238584, map=2444, x=62.90, y=53.50, vignette=6812},
  {name="Dual-Function Magnifiers",           id=89124, itemId=238582, map=2393, x=28.60, y=46.40, vignette=6866},
}

-- LEATHERWORKING
ProfData["Leatherworking"] = {
  {name="Artisan's Considered Order",         id=89096, itemId=238595, map=2393, x=44.80, y=56.20, vignette=6861},
  {name="Bundle of Tanner's Trinkets",        id=89092, itemId=238591, map=2536, x=45.20, y=45.30, vignette=6805},
  {name="Amani Leatherworker's Tool",         id=89089, itemId=238588, map=2437, x=33.10, y=78.90, vignette=6808},
  {name="Haranir Leatherworking Knife",       id=89095, itemId=238594, map=2413, x=36.10, y=25.20, vignette=6862},
  {name="Ethereal Leatherworking Knife",      id=89090, itemId=238589, map=2405, x=34.80, y=56.90, vignette=6807},
  {name="Prestigiously Racked Hide",          id=89091, itemId=238590, map=2437, x=30.80, y=84.10, vignette=6806},
  {name="Haranir Leatherworking Mallet",      id=89094, itemId=238593, map=2413, x=51.80, y=51.30, vignette=6863},
  {name="Patterns: Beyond the Void",          id=89093, itemId=238592, map=2444, x=53.80, y=51.60, vignette=6864},
}

-- MINING
ProfData["Mining"] = {
  {name="Solid Ore Punchers",                 id=89147, itemId=238599, map=2395, x=38.00, y=45.30, vignette=6857},
  {name="Spelunker's Lucky Charm",            id=89145, itemId=238597, map=2437, x=41.90, y=46.30, vignette=6859},
  {name="Spare Expedition Torch",             id=89151, itemId=238603, map=2413, x=38.80, y=65.90, vignette=6801},
  {name="Amani Expert's Chisel",              id=89149, itemId=238601, map=2536, x=33.60, y=66.00, vignette=6803},
  {name="Star Metal Deposit",                 id=89150, itemId=238602, map=2444, x=34.27, y=76.09, vignette=6802},
  {name="Glimmering Void Pearl",              id=89148, itemId=238600, map=2444, x=28.76, y=38.56, vignette=6804},
  {name="Lost Voidstorm Satchel",             id=89146, itemId=238598, map=2444, x=54.24, y=51.59, vignette=6858},
  {name="Miner's Guide to Voidstorm",         id=89144, itemId=238596, map=2444, x=30.47, y=69.07, vignette=6860},
}

-- SKINNING
ProfData["Skinning"] = {
  {name="Sin'dorei Tanning Oil",              id=89171, itemId=238633, map=2393, x=43.13, y=55.62, vignette=6787},
  {name="Thalassian Skinning Knife",          id=89173, itemId=238635, map=2395, x=48.50, y=76.20, vignette=6785},
  {name="Amani Tanning Oil",                  id=89170, itemId=238632, map=2437, x=40.40, y=36.00, vignette=6788},
  {name="Amani Skinning Knife",               id=89172, itemId=238634, map=2437, x=33.10, y=79.00, vignette=6786},
  {name="Cadre Skinning Knife",               id=89167, itemId=238629, map=2536, x=45.00, y=44.70, vignette=6791},
  {name="Primal Hide",                        id=89168, itemId=238630, map=2413, x=69.50, y=49.20, vignette=6790},
  {name="Lightbloom Afflicted Hide",          id=89166, itemId=238628, map=2413, x=76.00, y=51.00, vignette=6792},
  {name="Voidstorm Leather Sample",           id=89169, itemId=238631, map=2444, x=45.50, y=42.40, vignette=6789},
}

-- TAILORING
ProfData["Tailoring"] = {
  {name="A Really Nice Curtain",              id=89079, itemId=238613, map=2393, x=35.80, y=61.20, vignette=6799},
  {name="Particularly Enchanting Tablecloth", id=89084, itemId=238618, map=2393, x=31.70, y=68.20, vignette=6794},
  {name="Artisan's Cover Comb",               id=89085, itemId=238619, map=2437, x=40.40, y=49.40, vignette=6793},
  {name="Sin'dorei Outfitter's Ruler",        id=89080, itemId=238614, map=2395, x=46.30, y=34.80, vignette=6798},
  {name="A Child's Stuffy",                   id=89078, itemId=238612, map=2413, x=70.50, y=50.80, vignette=6800},
  {name="Wooden Weaving Sword",               id=89081, itemId=238615, map=2413, x=69.80, y=51.00, vignette=6797},
  {name="Book of Sin'dorei Stitches",         id=89082, itemId=238616, map=2444, x=61.90, y=83.70, vignette=6796},
  {name="Satin Throw Pillow",                 id=89083, itemId=238617, map=2444, x=61.40, y=85.00, vignette=6795},
}

ns.ProfData = ProfData  -- used by MapPins.lua

-- PURCHASEABLE KNOWLEDGE BOOKS (tracked via quest completion flag)
-- Organised by profession matching ProfData keys.
local BookData = {}

-- faction=<ID>, factionName=<fallback>, renown=<required level>
-- vendor=<NPC name>, map=<uiMapId>, vx/vy=<NPC coords as %>
-- currency=<currencyID>, currencyName=<fallback> for currency-bought books

-- The Singularity (faction 2699): Void Researcher Anomander – Voidstorm map=2405 @ 52.4,72.8
-- Silvermoon Court  (faction 2710): Caeris Fairdawn        – Eversong Woods map=2395 @ 43.4,47.4
-- Amani Tribe       (faction 2696): Magovu                 – Zul'Aman map=2437 @ 45.8,65.8
-- Echo of Abundance currency:       Chel the Chip          – Zul'Aman map=2437 @ 31.6,26.2

BookData["Alchemy"] = {
  {name="Beyond the Event Horizon: Alchemy",       itemId=262645, id=93794,
   faction=2699, factionName="The Singularity", renown=9,
   vendor="Void Researcher Anomander", map=2405, vx=52.4, vy=72.8},
}
BookData["Blacksmithing"] = {
  {name="Beyond the Event Horizon: Blacksmithing", itemId=262644, id=93795,
   faction=2699, factionName="The Singularity", renown=9,
   vendor="Void Researcher Anomander", map=2405, vx=52.4, vy=72.8},
}
BookData["Enchanting"] = {
  {name="Skill Issue: Enchanting",                 itemId=257600, id=92374,
   faction=2710, factionName="Silvermoon Court", renown=6,
   vendor="Caeris Fairdawn", map=2395, vx=43.4, vy=47.4},
  {name="Echo of Abundance: Enchanting",           itemId=250445, id=92186,
   currency=3377, currencyName="Echo of Abundance",
   vendor="Chel the Chip", map=2437, vx=31.6, vy=26.2},
}
BookData["Engineering"] = {
  {name="Beyond the Event Horizon: Engineering",   itemId=262646, id=93796,
   faction=2699, factionName="The Singularity", renown=9,
   vendor="Void Researcher Anomander", map=2405, vx=52.4, vy=72.8},
}
BookData["Herbalism"] = {
  {name="Echo of Abundance: Herbalism",            itemId=250443, id=92174,
   currency=3377, currencyName="Echo of Abundance",
   vendor="Chel the Chip", map=2437, vx=31.6, vy=26.2},
}
BookData["Jewelcrafting"] = {
  {name="Skill Issue: Jewelcrafting",              itemId=257599, id=93222,
   faction=2710, factionName="Silvermoon Court", renown=6,
   vendor="Caeris Fairdawn", map=2395, vx=43.4, vy=47.4},
}
BookData["Leatherworking"] = {
  {name="Whisper of the Loa: Leatherworking",      itemId=250922, id=92371,
   faction=2696, factionName="Amani Tribe", renown=6,
   vendor="Magovu", map=2437, vx=45.8, vy=65.8},
}
BookData["Mining"] = {
  {name="Whisper of the Loa: Mining",              itemId=250924, id=92372,
   faction=2696, factionName="Amani Tribe", renown=6,
   vendor="Magovu", map=2437, vx=45.8, vy=65.8},
  {name="Echo of Abundance: Mining",               itemId=250444, id=92187,
   currency=3377, currencyName="Echo of Abundance",
   vendor="Chel the Chip", map=2437, vx=31.6, vy=26.2},
}
BookData["Skinning"] = {
  {name="Whisper of the Loa: Skinning",            itemId=250923, id=92373,
   faction=2696, factionName="Amani Tribe", renown=6,
   vendor="Magovu", map=2437, vx=45.8, vy=65.8},
  {name="Echo of Abundance: Skinning",             itemId=250360, id=92188,
   currency=3377, currencyName="Echo of Abundance",
   vendor="Chel the Chip", map=2437, vx=31.6, vy=26.2},
}
BookData["Tailoring"] = {
  {name="Skill Issue: Tailoring",                  itemId=257601, id=93201,
   faction=2710, factionName="Silvermoon Court", renown=6,
   vendor="Caeris Fairdawn", map=2395, vx=43.4, vy=47.4},
}

ns.BookData = BookData  -- used by Panel.lua

-- PROF DETECTION
-- The data is keyed by the English profession names; the player's professions are
-- matched by their skill line, so this works in every client language.
local SKILL_LINES = {
  [171] = "Alchemy", [164] = "Blacksmithing", [333] = "Enchanting", [202] = "Engineering",
  [182] = "Herbalism", [773] = "Inscription", [755] = "Jewelcrafting", [165] = "Leatherworking",
  [186] = "Mining", [393] = "Skinning", [197] = "Tailoring",
}
local KEY_SKILL_LINE = {}
for id, key in pairs(SKILL_LINES) do KEY_SKILL_LINE[key] = id end
local displayNames = {}  -- [English key] = name in the client's language

-- Returns { [English profession name] = iconFileID } for the learned primary professions
-- (treasures and books exist only for primary professions).
local function GetPlayerProfNames()
  local profNames = {}
  local primary = { GetProfessions() }  -- [1], [2] = primary professions (either may be nil)
  for i = 1, 2 do
    local index = primary[i]
    if index then
      local name, icon, _, _, _, _, skillLine = GetProfessionInfo(index)
      local key = SKILL_LINES[skillLine] or name
      if key then
        profNames[key] = icon or true
        if name then displayNames[key] = name end
      end
    end
  end
  return profNames
end
ns.GetPlayerProfNames = GetPlayerProfNames

-- Profession name in the client's language (also for professions not learned).
function ns.ProfDisplayName(key)
  local name = displayNames[key]
  if name then return name end
  local id = KEY_SKILL_LINE[key]
  if id and C_TradeSkillUI and C_TradeSkillUI.GetTradeSkillDisplayName then
    name = C_TradeSkillUI.GetTradeSkillDisplayName(id)
  end
  if type(name) ~= "string" or name == "" then name = key end
  displayNames[key] = name
  return name
end

-- PRE-CACHE ALL ITEM DATA (names and icons load asynchronously)
function ns.PrecacheTrackerItems()
  for _, treasures in pairs(ProfData) do
    for _, v in ipairs(treasures) do
      RequestLoadItemDataByID(v.itemId)
    end
  end
  for _, books in pairs(BookData) do
    for _, v in ipairs(books) do
      RequestLoadItemDataByID(v.itemId)
    end
  end
end

