local addonName, ns = ...
local L = ns.L

-- Enemy cast bars & nameplates
-- * Kick colors: the cast bars of your target, your focus and enemy nameplates are
--   green while your interrupt is ready, grey while it is on cooldown; casts you can't
--   interrupt are darkened (same colors as the Arena Frames).
-- * Arena numbers: a big "1" / "2" / "3" next to the name on the nameplates of
--   arena1-3, for callouts and to match the arena frames.
-- * Totems: enemy totems (and other minions) show their important effect as a big
--   icon with a glow above the nameplate, e.g. Grounding, Tremor, Spirit Link.
--
-- Midnight: the enemy's spell, name and GUID are secret in PvP. So nothing here reads
-- them: the comparison "is this arena2?" and the totem's aura go straight into widgets
-- that accept secrets (alpha from boolean, Blizzard's aura container).

local MODULE = "enemyPlates"
local FLAT = "Interface\\Buttons\\WHITE8X8"
local FONT = STANDARD_TEXT_FONT
local TOTEM_SIZE = 30

local enabled = false
local function Opt(key) return enabled and LaifUI.GetOption(MODULE, key) end

local function InArena()
  local _, instanceType = IsInInstance()
  return instanceType == "arena"
end

-- The value, or nil when it is secret.
local function Plain(v) return not (issecretvalue and issecretvalue(v)) and v or nil end

-------------------------------------------------------------------------------
-- Kick colors on cast bars
-------------------------------------------------------------------------------
local CAST_START = { UNIT_SPELLCAST_START = true, UNIT_SPELLCAST_CHANNEL_START = true, UNIT_SPELLCAST_EMPOWER_START = true }

local bars = {}  -- [bar] = true: hooked cast bars

local function Paint(bar)
  local c = LaifUI.KickColor()
  bar:SetStatusBarTexture(FLAT)
  bar:SetStatusBarColor(c[1], c[2], c[3])
end

-- Blizzard picks the fill texture on cast start / stop; we take over while casting.
-- Full bars (finished, interrupted) keep Blizzard's look.
local function OnFillTexture(bar, isFull)
  if not Opt("kick") or isFull then
    if bar.laifShield then bar.laifShield:SetAlpha(0) end
    return
  end
  Paint(bar)
end

local function OnCastEvent(bar, event)
  if not (bar.laifShield and CAST_START[event]) then return end
  local unit = bar.unit
  if not (Opt("kick") and unit) then bar.laifShield:SetAlpha(0) return end
  local notInterruptible
  if event == "UNIT_SPELLCAST_START" then
    notInterruptible = select(8, UnitCastingInfo(unit))
  else
    notInterruptible = select(7, UnitChannelInfo(unit))
  end
  if notInterruptible ~= nil then
    bar.laifShield:SetAlphaFromBoolean(notInterruptible, 1, 0)
  else
    bar.laifShield:SetAlpha(0)
  end
end

local function HookBar(bar)
  if not bar or bars[bar] or not bar.UpdateBarFillTexture then return end
  bars[bar] = true
  -- Dark overlay on the filled part for casts you can't interrupt.
  local fill = bar:GetStatusBarTexture()
  if fill then
    bar.laifShield = bar:CreateTexture(nil, "ARTWORK", nil, 7)
    bar.laifShield:SetColorTexture(0, 0, 0, 0.55)
    bar.laifShield:SetAllPoints(fill)
    bar.laifShield:SetAlpha(0)
  end
  hooksecurefunc(bar, "UpdateBarFillTexture", OnFillTexture)
  bar:HookScript("OnEvent", OnCastEvent)
  bar:HookScript("OnHide", function(self) if self.laifShield then self.laifShield:SetAlpha(0) end end)
end

-- Your interrupt came off / went on cooldown: recolor bars that are casting.
local function RecolorBars()
  if not Opt("kick") then return end
  for bar in pairs(bars) do
    if bar:IsVisible() and (bar.casting or bar.channeling or bar.reverseChanneling) then Paint(bar) end
  end
end

-------------------------------------------------------------------------------
-- Arena numbers
-------------------------------------------------------------------------------
local function CreateArenaNumbers(plate)
  local uf = plate.UnitFrame
  local holder = CreateFrame("Frame", nil, plate)
  holder:SetSize(1, 1)
  holder:SetFrameLevel(uf:GetFrameLevel() + 20)
  holder.digits = {}
  for i = 1, 3 do
    local d = CreateFrame("Frame", nil, holder)
    d:SetSize(24, 24)
    d:SetPoint("RIGHT", uf.HealthBarsContainer or uf, "LEFT", -4, 0)
    local text = d:CreateFontString(nil, "OVERLAY")
    text:SetFont(FONT, 20, "THICKOUTLINE")
    text:SetPoint("RIGHT")
    text:SetTextColor(1, 0.82, 0)
    text:SetText(i)
    d:SetAlpha(0)
    holder.digits[i] = d
  end
  plate.laifArena = holder
  return holder
end

local function UpdateArenaNumber(plate, unit)
  local holder = plate.laifArena
  local show = unit and Opt("arenaNumbers") and InArena() and Plain(UnitCanAttack("player", unit))
  if show and not holder then holder = CreateArenaNumbers(plate) end
  if not holder then return end
  for i, d in ipairs(holder.digits) do
    if show and UnitExists("arena" .. i) then
      -- Possibly secret in arenas: only the matching digit becomes visible. UnitIsUnit
      -- gives nil when it can't compare the two units (e.g. a stealthed opponent).
      local same = UnitIsUnit(unit, "arena" .. i)
      if issecretvalue and issecretvalue(same) then
        d:SetAlphaFromBoolean(same, 1, 0)
      else
        d:SetAlpha(same and 1 or 0)
      end
    else
      d:SetAlpha(0)
    end
  end
end

-------------------------------------------------------------------------------
-- Totems
-------------------------------------------------------------------------------
local AF = AuraUtil and AuraUtil.AuraFilters
local IMPORTANT = AF and AuraUtil.CreateFilterString(AF.Helpful, AF.Important)

local function InitTotemIcon(icon, container)
  icon:SetSize(TOTEM_SIZE, TOTEM_SIZE)
  icon:SetPoint("CENTER", container, "CENTER")
  local tex = icon:CreateTexture(nil, "ARTWORK")
  tex:SetAllPoints()
  tex:SetTexCoord(0.08, 0.92, 0.08, 0.92)
  icon:SetIcon(tex)
  local cd = CreateFrame("Cooldown", nil, icon, "CooldownFrameTemplate")
  cd:SetAllPoints()
  cd:SetDrawEdge(false)
  cd:SetReverse(true)
  icon:SetDurationCooldown(cd)
  local border = LaifUI.CreateBorder(icon, 2)
  border:SetPoint("TOPLEFT", -2, 2)
  border:SetPoint("BOTTOMRIGHT", 2, -2)
  border:SetBorderColor(1, 0.25, 0.25, 1)
  local glow = icon:CreateTexture(nil, "OVERLAY", nil, 7)
  glow:SetAtlas("clickcast-highlight-spellbook")
  glow:SetBlendMode("ADD")
  glow:SetDesaturated(true)
  glow:SetVertexColor(1, 0.3, 0.3)
  glow:SetPoint("TOPLEFT", -TOTEM_SIZE * 0.41, TOTEM_SIZE * 0.41)
  glow:SetPoint("BOTTOMRIGHT", TOTEM_SIZE * 0.41, -TOTEM_SIZE * 0.41)
  if icon.SetCancelAuraButtons then icon:SetCancelAuraButtons(nil) end
  if icon.SetHideTooltipInCombat then icon:SetHideTooltipInCombat(true) end
  if not InCombatLockdown() and icon.SetMouseMotionEnabled then icon:SetMouseMotionEnabled(false) end
end

local function CreateTotem(plate)
  local uf = plate.UnitFrame
  local ok, container = pcall(CreateFrame, "AuraContainer", nil, plate, "CustomAuraContainerTemplate")
  if not ok or not container then return end
  container:SetSize(1, 1)
  container:SetFrameLevel(uf:GetFrameLevel() + 25)
  container:SetPoint("BOTTOM", uf.HealthBarsContainer or uf, "TOP", 0, 18 + TOTEM_SIZE / 2)
  container:SetEnabled(false)
  if container.SetEditModePreviewEnabled then container:SetEditModePreviewEnabled(false) end
  container:AddAuraSlot("Important", IMPORTANT, {
    initializeFrame = function(icon) InitTotemIcon(icon, container) end,
  })
  container:Hide()
  plate.laifTotem = container
  return container
end

-- Enemy minion (totem, guardian ...). Not secret-safe values count as "no".
local function IsEnemyTotem(unit)
  if not UnitIsMinion then return false end
  return Plain(UnitCanAttack("player", unit)) and Plain(UnitIsMinion(unit)) and true or false
end

local function UpdateTotem(plate, unit)
  local container = plate.laifTotem
  local show = unit and IMPORTANT and Opt("totems") and IsEnemyTotem(unit)
  if show and not container then container = CreateTotem(plate) end
  if not container then return end
  if show then
    container:SetUnit(unit)
    container:SetEnabled(true)
    container:Show()
  else
    container:SetEnabled(false)
    container:Hide()
  end
end

-------------------------------------------------------------------------------
-- Nameplates
-------------------------------------------------------------------------------
local function GetPlate(unit)
  local plate = C_NamePlate.GetNamePlateForUnit(unit, issecure())
  if not plate or plate:IsForbidden() or not plate.UnitFrame then return end
  return plate
end

local function PlateAdded(unit)
  local plate = GetPlate(unit)
  if not plate then return end
  plate.laifUnit = unit
  local castBar = plate.UnitFrame.castBar
  if castBar then HookBar(castBar) end
  UpdateArenaNumber(plate, unit)
  UpdateTotem(plate, unit)
end

local function PlateRemoved(unit)
  local plate = GetPlate(unit)
  if not plate then return end
  plate.laifUnit = nil
  UpdateArenaNumber(plate, nil)
  UpdateTotem(plate, nil)
end

local function RefreshPlates()
  for _, plate in ipairs(C_NamePlate.GetNamePlates(issecure())) do
    if not plate:IsForbidden() and plate.UnitFrame then
      local unit = plate.UnitFrame.unit or plate.laifUnit
      if unit then PlateAdded(unit) end
    end
  end
end

-------------------------------------------------------------------------------
-- Events
-------------------------------------------------------------------------------
local events = CreateFrame("Frame")
events:SetScript("OnEvent", function(_, event, unit)
  if event == "NAME_PLATE_UNIT_ADDED" then
    PlateAdded(unit)
  elseif event == "NAME_PLATE_UNIT_REMOVED" then
    PlateRemoved(unit)
  elseif event == "SPELL_UPDATE_COOLDOWN" then
    RecolorBars()
  else  -- arena opponents changed / zone changed
    RefreshPlates()
  end
end)

local REGISTERED = { "NAME_PLATE_UNIT_ADDED", "NAME_PLATE_UNIT_REMOVED", "SPELL_UPDATE_COOLDOWN",
  "ARENA_OPPONENT_UPDATE", "PLAYER_ENTERING_WORLD" }

local function Apply(isEnabled)
  enabled = isEnabled
  for _, event in ipairs(REGISTERED) do
    if enabled then events:RegisterEvent(event) else events:UnregisterEvent(event) end
  end
  if not IsLoggedIn() then return end
  HookBar(TargetFrameSpellBar)
  HookBar(FocusFrameSpellBar)
  RefreshPlates()
  if not enabled then
    for bar in pairs(bars) do if bar.laifShield then bar.laifShield:SetAlpha(0) end end
  end
end

local loginFrame = CreateFrame("Frame")
loginFrame:RegisterEvent("PLAYER_LOGIN")
loginFrame:SetScript("OnEvent", function()
  if enabled then Apply(true) end
end)

LaifUI.RegisterModule({
  key      = MODULE,
  category = "pvp",
  label    = L["EP_LABEL"],
  tooltip  = L["EP_TOOLTIP"],
  default  = true,
  options  = {
    { key = "kick",         label = L["EP_OPT_KICK"],   tooltip = L["EP_OPT_KICK_TIP"],   default = true },
    { key = "arenaNumbers", label = L["EP_OPT_ARENA"],  tooltip = L["EP_OPT_ARENA_TIP"],  default = true },
    { key = "totems",       label = L["EP_OPT_TOTEMS"], tooltip = L["EP_OPT_TOTEMS_TIP"], default = true },
  },
  OnOptionChanged = function() if enabled and IsLoggedIn() then RefreshPlates() end end,
  Apply    = Apply,
})
