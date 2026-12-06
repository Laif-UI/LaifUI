local addonName, ns = ...
local L = ns.L

-- Debuff Blacklist: debuffs on the list are not shown in Blizzard's debuff frame
-- (the player's debuffs next to the minimap).
--
-- How: after Blizzard laid out its debuff buttons (post-hook on UpdateGridLayout)
-- the blacklisted buttons are hidden and the remaining ones move up into the free
-- slots, using the positions Blizzard just gave them. No Blizzard data is written,
-- so its aura code is not tainted.
--
-- Deserter: on the list by default. While it's on the list and active, its icon and time
-- left show see-through over the queue eye (why queuing doesn't work); not in instances.
--
-- Limit (WoW 12.x): in some situations (e.g. in combat) the client hides an aura's
-- spell ID and name from addons ("secret values"). Such a debuff can't be matched
-- and stays visible; a debuff we already recognized keeps being hidden.

local MODULE = "debuffBlacklist"

local enabled = false
local hooked = false
local knownHidden = {}  -- auraInstanceID -> true/false, for debuffs we could read

-- The 10-minute lockout debuffs of Bloodlust, Heroism, Time Warp, Primal Rage, Fury of
-- the Aspects, drums and similar effects. On the list by default; added once to
-- existing lists too (removing one afterwards sticks).
local LUST_DEBUFFS = {
  57724,   -- Sated (Bloodlust)
  57723,   -- Exhaustion (Heroism, drums)
  80354,   -- Temporal Displacement (Time Warp)
  390435,  -- Exhaustion (Fury of the Aspects)
  264689,  -- Fatigued (Primal Rage, hunter pets)
  95809,   -- Insanity (Ancient Hysteria)
  160455,  -- Fatigued (Netherwinds / drums)
}
local LUST_VERSION = 1

local DESERTER = 26013

local function List()
  local list = LaifUIDB.debuffBlacklistList
  if type(list) ~= "table" then
    list = {}
    LaifUIDB.debuffBlacklistList = list
  end
  if (LaifUIDB.debuffBlacklistLust or 0) < LUST_VERSION then
    for _, id in ipairs(LUST_DEBUFFS) do list[id] = true end
    LaifUIDB.debuffBlacklistLust = LUST_VERSION
  end
  if not LaifUIDB.debuffBlacklistDeserter then
    list[DESERTER] = true
    LaifUIDB.debuffBlacklistDeserter = true
  end
  return list
end

local function Readable(v)
  return v ~= nil and not (issecretvalue and issecretvalue(v))
end

-- Returns true / false, or nil when the aura can't be read.
local function IsBlacklisted(aura)
  local list = List()
  local id, name = aura.spellId, aura.name
  local readable = false
  if Readable(id) then
    readable = true
    if list[id] then return true end
  end
  if Readable(name) then
    readable = true
    if list[name:lower()] then return true end
  end
  if readable then return false end
  return nil
end

-- WoW 12: while auras are secret (combat, encounters, Mythic+, PvP) the aura API
-- raises an error for addon code instead of returning data. Ask first, and never
-- let a refused query escape as a Lua error.
local function ReadAura(unit, index)
  if C_Secrets and C_Secrets.ShouldUnitAuraIndexBeSecret
    and C_Secrets.ShouldUnitAuraIndexBeSecret(unit, index, "HARMFUL") then
    return nil
  end
  local ok, aura = pcall(C_UnitAuras.GetAuraDataByIndex, unit, index, "HARMFUL")
  if ok then return aura end
end

-- WoW keeps some debuffs secret in combat; those can only be hidden out of combat.
local function WarnIfSecret(id)
  if not (C_Secrets and C_Secrets.ShouldSpellAuraBeSecret) then return end
  local ok, secret = pcall(C_Secrets.ShouldSpellAuraBeSecret, id)
  if ok and secret == true then LaifUI.Print(string.format(L["DB_WARN_SECRET"], id)) end
end

-- Out of combat every debuff can be read: remember for each aura instance whether it is
-- on the list, so it stays hidden in combat, when WoW refuses to tell us which it is.
-- (A debuff that is applied in combat, e.g. Sated from Bloodlust, can only be recognized
-- once it can be read, so at the latest after that fight.)
-- In battlegrounds and arenas WoW keeps the debuff list secret even out of combat, so
-- the scan above learns nothing there. Asking for a listed spell directly can still give
-- its aura instance.
local function LearnListed(unit)
  for entry in pairs(List()) do
    local ok, aura
    if type(entry) == "number" then
      if unit == "player" then ok, aura = pcall(C_UnitAuras.GetPlayerAuraBySpellID, entry) end
    else
      ok, aura = pcall(C_UnitAuras.GetAuraDataBySpellName, unit, entry, "HARMFUL")
    end
    if ok and Readable(aura) and type(aura) == "table" and Readable(aura.auraInstanceID) then
      knownHidden[aura.auraInstanceID] = true
    end
  end
end

local function Scan(unit)
  unit = unit or (PlayerFrame and PlayerFrame.unit) or "player"
  if InCombatLockdown() then LearnListed(unit) return end
  local seen = {}
  for index = 1, 40 do
    local aura = ReadAura(unit, index)
    if not aura then break end
    local instance = aura.auraInstanceID
    local hide = IsBlacklisted(aura)
    if Readable(instance) then
      if hide == nil then seen[instance] = knownHidden[instance] else seen[instance] = hide end
    end
  end
  knownHidden = seen   -- also forgets auras that are gone
  LearnListed(unit)
end

local function ShouldHide(button, unit)
  local info = button.buttonInfo
  if not info or info.auraType ~= "Debuff" or not info.index then return false end
  local aura = ReadAura(unit, info.index)
  local instance = (aura and aura.auraInstanceID) or info.auraInstanceID
  local hide = aura and IsBlacklisted(aura)
  if hide == nil then
    -- Can't read it now (secret): use what we learned out of combat.
    return Readable(instance) and knownHidden[instance] == true
  end
  if Readable(instance) then knownHidden[instance] = hide end
  return hide == true
end

-- Slot positions from Blizzard's last layout (slot i = position of the i-th button).
local slots = {}

-- capture: Blizzard just laid the buttons out (post-hook), read the slot positions.
-- Otherwise (list changed in the settings) the last known positions are reused, so
-- Blizzard's aura code never has to be called from here.
local function Relayout(debuffFrame, capture)
  if debuffFrame.IsEditing and debuffFrame:IsEditing() then return end
  local unit = PlayerFrame and PlayerFrame.unit or "player"

  -- Blizzard's layout order: the buttons with an aura (plus private aura anchors).
  local laid = {}
  for _, f in ipairs(debuffFrame.auraFrames or {}) do
    if f.hasValidInfo or f.isAuraAnchor then laid[#laid + 1] = f end
  end
  if capture then
    wipe(slots)
    for i, f in ipairs(laid) do slots[i] = { f:GetPoint(1) } end
  end
  if capture and not (enabled and next(List())) then return end  -- nothing to do
  if enabled then LearnListed(unit) end

  local slot, moved = 0, false
  for _, f in ipairs(laid) do
    if enabled and not f.isAuraAnchor and ShouldHide(f, unit) then
      f:Hide()
      moved = true
    else
      slot = slot + 1
      if not f.isAuraAnchor then f:Show() end
      local p = slots[slot]
      if (moved or not capture) and p and p[1] then
        f:ClearAllPoints()
        f:SetPoint(unpack(p))
      end
    end
  end
end

-------------------------------------------------------------------------------
-- Deserter over the queue eye
-------------------------------------------------------------------------------
local DESERTER_ALPHA = 0.6
local deserterFrame

local function DeserterLeft()
  if not (enabled and List()[DESERTER]) then return nil end
  if IsInInstance() then return nil end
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

local function Refresh()
  UpdateDeserter()
  Scan()
  if hooked and DebuffFrame then Relayout(DebuffFrame, false) end
end

local function InstallHooks()
  if hooked or not DebuffFrame or not DebuffFrame.UpdateGridLayout then return end
  hooked = true
  hooksecurefunc(DebuffFrame, "UpdateGridLayout", function(self) Relayout(self, true) end)
  -- Alt + right-click on a debuff adds it to the list (Blizzard's own click event).
  EventRegistry:RegisterCallback("BuffButton.OnClick", function(_, button, mouseButton)
    if not enabled or mouseButton ~= "RightButton" or not IsAltKeyDown() then return end
    local info = button.buttonInfo
    if not info or info.auraType ~= "Debuff" or not info.index then return end
    local aura = ReadAura(PlayerFrame.unit, info.index)
    if aura and Readable(aura.spellId) then
      List()[aura.spellId] = true
      LaifUI.Print(string.format(L["DB_ADDED"], Readable(aura.name) and aura.name or aura.spellId, aura.spellId))
      WarnIfSecret(aura.spellId)
      Refresh()
      if ns.DebuffPage then ns.DebuffPage:Refresh() end
    else
      LaifUI.Print(L["DB_SECRET"])
    end
  end, "LaifUIDebuffBlacklist")
  -- Learn the debuffs whenever they can be read (out of combat).
  local scanner = CreateFrame("Frame")
  scanner:RegisterEvent("PLAYER_REGEN_ENABLED")
  scanner:RegisterEvent("PLAYER_ENTERING_WORLD")
  scanner:RegisterUnitEvent("UNIT_AURA", "player", "vehicle")
  scanner:SetScript("OnEvent", function(_, event)
    if not enabled then return end
    if event == "PLAYER_ENTERING_WORLD" then wipe(knownHidden) end
    UpdateDeserter()
    Scan()
    if event == "PLAYER_REGEN_ENABLED" and DebuffFrame then Relayout(DebuffFrame, false) end
  end)
end

local waiter
local function Apply(isEnabled)
  enabled = isEnabled
  if enabled then InstallHooks() end
  if enabled and not hooked and not waiter then
    -- Blizzard_BuffFrame not loaded yet.
    waiter = CreateFrame("Frame")
    waiter:RegisterEvent("ADDON_LOADED")
    waiter:SetScript("OnEvent", function(self, _, name)
      if name ~= "Blizzard_BuffFrame" then return end
      self:UnregisterEvent("ADDON_LOADED")
      if enabled then InstallHooks() end
    end)
  end
  Refresh()
end

-------------------------------------------------------------------------------
-- Settings page
-------------------------------------------------------------------------------
local page = LaifUI.CreatePage(L["DB_LABEL"])
ns.DebuffPage = page
local function ModuleOn() return enabled end

page:Text(L["DB_PAGE_NOTE"], { height = 58 })
page:Input(L["DB_INPUT"], L["DB_INPUT_TIP"], L["DB_ADD"], function(text)
  local id = tonumber(text)
  if id then
    List()[id] = true
    WarnIfSecret(id)
  else
    List()[text:lower()] = true
  end
  Refresh()
  return true
end, { enabledIf = ModuleOn })

page:Header(L["DB_PAGE_LIST"])
local area = page:Area()
local rows = {}
local ROW_HEIGHT = 24

local function RemoveEntry(self)
  List()[self.entry] = nil
  Refresh()
  page:Refresh()
end

local function Row(i)
  local row = rows[i]
  if row then return row end
  row = CreateFrame("Frame", nil, area)
  row:SetSize(500, ROW_HEIGHT)
  row:SetPoint("TOPLEFT", 0, -(i - 1) * ROW_HEIGHT)
  row.icon = row:CreateTexture(nil, "ARTWORK")
  row.icon:SetSize(20, 20)
  row.icon:SetPoint("LEFT", 0, 0)
  row.text = row:CreateFontString(nil, "ARTWORK", LaifUI.FONTS.normal)
  row.text:SetPoint("LEFT", row.icon, "RIGHT", 6, 0)
  row.remove = LaifUI.CreateButton(row, L["DB_REMOVE"], 80, 20)
  row.remove:SetPoint("LEFT", row, "LEFT", 380, 0)
  row.remove:SetScript("OnClick", RemoveEntry)
  rows[i] = row
  return row
end

local empty = area:CreateFontString(nil, "ARTWORK", LaifUI.FONTS.note)
empty:SetPoint("TOPLEFT", 0, -4)
empty:SetText(L["DB_EMPTY"])

page:OnRefresh(function()
  local entries = {}
  for entry in pairs(List()) do entries[#entries + 1] = entry end
  table.sort(entries, function(a, b) return tostring(a) < tostring(b) end)
  for i, entry in ipairs(entries) do
    local row = Row(i)
    row.remove.entry = entry
    if type(entry) == "number" then
      local info = C_Spell.GetSpellInfo(entry)
      row.icon:SetTexture(info and info.iconID or 134400)
      row.text:SetText((info and info.name or "?") .. "  |cff888888(" .. entry .. ")|r")
    else
      row.icon:SetTexture(134400)
      row.text:SetText(entry .. "  |cff888888(" .. L["DB_BY_NAME"] .. ")|r")
    end
    row.remove:SetEnabled(enabled)
    row:Show()
  end
  for i = #entries + 1, #rows do rows[i]:Hide() end
  empty:SetShown(#entries == 0)
  page.extraHeight = math.max(#entries, 1) * ROW_HEIGHT
end)

LaifUI.RegisterModule({
  key      = MODULE,
  category = "combat",
  label    = L["DB_LABEL"],
  tooltip  = L["DB_TOOLTIP"],
  default  = true,
  page     = page,
  Apply    = Apply,
})
