local addonName, ns = ...
local L = ns.L

-- Defensive Display: one icon that shows your strongest active defensive with its
-- remaining time. Three layers lie exactly on top of each other, the strongest on top:
-- * Immunities (Aspect of the Turtle, Divine Shield, Ice Block ...): your own spells,
--   known through the Cooldown Manager (they have to be tracked there).
-- * External defensives (Pain Suppression, Ironbark ...): Blizzard's aura container with
--   the EXTERNAL_DEFENSIVE filter.
-- * Big defensives (Survival of the Fittest ...): the container with BIG_DEFENSIVE.
-- In combat WoW doesn't let addons read auras, so nothing here compares spells: the
-- containers are drawn by Blizzard, and a layer on top simply covers the ones below.
-- When the top one runs out, the next one shows with its remaining time.
-- Which spells count as external / big is Blizzard's choice; within one layer Blizzard's
-- container decides which aura is in front.

local MODULE = "defensiveDisplay"

local DEFAULTS = {
  size        = 48,
  border      = true,
  countdown   = true,
  alpha       = 100,  -- %
  immunities  = true,
  externals   = true,
  big         = true,
}

-- Immunities among your own spells (the Cooldown Manager reports when they are active).
local IMMUNITIES = {
  [186265] = true,  -- Aspect of the Turtle
  [642]    = true,  -- Divine Shield
  [1022]   = true,  -- Blessing of Protection
  [204018] = true,  -- Blessing of Spellwarding
  [45438]  = true,  -- Ice Block
  [31224]  = true,  -- Cloak of Shadows
  [196555] = true,  -- Netherwalk
  [409293] = true,  -- Burrow
}

local VIEWERS = { "EssentialCooldownViewer", "UtilityCooldownViewer", "BuffIconCooldownViewer", "BuffBarCooldownViewer" }
local SAMPLE_SPELL = 642
local QUESTION_MARK = 134400

local enabled = false
local unlocked = false

local function DB()
  if type(LaifUIDB.defensiveDisplaySettings) ~= "table" then LaifUIDB.defensiveDisplaySettings = {} end
  return LaifUIDB.defensiveDisplaySettings
end

local function Get(key)
  local v = LaifUIDB and DB()[key]
  if v == nil then return DEFAULTS[key] end
  return v
end

local function Custom()
  local db = DB()
  if type(db.immunities) ~= "table" then db.immunities = {} end
  return db.immunities
end

local function IsImmunity(spell)
  return spell and (IMMUNITIES[spell] or Custom()[spell]) and true or false
end

local function Readable(v) return v ~= nil and not (issecretvalue and issecretvalue(v)) end

-------------------------------------------------------------------------------
-- Frames
-------------------------------------------------------------------------------
local holder = CreateFrame("Frame", "LaifUIDefensiveDisplay", UIParent, "BackdropTemplate")
holder:SetFrameStrata("MEDIUM")
holder:SetClampedToScreen(true)
holder:SetMovable(true)
holder:EnableMouse(false)
holder:RegisterForDrag("LeftButton")
holder:Hide()
holder.label = holder:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
holder.label:SetPoint("BOTTOM", holder, "TOP", 0, 4)
holder.label:Hide()

local styled = {}  -- every icon we look after: { frame, tex, cd, border }

local function StyleIcon(entry)
  local size = Get("size")
  entry.frame:SetSize(size, size)
  entry.border:SetShown(Get("border"))
  entry.cd:SetHideCountdownNumbers(not Get("countdown"))
end

