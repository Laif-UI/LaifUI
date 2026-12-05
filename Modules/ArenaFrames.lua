local addonName, ns = ...
local L = ns.L

-- Arena Frames
-- Own enemy frames for arena1-3 in the Laif UI look:
--   [spec]      [name ---- health in class color ----] [trinket] [DR DR DR]
--   [cast icon] [cast bar --------------------------]
-- * Health, name, spec icon and class color: own frame, fed from the game; secret
--   values go straight into widgets that accept them (status bar, texture, text).
-- * Cast bar, trinket and DR: Blizzard's own pieces of its arena
--   frames, moved onto these frames (in Midnight only Blizzard can fill them).
--   Blizzard's arena frames themselves are hidden inside arenas.
-- * Cast bar: green while your interrupt is ready, grey while it is on cooldown,
--   dark overlay on casts you can't interrupt, red frame on casts Blizzard marks
--   as important.
-- * Trinket used: flash + sound. Borders on target (white) and focus (purple).
-- * Dampening above the frames.
-- Left click: target, right click: focus. /larena: test mode to move the frames.
--
-- Everything is event driven (unit events of arena1-3 only); no OnUpdate except
-- Blizzard's own cast bar and a 1 s dampening ticker during matches.

local MODULE = "arenaFrames"
local POS_KEY = "arenaFramesPos"
local MAX = 3
local GAP = 2
-- Size and spacing: settings (sliders); these are the current values.
local WIDTH, HEIGHT, CAST_HEIGHT, SPACING = 190, 34, 14, 22
local FLAT = "Interface\\Buttons\\WHITE8X8"
local FONT = STANDARD_TEXT_FONT

local enabled = false
local frames = {}           -- [i] = our frame
local holder, hiddenParent
local testMode = false

local function Opt(key) return enabled and LaifUI.GetOption(MODULE, key) end
local function IsSecret(v) return issecretvalue and issecretvalue(v) end

local function InArena()
  local _, instanceType = IsInInstance()
  return instanceType == "arena"
end

local function Crop(texture) texture:SetTexCoord(0.08, 0.92, 0.08, 0.92) end

local function Border(parent, size, inset)
  local b = LaifUI.CreateBorder(parent, size)
  inset = inset or -1
  b:SetPoint("TOPLEFT", inset, -inset)
  b:SetPoint("BOTTOMRIGHT", -inset, inset)
  return b
end

-------------------------------------------------------------------------------
-- Your interrupt
-------------------------------------------------------------------------------
local function KickColor()
  if not Opt("kickColor") then return LaifUI.KICK_NONE end
  return LaifUI.KickColor()
end

-------------------------------------------------------------------------------
-- Frames
-------------------------------------------------------------------------------
local function CreateHolder()
  holder = CreateFrame("Frame", "LaifUIArenaHolder", UIParent)
  holder:SetMovable(true)
  holder:SetClampedToScreen(true)
  local pos = LaifUIDB[POS_KEY]
  if type(pos) == "table" then
    holder:SetPoint(pos[1], UIParent, pos[2], pos[3], pos[4])
  else
    holder:SetPoint("RIGHT", UIParent, "RIGHT", -168, -55)
  end
  -- Drag handle, only in test mode.
  holder.mover = CreateFrame("Frame", nil, holder)
  holder.mover:SetAllPoints()
  holder.mover:SetFrameStrata("DIALOG")
  holder.mover:EnableMouse(true)
  holder.mover:RegisterForDrag("LeftButton")
  local tex = holder.mover:CreateTexture(nil, "BACKGROUND")
  tex:SetAllPoints()
  tex:SetColorTexture(0, 0.6, 1, 0.15)
  local label = holder.mover:CreateFontString(nil, "OVERLAY")
  label:SetFont(FONT, 11, "OUTLINE")
  label:SetPoint("BOTTOM", holder, "TOP", 0, 4)
  label:SetText(L["ARENA_MOVER"])
  holder.mover:SetScript("OnDragStart", function() holder:StartMoving() end)
  holder.mover:SetScript("OnDragStop", function()
    holder:StopMovingOrSizing()
    local point, _, relPoint, x, y = holder:GetPoint(1)
    LaifUIDB[POS_KEY] = { point, relPoint, x, y }
  end)
  holder.mover:Hide()

  hiddenParent = CreateFrame("Frame")
  hiddenParent:Hide()
