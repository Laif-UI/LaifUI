local addonName, ns = ...
local L = ns.L

-- Minimap layout
-- * Coordinates: Blizzard's player coordinates (Minimap settings -> "Show Player
--   Coordinates") on the map's bottom edge instead of below it, with a black outline.
-- * Header in the map: the bar above the minimap (tracking, zone name, calendar) goes
--   away; the zone name sits at the top inside the map, the clock on its bottom edge with
--   the coordinates above it (instances have no coordinates: the clock stays at the edge).
--   Calendar and tracking icons are invisible: click the clock for the calendar (it turns
--   yellow on pending invites), right click the map for tracking. The map moves up.
--
-- Blizzard's own frames are only re-anchored, rescaled and restyled (no new buttons),
-- so they keep working as before. Blizzard re-anchors them on Edit Mode changes; the
-- layout is applied again after those (post-hooks).

local MODULE = "minimapLayout"  -- not "minimap": LaifUIDB.minimap is the minimap button position

local COORDS_OFFSET = 12     -- coordinates / clock: px above the map's bottom edge
local ZONE_OFFSET = -20      -- zone name: px below the map's top edge
local MAP_TOP = -5           -- map: px below the top of the minimap area (Blizzard: -30)
local CORNER_GAP = 2         -- calendar / tracking: gap between the two icons in the top right corner
local FONT_SIZE = 10         -- coordinates
local ZONE_FONT_SIZE = 12    -- zone name
local ZONE_WIDTH = 180       -- zone name: room for the difficulty after it (Blizzard: 130)
local DIFF_GAP = 1           -- difficulty line: px below the zone name (and coordinates above the clock)
local DIGIT_GAP = 4          -- coordinates: extra px (digits fill their line more than letters do)

-- Instance difficulty (GetInstanceInfo difficultyID) -> short text after the zone name.
local DIFFICULTY = {
  [1] = "N", [3] = "N", [4] = "N", [14] = "N",          -- normal dungeon / raid (incl. legacy 10 / 25)
  [2] = "HC", [5] = "HC", [6] = "HC", [15] = "HC",      -- heroic
  [16] = "M", [23] = "M",                               -- mythic raid / dungeon
  [8] = "M+",                                           -- mythic keystone
  [7] = "LFR", [17] = "LFR",                            -- raid finder
  [24] = "TW", [33] = "TW",                             -- timewalking
}

local enabled = false
local original = {}          -- [frame] = { points, scale, level, height }
local busy = false

local function Opt(key) return enabled and LaifUI.GetOption(MODULE, key) end

-------------------------------------------------------------------------------
-- Remember / restore Blizzard's state
-------------------------------------------------------------------------------
local function Save(frame)
  if not frame or original[frame] then return end
  local points = {}
  for i = 1, frame:GetNumPoints() do points[i] = { frame:GetPoint(i) } end
  original[frame] = { points = points, scale = frame:GetScale(), level = frame:GetFrameLevel(), height = frame:GetHeight() }
end

local function Restore(frame)
  local o = frame and original[frame]
  if not o then return end
  frame:ClearAllPoints()
  for _, p in ipairs(o.points) do frame:SetPoint(unpack(p)) end
  frame:SetScale(o.scale)
  frame:SetFrameLevel(o.level)
  frame:SetHeight(o.height)
end

-- Places a Blizzard frame on the map: own anchor, map scale, above the map.
local function Place(frame, scale, point, relativeTo, relativePoint, x, y)
  if not frame then return end
  Save(frame)
  frame:ClearAllPoints()
  frame:SetScale(scale)
  frame:SetPoint(point, relativeTo, relativePoint, x, y)
  frame:SetFrameLevel(Minimap:GetFrameLevel() + 10)
end

-------------------------------------------------------------------------------
-- Fonts
-------------------------------------------------------------------------------
local fontDefaults = {}
local function Outline(fontString, on, size)
  if not fontString then return end
  fontDefaults[fontString] = fontDefaults[fontString] or { fontString:GetFont() }
  local file, defaultSize, flags = unpack(fontDefaults[fontString])
  if on then
    fontString:SetFont(file, size or defaultSize, "OUTLINE")
    fontString:SetShadowOffset(0, 0)
  else
    fontString:SetFont(file, defaultSize, flags)
    fontString:SetShadowOffset(1, -1)
  end
end