local function NewParts(frame, tex)
  tex:SetTexCoord(0.08, 0.92, 0.08, 0.92)
  local cd = CreateFrame("Cooldown", nil, frame, "CooldownFrameTemplate")
  cd:SetAllPoints()
  cd:SetDrawEdge(false)
  cd:SetReverse(true)
  local border = LaifUI.CreateBorder(frame, 1)
  border:SetPoint("TOPLEFT", -1, 1)
  border:SetPoint("BOTTOMRIGHT", 1, -1)
  border:SetBorderColor(0, 0, 0, 1)
  local entry = { frame = frame, tex = tex, cd = cd, border = border }
  styled[#styled + 1] = entry
  StyleIcon(entry)
  return entry
end

-- Blizzard's aura container for one filter; level = its layer (higher = in front).
local AF = AuraUtil and AuraUtil.AuraFilters
local containers = {}

local function CreateContainer(key, filterName, level)
  if not (AF and AF[filterName]) then return end
  local filter = AuraUtil.CreateFilterString(AF.Helpful, AF[filterName])
  local ok, container = pcall(CreateFrame, "AuraContainer", nil, holder, "CustomAuraContainerTemplate")
  if not ok or not container then return end
  container:SetSize(1, 1)
  container:SetPoint("CENTER", holder, "CENTER")
  container:SetFrameLevel(holder:GetFrameLevel() + level)
  container:SetEnabled(false)
  if container.SetEditModePreviewEnabled then container:SetEditModePreviewEnabled(false) end
  container:AddAuraSlot(filterName, filter, {
    initializeFrame = function(icon)
      icon:SetPoint("CENTER", container, "CENTER")
      local tex = icon:CreateTexture(nil, "ARTWORK")
      tex:SetAllPoints()
      icon:SetIcon(tex)
      local entry = NewParts(icon, tex)
      icon:SetDurationCooldown(entry.cd)
      if icon.SetCancelAuraButtons then icon:SetCancelAuraButtons(nil) end
      if icon.SetHideTooltipInCombat then icon:SetHideTooltipInCombat(true) end
      if not InCombatLockdown() and icon.SetMouseMotionEnabled then icon:SetMouseMotionEnabled(false) end
    end,
  })
  container:Hide()
  containers[key] = container
end

CreateContainer("big", "BigDefensive", 2)
CreateContainer("externals", "ExternalDefensive", 12)

-- Top layer: our own icon for immunities (and the sample while unlocked).
local top = CreateFrame("Frame", nil, holder)
top:SetPoint("CENTER")
top:SetFrameLevel(holder:GetFrameLevel() + 22)
top:Hide()
local topEntry = NewParts(top, top:CreateTexture(nil, "ARTWORK"))
topEntry.tex:SetAllPoints()

-------------------------------------------------------------------------------
-- Immunities from the Cooldown Manager
-------------------------------------------------------------------------------
local active = {}  -- CDM item -> { spell, unit, aura }
local hookedItems = setmetatable({}, { __mode = "k" })

local function ItemSpells(item)
  local id = item.cooldownID
  if not Readable(id) then return end
  local info = C_CooldownViewer and C_CooldownViewer.GetCooldownViewerCooldownInfo(id)
  if not info then return end
  return info.overrideSpellID, info.spellID
end

local function ImmunitySpell(item)
  local override, base = ItemSpells(item)
  if IsImmunity(override) then return override end
  if IsImmunity(base) then return base end
end

local function UpdateTop()
  if unlocked then
    topEntry.tex:SetTexture(C_Spell.GetSpellTexture(SAMPLE_SPELL) or QUESTION_MARK)
    topEntry.cd:Clear()
    top:Show()
    return
  end
  local shown
  if enabled and Get("immunities") then
    for _, a in pairs(active) do shown = a break end
  end
  if not shown then
    top:Hide()
    return
  end
  topEntry.tex:SetTexture(C_Spell.GetSpellTexture(shown.spell) or QUESTION_MARK)
  local ok, duration = pcall(C_UnitAuras.GetAuraDuration, shown.unit, shown.aura)
  if ok and duration and topEntry.cd.SetCooldownFromDurationObject then
    topEntry.cd:SetCooldownFromDurationObject(duration)
  else
    topEntry.cd:Clear()
  end
  top:Show()
end

local function HookItems(viewer)
  local pool = viewer.itemFramePool
  if not (pool and pool.EnumerateActive) then return end
  for item in pool:EnumerateActive() do
    if not hookedItems[item] then
      hookedItems[item] = true
      if item.OnAuraInstanceInfoSet then
        hooksecurefunc(item, "OnAuraInstanceInfoSet", function(self, _, auraInstanceID)
          local spell = ImmunitySpell(self)
          if spell and auraInstanceID then
            local unit = self.GetAuraDataUnit and self:GetAuraDataUnit() or "player"
            active[self] = { spell = spell, unit = unit, aura = auraInstanceID }
          else
            active[self] = nil
          end
          UpdateTop()
        end)
      end
      if item.OnAuraInstanceInfoCleared then
        hooksecurefunc(item, "OnAuraInstanceInfoCleared", function(self)
          if active[self] then
            active[self] = nil
            UpdateTop()
          end
        end)
      end
      -- A reused frame gets a new spell.
      if item.OnCooldownIDSet then
        hooksecurefunc(item, "OnCooldownIDSet", function(self)
          if active[self] then
            active[self] = nil
            UpdateTop()
          end
        end)
      end
    end
  end
end

local hooked = false
local function InstallHooks()
  if hooked or not _G[VIEWERS[1]] then return end
  hooked = true
  for _, name in ipairs(VIEWERS) do
    local viewer = _G[name]
    if viewer then
      hooksecurefunc(viewer, "Layout", function() HookItems(viewer) end)
      HookItems(viewer)
    end
  end
end

-------------------------------------------------------------------------------
-- Layout
-------------------------------------------------------------------------------
local function Layout()
  local size = Get("size")
  holder:SetSize(size, size)
  local db = DB()
  holder:ClearAllPoints()
  if db.point then
    -- Saved by the first version (any anchor point): converted to the center offset.
    holder:SetPoint(db.point, UIParent, db.point, db.x or 0, db.y or 0)
    local hx, hy = holder:GetCenter()
    local ux, uy = UIParent:GetCenter()
    db.point = nil
    if hx and ux then db.x, db.y = math.floor(hx - ux + 0.5), math.floor(hy - uy + 0.5) end
    holder:ClearAllPoints()
  end
  holder:SetPoint("CENTER", UIParent, "CENTER", db.x or 0, db.y or -140)
  holder:SetAlpha(Get("alpha") / 100)
  top:SetSize(size, size)
  for _, entry in ipairs(styled) do StyleIcon(entry) end
  for key, container in pairs(containers) do
    local on = enabled and Get(key) and not unlocked
    if on then
      container:SetUnit("player")
      container:SetEnabled(true)
      container:Show()
    else
      container:SetEnabled(false)
      container:Hide()
    end
  end
  holder:SetShown(enabled)
  UpdateTop()
end

-------------------------------------------------------------------------------
-- Unlock (move the icon)
-------------------------------------------------------------------------------
-- Saved as the offset of the icon's center from the screen center (X / Y sliders).
local OnMoved
local function SavePosition()
  local hx, hy = holder:GetCenter()
  local ux, uy = UIParent:GetCenter()
  if not (hx and ux) then return end
  local db = DB()
  db.point, db.x, db.y = nil, math.floor(hx - ux + 0.5), math.floor(hy - uy + 0.5)
end

holder:SetScript("OnDragStart", function(self) if unlocked then self:StartMoving() end end)
holder:SetScript("OnDragStop", function(self)
  self:StopMovingOrSizing()
  SavePosition()
  Layout()
  if OnMoved then OnMoved() end
end)

local function SetUnlocked(on)
  unlocked = on and enabled
  holder:EnableMouse(unlocked)
  if unlocked then
    holder:SetBackdrop({ bgFile = "Interface\\Buttons\\WHITE8X8", edgeFile = "Interface\\Buttons\\WHITE8X8", edgeSize = 1 })
    holder:SetBackdropColor(0, 0.6, 1, 0.15)
    holder:SetBackdropBorderColor(0, 0.8, 1, 0.8)
    holder.label:SetText(L["DD_DRAG"])
    holder.label:Show()
  else
    holder:SetBackdrop(nil)
    holder.label:Hide()
  end
  Layout()
end

-------------------------------------------------------------------------------
-- Module
-------------------------------------------------------------------------------
local events = CreateFrame("Frame")
events:RegisterEvent("PLAYER_LOGIN")
events:RegisterEvent("ADDON_LOADED")
events:SetScript("OnEvent", function(_, event, name)
  if event == "ADDON_LOADED" and name ~= "Blizzard_CooldownViewer" then return end
  InstallHooks()
  if enabled then Layout() end
end)

local function Apply(isEnabled)
  enabled = isEnabled
  if not enabled then
    unlocked = false
    holder:EnableMouse(false)
    holder:SetBackdrop(nil)
    holder.label:Hide()
  end
  InstallHooks()
  Layout()
  -- The loss of control alert may be docked to this icon (or free while it is off).
  if IsLoggedIn() and LaifUI.LayoutLossOfControl then LaifUI.LayoutLossOfControl() end
end

-------------------------------------------------------------------------------
-- Settings page
-------------------------------------------------------------------------------
local page = LaifUI.CreatePage(L["DD_LABEL"])
local function ModuleOn() return enabled end
local function Setting(key)
  return function() return Get(key) end, function(v)
    DB()[key] = v
    if enabled then Layout() end
  end
end

page:Header(L["DD_PAGE_POSITION"])
local moveButton, centerButton, resetButton = page:Buttons({
  { text = L["DD_UNLOCK"], width = 180, onClick = function()
    SetUnlocked(not unlocked)
    page:Refresh()
  end },
  { text = L["DD_CENTER_X"], tooltip = L["DD_CENTER_X_TIP"], width = 160, onClick = function()
    DB().x = 0
    if enabled then Layout() end
    page:Refresh()
  end },
  { text = L["DD_RESET"], width = 140, onClick = function()
    local db = DB()
    db.point, db.x, db.y = nil, nil, nil
    if enabled then Layout() end
    page:Refresh()
  end },
})
page:OnRefresh(function()
  moveButton:SetText(unlocked and L["DD_LOCK"] or L["DD_UNLOCK"])
  moveButton:SetEnabled(enabled)
  centerButton:SetEnabled(enabled)
  resetButton:SetEnabled(enabled)
end)
page:Text(L["DD_PAGE_POSITION_NOTE"], { font = "GameFontDisableSmall", height = 20 })

-- X / Y: offset of the icon's center from the screen center (0 / 0 = exact center).
local halfW = math.floor((UIParent:GetWidth() or 2000) / 2)
local halfH = math.floor((UIParent:GetHeight() or 1200) / 2)
local function Offset(key, default)
  return function() return DB()[key] or default end, function(v)
    DB()[key] = v
    if enabled then Layout() end
  end
end
local get, set = Offset("x", 0)
page:Slider(L["DD_OPT_X"], L["DD_OPT_XY_TIP"], -halfW, halfW, 1, get, set, { format = "%d", enabledIf = ModuleOn })
get, set = Offset("y", -140)
page:Slider(L["DD_OPT_Y"], L["DD_OPT_XY_TIP"], -halfH, halfH, 1, get, set, { format = "%d", enabledIf = ModuleOn })
OnMoved = function() page:Refresh() end

page:Header(L["DD_PAGE_LOOK"])
get, set = Setting("size")
page:Slider(L["DD_OPT_SIZE"], nil, 24, 96, 2, get, set, { format = "%d px", enabledIf = ModuleOn })
get, set = Setting("alpha")
page:Slider(L["DD_OPT_ALPHA"], L["DD_OPT_ALPHA_TIP"], 10, 100, 5, get, set, { format = "%d %%", enabledIf = ModuleOn })
get, set = Setting("border")
page:Check(L["DD_OPT_BORDER"], nil, get, set, { enabledIf = ModuleOn })
get, set = Setting("countdown")
page:Check(L["DD_OPT_COUNTDOWN"], L["DD_OPT_COUNTDOWN_TIP"], get, set, { enabledIf = ModuleOn })

page:Header(L["DD_PAGE_LAYERS"])
page:Text(L["DD_PAGE_LAYERS_NOTE"], { font = "GameFontDisableSmall", height = 44 })
get, set = Setting("immunities")
page:Check(L["DD_OPT_IMMUNITIES"], L["DD_OPT_IMMUNITIES_TIP"], get, set, { enabledIf = ModuleOn })
get, set = Setting("externals")
page:Check(L["DD_OPT_EXTERNALS"], L["DD_OPT_EXTERNALS_TIP"], get, set,
  { enabledIf = function() return enabled and containers.externals ~= nil end })
get, set = Setting("big")
page:Check(L["DD_OPT_BIG"], L["DD_OPT_BIG_TIP"], get, set,
  { enabledIf = function() return enabled and containers.big ~= nil end })

page:Header(L["DD_PAGE_IMMUNITIES"])
page:Text(L["DD_PAGE_IMMUNITIES_NOTE"], { font = "GameFontDisableSmall", height = 44 })
local listText = page:Text("", { height = 44 })
page:Input(L["DD_OPT_ADD"], L["DD_OPT_ADD_TIP"], L["DD_ADD"], function(value)
  local id = tonumber(value)
  if not id then
    local info = C_Spell.GetSpellInfo(value)
    id = info and info.spellID
  end
  if not id or not C_Spell.GetSpellName(id) then
    LaifUI.Print(string.format(L["DD_UNKNOWN_SPELL"], value))
    return false
  end
  Custom()[id] = true
  return true
end, { enabledIf = ModuleOn })
local clearButton = page:Buttons({ { text = L["DD_CLEAR"], width = 220, onClick = function()
  DB().immunities = {}
  page:Refresh()
end } })

local function SpellList(set)
  local names = {}
  for id in pairs(set) do names[#names + 1] = (C_Spell.GetSpellName(id) or "?") .. " (" .. id .. ")" end
  table.sort(names)
  return names
end

page:OnRefresh(function()
  local names = SpellList(IMMUNITIES)
  local own = SpellList(Custom())
  local text = table.concat(names, ", ")
  if #own > 0 then text = text .. "\n" .. L["DD_OWN"] .. " " .. table.concat(own, ", ") end
  listText:SetText(text)
  clearButton:SetEnabled(enabled and #own > 0)
end)

LaifUI.RegisterModule({
  key      = MODULE,
  category = "combat",
  label    = L["DD_LABEL"],
  tooltip  = L["DD_TOOLTIP"],
  default  = true,
  page     = page,
  Apply    = Apply,
})