end

local function CreateArenaFrame(i)
  local unit = "arena" .. i
  local f = CreateFrame("Button", "LaifUIArenaFrame" .. i, holder, "SecureUnitButtonTemplate")
  f:SetAttribute("unit", unit)
  f:SetAttribute("*type1", "target")
  f:SetAttribute("*type2", "focus")
  f:RegisterForClicks("AnyUp")
  f.unit, f.index = unit, i
  f:Hide()

  f.bg = f:CreateTexture(nil, "BACKGROUND")
  f.bg:SetAllPoints()
  f.bg:SetColorTexture(0.08, 0.08, 0.08, 0.9)

  f.health = CreateFrame("StatusBar", nil, f)
  f.health:SetAllPoints()
  f.health:SetStatusBarTexture(FLAT)
  f.health:SetStatusBarColor(0.5, 0.5, 0.5)
  f.health:SetMinMaxValues(0, 1)
  f.health:SetValue(1)

  local overlay = CreateFrame("Frame", nil, f)
  overlay:SetAllPoints()
  overlay:SetFrameLevel(f.health:GetFrameLevel() + 2)
  f.overlay = overlay
  f.border = Border(overlay)
  f.name = overlay:CreateFontString(nil, "OVERLAY")
  f.name:SetFont(FONT, 12, "OUTLINE")
  f.name:SetPoint("LEFT", 5, 4)
  f.name:SetPoint("RIGHT", -5, 4)
  f.name:SetJustifyH("LEFT")
  f.name:SetWordWrap(false)
  f.specName = overlay:CreateFontString(nil, "OVERLAY")
  f.specName:SetFont(FONT, 9, "OUTLINE")
  f.specName:SetPoint("BOTTOMLEFT", 5, 3)
  f.specName:SetTextColor(0.85, 0.85, 0.85)

  f.target = LaifUI.CreateBorder(overlay, 2)
  f.target:SetAllPoints()
  f.target:SetBorderColor(1, 1, 1, 1)
  f.target:SetAlpha(0)
  f.focus = LaifUI.CreateBorder(overlay, 2)
  f.focus:SetPoint("TOPLEFT", 2, -2)
  f.focus:SetPoint("BOTTOMRIGHT", -2, 2)
  f.focus:SetBorderColor(0.75, 0.35, 1, 1)
  f.focus:SetAlpha(0)

  -- Spec icon slot (left). Blizzard's crowd control icon is not used: it calls back into
  -- its parent frame, which would taint Blizzard's arena frame update.
  f.spec = CreateFrame("Frame", nil, f)
  f.spec:SetPoint("TOPRIGHT", f, "TOPLEFT", -GAP - 1, 0)
  f.spec.icon = f.spec:CreateTexture(nil, "ARTWORK")
  f.spec.icon:SetAllPoints()
  Crop(f.spec.icon)
  Border(f.spec)

  -- Trinket slot (right); Blizzard's trinket goes into it.
  f.trinketSlot = CreateFrame("Frame", nil, f)
  f.trinketSlot:SetPoint("TOPLEFT", f, "TOPRIGHT", GAP + 1, 0)
  f.trinketSlot.icon = f.trinketSlot:CreateTexture(nil, "BACKGROUND")
  f.trinketSlot.icon:SetAllPoints()
  f.trinketSlot.icon:SetColorTexture(0, 0, 0, 0.5)
  Border(f.trinketSlot)
  f.flash = f.trinketSlot:CreateTexture(nil, "OVERLAY", nil, 7)
  f.flash:SetAllPoints()
  f.flash:SetColorTexture(1, 1, 1, 1)
  f.flash:SetBlendMode("ADD")
  f.flash:SetAlpha(0)
  f.flashAnim = f.flash:CreateAnimationGroup()
  local fade = f.flashAnim:CreateAnimation("Alpha")
  fade:SetFromAlpha(0.9)
  fade:SetToAlpha(0)
  fade:SetDuration(0.8)

  -- Test mode only: sample cast bar.
  f.testCast = CreateFrame("StatusBar", nil, f)
  f.testCast:SetPoint("TOPLEFT", f, "BOTTOMLEFT", 0, -GAP - 1)
  f.testCast:SetPoint("TOPRIGHT", f, "BOTTOMRIGHT", 0, -GAP - 1)
  f.testCast:SetStatusBarTexture(FLAT)
  f.testCast:SetMinMaxValues(0, 1)
  f.testCast:SetValue(0.6)
  Border(f.testCast)
  f.testCast:Hide()

  frames[i] = f
  return f
