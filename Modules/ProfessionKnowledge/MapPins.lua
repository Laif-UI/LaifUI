local _, ns = ...
local L = ns.L

-- World map + minimap pins for missing profession treasures.
-- A left click on a pin places Blizzard's own user waypoint and super-tracks it,
-- so the standard UI guides the player (map pin, distance, in-world beacon).

local PIN_ATLAS          = "VignetteLoot"
local WORLD_PIN_SIZE     = 22
local MINIMAP_PIN_SIZE   = 14
local MINIMAP_EDGE_YARDS = 1500  -- farther treasures are not drawn at the minimap edge
local MINIMAP_INTERVAL   = 0.05  -- seconds between minimap position updates

-------------------------------------------------------------------------------
-- Map geometry
-- Each uiMapID is an affine transform between map coords (0..1) and world
-- coords (yards). Built from three corners, so no assumption is made about
-- the orientation of the world axes.
-------------------------------------------------------------------------------
local geoCache = {}

local function GetGeo(mapID)
  if not mapID then return nil end
  local g = geoCache[mapID]
  if g == nil then
    g = false
    local c0, o  = C_Map.GetWorldPosFromMapPos(mapID, CreateVector2D(0, 0))
    local c1, px = C_Map.GetWorldPosFromMapPos(mapID, CreateVector2D(1, 0))
    local c2, py = C_Map.GetWorldPosFromMapPos(mapID, CreateVector2D(0, 1))
    if c0 and o and px and py and c0 == c1 and c0 == c2 then
      local ox, oy = o:GetXY()
      local ax, ay = px:GetXY()
      local bx, by = py:GetXY()
      ax, ay, bx, by = ax - ox, ay - oy, bx - ox, by - oy
      local det = ax * by - bx * ay
      if det ~= 0 then
        g = {
          cont = c0, ox = ox, oy = oy, ax = ax, ay = ay, bx = bx, by = by, det = det,
          w = math.sqrt(ax * ax + ay * ay),  -- yards per map unit (horizontal)
          h = math.sqrt(bx * bx + by * by),  -- yards per map unit (vertical)
        }
      end
    end
    geoCache[mapID] = g
  end
  return g or nil
end

-- Position (0..1) on fromMap -> position on toMap (may lie outside 0..1).
local function TranslateMapPos(fromMap, x, y, toMap)
  if fromMap == toMap then return x, y end
  local a, b = GetGeo(fromMap), GetGeo(toMap)
  if not a or not b or a.cont ~= b.cont then return nil end
  local dx = a.ox + a.ax * x + a.bx * y - b.ox
  local dy = a.oy + a.ay * x + a.by * y - b.oy
  return (dx * b.by - b.bx * dy) / b.det, (b.ax * dy - b.ay * dx) / b.det
end

-------------------------------------------------------------------------------
-- Missing treasures (cached; rebuilt after loot / profession changes)
-------------------------------------------------------------------------------
local missing = {}    -- { v = treasure, prof = "Alchemy", own = bool }
local signature      -- identifies the current set of missing treasures
local version = 0    -- bumped only when the pins actually change

