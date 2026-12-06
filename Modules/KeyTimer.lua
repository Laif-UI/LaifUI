local addonName, ns = ...
local L = ns.L

-- Key Timer: a Mythic+ timer in the Laif UI look (in the spirit of GottaGoFast). During a
-- key it sits where the quest / objective tracker is and shows:
-- * key level, dungeon and affixes,
-- * the timer with a bar and the +3 / +2 marks, the time left for each,
-- * deaths and the time they cost,
-- * every boss with its kill time,
-- * enemy forces in percent (and count), with the time they were done.
-- Blizzard's objective tracker is faded out during the key (optional) and comes back after.
-- Everything read here (world timer, scenario criteria, deaths) is not secret in WoW 12.

local MODULE = "keyTimer"

local DEFAULTS = {
  hideBlizzard = true, decimals = false, affixes = true, deaths = true, forcesCount = true,
  scale = 1, width = 260, background = 0.6, texture = "Interface\\Buttons\\WHITE8X8",
}

local PLUS3, PLUS2 = 0.6, 0.8      -- share of the time limit for +3 / +2
local ACCENT = { 0, 0.8, 1 }
local GOLD   = { 1, 0.82, 0.2 }
local SILVER = { 0.78, 0.8, 0.86 }
local GREEN  = { 0.35, 0.9, 0.45 }
local RED    = { 1, 0.3, 0.25 }
local DIM    = { 0.5, 0.5, 0.5 }
local PAD = 8

local enabled = false
local unlocked = false
local dragging = false

local HOME = { point = "RIGHT", x = -106, y = 221 }  -- default position

local function DB()
  -- New installs start right of the screen center (point nil = on top of the objective tracker).
  if type(LaifUIDB.keyTimerSettings) ~= "table" then
    LaifUIDB.keyTimerSettings = { point = HOME.point, x = HOME.x, y = HOME.y }
  end
  return LaifUIDB.keyTimerSettings
end

local function Get(key)
  local v = LaifUIDB and DB()[key]
  if v == nil then return DEFAULTS[key] end
  return v
end

local function Secret(v) return issecretvalue and issecretvalue(v) end

local function Clock(seconds, decimals)
  local negative = seconds < 0
  seconds = math.abs(seconds)
  local h = math.floor(seconds / 3600)
  local m = math.floor(seconds / 60) % 60
  local s = seconds % 60
  local text
  if decimals then
    local whole = math.floor(s)
    local tenth = math.floor((s - whole) * 10)
    text = string.format("%02d.%d", whole, tenth)
  else
    text = string.format("%02d", math.floor(s))
  end
  text = (h > 0 and string.format("%d:%02d:", h, m) or string.format("%d:", m)) .. text
  return negative and ("-" .. text) or text
end

-------------------------------------------------------------------------------
-- Run state: the key that is running (kept across /reload for the kill times)
-------------------------------------------------------------------------------
local function Run()
  if type(LaifUIDB.keyTimerRun) ~= "table" then LaifUIDB.keyTimerRun = {} end
  return LaifUIDB.keyTimerRun
end

local function NewRun(mapID, level)
  LaifUIDB.keyTimerRun = { mapID = mapID, level = level, kills = {} }
  return LaifUIDB.keyTimerRun
end

local timerID, apiElapsed, apiChangedAt = nil, 0, 0

local function FindTimer()
  timerID = nil
  if not GetWorldElapsedTimers then return end
  local ids = { GetWorldElapsedTimers() }
  for _, id in ipairs(ids) do
    local _, elapsed, kind = GetWorldElapsedTime(id)
    if kind == Enum.WorldElapsedTimerTypes.ChallengeMode then
      timerID = id
      apiElapsed, apiChangedAt = elapsed or 0, GetTime()
      return
    end
  end
end

-- The world timer only has whole seconds: interpolate between its ticks.
local function Elapsed()
  if not timerID then return nil end
  local _, elapsed = GetWorldElapsedTime(timerID)
  if not elapsed or Secret(elapsed) then return nil end
  if elapsed ~= apiElapsed then apiElapsed, apiChangedAt = elapsed, GetTime() end
  return apiElapsed + math.min(0.999, GetTime() - apiChangedAt)