end

-------------------------------------------------------------------------------
-- Unit data (all of it may be secret: only passed into widgets)
-------------------------------------------------------------------------------
local function UpdateHealth(f)
  local unit = f.unit
  if not UnitExists(unit) then return end
  f.health:SetMinMaxValues(0, UnitHealthMax(unit))
  f.health:SetValue(UnitHealth(unit))
end

local function UpdateName(f)
  if UnitExists(f.unit) then
    f.name:SetText(UnitName(f.unit))
  else
    f.name:SetText("")
  end
end

-- Spec icon, spec name and class color: Blizzard's helper writes them (secret-safe).
local function UpdateSpec(f)
  if not (UnitFrameUtil and UnitFrameUtil.UpdateArenaOpponentSpecDisplay) then return end
  pcall(UnitFrameUtil.UpdateArenaOpponentSpecDisplay, {
    specPortrait = f.spec.icon,
    specNameText = f.specName,
    barTexture = f.health:GetStatusBarTexture(),
  }, f.index)
end

local function UpdatePresence(f)
  -- Unit out of sight (stealth, before the gates): faded.
  local exists = UnitExists(f.unit)
  if IsSecret(exists) then exists = true end
  f.health:SetAlpha(exists and 1 or 0.4)
end

local function UpdateTargets()
  for _, f in ipairs(frames) do
    if UnitExists(f.unit) then
      -- UnitIsUnit may be secret in arenas, or nil when it can't compare.
      LaifUI.AlphaIf(f.target, UnitIsUnit(f.unit, "target"))
      LaifUI.AlphaIf(f.focus, Opt("focus") and UnitIsUnit(f.unit, "focus"))
    else
      f.target:SetAlpha(0)
      f.focus:SetAlpha(0)
    end
  end
end

local function UpdateAll(f)
  UpdateName(f)
  UpdateSpec(f)
  UpdateHealth(f)
  UpdatePresence(f)
end

-------------------------------------------------------------------------------
-- Blizzard's pieces: cast bar, trinket, DR
-------------------------------------------------------------------------------
local CAST_START = { UNIT_SPELLCAST_START = true, UNIT_SPELLCAST_CHANNEL_START = true, UNIT_SPELLCAST_EMPOWER_START = true }
local CAST_STOP = { UNIT_SPELLCAST_STOP = true, UNIT_SPELLCAST_CHANNEL_STOP = true, UNIT_SPELLCAST_EMPOWER_STOP = true,
  UNIT_SPELLCAST_INTERRUPTED = true, UNIT_SPELLCAST_FAILED = true }

local function ColorCast(bar)
  local c = KickColor()
  bar:SetStatusBarColor(c[1], c[2], c[3])
end

local function OnFillTexture(bar)
  if not bar.laifFrame then return end
  bar:SetStatusBarTexture(FLAT)
  ColorCast(bar)
end

local function OnCastEvent(bar, event, _, _, spellID)
  local f = bar.laifFrame
  if not f then return end
  if CAST_START[event] then
    local notInterruptible
    if event == "UNIT_SPELLCAST_START" then
      notInterruptible = select(8, UnitCastingInfo(f.unit))
    else
      notInterruptible = select(7, UnitChannelInfo(f.unit))
    end
    -- type() is safe on secret values (a comparison would error).
    if type(notInterruptible) == "boolean" then LaifUI.AlphaIf(f.shield, notInterruptible) else f.shield:SetAlpha(0) end
    if Opt("important") and type(spellID) == "number" and C_Spell.IsSpellImportant then
      LaifUI.AlphaIf(f.glow, C_Spell.IsSpellImportant(spellID))
    else
      f.glow:SetAlpha(0)
    end
  elseif CAST_STOP[event] then
    f.shield:SetAlpha(0)
    f.glow:SetAlpha(0)
  end
