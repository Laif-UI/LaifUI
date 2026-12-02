local addonName, ns = ...
local L = ns.L

-- Dungeon Teleports
-- Click a dungeon portrait in the Mythic+ Dungeons window (Group Finder ->
-- Mythic+ Dungeons) to cast its teleport. Each portrait gets an invisible
-- secure spell button on top; Blizzard's own tooltip (best runs, score) is kept
-- and extended with the teleport state.

local MODULE = "dungeonTeleports"

-- [challenge mapID] = { teleport spellIDs } (first one the player knows is used)
local TELEPORTS = {
  -- Midnight
  [557] = { 1254400 },           -- Windrunner Spire
  [558] = { 1254572 },           -- Magisters' Terrace
  [559] = { 1254563 },           -- Nexus-Point Xenas
  [560] = { 1254559 },           -- Maisara Caverns
  [584] = { 1286801 },           -- The Blinding Vale
  [585] = { 1286804 },           -- Voidscar Arena
  [586] = { 1286807 },           -- Den of Nalorakk
  [587] = { 1286809 },           -- Murder Row
  [588] = { 1286812 },           -- Altar of Fangs
  -- The War Within
  [499] = { 445444 },            -- Priory of the Sacred Flame
  [500] = { 445443 },            -- The Rookery
  [501] = { 445269 },            -- The Stonevault
  [502] = { 445416 },            -- City of Threads
  [503] = { 445417 },            -- Ara-Kara, City of Echoes
  [504] = { 445441 },            -- Darkflame Cleft
  [505] = { 445414 },            -- The Dawnbreaker
  [506] = { 445440 },            -- Cinderbrew Meadery
  [507] = { 445424 },            -- Grim Batol
  [525] = { 1216786 },           -- Operation: Floodgate
  [542] = { 1237215 },           -- Eco-Dome Al'dani
  -- Dragonflight
  [399] = { 393256 },            -- Ruby Life Pools
  [400] = { 393262 },            -- The Nokhud Offensive
  [401] = { 393279 },            -- The Azure Vault
  [402] = { 393273 },            -- Algeth'ar Academy
  [403] = { 393222 },            -- Uldaman: Legacy of Tyr
  [404] = { 393276 },            -- Neltharus
  [405] = { 393267 },            -- Brackenhide Hollow
  [406] = { 393283 },            -- Halls of Infusion
  [463] = { 424197 },            -- Dawn of the Infinite: Galakrond's Fall
  [464] = { 424197 },            -- Dawn of the Infinite: Murozond's Rise
  -- Shadowlands
  [375] = { 354464 },            -- Mists of Tirna Scithe
  [376] = { 354462 },            -- The Necrotic Wake
  [377] = { 354468 },            -- De Other Side
  [378] = { 354465 },            -- Halls of Atonement
  [379] = { 354463 },            -- Plaguefall
  [380] = { 354469 },            -- Sanguine Depths
  [381] = { 354466 },            -- Spires of Ascension
  [382] = { 354467 },            -- Theater of Pain
  [391] = { 367416 },            -- Tazavesh: Streets of Wonder
  [392] = { 367416 },            -- Tazavesh: So'leah's Gambit
  -- Battle for Azeroth
  [244] = { 424187 },            -- Atal'Dazar
  [245] = { 410071 },            -- Freehold
  [247] = { 467553 },            -- The MOTHERLODE!!
  [248] = { 424167 },            -- Waycrest Manor
  [249] = { 1286831 },           -- Kings' Rest
  [250] = { 1286828 },           -- Temple of Sethraliss
  [251] = { 410074 },            -- The Underrot
  [353] = { 445418, 464256 },    -- Siege of Boralus (Alliance / Horde)
  [369] = { 373274 },            -- Operation: Mechagon - Junkyard
  [370] = { 373274 },            -- Operation: Mechagon - Workshop
  -- Legion
  [198] = { 424163 },            -- Darkheart Thicket
  [199] = { 424153 },            -- Black Rook Hold
  [200] = { 393764 },            -- Halls of Valor
  [206] = { 410078 },            -- Neltharion's Lair
  [210] = { 393766 },            -- Court of Stars
  [227] = { 373262 },            -- Return to Karazhan: Lower
  [234] = { 373262 },            -- Return to Karazhan: Upper
  [239] = { 1254551 },           -- The Seat of the Triumvirate
  [583] = { 1254551 },           -- The Seat of the Triumvirate (Midnight)
  -- Cataclysm / Wrath (re-released)
  [438] = { 410080 },            -- The Vortex Pinnacle
  [456] = { 424142 },            -- Throne of the Tides
  [556] = { 1254555 },           -- Pit of Saron
  -- Warlords of Draenor
  [161] = { 159898, 1254557 },   -- Skyreach
  [163] = { 159895 },            -- Bloodmaul Slag Mines
  [164] = { 159897 },            -- Auchindoun
  [165] = { 159899 },            -- Shadowmoon Burial Grounds
  [166] = { 159900 },            -- Grimrail Depot
  [167] = { 159902 },            -- Upper Blackrock Spire
  [168] = { 159901 },            -- The Everbloom
  [169] = { 159896 },            -- Iron Docks
  -- Mists of Pandaria
  [2]   = { 131204 },            -- Temple of the Jade Serpent
  [56]  = { 131205 },            -- Stormstout Brewery
  [57]  = { 131225 },            -- Gate of the Setting Sun
  [58]  = { 131206 },            -- Shado-Pan Monastery
  [59]  = { 131228 },            -- Siege of Niuzao Temple
  [60]  = { 131222 },            -- Mogu'shan Palace
  [76]  = { 131232 },            -- Scholomance
  [77]  = { 131231 },            -- Scarlet Halls
  [78]  = { 131229 },            -- Scarlet Monastery
}

