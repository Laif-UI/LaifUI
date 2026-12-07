local addonName, ns = ...
local L = ns.L

-- Group sort: the order of Blizzard's (raid style) party frames in arena, dungeons and
-- open-world groups: you on top, in the middle or at the bottom, the others by role
-- (tank, healer, damage) or in Blizzard's order.
-- And macros that always hit the same person: write [@tank], [@healer], [@dps1],
-- [@frame2] ... in a macro; Laif UI puts in the matching unit (party2 ...) whenever the
-- group changes. (No enemy placeholders: since 12.1.5 WoW doesn't tell addons the specs
-- of arena enemies.)
--
-- How the frames are sorted: Blizzard assigns the units to its frames and places them
-- (CompactPartyFrame:RefreshMembers / UpdateLayout). Afterwards Laif UI only swaps the
-- frames' positions: the spots Blizzard used stay the same, who stands where changes.
-- Units, clicks and Blizzard's code are not touched. Frames can only be moved out of
-- combat (WoW protects them); a change in combat is sorted when combat ends.
--
-- How macros are kept: a placeholder is replaced by a unit (or "none" if there is no such
-- person, so [@tank,exists] simply doesn't match), and a comment line "#laif 1=tank" at
-- the end remembers which @ it was. WoW ignores that line. Macros can only be changed out
-- of combat, and not while the macro window is open.

local MODULE = "groupSort"

local DEFAULTS = {
  arena   = "top",
  dungeon = "tank",
  world   = "off",
  others  = "role",
  macros  = true,
}

local ROLE_ORDER = { TANK = 1, HEALER = 2, DAMAGER = 3, NONE = 3 }
local MAX_MACRO = 255
local INSPECT_INTERVAL = 1.5

local enabled = false

local function DB()
  if type(LaifUIDB.groupSortSettings) ~= "table" then LaifUIDB.groupSortSettings = {} end
  return LaifUIDB.groupSortSettings
end

local function Get(key)
  local v = LaifUIDB and DB()[key]
  if v == nil then return DEFAULTS[key] end
  return v
end

local function Readable(v) return v ~= nil and not (issecretvalue and issecretvalue(v)) end

-------------------------------------------------------------------------------
-- Roles
-------------------------------------------------------------------------------
local function SpecRole(specID)
  if not (Readable(specID) and specID and specID > 0) then return nil end
  local _, _, _, _, role = GetSpecializationInfoByID(specID)
  if Readable(role) then return role end
end

local inspectQueue = {}
local lastInspect = 0
local inspectEvents = CreateFrame("Frame")
-- Roles found by inspecting, per player (WoW often keeps only the last inspected spec, so
-- without this two players would be inspected in turn forever).
local roleByGUID = {}
local triedAt = {}  -- GUID -> when we last asked WoW to inspect
local RETRY = 30

local function GUID(unit)
  local guid = UnitGUID(unit)
  if Readable(guid) then return guid end
end

local function Role(unit)
  if UnitIsUnit(unit, "player") then
    local spec = GetSpecialization and GetSpecialization()
    local role = spec and GetSpecializationRole(spec)
    if Readable(role) and role then return role end
  end
  local role = UnitGroupRolesAssigned(unit)
  if Readable(role) and role and role ~= "NONE" then return role end
  -- No role from the group finder (arena, premade): the spec, if WoW knows it.
  local guid = GUID(unit)
  local ok, spec = pcall(GetInspectSpecialization, unit)
  role = ok and SpecRole(spec)
  if role then
    if guid then roleByGUID[guid] = role end
    return role
  end
  if guid and roleByGUID[guid] then return roleByGUID[guid] end
  if guid and GetTime() - (triedAt[guid] or -RETRY) >= RETRY then inspectQueue[unit] = true end
  return "NONE"
end

local Update  -- set below

local function InspectNext()
  if InCombatLockdown() or GetTime() - lastInspect < INSPECT_INTERVAL then return end
  if InspectFrame and InspectFrame:IsShown() then return end  -- don't disturb Blizzard's inspect
  for unit in pairs(inspectQueue) do
    inspectQueue[unit] = nil
    if UnitExists(unit) and CanInspect(unit) then
      lastInspect = GetTime()
      local guid = GUID(unit)
      if guid then triedAt[guid] = lastInspect end
      inspectEvents:RegisterEvent("INSPECT_READY")
      NotifyInspect(unit)
      return
    end
  end
end

inspectEvents:SetScript("OnEvent", function(self)
  self:UnregisterEvent("INSPECT_READY")
  if Update then C_Timer.After(0.1, Update) end
end)

-------------------------------------------------------------------------------
-- Order
-------------------------------------------------------------------------------
local function Context()
  local _, instance = IsInInstance()
  if instance == "arena" then return "arena" end
  if instance == "party" then return "dungeon" end
  return "world"
end

local function Mode() return Get(Context()) end

local function PartyFrameReady()
  local frame = CompactPartyFrame
  return frame and frame.memberUnitFrames and frame:IsShown() and not IsInRaid() and true or false
end

-- Units in Blizzard's order (as its frames show them).
local function BlizzardOrder()
  local units = {}
  if PartyFrameReady() then
    for _, f in ipairs(CompactPartyFrame.memberUnitFrames) do
      if f:IsShown() and f.unit and UnitExists(f.unit) then units[#units + 1] = f.unit end
    end
  end
  if #units == 0 then
    units[1] = "player"
    for i = 1, GetNumSubgroupMembers() do units[#units + 1] = "party" .. i end
  end
  return units
end

-- Units in Laif UI's order (or Blizzard's if sorting is off here).
local function Order()
  local mode = Mode()
  if mode == "off" or IsInRaid() then return BlizzardOrder() end
  local others = {}
  for i = 1, GetNumSubgroupMembers() do
    local unit = "party" .. i
    if UnitExists(unit) then others[#others + 1] = { unit = unit, index = i } end
  end
  if Get("others") == "role" then
    for _, o in ipairs(others) do o.role = ROLE_ORDER[Role(o.unit)] or 3 end
    table.sort(others, function(a, b)
      if a.role ~= b.role then return a.role < b.role end
      return a.index < b.index
    end)
  else
    -- Blizzard's order of the others.
    local pos = {}
    for i, unit in ipairs(BlizzardOrder()) do pos[unit] = i end
    table.sort(others, function(a, b) return (pos[a.unit] or 9 + a.index) < (pos[b.unit] or 9 + b.index) end)
  end
  local units = {}
  for _, o in ipairs(others) do units[#units + 1] = o.unit end
  if mode == "tank" then
    -- Tank(s) first, then you, then the rest (you first if you tank).
    local tanks, rest = {}, {}
    for _, unit in ipairs(units) do
      if Role(unit) == "TANK" then tanks[#tanks + 1] = unit else rest[#rest + 1] = unit end
    end
    if Role("player") == "TANK" then table.insert(tanks, 1, "player") else tanks[#tanks + 1] = "player" end
    for _, unit in ipairs(rest) do tanks[#tanks + 1] = unit end
    return tanks
  end
  local at = 1
  if mode == "bottom" then
    at = #units + 1
  elseif mode == "middle" then
    at = math.floor((#units + 1) / 2) + 1
  end
  table.insert(units, at, "player")
  return units
end

-------------------------------------------------------------------------------
-- Sorting the frames
-------------------------------------------------------------------------------
local moved = false  -- we placed frames (so "off" puts Blizzard's order back)

-- Offset of a frame's top left from the container's top left, in the frame's units.
local function Offset(f, container)
  local l, t = f:GetLeft(), f:GetTop()
  local cl, ct = container:GetLeft(), container:GetTop()
  if not (l and t and cl and ct) then return nil end
  local k = container:GetEffectiveScale() / f:GetEffectiveScale()
  return l - cl * k, t - ct * k
end

local function SortFrames()
  if not PartyFrameReady() or InCombatLockdown() then return end
  if EditModeManagerFrame and EditModeManagerFrame.IsEditModeActive and EditModeManagerFrame:IsEditModeActive() then return end
  local container = CompactPartyFrame
  local off = not enabled or Mode() == "off"
  if off and not moved then return end

  local members, byUnit = {}, {}
  for _, f in ipairs(container.memberUnitFrames) do
    if f:IsShown() and f.unit then
      members[#members + 1] = f
      byUnit[f.unit] = f
    end
  end
  if #members < 2 then return end

  -- The spots in use, top to bottom / left to right.
  local slots = {}
  for _, f in ipairs(members) do
    local x, y = Offset(f, container)
    if not x then return end
    slots[#slots + 1] = { x = x, y = y }
  end
  table.sort(slots, function(a, b)
    if math.abs(a.y - b.y) > 1 then return a.y > b.y end
    return a.x < b.x
  end)
  -- Pet frames are anchored to a member frame: they keep their spot.
  local pets = {}
  for _, p in ipairs(container.petUnitFrames or {}) do
    if p:IsShown() then
      local x, y = Offset(p, container)
      if x then pets[#pets + 1] = { frame = p, x = x, y = y } end
    end
  end

  local order
  if off then
    order = {}
    for _, f in ipairs(members) do order[#order + 1] = f end  -- Blizzard's order
  else
    order = {}
    local used = {}
    for _, unit in ipairs(Order()) do
      local f = byUnit[unit]
      if f and not used[f] then
        used[f] = true
        order[#order + 1] = f
      end
    end
    for _, f in ipairs(members) do if not used[f] then order[#order + 1] = f end end
  end

  for i, f in ipairs(order) do
    local slot = slots[i]
    f:ClearAllPoints()
    f:SetPoint("TOPLEFT", container, "TOPLEFT", slot.x, slot.y)
  end
  for _, p in ipairs(pets) do
    p.frame:ClearAllPoints()
    p.frame:SetPoint("TOPLEFT", container, "TOPLEFT", p.x, p.y)
  end
  moved = not off
end

-------------------------------------------------------------------------------
-- Macros
-------------------------------------------------------------------------------
-- Placeholder -> unit right now (nil = nobody).
local function Resolve()
  local map = {}
  local order = Order()
  for i, unit in ipairs(order) do map["frame" .. i] = unit end
  local dps = 0
  for _, unit in ipairs(order) do
    if unit ~= "player" then
      local role = Role(unit)
      if role == "TANK" and not map.tank then
        map.tank = unit
      elseif role == "HEALER" and not map.healer then
        map.healer = unit
      elseif role ~= "TANK" and role ~= "HEALER" then
        dps = dps + 1
        map["dps" .. dps] = unit
      end
    end
  end
  map.dps = map.dps1
  return map
end

local SELECTORS = { tank = true, healer = true, dps = true }
for i = 1, 5 do SELECTORS["frame" .. i] = true end
for i = 1, 4 do SELECTORS["dps" .. i] = true end

-- A unit Laif UI may have written there before.
local function Generated(token)
  return token == "none" or token == "player" or token:match("^party%d$") or token:match("^raid%d+$")
end

-- The macro text with every placeholder replaced; nil if it isn't one of ours.
local function Rewrite(body, map)
  local old = {}
  local lines = {}
  for line in (body .. "\n"):gmatch("(.-)\n") do
    local header = line:match("^#[Ll][Aa][Ii][Ff]%s+(.*)$")
    if header then
      for k, sel in header:gmatch("(%d+)=([%w]+)") do old[tonumber(k)] = sel:lower() end
    else
      lines[#lines + 1] = line
    end
  end
  local text = table.concat(lines, "\n")
  local found = {}
  local k = 0
  text = text:gsub("@([%w]+)", function(token)
    k = k + 1
    local lower = token:lower()
    local sel
    if SELECTORS[lower] then
      sel = lower
    elseif old[k] and SELECTORS[old[k]] and Generated(lower) then
      sel = old[k]
    end
    if not sel then return nil end
    found[#found + 1] = k .. "=" .. sel
    return "@" .. (map[sel] or "none")
  end)
  if #found == 0 then return nil end
  text = text:gsub("\n+$", "")
  return text .. "\n#laif " .. table.concat(found, ",")
end

local reportedLong = {}

local function MacroIndices()
  local global, perChar = GetNumMacros()
  local list = {}
  for i = 1, global or 0 do list[#list + 1] = i end
  local base = MAX_ACCOUNT_MACROS or 120
  for i = 1, perChar or 0 do list[#list + 1] = base + i end
  return list
end

local function UpdateMacros()
  if not (enabled and Get("macros")) then return end
  -- In combat: again when it ends (PLAYER_REGEN_ENABLED). Macro window open: when it closes.
  if InCombatLockdown() or (MacroFrame and MacroFrame:IsShown()) then return end
  local map = Resolve()
  for _, index in ipairs(MacroIndices()) do
    local name, _, body = GetMacroInfo(index)
    if name and body and body:find("@", 1, true) then
      local new = Rewrite(body, map)
      if new and new ~= body then
        if #new > MAX_MACRO then
          if not reportedLong[name] then
            reportedLong[name] = true
            LaifUI.Print(string.format(L["GS_MACRO_LONG"], name))
          end
        else
          EditMacro(index, name, nil, new)
        end
      end
    end
  end
end

-------------------------------------------------------------------------------
-- Updates
-------------------------------------------------------------------------------
local scheduled = false
Update = function()
  scheduled = false
  if not enabled then return end
  SortFrames()
  UpdateMacros()
  InspectNext()
end

local function Schedule()
  if scheduled then return end
  scheduled = true
  C_Timer.After(0.1, Update)
end

-- Blizzard just put its frames back in its order (e.g. a pet gone when someone died):
-- sort again right away, in the same frame, so the switch is never drawn; macros and
-- inspecting follow a moment later.
local function Relaid()
  if enabled then SortFrames() end
  Schedule()
end

local hookedParty = false
local function HookParty()
  if hookedParty or not CompactPartyFrame then return end
  hookedParty = true
  -- RefreshMembers: new units (calls Blizzard's layout itself); UpdateLayout: other layout
  -- changes (Edit Mode settings ...).
  hooksecurefunc(CompactPartyFrame, "RefreshMembers", Relaid)
  hooksecurefunc(CompactPartyFrame, "UpdateLayout", Relaid)
end
if CompactPartyFrame_Generate then
  hooksecurefunc("CompactPartyFrame_Generate", function()
    HookParty()
    Schedule()
  end)
end

local events = CreateFrame("Frame")
events:SetScript("OnEvent", function(_, event)
  if event == "PLAYER_LOGIN" or event == "PLAYER_ENTERING_WORLD" then HookParty() end
  Schedule()
end)
for _, e in ipairs({ "PLAYER_LOGIN", "PLAYER_ENTERING_WORLD", "GROUP_ROSTER_UPDATE", "PLAYER_ROLES_ASSIGNED",
  "PLAYER_SPECIALIZATION_CHANGED", "PLAYER_REGEN_ENABLED", "UPDATE_MACROS", "EDIT_MODE_LAYOUTS_UPDATED" }) do
  pcall(events.RegisterEvent, events, e)
end

-- Macro window closed: changes made there are picked up.
local macroHooked = false
local function HookMacroFrame()
  if macroHooked or not MacroFrame then return end
  macroHooked = true
  MacroFrame:HookScript("OnHide", Schedule)
end
local macroEvents = CreateFrame("Frame")
macroEvents:RegisterEvent("ADDON_LOADED")
macroEvents:SetScript("OnEvent", function(_, _, name)
  if name == "Blizzard_MacroUI" then HookMacroFrame() end
end)

local function Apply(isEnabled)
  enabled = isEnabled
  HookParty()
  HookMacroFrame()
  if IsLoggedIn() then
    if enabled then
      Schedule()
    else
      SortFrames()  -- Blizzard's order back
    end
  end
end

-------------------------------------------------------------------------------
-- Settings page
-------------------------------------------------------------------------------
local page = LaifUI.CreatePage(L["GS_LABEL"])
local function ModuleOn() return enabled end
local function Setting(key)
  return function() return Get(key) end, function(v)
    DB()[key] = v
    if enabled then Schedule() end
  end
end

local PLAYER_CHOICES = {
  { value = "off",    text = L["GS_OFF"] },
  { value = "top",    text = L["GS_TOP"] },
  { value = "tank",   text = L["GS_TANK_TOP"] },
  { value = "middle", text = L["GS_MIDDLE"] },
  { value = "bottom", text = L["GS_BOTTOM"] },
}

page:Header(L["GS_PAGE_SORT"])
page:Text(L["GS_PAGE_SORT_NOTE"], { font = "GameFontDisableSmall", height = 44 })
local get, set = Setting("arena")
page:Dropdown(L["GS_OPT_ARENA"], nil, PLAYER_CHOICES, get, set, { enabledIf = ModuleOn })
get, set = Setting("dungeon")
page:Dropdown(L["GS_OPT_DUNGEON"], nil, PLAYER_CHOICES, get, set, { enabledIf = ModuleOn })
get, set = Setting("world")
page:Dropdown(L["GS_OPT_WORLD"], nil, PLAYER_CHOICES, get, set, { enabledIf = ModuleOn })
get, set = Setting("others")
page:Dropdown(L["GS_OPT_OTHERS"], nil, {
  { value = "role",     text = L["GS_OTHERS_ROLE"] },
  { value = "blizzard", text = L["GS_OTHERS_BLIZZARD"] },
}, get, set, { enabledIf = ModuleOn })

page:Header(L["GS_PAGE_MACROS"])
get, set = Setting("macros")
page:Check(L["GS_OPT_MACROS"], L["GS_OPT_MACROS_TIP"], get, set, { enabledIf = ModuleOn })
page:Text(L["GS_MACROS_NOTE"], { font = "GameFontDisableSmall", height = 150 })
local current = page:Text("", { height = 60 })
page:Buttons({ { text = L["GS_UPDATE_NOW"], width = 220, onClick = function()
  if enabled then
    Update()
    if InCombatLockdown() then LaifUI.Print(L["GS_AFTER_COMBAT"]) end
  end
  page:Refresh()
end } })

local SHOW = { "tank", "healer", "dps1", "dps2", "dps3" }
page:OnRefresh(function()
  if not enabled then
    current:SetText("")
    return
  end
  local map = Resolve()
  local parts = {}
  for _, sel in ipairs(SHOW) do
    local unit = map[sel]
    if unit then
      local name = UnitName(unit)
      if not Readable(name) then name = nil end
      parts[#parts + 1] = "@" .. sel .. " = " .. unit .. (name and (" (" .. name .. ")") or "")
    end
  end
  current:SetText(#parts > 0 and (L["GS_CURRENT"] .. " " .. table.concat(parts, ",  ")) or L["GS_NO_GROUP"])
end)

LaifUI.RegisterModule({
  key      = MODULE,
  category = "frames",
  label    = L["GS_LABEL"],
  tooltip  = L["GS_TOOLTIP"],
  default  = true,
  page     = page,
  Apply    = Apply,
})