end

local function AdoptCastBar(f, bar)
  if bar.laifFrame ~= f then
    bar.laifFrame = f
    bar:SetParent(f)
    for _, key in ipairs({ "Border", "BarBorder", "TextBorder", "Flash", "BorderShield" }) do
      if bar[key] then bar[key]:SetAlpha(0) end
    end
    if bar.Background then
      bar.Background:SetTexture(FLAT)
      bar.Background:SetVertexColor(0.05, 0.05, 0.05, 0.85)
    end
    if bar.Text then
      bar.Text:SetFont(FONT, 10, "OUTLINE")
      bar.Text:SetShadowOffset(0, 0)
      bar.Text:ClearAllPoints()
      bar.Text:SetPoint("LEFT", 4, 0)
      bar.Text:SetPoint("RIGHT", -4, 0)
    end
    Border(bar)
    f.shield = bar:CreateTexture(nil, "ARTWORK", nil, 7)
    f.shield:SetColorTexture(0, 0, 0, 0.55)
    f.shield:SetAllPoints(bar:GetStatusBarTexture())
    f.shield:SetAlpha(0)
    f.glow = LaifUI.CreateBorder(bar, 2)
    f.glow:SetPoint("TOPLEFT", -3, 3)
    f.glow:SetPoint("BOTTOMRIGHT", 3, -3)
    f.glow:SetBorderColor(1, 0.2, 0.2, 1)
    f.glow:SetAlpha(0)
    if bar.Icon then
      Crop(bar.Icon)
      f.castIconBorder = LaifUI.CreateBorder(bar)
      f.castIconBorder:SetPoint("TOPLEFT", bar.Icon, "TOPLEFT", -1, 1)
      f.castIconBorder:SetPoint("BOTTOMRIGHT", bar.Icon, "BOTTOMRIGHT", 1, -1)
    end
    hooksecurefunc(bar, "UpdateBarFillTexture", OnFillTexture)
    bar:HookScript("OnEvent", OnCastEvent)
  end
  bar:ClearAllPoints()
  bar:SetPoint("TOPLEFT", f, "BOTTOMLEFT", 0, -GAP - 1)
  bar:SetPoint("TOPRIGHT", f, "BOTTOMRIGHT", 0, -GAP - 1)
  bar:SetHeight(CAST_HEIGHT)
  if bar.Icon then
    bar.Icon:ClearAllPoints()
    bar.Icon:SetSize(CAST_HEIGHT, CAST_HEIGHT)
    bar.Icon:SetPoint("TOPRIGHT", bar, "TOPLEFT", -GAP - 1, 0)
  end
end

-- Voice: Windows' text-to-speech via the game (female voice preferred).
local FEMALE = { "hedda", "katja", "zira", "hazel", "susan", "aria", "jenny", "female", "frau" }
local voiceID
local function FemaleVoice()
  if voiceID ~= nil then return voiceID or nil end
  voiceID = false
  local voices = C_VoiceChat and C_VoiceChat.GetTtsVoices and C_VoiceChat.GetTtsVoices()
  if type(voices) ~= "table" or #voices == 0 then return nil end
  for _, v in ipairs(voices) do
    local name = type(v.name) == "string" and v.name:lower() or ""
    for _, hint in ipairs(FEMALE) do
      if name:find(hint, 1, true) then voiceID = v.voiceID return voiceID end
    end
  end
  voiceID = voices[1].voiceID
  return voiceID
end

local function Say(text)
  local id = FemaleVoice()
  if id and C_VoiceChat.SpeakText then
    C_VoiceChat.SpeakText(id, text, 1, 100, true)
    return true
  end
end