-------------------------------------------------------------------------------
-- Calendar / tracking: no icons, the clock and the map take their clicks
-------------------------------------------------------------------------------
local iconsHidden = false
local function SetIconsHidden(hide)
  local cluster = MinimapCluster
  iconsHidden = hide
  for _, frame in ipairs({ GameTimeFrame, cluster and cluster.Tracking }) do
    if frame then
      frame:SetAlpha(hide and 0 or 1)
      frame:EnableMouse(not hide)
      if frame.Button then frame.Button:EnableMouse(not hide) end
    end
  end
end

-- Clock and coordinates in the zone name's color (Blizzard colors it by the zone's PvP
-- type: sanctuary, contested, ...).
local function ZoneColor()
  if MinimapZoneText then return MinimapZoneText:GetTextColor() end
  return 1, 1, 1
end

-- Clock: yellow while calendar invites are pending (the calendar icon would flash),
-- else in the zone name's color when it is on the map's edge.
local function UpdateInvites()
  if not TimeManagerClockTicker then return end
  local pending = iconsHidden and C_Calendar and C_Calendar.GetNumPendingInvites and C_Calendar.GetNumPendingInvites() or 0
  if pending > 0 then TimeManagerClockTicker:SetTextColor(1, 0.82, 0)
  elseif iconsHidden then TimeManagerClockTicker:SetTextColor(ZoneColor())
  else TimeManagerClockTicker:SetTextColor(1, 1, 1) end
end

local clicksHooked = false
local function HookClicks()
  if clicksHooked or not TimeManagerClockButton then return end
  clicksHooked = true
  -- Clock: left click = calendar, right click = Blizzard's clock window (alarm, stopwatch).
  local original = TimeManagerClockButton:GetScript("OnClick")
  TimeManagerClockButton:RegisterForClicks("LeftButtonUp", "RightButtonUp")
  TimeManagerClockButton:SetScript("OnClick", function(self, button, ...)
    if iconsHidden and button == "LeftButton" and ToggleCalendar then
      ToggleCalendar()
    elseif original then
      original(self, button, ...)
    end
  end)
  -- Map: right click = tracking menu, middle click = calendar.
  Minimap:HookScript("OnMouseUp", function(_, button)
    if iconsHidden and button == "MiddleButton" and ToggleCalendar then
      ToggleCalendar()
      return
    end
    local tracking = MinimapCluster and MinimapCluster.Tracking
    if iconsHidden and button == "RightButton" and tracking and tracking.Button and tracking.Button.OpenMenu then
      tracking.Button:OpenMenu()
    end
  end)
  local events = CreateFrame("Frame")
  events:RegisterEvent("CALENDAR_UPDATE_PENDING_INVITES")
  events:RegisterEvent("PLAYER_ENTERING_WORLD")
  events:SetScript("OnEvent", UpdateInvites)
end

-------------------------------------------------------------------------------
-- Layout
-------------------------------------------------------------------------------
local baseScale       -- Edit Mode's scale of the map
local zoneTextPoints  -- Blizzard's anchor of the zone name text

local function Frames()
  local cluster = MinimapCluster
  local container = cluster and cluster.MinimapContainer
  if not (container and Minimap) then return end
  return cluster, container, container.PlayerCoords or cluster.PlayerCoords
end

-- Zone name + difficulty: on a line below the name when the name is in the map, else
-- after it, e.g. "Liberation of Undermine (HC)". Blizzard sets the zone
-- name in Minimap_Update (post-hooked); without our option its text stays untouched.
local function DifficultyTag()
  if not IsInInstance() then return nil end
  local _, _, difficultyID = GetInstanceInfo()
  if difficultyID == nil or (issecretvalue and issecretvalue(difficultyID)) then return nil end
  local tag = DIFFICULTY[difficultyID]
  if difficultyID == 8 and C_ChallengeMode and C_ChallengeMode.GetActiveKeystoneInfo then
    local level = C_ChallengeMode.GetActiveKeystoneInfo()
    if type(level) == "number" and not (issecretvalue and issecretvalue(level)) and level > 0 then
      tag = "M+" .. level
    end
  end
  return tag
end

-- Zone button: clickable only on the text itself. Its frame is wider than the name and
-- lies above the map, so it would swallow clicks on minimap buttons next to the name.
local function FitZoneHitRect()
  local zone = MinimapCluster and MinimapCluster.ZoneTextButton
  if not (zone and MinimapZoneText) then return end
  if not Opt("header") then zone:SetHitRectInsets(0, 0, 0, 0) return end
  local width = MinimapZoneText:GetStringWidth()
  if type(width) ~= "number" or (issecretvalue and issecretvalue(width)) then return end
  local inset = math.max(0, (zone:GetWidth() - width) / 2 - 2)
  zone:SetHitRectInsets(inset, inset, 0, 0)