-- Rebuilds the list; returns true if the set of pins changed. Most events
-- (bag updates, loot windows) change nothing, so pins are kept as they are.
local function RebuildMissing()
  if not (ns.pkEnabled and ns.PKDB) then
    -- Module off: no pins at all.
    if signature == "off" then return false end
    wipe(missing)
    signature = "off"
    return true
  end
  wipe(missing)
  local profNames = ns.GetPlayerProfNames()
  local showAll = ns.PKDB.pinsAllProfs == true
  local idSum, ownCount = 0, 0
  for profName, treasures in pairs(ns.ProfData) do
    local own = profNames[profName] and true or false
    if own or showAll then
      for _, v in ipairs(treasures) do
        if not C_QuestLog.IsQuestFlaggedCompleted(v.id) then
          missing[#missing + 1] = { v = v, prof = ns.ProfDisplayName(profName), own = own }
          idSum = idSum + v.id
          if own then ownCount = ownCount + 1 end
        end
      end
    end
  end
  local sig = #missing .. ":" .. idSum .. ":" .. ownCount
  if sig == signature then return false end
  signature = sig
  return true
end

local function ItemName(v)
  return ns.ItemName(v.itemId, v.name)
end

local ZoneName = ns.ZoneName

-------------------------------------------------------------------------------
-- Waypoints (Blizzard user waypoint + super tracking)
-------------------------------------------------------------------------------
local pendingWaypoint  -- requested in combat, placed afterwards
local activeWaypoint   -- { entry, map, x, y } of the waypoint we placed

-- City maps may not take a user waypoint: walk up to a parent that does.
local function FindPinnableMap(v)
  local mapID, x, y = v.map, v.x / 100, v.y / 100
  while mapID and mapID ~= 0 do
    if C_Map.CanSetUserWaypointOnMap(mapID) then return mapID, x, y end
    local info = C_Map.GetMapInfo(mapID)
    local parent = info and info.parentMapID
    if not parent or parent == 0 then return nil end
    x, y = TranslateMapPos(mapID, x, y, parent)
    if not x then return nil end
    mapID = parent
  end
end

local function ApplyWaypoint(entry, quiet)
  local v = entry.v
  local mapID, x, y = FindPinnableMap(v)
  if not mapID then
    LaifUI.Print("|cffff4444" .. L["PK_PIN_WAYPOINT_FAILED"] .. "|r")
    return
  end
  C_Map.SetUserWaypoint(UiMapPoint.CreateFromCoordinates(mapID, x, y))
  C_SuperTrack.SetSuperTrackedUserWaypoint(true)
  activeWaypoint = { entry = entry, map = mapID, x = x, y = y }
  if not quiet then
    LaifUI.Print("|cffffd200" .. string.format(L["PK_PIN_WAYPOINT_SET"],
      ItemName(v), ZoneName(v.map), v.x, v.y) .. "|r")
  end
end

-- Is the user waypoint on the map still the one we placed?
local function OwnWaypointActive()
  local wp = activeWaypoint
  if not wp or not C_Map.HasUserWaypoint() then return false end
  local cur = C_Map.GetUserWaypoint()
  return cur and cur.uiMapID == wp.map
    and math.abs(cur.position.x - wp.x) < 1e-3
    and math.abs(cur.position.y - wp.y) < 1e-3
end

local function RequestWaypoint(entry)
  if InCombatLockdown() then
    pendingWaypoint = entry
    LaifUI.Print("|cffffd200" .. L["PK_PIN_WAYPOINT_COMBAT"] .. "|r")
    return
  end
  ApplyWaypoint(entry)
end
ns.RequestWaypoint = RequestWaypoint  -- also used by the collection panel

-- Treasure looted: remove our waypoint (only if it is still the one we set).
local function CheckActiveWaypoint()
  local wp = activeWaypoint
  if not wp or InCombatLockdown() then return end
  if not C_QuestLog.IsQuestFlaggedCompleted(wp.entry.v.id) then return end
  activeWaypoint = nil
  if C_Map.HasUserWaypoint() then
    local cur = C_Map.GetUserWaypoint()
    if cur and cur.uiMapID == wp.map
      and math.abs(cur.position.x - wp.x) < 1e-3
      and math.abs(cur.position.y - wp.y) < 1e-3 then
      C_Map.ClearUserWaypoint()
      LaifUI.Print("|cffffd200" .. string.format(L["PK_PIN_COLLECTED"], ItemName(wp.entry.v)) .. "|r")
    end
  end
end

-------------------------------------------------------------------------------
-- Tooltip (shared by world map and minimap pins)
-------------------------------------------------------------------------------
local function PinOnEnter(self)
  local entry = self.entry
  if not entry then return end
  local v = entry.v
  GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
  GameTooltip:SetText(ItemName(v), 1, 0.82, 0)
  if entry.own then
    GameTooltip:AddLine(entry.prof, 0, 1, 0)
  else
    GameTooltip:AddLine(entry.prof .. " " .. L["PK_PIN_NOT_LEARNED"], 0.6, 0.6, 0.6)
  end
  GameTooltip:AddLine(string.format("%s  %.1f, %.1f", ZoneName(v.map), v.x, v.y), 0.68, 0.85, 0.9)
  GameTooltip:AddLine(L["PK_PIN_TOOLTIP_CLICK"], 0.6, 0.6, 0.6, true)
  GameTooltip:Show()
end

local function PinOnLeave()
  GameTooltip:Hide()
end

local function PinOnMouseUp(self, button)
  if button == "LeftButton" and self.entry then RequestWaypoint(self.entry) end
end

local function CreatePin(parent, size)
  local p = CreateFrame("Frame", nil, parent)
  p:SetSize(size, size)
  p:SetMouseMotionEnabled(true)
  p:SetMouseClickEnabled(true)
  p.tex = p:CreateTexture(nil, "ARTWORK")
  p.tex:SetAllPoints()
  p.tex:SetAtlas(PIN_ATLAS)
  p:SetScript("OnEnter", PinOnEnter)
  p:SetScript("OnLeave", PinOnLeave)
  p:SetScript("OnMouseUp", PinOnMouseUp)
  return p
end

-------------------------------------------------------------------------------
-- World map
-------------------------------------------------------------------------------
local worldLayer, worldProvider
local worldPins, worldUsed, worldKey = {}, 0, nil

-- Right clicks go through to the map (zoom out). Protected in combat.
local function PassRightClicks()
  if InCombatLockdown() then return end
  for _, p in ipairs(worldPins) do
    if not p.passes then
      p:SetPassThroughButtons("RightButton")
      p.passes = true
    end
  end
end

-- Pins keep one on-screen size at any zoom level.
local function AnchorWorldPin(p)
  local canvas = worldLayer:GetParent()
  local w, h = canvas:GetSize()
  local cs = canvas:GetScale()
  p:SetScale(1 / cs)
  p:ClearAllPoints()
  p:SetPoint("CENTER", canvas, "TOPLEFT", p.x * w * cs, -p.y * h * cs)
end

local function ClearWorld()
  for i = 1, worldUsed do
    worldPins[i]:Hide()
    worldPins[i].entry = nil
  end
  worldUsed = 0
  worldKey = nil
end

local function RescaleWorld()
  for i = 1, worldUsed do AnchorWorldPin(worldPins[i]) end
end

local function RefreshWorld()
  if not worldLayer then return end
  local mapID = WorldMapFrame:GetMapID()
  local key = (mapID or 0) .. ":" .. version
  if key == worldKey then
    RescaleWorld()  -- the map redraws often; keep pins (and a hovered tooltip)
    return
  end
  ClearWorld()
  worldKey = key
  if not ns.PKDB or ns.PKDB.worldPins == false then return end
  local info = mapID and C_Map.GetMapInfo(mapID)
  if not info or info.mapType == Enum.UIMapType.Cosmic or info.mapType == Enum.UIMapType.World then
    return
  end

  local created = false
  for _, entry in ipairs(missing) do
    local v = entry.v
    local x, y = TranslateMapPos(v.map, v.x / 100, v.y / 100, mapID)
    if x and x >= 0 and x <= 1 and y >= 0 and y <= 1 then
      worldUsed = worldUsed + 1
      local p = worldPins[worldUsed]
      if not p then
        p = CreatePin(worldLayer, WORLD_PIN_SIZE)
        worldPins[worldUsed] = p
        created = true
      end
      p.x, p.y, p.entry = x, y, entry
      p.tex:SetDesaturated(not entry.own)
      AnchorWorldPin(p)
      p:Show()
    end
  end
  if created then PassRightClicks() end
end

local function SetupWorldMap()
  if worldProvider or not WorldMapFrame then return end
  worldLayer = CreateFrame("Frame", nil, WorldMapFrame.ScrollContainer.Child)
  worldLayer:SetAllPoints()
  local levels = WorldMapFrame.GetPinFrameLevelsManager and WorldMapFrame:GetPinFrameLevelsManager()
  if levels and levels.GetValidFrameLevel then
    worldLayer:SetFrameLevel(levels:GetValidFrameLevel("PIN_FRAME_LEVEL_AREA_POI"))
  end

  worldProvider = CreateFromMixins(MapCanvasDataProviderMixin)
  worldProvider.OnMapChanged         = function() RefreshWorld() end
  worldProvider.RefreshAllData       = function() RefreshWorld() end
  worldProvider.RemoveAllData        = function() ClearWorld() end
  worldProvider.OnCanvasScaleChanged = function() RescaleWorld() end
  WorldMapFrame:AddDataProvider(worldProvider)
end

-------------------------------------------------------------------------------
-- Minimap
-------------------------------------------------------------------------------
local miniPins = {}
local miniEntries, miniMapID, miniVersion = {}, nil, nil

-- View diameters in yards per zoom level (fallback when the client has no API).
local OUTDOOR_DIAMETER = { [0] = 466 + 2 / 3, 400, 333 + 1 / 3, 266 + 2 / 3, 200, 133 + 1 / 3 }
local INDOOR_DIAMETER  = { [0] = 300, 240, 180, 120, 80, 50 }

local function MinimapRadiusYards()
  if C_Minimap and C_Minimap.GetViewRadius then
    local r = C_Minimap.GetViewRadius()
    if type(r) == "number" and r > 0 then return r end
  end
  local zoom = Minimap:GetZoom() or 0
  local t = (IsIndoors and IsIndoors()) and INDOOR_DIAMETER or OUTDOOR_DIAMETER
  return (t[zoom] or t[0]) / 2
end

local function HideMiniFrom(first)
  for i = first, #miniPins do
    if miniPins[i]:IsShown() then
      miniPins[i]:Hide()
      miniPins[i].entry = nil
    end
  end
end

local playerMapID     -- best map of the player, kept up to date by zone events
local rotateMinimap = false
local lastPX, lastPY, lastFacing, lastZoom, lastWidth, lastVersion

-- Treasure positions in the player's map, rebuilt on zone or pin changes.
local function RebuildMiniEntries()
  miniMapID, miniVersion = playerMapID, version
  wipe(miniEntries)
  if not playerMapID then return end
  for _, entry in ipairs(missing) do
    local v = entry.v
    local x, y = TranslateMapPos(v.map, v.x / 100, v.y / 100, playerMapID)
    if x then miniEntries[#miniEntries + 1] = { entry = entry, x = x, y = y } end
  end
end

local function UpdateMinimap()
  local mapID = playerMapID
  local g = GetGeo(mapID)
  local pos = g and Minimap:IsVisible() and C_Map.GetPlayerMapPosition(mapID, "player")
  if not pos then
    HideMiniFrom(1)
    lastPX = nil
    return
  end
  if miniMapID ~= mapID or miniVersion ~= version then RebuildMiniEntries() end

  local px, py = pos:GetXY()
  local facing = 0
  if rotateMinimap then
    local f = GetPlayerFacing()
    if type(f) == "number" then facing = f end
  end
  local zoom, width = Minimap:GetZoom(), Minimap:GetWidth()
  -- Standing still with the same view: nothing to move.
  if px == lastPX and py == lastPY and facing == lastFacing and zoom == lastZoom
    and width == lastWidth and version == lastVersion then
    return
  end
  lastPX, lastPY, lastFacing, lastZoom, lastWidth, lastVersion = px, py, facing, zoom, width, version

  local halfW, halfH = width / 2, Minimap:GetHeight() / 2
  local scale = halfW / MinimapRadiusYards()
  local limitX, limitY = halfW - 4, halfH - 4
  local square = GetMinimapShape and GetMinimapShape() == "SQUARE"
  local sinF, cosF = math.sin(facing), math.cos(facing)
  local maxDist2 = MINIMAP_EDGE_YARDS * MINIMAP_EDGE_YARDS

  local n = 0
  for _, me in ipairs(miniEntries) do
    local east  =  (me.x - px) * g.w
    local north = -(me.y - py) * g.h
    if east * east + north * north <= maxDist2 then
      -- Rotating minimap: facing direction points up.
      east, north = east * cosF + north * sinF, -east * sinF + north * cosF
      local sx, sy = east * scale, north * scale
      local onEdge = false
      if square then
        local m = math.max(math.abs(sx) / limitX, math.abs(sy) / limitY)
        if m > 1 then sx, sy, onEdge = sx / m, sy / m, true end
      else
        local r = math.sqrt(sx * sx + sy * sy)
        if r > limitX then sx, sy, onEdge = sx * limitX / r, sy * limitX / r, true end
      end

      n = n + 1
      local p = miniPins[n]
      if not p then
        p = CreatePin(Minimap, MINIMAP_PIN_SIZE)
        p:SetFrameLevel(Minimap:GetFrameLevel() + 20)
        miniPins[n] = p
      end
      if p.entry ~= me.entry then
        p.entry = me.entry
        p.tex:SetDesaturated(not me.entry.own)
      end
      p:ClearAllPoints()
      p:SetPoint("CENTER", Minimap, "CENTER", sx, sy)
      p:SetAlpha(onEdge and 0.5 or 1)
      p:Show()
    end
  end
  HideMiniFrom(n + 1)
end

-- The OnUpdate driver only runs while minimap pins can be shown at all:
-- option on, something missing, and the player on a map with coordinates
-- (never inside instances).
local miniDriver = CreateFrame("Frame")
miniDriver:Hide()
local miniElapsed = 0
miniDriver:SetScript("OnUpdate", function(_, elapsed)
  miniElapsed = miniElapsed + elapsed
  if miniElapsed < MINIMAP_INTERVAL then return end
  miniElapsed = 0
  UpdateMinimap()
end)

local function UpdateMinimapDriver()
  local active = ns.PKDB and ns.PKDB.minimapPins ~= false
    and #missing > 0 and GetGeo(playerMapID) ~= nil
  if active then
    lastPX = nil  -- force one redraw
    miniDriver:Show()
  else
    miniDriver:Hide()
    HideMiniFrom(1)
  end
end

local function UpdatePlayerMap()
  playerMapID = C_Map.GetBestMapForUnit("player")
  UpdateMinimapDriver()
end

-------------------------------------------------------------------------------
-- Refresh + options
-------------------------------------------------------------------------------
-- force: an option changed, so pins are rebuilt even if the treasure set is the same.
local function Invalidate(force)
  local changed = RebuildMissing()
  if changed or force then
    version = version + 1
    if worldLayer and WorldMapFrame:IsShown() then RefreshWorld() end
    UpdateMinimapDriver()
  end
  CheckActiveWaypoint()
  if ns.RefreshPanel then ns.RefreshPanel() end
end

local invalidateScheduled = false
local function ScheduleInvalidate()
  if invalidateScheduled then return end
  invalidateScheduled = true
  -- Treasure quest flags update shortly after looting.
  C_Timer.After(1, function()
    invalidateScheduled = false
    Invalidate(false)
  end)
end

-- Called by slash commands and the options panel after a setting changed.
function ns.InvalidatePins()
  Invalidate(true)
end

-------------------------------------------------------------------------------
-- Exact positions
-- Every treasure is a vignette. Within its range WoW knows the exact position:
-- the pin (and our waypoint) move there, and the position is saved account-wide
-- (PKDB.exact), so the pins are exact from then on, also on other characters.
-------------------------------------------------------------------------------
local byVignette  -- vignetteID -> treasure

local function Readable(v)
  return v ~= nil and not (issecretvalue and issecretvalue(v))
end

local function BuildVignetteIndex()
  byVignette = {}
  for _, treasures in pairs(ns.ProfData) do
    for _, v in ipairs(treasures) do
      if v.vignette then byVignette[v.vignette] = v end
    end
  end
end

-- Saved exact positions over the built-in data (x / y in percent, like the data).
local function ApplyExactPositions()
  local exact = ns.PKDB and ns.PKDB.exact
  if type(exact) ~= "table" then return end
  if not byVignette then BuildVignetteIndex() end
  for _, treasures in pairs(ns.ProfData) do
    for _, v in ipairs(treasures) do
      local e = exact[v.id]
      if type(e) == "table" and e.map and e.x and e.y then
        v.map, v.x, v.y = e.map, e.x, e.y
      end
    end
  end
end

local MOVE_THRESHOLD = 0.0002  -- in map units; smaller differences are ignored

local function ScanVignettes()
  if not (C_VignetteInfo and C_VignetteInfo.GetVignettes and ns.PKDB) then return end
  if not byVignette then BuildVignetteIndex() end
  local guids = C_VignetteInfo.GetVignettes()
  if type(guids) ~= "table" then return end
  local changed = false
  for _, guid in ipairs(guids) do
    if Readable(guid) then
      local info = C_VignetteInfo.GetVignetteInfo(guid)
      local id = info and info.vignetteID
      local v = Readable(id) and byVignette[id]
      if v and not C_QuestLog.IsQuestFlaggedCompleted(v.id) then
        local pos = C_VignetteInfo.GetVignettePosition(guid, v.map)
        local x, y
        if pos then x, y = pos:GetXY() end
        if Readable(x) and Readable(y) and x > 0 and y > 0 and x < 1 and y < 1
          and (math.abs(x * 100 - v.x) / 100 > MOVE_THRESHOLD or math.abs(y * 100 - v.y) / 100 > MOVE_THRESHOLD) then
          v.x, v.y = x * 100, y * 100
          ns.PKDB.exact = ns.PKDB.exact or {}
          ns.PKDB.exact[v.id] = { map = v.map, x = v.x, y = v.y }
          changed = true
          -- Our waypoint to this treasure moves along (only if it is still ours).
          if activeWaypoint and activeWaypoint.entry.v == v and OwnWaypointActive()
            and not InCombatLockdown() then
            ApplyWaypoint(activeWaypoint.entry, true)
          end
        end
      end
    end
  end
  if changed then Invalidate(true) end
end

-- VIGNETTES_UPDATED can come in bursts: scan at most twice a second.
local scanScheduled = false
local function ScheduleScan()
  if scanScheduled then return end
  scanScheduled = true
  C_Timer.After(0.5, function()
    scanScheduled = false
    if ns.pkEnabled then ScanVignettes() end
  end)
end

-------------------------------------------------------------------------------
-- World map filter menu ("Map Filter" dropdown on the world map)
-------------------------------------------------------------------------------
local FILTER_OPTIONS = {
  { key = "worldPins",    default = true,  label = "PK_FILTER_WORLDPINS" },
  { key = "minimapPins",  default = true,  label = "PK_FILTER_MINIMAPPINS" },
  { key = "pinsAllProfs", default = false, label = "PK_FILTER_PINSALL" },
}

local function IsOptionOn(opt)
  local value = ns.PKDB and ns.PKDB[opt.key]
  if value == nil then return opt.default end
  return value
end

local function ToggleOption(opt)
  if not ns.PKDB then return end
  ns.PKDB[opt.key] = not IsOptionOn(opt)
  Invalidate(true)
end

-- ModifyMenu also visits the menu that was built last when registering,
-- so each menu instance gets our entries only once.
local filterMenuDone = setmetatable({}, { __mode = "k" })
local function AddFilterEntries(_, root)
  if not ns.pkEnabled or filterMenuDone[root] then return end
  filterMenuDone[root] = true
  root:CreateDivider()
  root:CreateTitle(L["PK_ADDON_NAME"])
  for _, opt in ipairs(FILTER_OPTIONS) do
    root:CreateCheckbox(L[opt.label], IsOptionOn, ToggleOption, opt)
  end
end

local function SetupFilterMenu()
  if Menu and Menu.ModifyMenu then
    Menu.ModifyMenu("MENU_WORLD_MAP_TRACKING", AddFilterEntries)
  end
end

-------------------------------------------------------------------------------
-- Events
-------------------------------------------------------------------------------
local ZONE_EVENTS = {
  ZONE_CHANGED = true, ZONE_CHANGED_INDOORS = true, ZONE_CHANGED_NEW_AREA = true,
}

-- Events that only matter while the module is on.
local RUNTIME_EVENTS = {
  "ZONE_CHANGED", "ZONE_CHANGED_INDOORS", "ZONE_CHANGED_NEW_AREA",
  "PLAYER_ENTERING_WORLD", "CVAR_UPDATE", "PLAYER_REGEN_ENABLED",
  -- Collection changes: treasure looted, quest flag set, profession learned.
  "LOOT_CLOSED", "QUEST_TURNED_IN", "BAG_UPDATE_DELAYED", "SKILL_LINES_CHANGED",
  -- Treasure vignettes in range: exact positions.
  "VIGNETTES_UPDATED",
}

local events = CreateFrame("Frame")
local loggedIn = false

-- Module switch (ProfessionKnowledge.lua): before login only remembered, the
-- PLAYER_LOGIN handler then starts the pins.
local function SetRuntimeEvents(on)
  for _, event in ipairs(RUNTIME_EVENTS) do
    if on then events:RegisterEvent(event) else events:UnregisterEvent(event) end
  end
end

function ns.SetPinsActive(on)
  if not loggedIn then return end
  SetRuntimeEvents(on)
  if on then
    ApplyExactPositions()
    rotateMinimap = GetCVarBool("rotateMinimap")
    playerMapID = C_Map.GetBestMapForUnit("player")
  else
    pendingWaypoint = nil
  end
  Invalidate(true)  -- also starts / stops the minimap driver
end

events:RegisterEvent("PLAYER_LOGIN")
events:SetScript("OnEvent", function(self, event, arg1)
  if ZONE_EVENTS[event] then
    UpdatePlayerMap()

  elseif event == "VIGNETTES_UPDATED" then
    ScheduleScan()

  elseif event == "PLAYER_ENTERING_WORLD" then
    UpdatePlayerMap()
    ScheduleInvalidate()
    ScheduleScan()

  elseif event == "CVAR_UPDATE" then
    if arg1 == "rotateMinimap" then
      rotateMinimap = GetCVarBool("rotateMinimap")
      lastPX = nil
    end

  elseif event == "PLAYER_REGEN_ENABLED" then
    PassRightClicks()
    CheckActiveWaypoint()
    if pendingWaypoint then
      local entry = pendingWaypoint
      pendingWaypoint = nil
      ApplyWaypoint(entry)
    end

  elseif event == "ADDON_LOADED" then
    if arg1 == "Blizzard_WorldMap" then
      self:UnregisterEvent("ADDON_LOADED")
      SetupWorldMap()
    end

  elseif event == "PLAYER_LOGIN" then
    if C_AddOns.IsAddOnLoaded("Blizzard_WorldMap") then
      SetupWorldMap()
    else
      self:RegisterEvent("ADDON_LOADED")
    end
    SetupFilterMenu()
    loggedIn = true
    if ns.pkEnabled then ns.SetPinsActive(true) end

  else
    ScheduleInvalidate()
  end
end)