-- At most one alert per opponent every 30 s: Blizzard sometimes clears and sets the
-- cooldown again while it runs (a trinket has at least 90 s cooldown).
local ALERT_LOCK = 30
local function OnTrinketUsed(f)
  if not (Opt("trinketAlert") and InArena()) then return end
  local now = GetTime()
  if f.lastTrinketAlert and now - f.lastTrinketAlert < ALERT_LOCK then return end
  f.lastTrinketAlert = now
  f.flashAnim:Restart()
  if not (Opt("trinketVoice") and Say(L["ARENA_SAY_TRINKET"])) then
    PlaySound(SOUNDKIT.RAID_WARNING, "Master")
  end
end

local function AdoptTrinket(f, trinket)
  if trinket.laifFrame ~= f then
    trinket.laifFrame = f
    trinket:SetParent(f)
    Crop(trinket.Icon)
    -- Blizzard sets the cooldown on every arena cooldown update and clears it when the
    -- trinket is ready: only the first SetCooldown after a Clear is a use.
    hooksecurefunc(trinket.Cooldown, "SetCooldown", function()
      local owner = trinket.laifFrame
      if owner and not owner.trinketOnCD then
        owner.trinketOnCD = true
        OnTrinketUsed(owner)
      end
    end)
    hooksecurefunc(trinket.Cooldown, "Clear", function()
      local owner = trinket.laifFrame
      if owner then owner.trinketOnCD = nil end
    end)
  end
  trinket:SetFrameLevel(f.trinketSlot:GetFrameLevel() + 1)
  trinket:ClearAllPoints()
  trinket:SetAllPoints(f.trinketSlot)
end

local function AdoptDR(f, tray)
  if tray.laifFrame ~= f then
    tray.laifFrame = f
    tray:SetParent(f)
  end
  tray:ClearAllPoints()
  tray:SetPoint("LEFT", f.trinketSlot, "RIGHT", GAP + 2, 0)
end

-- Takes (again) the pieces of Blizzard's arena frame i; Blizzard re-anchors some
-- of them on every layout pass, so this runs after each one.
local adoptPending = false
local function AdoptPieces()
  if not (enabled and CompactArenaFrame) then return end
  -- Our frames are secure: anchoring to them is only allowed out of combat.
  if InCombatLockdown() then adoptPending = true return end
  adoptPending = false
  for i, member in ipairs(CompactArenaFrame.memberUnitFrames or {}) do
    local f = frames[i]
    if f then
      if member.CastingBarFrame then AdoptCastBar(f, member.CastingBarFrame) end
      if member.CcRemoverFrame then AdoptTrinket(f, member.CcRemoverFrame) end
      if member.SpellDiminishStatusTray then AdoptDR(f, member.SpellDiminishStatusTray) end
    end
  end
end

-- Blizzard's arena frames: hidden inside arenas (re-parented, out of combat only).
-- Their own parents are remembered: the title ("Arena") normally hangs on the arena
-- frame and would stay on screen if it were given back to UIParent.
local originalParent = {}
local function UpdateBlizzardFrames()
  if not CompactArenaFrame or InCombatLockdown() then return end
  local hide = enabled and InArena()
  for _, frame in ipairs({ CompactArenaFrame, CompactArenaFrameTitle }) do
    if frame then
      local current = frame:GetParent()
      if current ~= hiddenParent and originalParent[frame] == nil then originalParent[frame] = current or false end
      local parent = hide and hiddenParent or originalParent[frame]
      if parent ~= nil and current ~= parent then frame:SetParent(parent or nil) end
    end
  end
end

local hooked = false
local function HookBlizzard()
  if hooked or not CompactArenaFrame then return end
  hooked = true
  hooksecurefunc(CompactArenaFrame, "UpdateLayout", AdoptPieces)
  hooksecurefunc(CompactArenaFrame, "RefreshMembers", AdoptPieces)
  CompactArenaFrame:HookScript("OnShow", UpdateBlizzardFrames)
end