end

-- Reads everything about the key: nil when no key is running.
local function ReadKey()
  local mapID = C_ChallengeMode.GetActiveChallengeMapID()
  if not mapID or Secret(mapID) then return nil end
  local name, _, timeLimit, texture = C_ChallengeMode.GetMapUIInfo(mapID)
  local level, affixes = C_ChallengeMode.GetActiveKeystoneInfo()
  local run = Run()
  if run.mapID ~= mapID or run.level ~= level then run = NewRun(mapID, level) end
  run.kills = run.kills or {}
  local key = {
    mapID = mapID, name = name or "?", timeLimit = timeLimit or 0, level = level or 0,
    affixes = affixes or {}, bosses = {}, run = run,
  }
  local deaths, timeLost = C_ChallengeMode.GetDeathCount()
  key.deaths, key.timeLost = deaths or 0, timeLost or 0

  local numCriteria = select(3, C_Scenario.GetStepInfo()) or 0
  for i = 1, numCriteria do
    local info = C_ScenarioInfo.GetCriteriaInfo(i)
    if info and not Secret(info.quantity) then
      local id = info.criteriaID or i
      if info.isWeightedProgress then
        local total = info.totalQuantity or 0
        local count = tonumber((info.quantityString or ""):match("%d+")) or info.quantity or 0
        if info.completed then count = total end
        key.forces = {
          id = id, count = count, total = total, completed = info.completed,
          percent = total > 0 and math.min(100, count / total * 100) or 0,
        }
      else
        local bossName = (info.description or "?"):gsub("%s+[Dd]efeated$", ""):gsub("%s+besiegt$", "")
        key.bosses[#key.bosses + 1] = { id = id, name = bossName, completed = info.completed }
      end
    end
  end
  return key
end

-------------------------------------------------------------------------------
-- Display
-------------------------------------------------------------------------------
local frame = CreateFrame("Frame", "LaifUIKeyTimer", UIParent, "BackdropTemplate")
frame:SetSize(260, 120)
frame:SetFrameStrata("MEDIUM")
frame:SetClampedToScreen(true)
frame:SetMovable(true)
frame:RegisterForDrag("LeftButton")
frame:Hide()

local function Text(size, justify)
  local fs = frame:CreateFontString(nil, "OVERLAY")
  fs:SetFont(STANDARD_TEXT_FONT, size, "")
  fs:SetShadowOffset(1, -1)
  fs:SetShadowColor(0, 0, 0, 0.9)
  fs:SetJustifyH(justify or "LEFT")
  fs:SetWordWrap(false)
  return fs
end

local function Bar(height)
  local bar = CreateFrame("StatusBar", nil, frame)
  bar:SetHeight(height)
  bar.bg = bar:CreateTexture(nil, "BACKGROUND")
  bar.bg:SetAllPoints()
  bar.bg:SetColorTexture(1, 1, 1, 0.08)
  return bar
end

local title = Text(13)
local affixRow = {}
local timerText = Text(26)
local limitText = Text(12, "RIGHT")
local timeBar = Bar(5)
local mark3 = timeBar:CreateTexture(nil, "OVERLAY")
local mark2 = timeBar:CreateTexture(nil, "OVERLAY")
for _, m in ipairs({ mark3, mark2 }) do m:SetColorTexture(1, 1, 1, 0.8) m:SetSize(1, 9) end
local chest3 = Text(12)
local chest2 = Text(12, "RIGHT")
local deathText = Text(12)
local bossLines = {}
local forcesBar = Bar(16)
local forcesText = forcesBar:CreateFontString(nil, "OVERLAY")
forcesText:SetFont(STANDARD_TEXT_FONT, 11, "")
forcesText:SetShadowOffset(1, -1)
forcesText:SetPoint("LEFT", 6, 0)
local forcesRight = forcesBar:CreateFontString(nil, "OVERLAY")
forcesRight:SetFont(STANDARD_TEXT_FONT, 11, "")
forcesRight:SetShadowOffset(1, -1)
forcesRight:SetPoint("RIGHT", -6, 0)
local resultText = Text(13)
local dragLabel = Text(11, "CENTER")

local function BossLine(i)
  local line = bossLines[i]
  if not line then
    line = { left = Text(12), right = Text(12, "RIGHT") }
    bossLines[i] = line
  end
  return line
end

local function Affix(i)
  local tex = affixRow[i]
  if not tex then
    tex = frame:CreateTexture(nil, "ARTWORK")
    tex:SetSize(16, 16)
    tex:SetTexCoord(0.08, 0.92, 0.08, 0.92)
    affixRow[i] = tex
  end
  return tex
end

local function Color(fs, c) fs:SetTextColor(c[1], c[2], c[3]) end

-- Refresh runs every second (10x while unlocked): only touch the frame when a setting changed.
local look = {}
local function ApplyLook()
  local scale, width, background, value = Get("scale"), Get("width"), Get("background"), Get("texture")
  if look.scale == scale and look.width == width and look.background == background and look.texture == value then return end
  look.scale, look.width, look.background, look.texture = scale, width, background, value
  frame:SetScale(scale)
  frame:SetWidth(width)
  frame:SetBackdrop({ bgFile = "Interface\\Buttons\\WHITE8X8", edgeFile = "Interface\\Buttons\\WHITE8X8", edgeSize = 1 })
  frame:SetBackdropColor(0.04, 0.04, 0.05, Get("background"))
  frame:SetBackdropBorderColor(0, 0, 0, math.min(1, Get("background") + 0.2))
  local path = LaifUI.BarTexturePath and value ~= "default" and LaifUI.BarTexturePath(value) or "Interface\\Buttons\\WHITE8X8"
  for _, bar in ipairs({ timeBar, forcesBar }) do bar:SetStatusBarTexture(path) end
end

local function Row(region, y, height)
  region:ClearAllPoints()
  region:SetPoint("TOPLEFT", frame, "TOPLEFT", PAD, -y)
  region:SetPoint("TOPRIGHT", frame, "TOPRIGHT", -PAD, -y)
  if height then region:SetHeight(height) end
  region:Show()
end

-- Draws one key (real or the preview).
local function Draw(key, elapsed)
  local decimals = Get("decimals")
  local limit = key.timeLimit
  local y = PAD
  local result = key.run and key.run.result

  -- Title: +12 Dungeon, affixes on the right
  title:SetText(string.format("|cff00ccff+%d|r  %s", key.level, key.name))
  Color(title, { 1, 1, 1 })
  local shownAffixes = Get("affixes") and #key.affixes or 0
  for i = 1, #affixRow do affixRow[i]:Hide() end
  for i = 1, shownAffixes do
    local tex = Affix(i)
    local _, _, fileID = C_ChallengeMode.GetAffixInfo(key.affixes[i])
    tex:SetTexture(fileID or 134400)
    tex:ClearAllPoints()
    tex:SetPoint("TOPRIGHT", frame, "TOPRIGHT", -PAD - (shownAffixes - i) * 18, -y + 1)
    tex:Show()
  end
  Row(title, y, 16)
  title:SetPoint("TOPRIGHT", frame, "TOPRIGHT", -PAD - shownAffixes * 18, -y)
  y = y + 20

  -- Timer
  local shown = result and result.time or elapsed or 0
  timerText:SetText(Clock(shown, decimals or result ~= nil))
  if result then Color(timerText, result.onTime and GREEN or RED)
  elseif shown > limit then Color(timerText, RED)
  else Color(timerText, { 1, 1, 1 }) end
  Row(timerText, y, 28)
  limitText:SetText("/ " .. Clock(limit, false))
  Color(limitText, DIM)
  limitText:ClearAllPoints()
  limitText:SetPoint("BOTTOMRIGHT", timerText, "BOTTOMRIGHT", 0, 4)
  limitText:Show()
  y = y + 30

  Row(timeBar, y, 5)
  timeBar:SetMinMaxValues(0, math.max(1, limit))
  timeBar:SetValue(math.min(shown, limit))
  if shown > limit then timeBar:SetStatusBarColor(RED[1], RED[2], RED[3])
  elseif shown > limit * PLUS2 then timeBar:SetStatusBarColor(1, 1, 1)
  elseif shown > limit * PLUS3 then timeBar:SetStatusBarColor(SILVER[1], SILVER[2], SILVER[3])
  else timeBar:SetStatusBarColor(ACCENT[1], ACCENT[2], ACCENT[3]) end
  local width = timeBar:GetWidth()
  if not width or width <= 0 then width = Get("width") - 2 * PAD end
  mark3:ClearAllPoints() mark3:SetPoint("CENTER", timeBar, "LEFT", width * PLUS3, 0)
  mark2:ClearAllPoints() mark2:SetPoint("CENTER", timeBar, "LEFT", width * PLUS2, 0)
  y = y + 9

  -- +3 / +2: time left for each (dim once missed)
  local left3, left2 = limit * PLUS3 - shown, limit * PLUS2 - shown
  chest3:SetText("+3  " .. (left3 > 0 and Clock(left3, decimals) or Clock(limit * PLUS3, false)))
  Color(chest3, left3 > 0 and GOLD or DIM)
  chest2:SetText("+2  " .. (left2 > 0 and Clock(left2, decimals) or Clock(limit * PLUS2, false)))
  Color(chest2, left2 > 0 and SILVER or DIM)
  Row(chest3, y, 14)
  chest2:ClearAllPoints()
  chest2:SetPoint("TOPRIGHT", frame, "TOPRIGHT", -PAD, -y)
  chest2:Show()
  y = y + 18

  -- Deaths
  if Get("deaths") and key.deaths > 0 then
    deathText:SetText(string.format(L["KT_DEATHS"], key.deaths, Clock(key.timeLost, false)))
    Color(deathText, RED)
    Row(deathText, y, 14)
    y = y + 18
  else
    deathText:Hide()
  end

  -- Bosses
  y = y + 2
  local kills = key.run and key.run.kills or {}
  for i, boss in ipairs(key.bosses) do
    local line = BossLine(i)
    line.left:SetText(boss.name)
    local killed = kills[boss.id]
    if boss.completed then
      Color(line.left, GREEN)
      line.right:SetText(killed and Clock(killed, false) or "|TInterface\\RaidFrame\\ReadyCheck-Ready:12|t")
      Color(line.right, GREEN)
    else
      Color(line.left, { 0.9, 0.9, 0.9 })
      line.right:SetText("")
    end
    Row(line.left, y, 14)
    line.left:SetPoint("TOPRIGHT", frame, "TOPRIGHT", -PAD - 50, -y)
    line.right:ClearAllPoints()
    line.right:SetPoint("TOPRIGHT", frame, "TOPRIGHT", -PAD, -y)
    line.right:Show()
    y = y + 16
  end
  for i = #key.bosses + 1, #bossLines do bossLines[i].left:Hide() bossLines[i].right:Hide() end

  -- Enemy forces
  local forces = key.forces
  if forces then
    y = y + 4
    Row(forcesBar, y, 16)
    forcesBar:SetMinMaxValues(0, 100)
    forcesBar:SetValue(forces.percent)
    local c = forces.completed and GREEN or ACCENT
    forcesBar:SetStatusBarColor(c[1] * 0.75, c[2] * 0.75, c[3] * 0.75)
    forcesText:SetText(string.format("%.2f%%", forces.percent))
    forcesText:SetTextColor(1, 1, 1)
    local killedAt = kills[forces.id]
    if forces.completed then
      forcesRight:SetText(killedAt and Clock(killedAt, false) or "100%")
    elseif Get("forcesCount") then
      forcesRight:SetText(string.format("%d / %d", forces.count, forces.total))
    else
      forcesRight:SetText("")
    end
    forcesRight:SetTextColor(0.9, 0.9, 0.9)
    y = y + 20
  else
    forcesBar:Hide()
  end

  -- Result
  if result then
    y = y + 2
    if result.onTime then
      resultText:SetText(string.format(L["KT_DONE_TIMED"], result.upgrades or 1))
      Color(resultText, GREEN)
    else
      resultText:SetText(L["KT_DONE_DEPLETED"])
      Color(resultText, RED)
    end
    Row(resultText, y, 14)
    y = y + 18
  else
    resultText:Hide()
  end

  if unlocked then
    Row(dragLabel, y, 14)
    dragLabel:SetText(L["KT_DRAG"])
    Color(dragLabel, ACCENT)
    y = y + 18
  else
    dragLabel:Hide()
  end
  frame:SetHeight(y + PAD - 4)
end

-------------------------------------------------------------------------------
-- Preview (while unlocked)
-------------------------------------------------------------------------------
local previewStart = 0
local function PreviewKey()
  return {
    name = L["KT_PREVIEW_DUNGEON"], level = 12, timeLimit = 33 * 60, affixes = { 9, 152, 10 },
    deaths = 3, timeLost = 15,
    bosses = {
      { id = 1, name = L["KT_PREVIEW_BOSS"] .. " 1", completed = true },
      { id = 2, name = L["KT_PREVIEW_BOSS"] .. " 2", completed = true },
      { id = 3, name = L["KT_PREVIEW_BOSS"] .. " 3", completed = false },
      { id = 4, name = L["KT_PREVIEW_BOSS"] .. " 4", completed = false },
    },
    forces = { id = 5, count = 214, total = 285, percent = 214 / 285 * 100, completed = false },
    run = { kills = { [1] = 5 * 60 + 41, [2] = 13 * 60 + 7 } },
  }
end

-------------------------------------------------------------------------------
-- Position: on the objective tracker unless moved
-------------------------------------------------------------------------------
local function Place()
  if dragging then return end   -- the preview redraws 10x a second: don't snap it back
  frame:ClearAllPoints()
  local db = DB()
  if db.point then
    frame:SetPoint(db.point, UIParent, db.point, db.x or 0, db.y or 0)
  elseif ObjectiveTrackerFrame then
    frame:SetPoint("TOPRIGHT", ObjectiveTrackerFrame, "TOPRIGHT", 0, 0)
  else
    frame:SetPoint("TOPRIGHT", UIParent, "TOPRIGHT", -80, -260)
  end
end

frame:SetScript("OnDragStart", function(self)
  if unlocked then dragging = true self:StartMoving() end
end)
frame:SetScript("OnDragStop", function(self)
  self:StopMovingOrSizing()
  dragging = false
  -- Saved as TOPLEFT of UIParent (in the frame's own scale), whatever WoW anchored it to.
  local left, top = self:GetLeft(), self:GetTop()
  if left and top then
    local parentTop = UIParent:GetTop() * UIParent:GetEffectiveScale() / self:GetEffectiveScale()
    local db = DB()
    db.point, db.x, db.y = "TOPLEFT", math.floor(left + 0.5), math.floor(top - parentTop + 0.5)
  end
  Place()
end)

-------------------------------------------------------------------------------
-- Blizzard's tracker: faded out during the key (alpha only, no taint)
-------------------------------------------------------------------------------
local trackerHidden = false
local alphaHooked = false
local function HideTracker(hide)
  local tracker = ObjectiveTrackerFrame
  if not tracker then return end
  hide = hide and enabled and Get("hideBlizzard")
  if not alphaHooked then
    -- Blizzard sets it visible again now and then (e.g. after a cutscene): back to 0.
    alphaHooked = true
    hooksecurefunc(tracker, "SetAlpha", function(self, alpha)
      if trackerHidden and alpha ~= 0 then self:SetAlpha(0) end
    end)
  end
  if hide == trackerHidden and (not hide or tracker:GetAlpha() == 0) then return end
  trackerHidden = hide
  tracker:SetAlpha(hide and 0 or 1)
end

-------------------------------------------------------------------------------
-- Update
-------------------------------------------------------------------------------
local currentKey
local function Refresh()
  if not enabled then frame:Hide() HideTracker(false) return end
  if unlocked then
    HideTracker(false)
    ApplyLook()
    Place()
    frame:Show()
    Draw(PreviewKey(), (GetTime() - previewStart) % (33 * 60) + 17 * 60)
    return
  end
  local ok, key = pcall(ReadKey)
  if not ok then key = nil end
  currentKey = key
  if not key then
    frame:Hide()
    HideTracker(false)
    return
  end
  if not timerID then FindTimer() end
  -- Remember when each boss / the forces got done.
  local elapsed = Elapsed()
  if elapsed then
    for _, boss in ipairs(key.bosses) do
      if boss.completed and not key.run.kills[boss.id] and key.run.seen and key.run.seen[boss.id] == false then
        key.run.kills[boss.id] = math.floor(elapsed)
      end
    end
    if key.forces and key.forces.completed and not key.run.kills[key.forces.id]
      and key.run.seen and key.run.seen[key.forces.id] == false then
      key.run.kills[key.forces.id] = math.floor(elapsed)
    end
  end
  -- What was still open: only those get a kill time (not ones done before a reload).
  key.run.seen = key.run.seen or {}
  for _, boss in ipairs(key.bosses) do key.run.seen[boss.id] = boss.completed end
  if key.forces then key.run.seen[key.forces.id] = key.forces.completed end

  ApplyLook()
  Place()
  HideTracker(true)
  frame:Show()
  Draw(key, elapsed)
end

-- The timer text runs on its own (10x a second); everything else on events.
local sinceDraw, sinceRead = 0, 0
frame:SetScript("OnUpdate", function(_, dt)
  sinceDraw, sinceRead = sinceDraw + dt, sinceRead + dt
  if sinceRead >= 1 then
    sinceRead, sinceDraw = 0, 0
    Refresh()
  elseif sinceDraw >= 0.1 then
    sinceDraw = 0
    if unlocked then Refresh()
    elseif currentKey then Draw(currentKey, Elapsed()) end
  end
end)

local events = CreateFrame("Frame")
local EVENTS = {
  "PLAYER_ENTERING_WORLD", "ZONE_CHANGED_NEW_AREA", "CHALLENGE_MODE_START", "CHALLENGE_MODE_RESET",
  "CHALLENGE_MODE_COMPLETED", "CHALLENGE_MODE_DEATH_COUNT_UPDATED", "SCENARIO_CRITERIA_UPDATE",
  "SCENARIO_UPDATE", "WORLD_STATE_TIMER_START", "WORLD_STATE_TIMER_STOP",
}

events:SetScript("OnEvent", function(_, event)
  if event == "CHALLENGE_MODE_START" or event == "CHALLENGE_MODE_RESET" then
    LaifUIDB.keyTimerRun = nil
    timerID = nil
  elseif event == "WORLD_STATE_TIMER_START" or event == "PLAYER_ENTERING_WORLD" then
    timerID = nil
  elseif event == "CHALLENGE_MODE_COMPLETED" then
    local info = C_ChallengeMode.GetChallengeCompletionInfo and C_ChallengeMode.GetChallengeCompletionInfo()
    if type(info) == "table" and info.time and not Secret(info.time) then
      Run().result = { time = info.time / 1000, onTime = info.onTime, upgrades = info.keystoneUpgradeLevels }
    end
  end
  Refresh()
end)

local function SafeRegister(event)
  if C_EventUtils and C_EventUtils.IsEventValid and not C_EventUtils.IsEventValid(event) then return end
  events:RegisterEvent(event)
end

local function SetUnlocked(on)
  unlocked = on and enabled
  frame:EnableMouse(unlocked)
  previewStart = GetTime()
  Refresh()
end

local function Apply(isEnabled)
  enabled = isEnabled
  events:UnregisterAllEvents()
  if enabled then
    for _, e in ipairs(EVENTS) do SafeRegister(e) end
    timerID = nil
    if IsLoggedIn() then Refresh() end
  else
    unlocked = false
    frame:EnableMouse(false)
    currentKey = nil
    Refresh()
  end
end

-------------------------------------------------------------------------------
-- Settings page
-------------------------------------------------------------------------------
local page = LaifUI.CreatePage(L["KT_LABEL"])
local function ModuleOn() return enabled end
local function Setting(key)
  return function() return Get(key) end, function(v)
    DB()[key] = v
    if enabled then Refresh() end
  end
end

page:Text(L["KT_PAGE_NOTE"], { font = "GameFontDisableSmall", height = 30 })
page:Header(L["KT_PAGE_POSITION"])
local moveRow = page:Frame(30)
local moveButton = LaifUI.CreateButton(moveRow)
moveButton:SetSize(200, 24)
moveButton:SetPoint("LEFT", 0, 0)
local resetButton = LaifUI.CreateButton(moveRow)
resetButton:SetSize(160, 24)
resetButton:SetPoint("LEFT", moveButton, "RIGHT", 8, 0)
resetButton:SetText(L["KT_RESET"])
moveButton:SetScript("OnClick", function()
  SetUnlocked(not unlocked)
  page:Refresh()
end)
resetButton:SetScript("OnClick", function()
  local db = DB()
  db.point, db.x, db.y = HOME.point, HOME.x, HOME.y
  if enabled then Refresh() end
end)
page:OnRefresh(function()
  moveButton:SetText(unlocked and L["KT_LOCK"] or L["KT_UNLOCK"])
  moveButton:SetEnabled(enabled)
  resetButton:SetEnabled(enabled)
end)
page:Text(L["KT_PAGE_POSITION_NOTE"], { font = "GameFontDisableSmall", height = 20 })

page:Header(L["KT_PAGE_SHOW"])
local get, set = Setting("hideBlizzard")
page:Check(L["KT_OPT_HIDE_BLIZZARD"], L["KT_OPT_HIDE_BLIZZARD_TIP"], get, set, { enabledIf = ModuleOn })
get, set = Setting("decimals")
page:Check(L["KT_OPT_DECIMALS"], nil, get, set, { enabledIf = ModuleOn })
get, set = Setting("affixes")
page:Check(L["KT_OPT_AFFIXES"], nil, get, set, { enabledIf = ModuleOn })
get, set = Setting("deaths")
page:Check(L["KT_OPT_DEATHS"], nil, get, set, { enabledIf = ModuleOn })
get, set = Setting("forcesCount")
page:Check(L["KT_OPT_FORCES_COUNT"], L["KT_OPT_FORCES_COUNT_TIP"], get, set, { enabledIf = ModuleOn })

page:Header(L["KT_PAGE_LOOK"])
get, set = Setting("scale")
page:Slider(L["KT_OPT_SCALE"], nil, 0.6, 1.6, 0.05, get, set, { format = "%.2f", enabledIf = ModuleOn })
get, set = Setting("width")
page:Slider(L["KT_OPT_WIDTH"], nil, 200, 400, 10, get, set, { format = "%d px", enabledIf = ModuleOn })
get, set = Setting("background")
page:Slider(L["KT_OPT_BACKGROUND"], nil, 0, 1, 0.05, get, set, { format = "%.2f", enabledIf = ModuleOn })
get, set = Setting("texture")
page:Dropdown(L["KT_OPT_TEXTURE"], nil, function()
  local list = {}
  for _, choice in ipairs(LaifUI.BarTextureChoices and LaifUI.BarTextureChoices() or {}) do
    if choice.value ~= "default" then list[#list + 1] = choice end
  end
  return list
end, get, set, { enabledIf = ModuleOn })

LaifUI.RegisterModule({
  key      = MODULE,
  category = "dungeons",
  label    = L["KT_LABEL"],
  tooltip  = L["KT_TOOLTIP"],
  default  = true,
  page     = page,
  Apply    = Apply,
})