-- The globals IsSpellKnown / IsPlayerSpell are only deprecated wrappers in 12.x (present
-- while the loadDeprecationFallbacks CVar is on), so C_SpellBook is used directly.
local PLAYER_BANK = Enum.SpellBookSpellBank.Player
local function IsSpellKnown(spellID)
  return C_SpellBook.IsSpellInSpellBook(spellID, PLAYER_BANK, false)
    or (C_SpellBook.IsSpellKnown and C_SpellBook.IsSpellKnown(spellID, PLAYER_BANK)) or false
end
local GetSpellCooldown = C_Spell.GetSpellCooldown
local issecretvalue = issecretvalue or function() return false end

local GCD_THRESHOLD = 1.5  -- shorter cooldowns are only the global cooldown

local enabled = false
local hooked = false
local updatePending = false     -- an update was skipped in combat
local knownCache = {}           -- [mapID] = spellID or false
local buttons = {}              -- [dungeon icon frame] = secure button

local function KnownTeleport(mapID)
  local spell = knownCache[mapID]
  if spell == nil then
    spell = false
    for _, spellID in ipairs(TELEPORTS[mapID] or {}) do
      if IsSpellKnown(spellID) then
        spell = spellID
        break
      end
    end
    knownCache[mapID] = spell
  end
  return spell
end

-- Remaining cooldown in seconds, 0 when ready, nil when unknown (secret in combat).
local function CooldownRemaining(spellID)
  local cd = GetSpellCooldown(spellID)
  if not cd or issecretvalue(cd.startTime) or issecretvalue(cd.duration) then return nil end
  if cd.startTime == 0 or cd.duration <= GCD_THRESHOLD then return 0 end
  return math.max(0, cd.startTime + cd.duration - GetTime())
end

-------------------------------------------------------------------------------
-- Buttons
-------------------------------------------------------------------------------
local function ButtonOnEnter(self)
  local icon = self:GetParent()
  if icon.OnEnter then
    icon:OnEnter()  -- Blizzard's tooltip: dungeon name, score, best run
  else
    GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
  end
  GameTooltip_AddBlankLineToTooltip(GameTooltip)
  local remaining = CooldownRemaining(self.spellID)
  if remaining and remaining > 0 then
    GameTooltip_AddErrorLine(GameTooltip, string.format(L["TP_ON_COOLDOWN"], SecondsToTime(remaining)))
  else
    GameTooltip_AddInstructionLine(GameTooltip, L["TP_CLICK"])
  end
  GameTooltip:Show()