-------------------------------------------------------------------------------
-- Size and spacing (settings). Secure frames: resized out of combat only.
-------------------------------------------------------------------------------
local layoutPending = false
local function Layout()
  if not holder then return end
  if InCombatLockdown() then layoutPending = true return end
  layoutPending = false
  WIDTH = LaifUI.GetOption(MODULE, "width")
  HEIGHT = LaifUI.GetOption(MODULE, "height")
  CAST_HEIGHT = LaifUI.GetOption(MODULE, "castHeight")
  SPACING = LaifUI.GetOption(MODULE, "spacing")
  local stride = HEIGHT + GAP + 1 + CAST_HEIGHT + SPACING
  holder:SetScale(LaifUI.GetOption(MODULE, "scale") / 100)
  holder:SetSize(WIDTH, stride * MAX - SPACING)
  for i, f in ipairs(frames) do
    f:SetSize(WIDTH, HEIGHT)
    f:ClearAllPoints()
    f:SetPoint("TOPRIGHT", holder, "TOPRIGHT", 0, -(i - 1) * stride)
    f.spec:SetSize(HEIGHT, HEIGHT)
    f.trinketSlot:SetSize(HEIGHT, HEIGHT)
    f.testCast:SetHeight(CAST_HEIGHT)
  end
  AdoptPieces()
end

-------------------------------------------------------------------------------
-- Visibility (secure frames: out of combat only)
-------------------------------------------------------------------------------
local function NumOpponents()
  local n = GetNumArenaOpponentSpecs and GetNumArenaOpponentSpecs() or 0
  if IsSecret(n) or n == 0 then n = GetNumArenaOpponents and GetNumArenaOpponents() or 0 end
  if IsSecret(n) then n = MAX end
  return n
end

local pendingVisibility = false
local function UpdateVisibility()
  if InCombatLockdown() then
    pendingVisibility = true
    return
  end
  pendingVisibility = false
  local show = enabled and InArena() and not testMode
  local count = show and NumOpponents() or 0
  for i, f in ipairs(frames) do
    if testMode then
      f:SetShown(true)
    else
      f:SetShown(show and i <= count)
      f.testCast:Hide()
      if show and i <= count then UpdateAll(f) end
    end
  end
end

-------------------------------------------------------------------------------
-- Test mode (/larena)
-------------------------------------------------------------------------------
local TEST = {
  { spec = 62,  class = "MAGE",   name = "Arena 1", health = 0.75 },
  { spec = 256, class = "PRIEST", name = "Arena 2", health = 0.45 },
  { spec = 261, class = "ROGUE",  name = "Arena 3", health = 1 },
}

local function SetTestMode(on)
  if InCombatLockdown() or (on and InArena()) then return end
  testMode = on and enabled or false
  holder.mover:SetShown(testMode)
  for i, f in ipairs(frames) do
    if testMode then
      local t = TEST[i]
      local _, specName, _, icon = GetSpecializationInfoByID(t.spec)
      local color = RAID_CLASS_COLORS[t.class]
      f.name:SetText(t.name)
      f.specName:SetText(specName or "")
      f.spec.icon:SetTexture(icon)
      f.health:SetMinMaxValues(0, 1)
      f.health:SetValue(t.health)
      f.health:GetStatusBarTexture():SetVertexColor(color.r, color.g, color.b)
      f.health:SetAlpha(1)
      f.testCast:Show()
      local c = KickColor()
      f.testCast:SetStatusBarColor(c[1], c[2], c[3])
    else
      f.testCast:Hide()
    end
  end
  UpdateVisibility()
end

local function ResetPosition()
  if InCombatLockdown() then return end
  LaifUIDB[POS_KEY] = nil
  holder:ClearAllPoints()
  holder:SetPoint("RIGHT", UIParent, "RIGHT", -168, -55)
end

SLASH_LAIFUIARENA1 = "/larena"
SlashCmdList["LAIFUIARENA"] = function(msg)
  if not enabled then return end
  msg = strtrim((msg or ""):lower())
  if msg == "voice" then
    if not Say(L["ARENA_SAY_TRINKET"]) then LaifUI.Print(L["ARENA_NO_VOICE"]) end
    return
  end
  if msg == "reset" then
    ResetPosition()
  else
    SetTestMode(not testMode)
  end
end

-------------------------------------------------------------------------------
-- Dampening
-------------------------------------------------------------------------------
local dampening, dampeningTicker