end

-- With the zone name in the map: the difficulty on its own line below the name.
local diffText
local function DifficultyLine(tag)
  if not tag then
    if diffText then diffText:Hide() end
    return
  end
  if not diffText then
    diffText = MinimapCluster.ZoneTextButton:CreateFontString(nil, "OVERLAY")
    diffText:SetPoint("TOP", MinimapZoneText, "BOTTOM", 0, -DIFF_GAP)
  end
  local file = MinimapZoneText:GetFont()
  diffText:SetFont(file or STANDARD_TEXT_FONT, FONT_SIZE, "OUTLINE")
  diffText:SetTextColor(MinimapZoneText:GetTextColor())
  diffText:SetText(tag)
  diffText:Show()
end

local coordsColor  -- Blizzard's color of the coordinates (to restore)

-- Coordinates: only visible while the mouse is over the map (checked a few times a
-- second, so icons on the map don't count as leaving it).
local hoverFrame
local function WatchHover(text, on)
  if not on then
    if hoverFrame then hoverFrame:Hide() end
    text:SetAlpha(1)
    return
  end
  if not hoverFrame then
    hoverFrame = CreateFrame("Frame")
    local elapsed = 0
    hoverFrame:SetScript("OnUpdate", function(self, dt)
      elapsed = elapsed + dt
      if elapsed < 0.05 then return end
      elapsed = 0
      self.text:SetAlpha(Minimap:IsMouseOver() and 1 or 0)
    end)
  end
  hoverFrame.text = text
  text:SetAlpha(Minimap:IsMouseOver() and 1 or 0)
  hoverFrame:Show()
end

local function ColorCoords()
  local _, _, coords = Frames()
  local text = coords and coords.CoordText
  if not (text and text.GetTextColor) then return end
  if not coordsColor then coordsColor = { text:GetTextColor() } end
  if Opt("coords") then text:SetTextColor(ZoneColor()) else text:SetTextColor(unpack(coordsColor)) end
  WatchHover(text, Opt("coords"))
end

local zoneTagged = false
local function UpdateZoneText()
  if not MinimapZoneText then return end
  local tag = Opt("difficulty") and DifficultyTag()
  local below = tag and Opt("header") and MinimapCluster and MinimapCluster.ZoneTextButton
  DifficultyLine(below and tag or nil)
  if below then tag = nil end
  if tag then
    local zone = GetMinimapZoneText()
    if type(zone) == "string" and not (issecretvalue and issecretvalue(zone)) then
      MinimapZoneText:SetText(zone .. " (" .. tag .. ")")
      zoneTagged = true
    end
  elseif zoneTagged then
    zoneTagged = false
    MinimapZoneText:SetText(GetMinimapZoneText())
  end
  FitZoneHitRect()
  UpdateInvites()
  ColorCoords()
end

-- Coordinates above the clock, as close as the difficulty line below the zone name:
-- the same gap between the visible texts (screen px). The texts don't sit at the bottom
-- of their frames, so where the coordinates' text sits in its frame is measured once
-- they are visible (instances have none).
local coordsTextOffset  -- coords text bottom - coords frame bottom (in the coords frame's units)

local function TextTop(fs)
  local _, y = fs:GetCenter()
  return y and (y + fs:GetStringHeight() / 2) * fs:GetEffectiveScale()
end

local Layout
local shownHooked = false
local placeRetries = 0

local function PlaceCoordsAboveClock(coords)
  local ticker, text = TimeManagerClockTicker, coords.CoordText
  if not shownHooked then
    shownHooked = true
    coords:HookScript("OnShow", function() if not coordsTextOffset and Layout then C_Timer.After(0, Layout) end end)
  end
  if not coordsTextOffset and text and coords:IsVisible() then
    local _, ty = text:GetCenter()
    local cb = coords:GetBottom()
    if ty and cb then
      coordsTextOffset = ((ty - text:GetStringHeight() / 2) * text:GetEffectiveScale() - cb * coords:GetEffectiveScale())
        / coords:GetEffectiveScale()
    end
  end
  -- Gap between the zone name's text and the difficulty line's text.
  -- (The zone name can be secret in instances: then without the text's own margin.)
  local zs = MinimapZoneText:GetEffectiveScale()
  local zoneH, textH = MinimapZoneText:GetHeight(), MinimapZoneText:GetStringHeight()
  local margin = 0
  if not (issecretvalue and (issecretvalue(zoneH) or issecretvalue(textH))) then margin = (zoneH - textH) / 2 end
  local gap = (margin + DIFF_GAP + DIGIT_GAP) * zs
  local clockTop = ticker and TextTop(ticker)
  local mb = Minimap:GetBottom()
  if not (clockTop and mb) then
    -- Not laid out yet (login, clock just loaded): a place above the clock's line for
    -- now, and try again (10 frames, then 10 times once a second; the clock may be off).
    coords:ClearAllPoints()
    coords:SetPoint("BOTTOM", Minimap, "BOTTOM", 0, COORDS_OFFSET + FONT_SIZE + DIGIT_GAP)
    placeRetries = placeRetries + 1
    if Layout and placeRetries <= 20 then C_Timer.After(placeRetries <= 10 and 0 or 1, Layout) end
    return
  end
  placeRetries = 0
  local ce = coords:GetEffectiveScale()
  local y = (clockTop + gap - mb * Minimap:GetEffectiveScale()) / ce - (coordsTextOffset or 0)
  coords:ClearAllPoints()
  coords:SetPoint("BOTTOM", Minimap, "BOTTOM", 0, y)
end

local function DoLayout()
  local cluster, container, coords = Frames()
  if not cluster then return end

  Save(container)  -- before changing its scale
  -- Size: Edit Mode's scale (restored if an older version had enlarged the map).
  if not baseScale then baseScale = original[container].scale end
  local scale = baseScale
  container:SetScale(scale)

  local header = Opt("header")
  -- Map: moved up into the space of the removed header.
  container:ClearAllPoints()
  if header then
    container:SetPoint("TOP", cluster, "TOP", 10 / scale, MAP_TOP / scale)
  else
    local o = original[container]
    for _, p in ipairs(o.points) do
      local point, rel, relPoint, x, y = unpack(p)
      container:SetPoint(point, rel, relPoint, x * o.scale / scale, y * o.scale / scale)
    end
  end

  -- Coordinates on the map's bottom edge, above the clock when that is moved there too.
  if coords then
    if Opt("coords") then
      Save(coords)
      coords:ClearAllPoints()
      coords:SetHeight(FONT_SIZE + 4)
      coords:SetPoint("BOTTOM", Minimap, "BOTTOM", 0, COORDS_OFFSET)  -- above the clock: see the end
      coords:SetFrameLevel(Minimap:GetFrameLevel() + 10)
    else
      Restore(coords)
    end
    Outline(coords.CoordText, Opt("coords"), FONT_SIZE)
  end

  -- Header: zone name at the top in the map, calendar + tracking in its top right corner.
  local zone, tracking, calendar = cluster.ZoneTextButton, cluster.Tracking, GameTimeFrame
  if header then
    Place(zone, scale, "TOP", Minimap, "TOP", 0, ZONE_OFFSET)
    if zone.BorderTop then zone.BorderTop:SetAlpha(0) end
    if MinimapZoneText then
      if not zoneTextPoints then
        zoneTextPoints = {}
        for i = 1, MinimapZoneText:GetNumPoints() do zoneTextPoints[i] = { MinimapZoneText:GetPoint(i) } end
      end
      MinimapZoneText:ClearAllPoints()
      MinimapZoneText:SetPoint("CENTER", zone, "CENTER")
      MinimapZoneText:SetJustifyH("CENTER")
      MinimapZoneText:SetHeight(ZONE_FONT_SIZE + 4)  -- Blizzard's 12 px would cut the larger font
      MinimapZoneText:SetWidth(ZONE_WIDTH)
    end
    -- Calendar and tracking icons: invisible. Click on the clock = calendar, right click
    -- on the map = tracking menu. Mail / crafting order in the top right corner; the
    -- clock on the bottom edge below the coordinates, styled like them.
    Place(calendar, scale, "TOPRIGHT", Minimap, "TOPRIGHT", 0, 0)
    Place(tracking, scale, "TOPRIGHT", calendar, "BOTTOMRIGHT", -1, -CORNER_GAP)
    SetIconsHidden(true)
    Place(cluster.IndicatorFrame, scale, "TOPRIGHT", Minimap, "TOPRIGHT", 0, 0)
    -- Centered on its text line (the button is taller than the text).
    Place(TimeManagerClockButton, scale, "CENTER", Minimap, "BOTTOM", 0, COORDS_OFFSET + (FONT_SIZE + 4) / 2 - 1)
    HookClicks()
    -- Addon compartment: gone (invisible and not clickable).
    if AddonCompartmentFrame then
      AddonCompartmentFrame:SetAlpha(0)
      AddonCompartmentFrame:EnableMouse(false)
    end
  else
    for _, frame in ipairs({ zone, tracking, calendar, cluster.IndicatorFrame, TimeManagerClockButton }) do
      Restore(frame)
    end
    SetIconsHidden(false)
    if AddonCompartmentFrame then
      AddonCompartmentFrame:SetAlpha(1)
      AddonCompartmentFrame:EnableMouse(true)
    end
    if zone and zone.BorderTop then zone.BorderTop:SetAlpha(1) end
    if MinimapZoneText and zoneTextPoints then
      MinimapZoneText:ClearAllPoints()
      for _, p in ipairs(zoneTextPoints) do MinimapZoneText:SetPoint(unpack(p)) end
      MinimapZoneText:SetJustifyH("LEFT")
      MinimapZoneText:SetHeight(12)
      MinimapZoneText:SetWidth(130)
    end
  end
  -- Difficulty banner: invisible, the difficulty follows the zone name instead.
  if cluster.InstanceDifficulty then
    cluster.InstanceDifficulty:SetAlpha(Opt("difficulty") and 0 or 1)
  end
  UpdateZoneText()
  Outline(MinimapZoneText, header, ZONE_FONT_SIZE)
  Outline(TimeManagerClockTicker, header, FONT_SIZE)
  UpdateInvites()
  if coords and Opt("coords") and header and TimeManagerClockButton then PlaceCoordsAboveClock(coords) end
end

-- Our own SetPoint / SetScale calls can run Blizzard's hooks again: no re-entry.
function Layout()
  if busy then return end
  busy = true
  local ok, err = pcall(DoLayout)
  busy = false
  if not ok then geterrorhandler()(err) end
end

-------------------------------------------------------------------------------
-- Module
-------------------------------------------------------------------------------
local hooked = false
local touched = false
local function Install()
  if hooked or not MinimapCluster then return end
  hooked = true
  -- Edit Mode: size and header position are re-applied by Blizzard.
  hooksecurefunc(MinimapCluster, "SetEditModeScale", function(_, scale)
    baseScale = scale
    if touched then Layout() end
  end)
  hooksecurefunc(MinimapCluster, "SetHeaderUnderneath", function() if touched then Layout() end end)
  if MiniMapIndicatorFrame_UpdatePosition then
    hooksecurefunc("MiniMapIndicatorFrame_UpdatePosition", function() if touched then Layout() end end)
  end
  -- Zone name: Blizzard rewrites it on zone changes; difficulty / key start change the tag.
  if Minimap_Update then hooksecurefunc("Minimap_Update", UpdateZoneText) end
  local events = CreateFrame("Frame")
  for _, event in ipairs({ "PLAYER_ENTERING_WORLD", "PLAYER_DIFFICULTY_CHANGED", "CHALLENGE_MODE_START", "ZONE_CHANGED_NEW_AREA" }) do
    pcall(events.RegisterEvent, events, event)
  end
  events:SetScript("OnEvent", function() C_Timer.After(0, UpdateZoneText) end)
end

local function Apply(isEnabled)
  enabled = isEnabled
  if not enabled and not touched then return end
  if not IsLoggedIn() then return end  -- done at PLAYER_LOGIN
  Install()
  touched = true
  Layout()
end

local loginFrame = CreateFrame("Frame")
loginFrame:RegisterEvent("PLAYER_LOGIN")
loginFrame:RegisterEvent("ADDON_LOADED")
loginFrame:SetScript("OnEvent", function(self, event, name)
  if event == "PLAYER_LOGIN" then
    if enabled then Apply(true) end
  elseif name == "Blizzard_TimeManager" then
    -- The clock loads on demand.
    self:UnregisterEvent("ADDON_LOADED")
    if touched then Layout() end
  end
end)

LaifUI.RegisterModule({
  key      = MODULE,
  category = "interface",
  label    = L["MM_LABEL"],
  tooltip  = L["MM_TOOLTIP"],
  default  = true,
  options  = {
    { key = "coords", label = L["MM_OPT_COORDS"], tooltip = L["MM_OPT_COORDS_TIP"], default = true },
    { key = "header", label = L["MM_OPT_HEADER"], tooltip = L["MM_OPT_HEADER_TIP"], default = true },
    { key = "difficulty", label = L["MM_OPT_DIFFICULTY"], tooltip = L["MM_OPT_DIFFICULTY_TIP"], default = true },
  },
  OnOptionChanged = function() if touched then Layout() end end,
  Apply    = Apply,
})
