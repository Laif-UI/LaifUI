local addonName, ns = ...
local L = ns.L

-- Channel Ticks: marks the ticks of channeled spells on Blizzard's player cast bar
-- (and the one at the personal resource display), so you can see when to clip or
-- chain the channel without losing a tick. At login only the spells of the player's
-- class are watched; everything else stays switched off.
--
-- Generic spells: the base tick interval comes from the table below and is divided by
-- the player's spell haste. Ticks are marked every interval from the channel start, so
-- talents that lengthen a channel simply give more ticks. (WoW 12 gives addons no
-- combat log, so ticks can't be measured; the table holds the values.)
-- Chaining: if the same spell is recast while its channel runs and the new channel is
-- clearly longer than a fresh one (WoW added the remaining time), the first tick is the
-- one the old channel was due next, then every interval. Without that carry-over the
-- ticks simply start fresh.
--
-- Disintegrate (Evoker) has its own logic after "DisintegrateTicks" by ljosberinn
-- (MIT license, https://github.com/ljosberinn/DisintegrateTicks):
-- * 4 ticks, 5 with Azure Celerity; tick interval 1 s (0.75 s with Azure Celerity,
--   x0.8 with Natural Convergence), divided by haste. Haste is read from the actual
--   channel duration (base 3 s, x0.8 with Natural Convergence).
-- * Chained: a new channel that starts while one is running keeps the tick that was
--   due next; the remaining ticks are spread evenly over the rest of the new channel.
-- * A channel start within 0.5 s of the last one is ignored (e.g. Hover during the
--   channel restarts it with the same end time).
-- The bars count down from right to left; the player's own cast info is not secret.

local MODULE = "channelTicks"

local DISINTEGRATE = 356995
local AZURE_CELERITY = 1219723
local NATURAL_CONVERGENCE = 369913

-- class -> { [channel spell ID] = base tick interval in seconds }
-- Values from the game data of WoW 12.1.5 (SpellEffect.EffectAuraPeriod of the channel
-- aura, via wago.tools DB2). Spells whose period is not the visible hit (Fists of Fury,
-- Eye Beam, Fel Devastation) are left out.
local CHANNELS = {
  PRIEST = {
    [15407]  = 0.75,   -- Mind Flay (4.5 s)
    [391403] = 0.375,  -- Mind Flay: Insanity (1.5 s)
    [263165] = 1.0,    -- Void Torrent (3 s)
    [47758]  = 1.0,    -- Penance, damage (2 s)
    [47757]  = 1.0,    -- Penance, heal (2 s)
    [64843]  = 1.25,   -- Divine Hymn (5 s)
  },
  WARLOCK = {
    [234153] = 1.0,    -- Drain Life (5 s)
    [755]    = 1.0,    -- Health Funnel (5 s)
  },
  MONK = {
    [117952] = 1.0,    -- Crackling Jade Lightning (4 s)
    [115175] = 1.0,    -- Soothing Mist (8 s)
    [101546] = 0.5,    -- Spinning Crane Kick (1.5 s)
  },
  MAGE = {
    [205021] = 0.5,    -- Ray of Frost (4 s)
    [5143]   = 0.625,  -- Arcane Missiles (2.5 s)
  },
  DRUID = {
    [740]    = 1.0,    -- Tranquility (6 s)
  },
  HUNTER = {
    [257044] = 0.333,  -- Rapid Fire (2 s)
  },
  EVOKER = {
    [DISINTEGRATE] = "disintegrate",   -- 1 s (3 s), own logic below
  },
}

local enabled = false
local spells          -- the player's class table from CHANNELS (nil = nothing to watch)
local bars = {}       -- cast bars that get ticks: [bar] = { ticks }
local state = { channeling = false, chaining = false, lastStart = 0, firstTick = 0 }
local freshDuration = {}   -- [spell ID] = duration of the last channel that was not chained
local unhasted = {}        -- [spell ID] = channel duration without haste (learned, includes talents)

-- Unhasted channel durations from the game data (SpellMisc -> SpellDuration, WoW 12.1.7).
local BASE_DURATION = {
  [15407] = 4.5, [391403] = 1.5, [263165] = 3, [47758] = 2, [47757] = 2, [64843] = 5,
  [234153] = 5, [755] = 5, [117952] = 4, [115175] = 8, [101546] = 1.5,
  [205021] = 4, [5143] = 2.5, [740] = 6, [257044] = 2,
}

local function Known(spellID)
  return C_SpellBook and C_SpellBook.IsSpellKnown and C_SpellBook.IsSpellKnown(spellID)
end

-------------------------------------------------------------------------------
-- Disintegrate
-------------------------------------------------------------------------------
local function DisintegrateMaxTicks() return Known(AZURE_CELERITY) and 5 or 4 end

local function DisintegrateInterval(duration)
  local base = 1
  if Known(AZURE_CELERITY) then base = base * 0.75 end
  if Known(NATURAL_CONVERGENCE) then base = base * 0.8 end
  local baseDuration = 3
  if Known(NATURAL_CONVERGENCE) then baseDuration = baseDuration * 0.8 end
  return base / (baseDuration / duration)
end

-------------------------------------------------------------------------------
-- Ticks
-------------------------------------------------------------------------------
local function HideTicks()
  for _, ticks in pairs(bars) do
    for _, tick in ipairs(ticks) do tick:Hide() end
  end
end

local function Color()
  if LaifUI.GetOption(MODULE, "classColor") and C_ClassColor then
    local _, class = UnitClass("player")
    local c = class and C_ClassColor.GetClassColor(class)
    if c then return c.r, c.g, c.b end
  end
  return 1, 1, 1
end

-- Tick times (seconds after the channel start) inside the bar.
local function TickTimes()
  local times, duration, interval = {}, state.duration, state.interval
  if state.disintegrate then
    local maxTicks = DisintegrateMaxTicks()
    for i = 1, maxTicks do
      local t = i * interval
      if state.chaining then
        t = state.firstTick + (i - 1) * (duration - state.firstTick) / (maxTicks - 1)
      end
      times[#times + 1] = t
    end
  else
    local first = state.chaining and state.firstTick or interval
    for i = 0, 40 do
      local t = first + i * interval
      if t >= duration then break end
      if t > 0.01 then times[#times + 1] = t end
    end
  end
  return times
end

local function DrawBar(bar, ticks, times)
  local duration = state.duration
  local width, height = bar:GetWidth(), bar:GetHeight()
  if not (width and width > 0) then return end
  local r, g, b = Color()
  for i, t in ipairs(times) do
    local tick = ticks[i]
    if not tick then
      tick = bar:CreateTexture(nil, "OVERLAY", nil, 7)
      ticks[i] = tick
    end
    tick:SetColorTexture(r, g, b, 1)
    tick:SetSize(2, height * 0.95)
    tick:ClearAllPoints()
    tick:SetPoint("CENTER", bar, "LEFT", (duration - t) * width / duration, 0)
    tick:SetShown(t < duration * 0.99)
  end
  for i = #times + 1, #ticks do ticks[i]:Hide() end
end

local function DrawAll()
  HideTicks()
  if not (enabled and state.channeling and state.duration and state.duration > 0) then return end
  local times = TickTimes()
  for bar, ticks in pairs(bars) do
    if bar:IsShown() then DrawBar(bar, ticks, times) end
  end
end

-------------------------------------------------------------------------------
-- Channel events
-------------------------------------------------------------------------------
local events = CreateFrame("Frame")
local UpdateEvents  -- defined below

local function OnChannelStart(spellID)
  local _, _, _, startMS, endMS = UnitChannelInfo("player")
  if not (startMS and endMS) then return end
  local startTime, endTime = startMS / 1000, endMS / 1000
  local duration = endTime - startTime
  if duration <= 0 then return end
  local base = spells[spellID]

  if base == "disintegrate" then
    if startTime - state.lastStart < 0.5 then return end
    state.lastStart = startTime
    local interval = DisintegrateInterval(duration)
    state.firstTick = 0
    if state.channeling and state.disintegrate and state.endTime and state.interval then
      -- Chained: time until the tick of the old channel that would have come next.
      state.firstTick = math.max(0, math.fmod(state.endTime - startTime, state.interval))
    end
    state.chaining = state.channeling and state.disintegrate
    state.disintegrate = true
    state.interval = interval
  else
    local fresh = freshDuration[spellID]
    local chained = state.channeling and state.spellID == spellID and state.endTime and state.interval
      and fresh and duration > fresh * 1.05
    -- Haste is secret in combat (WoW 12). The channel duration is not and is hasted too:
    -- interval = base tick * duration / unhasted duration. The unhasted duration (with
    -- talents) is learned whenever haste can be read, else the game data value is used.
    local haste = UnitSpellHaste and UnitSpellHaste("player")
    local interval
    if type(haste) == "number" and not (issecretvalue and issecretvalue(haste)) then
      interval = base / (1 + haste / 100)
      if not chained then unhasted[spellID] = duration * (1 + haste / 100) end
    elseif chained then
      interval = state.interval
    else
      local full = unhasted[spellID] or BASE_DURATION[spellID]
      interval = full and base * duration / full or base
    end
    if chained then
      state.firstTick = math.fmod(math.max(0, state.endTime - startTime), state.interval)
      if state.firstTick < 0.01 then state.firstTick = state.interval end
    else
      freshDuration[spellID] = duration
      state.firstTick = 0
    end
    state.disintegrate, state.chaining = false, chained and true or false
    state.interval = interval
  end
  state.spellID = spellID
  state.channeling = true
  state.endTime, state.duration = endTime, duration
  DrawAll()
end

local function OnChannelStop()
  state.channeling, state.chaining, state.disintegrate = false, false, false
  state.duration = nil
  HideTicks()
end

events:SetScript("OnEvent", function(_, event, ...)
  if event == "PLAYER_LOGIN" then return UpdateEvents() end
  local spellID = select(3, ...)
  if not (spells and spells[spellID]) then return end
  if event == "UNIT_SPELLCAST_CHANNEL_START" then
    OnChannelStart(spellID)
  elseif event == "UNIT_SPELLCAST_CHANNEL_UPDATE" then
    local _, _, _, _, endMS = UnitChannelInfo("player")
    if endMS then state.endTime = endMS / 1000 end
  elseif event == "UNIT_SPELLCAST_CHANNEL_STOP" then
    OnChannelStop()
  end
end)

-------------------------------------------------------------------------------
-- Cast bars (Blizzard's player cast bar and the one at the personal resource display)
-------------------------------------------------------------------------------
local function AddBar(bar)
  if type(bar) ~= "table" or bars[bar] then return end
  bars[bar] = {}
  bar:HookScript("OnShow", function() if state.channeling then DrawAll() end end)
  bar:HookScript("OnSizeChanged", function() if state.channeling then DrawAll() end end)
end

-- At login: only the player's class is watched.
function UpdateEvents()
  local _, class = UnitClass("player")
  spells = CHANNELS[class]
  events:UnregisterAllEvents()
  events:RegisterEvent("PLAYER_LOGIN")
  if enabled and spells then
    AddBar(_G["PlayerCastingBarFrame"])
    AddBar(_G["OverlayPlayerCastingBarFrame"])
    events:RegisterUnitEvent("UNIT_SPELLCAST_CHANNEL_START", "player")
    events:RegisterUnitEvent("UNIT_SPELLCAST_CHANNEL_UPDATE", "player")
    events:RegisterUnitEvent("UNIT_SPELLCAST_CHANNEL_STOP", "player")
  else
    OnChannelStop()
  end
end

events:RegisterEvent("PLAYER_LOGIN")

local function Apply(isEnabled)
  enabled = isEnabled
  if IsLoggedIn() then UpdateEvents() end
end

LaifUI.RegisterModule({
  key      = MODULE,
  category = "combat",
  label    = L["CT_LABEL"],
  tooltip  = L["CT_TOOLTIP"],
  default  = true,
  options  = {
    { key = "classColor", label = L["CT_OPT_COLOR"], tooltip = L["CT_OPT_COLOR_TIP"], default = false },
  },
  OnOptionChanged = function() DrawAll() end,
  Apply    = Apply,
})