end

local function CreateButton(icon)
  local b = CreateFrame("Button", nil, icon, "SecureActionButtonTemplate")
  b:SetAllPoints(icon)
  b:RegisterForClicks("LeftButtonUp", "LeftButtonDown")
  b:SetAttribute("type", "spell")

  local hl = b:CreateTexture(nil, "HIGHLIGHT")
  hl:SetAllPoints()
  hl:SetColorTexture(1, 1, 1, 0.15)

  b.Cooldown = CreateFrame("Cooldown", nil, b, "CooldownFrameTemplate")
  b.Cooldown:SetAllPoints()
  b.Cooldown:SetHideCountdownNumbers(true)
  b.Cooldown:SetDrawEdge(false)
  b.Cooldown:SetSwipeColor(0, 0, 0, 0.6)

  b:SetScript("OnEnter", ButtonOnEnter)
  b:SetScript("OnLeave", GameTooltip_Hide)
  buttons[icon] = b
  return b
end

local function UpdateCooldown(b)
  local cd = GetSpellCooldown(b.spellID)
  if cd and not issecretvalue(cd.startTime) and not issecretvalue(cd.duration)
    and cd.duration > GCD_THRESHOLD then
    b.Cooldown:SetCooldown(cd.startTime, cd.duration, cd.modRate)
  else
    b.Cooldown:Clear()
  end
end

-- Secure buttons can only be created, changed and shown out of combat.
local function UpdateButtons()
  if InCombatLockdown() then
    updatePending = true
    return
  end
  updatePending = false
  local icons = ChallengesFrame and ChallengesFrame.DungeonIcons
  if not icons then return end

  for _, icon in ipairs(icons) do
    local spell = enabled and icon:IsShown() and icon.mapID and KnownTeleport(icon.mapID)
    local b = buttons[icon]
    if spell then
      b = b or CreateButton(icon)
      if b.spellID ~= spell then
        b.spellID = spell
        b:SetAttribute("spell", C_Spell.GetSpellName(spell) or spell)
      end
      UpdateCooldown(b)
      b:Show()
    elseif b then
      b:Hide()
    end
  end
end

-------------------------------------------------------------------------------
-- Setup
-------------------------------------------------------------------------------
local function InstallHook()
  if hooked or not (ChallengesFrame and ChallengesFrame.Update) then return hooked end
  hooked = true
  hooksecurefunc(ChallengesFrame, "Update", UpdateButtons)
  return true
end

local events = CreateFrame("Frame")
events:SetScript("OnEvent", function(self, event, name)
  if event == "ADDON_LOADED" then
    if name == "Blizzard_ChallengesUI" then
      self:UnregisterEvent("ADDON_LOADED")
      InstallHook()
    end
  elseif event == "PLAYER_REGEN_ENABLED" then
    if updatePending then UpdateButtons() end
  elseif event == "SPELLS_CHANGED" then
    wipe(knownCache)
    if ChallengesFrame and ChallengesFrame:IsShown() then UpdateButtons() end
  end
end)

local function Apply(isEnabled)
  enabled = isEnabled
  if enabled then
    events:RegisterEvent("PLAYER_REGEN_ENABLED")
    events:RegisterEvent("SPELLS_CHANGED")
    -- The Mythic+ window loads on demand.
    if not InstallHook() then events:RegisterEvent("ADDON_LOADED") end
  else
    events:UnregisterEvent("SPELLS_CHANGED")
  end
  -- Off: hide the buttons (after combat if necessary). PLAYER_REGEN_ENABLED stays
  -- registered until that pending update has run. On: only refresh if the window
  -- is open, otherwise its next Update does it (spells may not be loaded yet at
  -- login, and an early lookup would cache them as unknown).
  if hooked and (not enabled or ChallengesFrame:IsShown()) then UpdateButtons() end
  if not enabled and not updatePending then events:UnregisterEvent("PLAYER_REGEN_ENABLED") end
end

LaifUI.RegisterModule({
  key       = MODULE,
  category  = "dungeons",
  label     = L["TP_LABEL"],
  tooltip   = L["TP_TOOLTIP"],
  default   = true,
  Apply     = Apply,
})
