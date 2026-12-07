local addonName, ns = ...
local L = ns.L

-- Important debuffs: a second debuff bar with only what needs a reaction. Blizzard's
-- debuff frame (below the buffs) keeps showing every debuff.
--
-- Shown: boss / dungeon mechanics (Blizzard flags them as boss auras; red time) and
-- debuffs someone in the group can dispel. Debuffs whose full duration is over 60
-- seconds (or permanent) are left out: they last the fight and need no reaction.
-- Loss of control has its own display (module Loss of Control).
--
-- How: Blizzard's custom aura container (WoW 12), made for addon aura bars. The
-- client filters and fills the buttons itself, also while auras are secret in combat.
-- Filtering debuffs on yourself by spell ID is not allowed there (by design), so the
-- selection uses Blizzard's flags, not a list of spells.
--
-- Place and look: where the debuff frame sits in Edit Mode layout "Default" (above the
-- Cooldown Manager's buff bars, growing right, 9 per row, icons at 200 %).
--
-- Deserter: while it's active, its icon and time left show see-through over the queue
-- eye (why queuing doesn't work); not in instances.

local MODULE = "importantDebuffs"

local SCALE = 2           -- Edit Mode "Icon size 200 %"
local PER_ROW = 9
local SPACING = 5         -- between icons (unscaled)
local BUTTON_W, BUTTON_H = 30, 40   -- Blizzard's aura button: icon 30 + time below
local MAX_DURATION = 60   -- seconds; longer (and permanent) debuffs are left out
local BOSS_COLOR = { 1, 0.25, 0.25 }

local enabled = false
local function Opt(key) return enabled and LaifUI.GetOption(MODULE, key) end

-------------------------------------------------------------------------------
-- Debuff bar
-------------------------------------------------------------------------------
local container

-- Runs once per button, inside Blizzard's secure frame creation.
local function InitButton(button, timeColor)
  button:SetSize(BUTTON_W, BUTTON_H)
  local icon = button:CreateTexture(nil, "BACKGROUND")
  icon:SetSize(BUTTON_W, BUTTON_W)
  icon:SetPoint("TOP")
  button:SetIcon(icon)

  local border = button:CreateTexture(nil, "OVERLAY")
  border:SetSize(BUTTON_W + 3, BUTTON_W + 3)
  border:SetPoint("CENTER", icon, "CENTER")
  button:AddDispelTypeTexture(border, { showWithoutDispelType = false })

  local count = button:CreateFontString(nil, "OVERLAY", "NumberFontNormal")
  count:SetPoint("BOTTOMRIGHT", icon, "BOTTOMRIGHT", -2, 2)
  button:SetApplicationCount(count)

  local duration = button:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
  duration:SetPoint("TOP", icon, "BOTTOM", 0, 0)
  if timeColor then duration:SetTextColor(timeColor[1], timeColor[2], timeColor[3]) end
  button:SetDurationText(duration)
  if timeColor then duration:SetTextColor(timeColor[1], timeColor[2], timeColor[3]) end
end

local function Place()
  if not container then return end
  container:ClearAllPoints()
  local bars = BuffBarCooldownViewer
  if bars then
    container:SetPoint("BOTTOMLEFT", bars, "TOPLEFT", 0, 4 / SCALE)
  else
    container:SetPoint("BOTTOM", UIParent, "CENTER", 0, -120 / SCALE)
  end
end

local function CreateBar()
  if container then return true end
  if not (AnchorUtil and AnchorUtil.FlowLayoutAxis and AuraContainerSortMethod) then return false end
  local ok, frame = pcall(CreateFrame, "AuraContainer", "LaifUIImportantDebuffs", UIParent, "CustomAuraContainerTemplate")
  if not ok or not frame then return false end
  container = frame
  container:SetScale(SCALE)
  container:SetFlowLayoutAxis(AnchorUtil.FlowLayoutAxis.Horizontal)
  container:SetFlowLayoutAnchorPoint("BOTTOMLEFT")
  container:SetFlowLayoutGrowthDirection(AnchorUtil.FlowDirection.Right, AnchorUtil.FlowDirection.Up)
  container:SetFlowLayoutMaximumLineSize(PER_ROW * (BUTTON_W + SPACING))
  local layout = { elementSpacing = SPACING, lineSpacing = SPACING, groupSpacing = SPACING }

  -- Boss / dungeon mechanics first, with a red time.
  container:AddAuraGroup("boss", "HARMFUL", {
    initializeFrame = function(button) InitButton(button, BOSS_COLOR) end,
    candidateFilters = { isBossOrRoleAura = true, maxDuration = MAX_DURATION },
    sortMethod = AuraContainerSortMethod.Expiration,
    layout = layout,
  })
  -- Then what the group can dispel (not the boss ones again).
  container:AddAuraGroup("dispel", "HARMFUL|RAID_PLAYER_DISPELLABLE", {
    initializeFrame = function(button) InitButton(button) end,
    candidateFilters = { isBossOrRoleAura = false, maxDuration = MAX_DURATION },
    sortMethod = AuraContainerSortMethod.Expiration,
    layout = layout,
  })
  container:SetUnit("player")
  Place()
  return true
end

local barPending = false
local function UpdateBar()
  if not IsLoggedIn() then return end
  -- Created / changed out of combat only (retried when combat ends).
  barPending = InCombatLockdown()
  if barPending then return end
  local on = Opt("bar")
  if on and not CreateBar() then return end
  if container then
    container:SetEnabled(on and true or false)
    container:SetShown(on and true or false)
    if on then Place() end
  end
end

-------------------------------------------------------------------------------
-- Deserter over the queue eye
-------------------------------------------------------------------------------
local DESERTER = 26013
local DESERTER_ALPHA = 0.6
local deserterFrame

local function Readable(v)
  return v ~= nil and not (issecretvalue and issecretvalue(v))
end

local function DeserterLeft()
  if not Opt("deserter") or IsInInstance() then return nil end
  local ok, aura = pcall(C_UnitAuras.GetPlayerAuraBySpellID, DESERTER)
  if not (ok and Readable(aura) and type(aura) == "table") then return nil end
  local exp = aura.expirationTime
  if not Readable(exp) or exp == 0 then return nil end
  local left = exp - GetTime()
  return left > 0 and left or nil
end

local function FormatLeft(left)
  if left >= 60 then return math.ceil(left / 60) .. " m" end
  return math.ceil(left) .. " s"
end

local function UpdateDeserter()
  local left = DeserterLeft()
  if not left or not QueueStatusButton then
    if deserterFrame then deserterFrame:Hide() end
    return
  end
  if not deserterFrame then
    local f = CreateFrame("Frame", nil, UIParent)
    f:SetSize(30, 30)
    f:SetFrameStrata("HIGH")
    f:EnableMouse(false)  -- the eye stays clickable
    f.icon = f:CreateTexture(nil, "ARTWORK")
    f.icon:SetAllPoints()
    f.icon:SetTexture(C_Spell.GetSpellTexture(DESERTER) or 134400)
    f.icon:SetTexCoord(0.08, 0.92, 0.08, 0.92)
    f.text = f:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
    f.text:SetPoint("TOP", f, "BOTTOM", 0, -1)
    f.elapsed = 0
    f:SetScript("OnUpdate", function(self, elapsed)
      self.elapsed = self.elapsed + elapsed
      if self.elapsed < 1 then return end
      self.elapsed = 0
      UpdateDeserter()
    end)
    deserterFrame = f
  end
  deserterFrame:ClearAllPoints()
  deserterFrame:SetPoint("CENTER", QueueStatusButton, "CENTER")
  deserterFrame:SetAlpha(DESERTER_ALPHA)
  deserterFrame.text:SetText(FormatLeft(left))
  deserterFrame:Show()
end

-------------------------------------------------------------------------------
-- Module
-------------------------------------------------------------------------------
local function Update()
  UpdateBar()
  UpdateDeserter()
end

local events = CreateFrame("Frame")
events:RegisterEvent("PLAYER_LOGIN")
events:RegisterEvent("PLAYER_ENTERING_WORLD")
events:RegisterEvent("PLAYER_REGEN_ENABLED")
events:RegisterUnitEvent("UNIT_AURA", "player")
events:SetScript("OnEvent", function(_, event)
  if event == "PLAYER_LOGIN" then
    -- Settings of the old Debuff Blacklist (replaced by this module).
    LaifUIDB.debuffBlacklistList, LaifUIDB.debuffBlacklistLust, LaifUIDB.debuffBlacklistDeserter = nil, nil, nil
    LaifUIDB.debuffBlacklist = nil
    Update()
  elseif event == "PLAYER_REGEN_ENABLED" then
    if barPending then UpdateBar() end
  elseif event == "PLAYER_ENTERING_WORLD" then
    Update()
  elseif enabled then
    UpdateDeserter()
  end
end)

local function Apply(isEnabled)
  enabled = isEnabled
  Update()
end

LaifUI.RegisterModule({
  key      = MODULE,
  category = "combat",
  label    = L["ID_LABEL"],
  tooltip  = L["ID_TOOLTIP"],
  default  = true,
  options  = {
    { key = "bar",      label = L["ID_OPT_BAR"],      tooltip = L["ID_OPT_BAR_TIP"],      default = true },
    { key = "deserter", label = L["ID_OPT_DESERTER"], tooltip = L["ID_OPT_DESERTER_TIP"], default = true },
  },
  OnOptionChanged = function() Update() end,
  Apply    = Apply,
})