local function UpdateDampening()
  local percent = C_Commentator and C_Commentator.GetDampeningPercent and C_Commentator.GetDampeningPercent()
  if type(percent) ~= "number" or IsSecret(percent) or percent <= 0 then
    dampening:Hide()
  else
    dampening.text:SetFormattedText(L["ARENA_DAMPENING"], percent)
    dampening:Show()
  end
end

local function StartDampening()
  if not (Opt("dampening") and InArena()) then
    if dampeningTicker then dampeningTicker:Cancel() dampeningTicker = nil end
    if dampening then dampening:Hide() end
    return
  end
  if not dampening then
    dampening = CreateFrame("Frame", nil, holder)
    dampening:SetSize(200, 16)
    dampening:SetPoint("BOTTOM", holder, "TOP", 0, 6)
    dampening.text = dampening:CreateFontString(nil, "OVERLAY")
    dampening.text:SetFont(FONT, 12, "OUTLINE")
    dampening.text:SetPoint("CENTER")
    dampening.text:SetTextColor(1, 0.82, 0)
  end
  if not dampeningTicker then dampeningTicker = C_Timer.NewTicker(1, UpdateDampening) end
  UpdateDampening()
end

-------------------------------------------------------------------------------
-- Events
-------------------------------------------------------------------------------
local unitEvents = CreateFrame("Frame")
local UNIT_EVENTS = { "UNIT_HEALTH", "UNIT_MAXHEALTH", "UNIT_NAME_UPDATE" }

unitEvents:SetScript("OnEvent", function(_, event, unit)
  local f = frames[tonumber(type(unit) == "string" and not IsSecret(unit) and unit:match("^arena(%d)$") or 0)]
  if not f or testMode then return end
  if event == "UNIT_NAME_UPDATE" then UpdateName(f) else UpdateHealth(f) end
end)

local function RegisterUnits(on)
  for _, event in ipairs(UNIT_EVENTS) do
    if on then unitEvents:RegisterUnitEvent(event, "arena1", "arena2", "arena3")
    else unitEvents:UnregisterEvent(event) end
  end
end

local function RecolorCasts()
  if not (enabled and holder and InArena()) then return end
  for _, f in ipairs(frames) do
    local member = CompactArenaFrame and CompactArenaFrame.memberUnitFrames and CompactArenaFrame.memberUnitFrames[f.index]
    local bar = member and member.CastingBarFrame
    if bar and bar.laifFrame and bar:IsShown() then ColorCast(bar) end
  end
end

-- Your interrupt came off / went on cooldown (Core works it out once for all bars).
LaifUI.OnKickChanged(function() RecolorCasts() end)

local function EnterWorld()
  for _, f in ipairs(frames) do f.trinketOnCD, f.lastTrinketAlert = nil, nil end
  HookBlizzard()
  UpdateBlizzardFrames()
  AdoptPieces()
  RegisterUnits(enabled and InArena())
  if testMode and InArena() then SetTestMode(false) end
  UpdateVisibility()
  UpdateTargets()
  StartDampening()
end

local events = CreateFrame("Frame")
events:SetScript("OnEvent", function(_, event, ...)
  if event == "PLAYER_LOGIN" then
    CreateHolder()
    for i = 1, MAX do CreateArenaFrame(i) end
    Layout()
    if CompactArenaFrame_Generate then
      hooksecurefunc("CompactArenaFrame_Generate", function()
        if enabled then HookBlizzard() AdoptPieces() UpdateBlizzardFrames() end
      end)
    end
    if enabled then
      pcall(SetCVar, "pvpFramesDisplayClassColor", "1")
      pcall(SetCVar, "spellDiminishPVPEnemiesEnabled", "1")
    end
    return
  end
  if not (enabled and holder) then return end
  if event == "PLAYER_ENTERING_WORLD" then
    EnterWorld()
  elseif event == "ARENA_OPPONENT_UPDATE" or event == "ARENA_PREP_OPPONENT_SPECIALIZATIONS" then
    UpdateBlizzardFrames()
    UpdateVisibility()
    for _, f in ipairs(frames) do if f:IsShown() then UpdateAll(f) end end
    UpdateTargets()
  elseif event == "PVP_MATCH_STATE_CHANGED" then
    StartDampening()
  elseif event == "PLAYER_TARGET_CHANGED" or event == "PLAYER_FOCUS_CHANGED" then
    UpdateTargets()
  elseif event == "PLAYER_REGEN_ENABLED" then
    if pendingVisibility then UpdateVisibility() end
    if adoptPending then AdoptPieces() end
    if layoutPending then Layout() end
    UpdateBlizzardFrames()
  end
end)
for _, event in ipairs({ "PLAYER_LOGIN", "PLAYER_ENTERING_WORLD", "ARENA_OPPONENT_UPDATE",
  "ARENA_PREP_OPPONENT_SPECIALIZATIONS", "PVP_MATCH_STATE_CHANGED", "PLAYER_TARGET_CHANGED",
  "PLAYER_FOCUS_CHANGED", "PLAYER_REGEN_ENABLED" }) do
  events:RegisterEvent(event)
end

local function Apply(isEnabled)
  local was = enabled
  enabled = isEnabled
  if not (IsLoggedIn() and holder) then return end
  if enabled then
    EnterWorld()
  elseif was then
    if testMode then SetTestMode(false) end
    RegisterUnits(false)
    UpdateVisibility()
    StartDampening()
    LaifUI.Print(L["ARENA_RELOAD"])
  end
end

LaifUI.RegisterModule({
  key      = MODULE,
  category = "pvp",
  label    = L["ARENA_LABEL"],
  tooltip  = L["ARENA_TOOLTIP"],
  default  = true,
  options  = {
    { key = "kickColor",    label = L["ARENA_OPT_KICK"],      tooltip = L["ARENA_OPT_KICK_TIP"],      default = true },
    { key = "important",    label = L["ARENA_OPT_IMPORTANT"], tooltip = L["ARENA_OPT_IMPORTANT_TIP"], default = true },
    { key = "trinketAlert", label = L["ARENA_OPT_TRINKET"],   tooltip = L["ARENA_OPT_TRINKET_TIP"],   default = true },
    { key = "trinketVoice", label = L["ARENA_OPT_VOICE"],     tooltip = L["ARENA_OPT_VOICE_TIP"],     default = true },
    { key = "focus",        label = L["ARENA_OPT_FOCUS"],     tooltip = L["ARENA_OPT_FOCUS_TIP"],     default = true },
    { key = "dampening",    label = L["ARENA_OPT_DAMPENING"], tooltip = L["ARENA_OPT_DAMPENING_TIP"], default = true },
    { key = "width",      type = "slider", label = L["ARENA_OPT_WIDTH"],   tooltip = L["ARENA_OPT_WIDTH_TIP"],   min = 120, max = 320, step = 5, default = 190, format = "%d px" },
    { key = "height",     type = "slider", label = L["ARENA_OPT_HEIGHT"],  tooltip = L["ARENA_OPT_HEIGHT_TIP"],  min = 20,  max = 60,  step = 1, default = 34,  format = "%d px" },
    { key = "castHeight", type = "slider", label = L["ARENA_OPT_CAST"],    tooltip = L["ARENA_OPT_CAST_TIP"],    min = 8,   max = 30,  step = 1, default = 14,  format = "%d px" },
    { key = "spacing",    type = "slider", label = L["ARENA_OPT_SPACING"], tooltip = L["ARENA_OPT_SPACING_TIP"], min = 0,   max = 60,  step = 1, default = 22,  format = "%d px" },
    { key = "scale",      type = "slider", label = L["ARENA_OPT_SCALE"],   tooltip = L["ARENA_OPT_SCALE_TIP"],   min = 50,  max = 200, step = 5, default = 130, format = "%d %%" },
    { key = "test",       type = "button", label = L["ARENA_BTN_TEST"],    tooltip = L["ARENA_BTN_TEST_TIP"],    onClick = function() SetTestMode(not testMode) end },
    { key = "reset",      type = "button", label = L["ARENA_BTN_RESET"],   tooltip = L["ARENA_BTN_RESET_TIP"],   onClick = function() ResetPosition() end },
  },
  OnOptionChanged = function()
    if not enabled then return end
    Layout()
    UpdateTargets()
    StartDampening()
  end,
  Apply    = Apply,
})
