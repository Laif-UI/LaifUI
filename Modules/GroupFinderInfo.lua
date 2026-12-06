local addonName, ns = ...
local L = ns.L

-- Group Finder Info: more detail in the Premade Groups search results (dungeons).
-- * Spec icons instead of the class-colored role icons (ring in the class color).
-- * The group leader is marked with a crown.
-- * The leader's Mythic+ rating next to the members, in Blizzard's rating color.
--   (Blizzard only sends the leader's rating; the other members' ratings are unknown.)
--
-- How: post-hook on LFGListSearchEntry_Update. The icons are own frames on top of
-- Blizzard's member icons; Blizzard's entries are only read, never written.

local MODULE = "groupFinderInfo"
local ROLE_ORDER = { TANK = 1, HEALER = 2, DAMAGER = 3 }
-- Blizzard places the member icons 18 px apart; the rings may overlap their neighbors by 1 px.
local RING_SIZE, SPEC_SIZE = 20, 17
local LEADER_ICON ="Interface\\GroupFrame\\UI-Group-LeaderIcon"

local enabled = false
local hooked = false
local overlays = {}   -- [Blizzard member icon] = our overlay
local scoreTexts = {} -- [search entry] = fontString
local specIcons       -- [classFile][localized spec name] = icon file ID

local function Opt(key)
  return enabled and LaifUI.GetOption(MODULE, key)
end

local function Usable(v)
  return v ~= nil and not (issecretvalue and issecretvalue(v))
end

local function SpecIcon(classFile, specName)
  if not specIcons then
    specIcons = {}
    local numSpecs = (C_SpecializationInfo and C_SpecializationInfo.GetNumSpecializationsForClassID)
      or GetNumSpecializationsForClassID
    for classID = 1, (GetNumClasses and GetNumClasses() or 13) do
      local _, file = GetClassInfo(classID)
      if file and numSpecs and GetSpecializationInfoForClassID then
        specIcons[file] = {}
        for i = 1, (numSpecs(classID) or 0) do
          local _, name, _, icon = GetSpecializationInfoForClassID(classID, i)
          if name then specIcons[file][name] = icon end
        end
      end
    end
  end
  return specIcons[classFile] and specIcons[classFile][specName]
end

-------------------------------------------------------------------------------
-- Overlays
-------------------------------------------------------------------------------
local function GetOverlay(icon)
  local o = overlays[icon]
  if o then return o end
  o = CreateFrame("Frame", nil, icon)
  o:SetAllPoints()
  o:SetFrameLevel(icon:GetFrameLevel() + 2)
  o.ring = o:CreateTexture(nil, "ARTWORK", nil, 1)
  o.ring:SetSize(RING_SIZE, RING_SIZE)
  o.ring:SetPoint("CENTER")
  o.spec = o:CreateTexture(nil, "ARTWORK", nil, 2)
  o.spec:SetSize(SPEC_SIZE, SPEC_SIZE)
  o.spec:SetPoint("CENTER")
  o.spec:SetTexCoord(0.08, 0.92, 0.08, 0.92)  -- cut off the icon border: sharper at this size
  local mask = o:CreateMaskTexture()
  mask:SetAtlas("CircleMask")
  mask:SetAllPoints(o.spec)
  o.spec:AddMaskTexture(mask)
  o.leader = o:CreateTexture(nil, "OVERLAY")
  o.leader:SetTexture(LEADER_ICON)
  o.leader:SetSize(12, 12)
  o.leader:SetPoint("BOTTOM", o, "TOP", 0, 0)
  overlays[icon] = o
  return o
end

local function HideEntry(entry)
  local icons = entry.DataDisplay and entry.DataDisplay.Enumerate and entry.DataDisplay.Enumerate.Icons
  for _, icon in ipairs(icons or {}) do
    if overlays[icon] then overlays[icon]:Hide() end
  end
  if scoreTexts[entry] then scoreTexts[entry]:Hide() end
end

-- Members sorted like Blizzard fills the icons: tanks, healers, damage dealers.
local function Members(resultID, count)
  local list = {}
  for i = 1, count do
    local ok, info = pcall(C_LFGList.GetSearchResultPlayerInfo, resultID, i)
    if not ok or not Usable(info) or type(info) ~= "table" then return nil end
    local role, class = info.assignedRole, info.classFilename
    if not (Usable(role) and Usable(class)) then return nil end
    list[#list + 1] = {
      order = ROLE_ORDER[role] or 4, index = i, class = class,
      spec = Usable(info.specName) and info.specName or nil,
      leader = Usable(info.isLeader) and info.isLeader or false,
    }
  end
  table.sort(list, function(a, b)
    if a.order ~= b.order then return a.order < b.order end
    return a.index < b.index
  end)
  return list
end

local function UpdateScore(entry, info, firstIcon)
  local text = scoreTexts[entry]
  local score = info.leaderOverallDungeonScore
  if not (Opt("leaderScore") and Usable(score) and score > 0 and firstIcon) then
    if text then text:Hide() end
    return
  end
  if not text then
    text = entry.DataDisplay:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    scoreTexts[entry] = text
  end
  text:ClearAllPoints()
  text:SetPoint("RIGHT", firstIcon, "LEFT", -3, 0)
  local color = C_ChallengeMode and C_ChallengeMode.GetDungeonScoreRarityColor
    and C_ChallengeMode.GetDungeonScoreRarityColor(score)
  text:SetText(score)
  if color then text:SetTextColor(color.r, color.g, color.b) else text:SetTextColor(1, 1, 1) end
  text:Show()
end

-- "Temple of Sethraliss (Mythic Keystone)" -> "Temple of Sethraliss (M+)". Blizzard sets the
-- full text again on every update, so turning the option off restores it.
local function ShortenActivityName(entry, activity)
  local label = entry.ActivityName
  local text = type(label) == "table" and label.GetText and label:GetText()
  if not (Opt("shortKeystone") and activity and Usable(activity.isMythicPlusActivity) and activity.isMythicPlusActivity and Usable(text)) then return end
  local short = text:gsub("%s*%([^()]*%)%s*$", " (M+)")
  if short ~= text then entry.ActivityName:SetText(short) end
end

local function UpdateEntry(entry)
  if not enabled then return HideEntry(entry) end
  local resultID = entry.resultID
  local display = entry.DataDisplay
  local enumerate = display and display.Enumerate
  if not (resultID and enumerate and enumerate:IsShown() and enumerate.Icons)
    or not C_LFGList.HasSearchResultInfo(resultID)
    or LFGListFrame.CategorySelection.selectedCategory ~= GROUP_FINDER_CATEGORY_ID_DUNGEONS then
    return HideEntry(entry)
  end

  -- WoW 12: parts of a listing can be secret (e.g. while in a PvP instance or in combat).
  local info = C_LFGList.GetSearchResultInfo(resultID)
  if not (Usable(info) and type(info) == "table") then return HideEntry(entry) end
  local ids = info.activityIDs
  local first = Usable(ids) and type(ids) == "table" and ids[1]
  local ok, activity = false, nil
  if Usable(first) and first then ok, activity = pcall(C_LFGList.GetActivityInfoTable, first) end
  if not (ok and Usable(activity) and type(activity) == "table") then return HideEntry(entry) end
  local numPlayers = activity.maxNumPlayers
  if not (Usable(numPlayers) and numPlayers and Usable(info.numMembers)) then return HideEntry(entry) end
  numPlayers = math.min(numPlayers, #enumerate.Icons)

  local members = Members(resultID, info.numMembers)
  HideEntry(entry)
  if members then
    -- Icons are numbered from right to left; Blizzard fills them from numPlayers down.
    for n, member in ipairs(members) do
      local icon = enumerate.Icons[numPlayers - n + 1]
      if not icon then break end
      local specIcon = Opt("specIcons") and member.spec and SpecIcon(member.class, member.spec)
      local showLeader = Opt("leader") and member.leader
      if specIcon or showLeader then
        local o = GetOverlay(icon)
        o.ring:SetShown(specIcon and true or false)
        o.spec:SetShown(specIcon and true or false)
        if specIcon then
          o.ring:SetAtlas("groupfinder-icon-class-color-" .. member.class, false)
          o.spec:SetTexture(specIcon)
          o.spec:SetDesaturated(Usable(info.isDelisted) and info.isDelisted and true or false)
        end
        o.leader:SetShown(showLeader and true or false)
        o:Show()
      end
    end
  end
  UpdateScore(entry, info, enumerate.Icons[numPlayers])
  ShortenActivityName(entry, activity)
end

-------------------------------------------------------------------------------
-- Setup
-------------------------------------------------------------------------------
local function RefreshShown()
  local panel = LFGListFrame and LFGListFrame.SearchPanel
  local box = panel and panel.ScrollBox
  if box and box.ForEachFrame then
    box:ForEachFrame(function(entry) UpdateEntry(entry) end)
  end
end

local function TryHook()
  if hooked or not LFGListSearchEntry_Update then return end
  hooked = true
  hooksecurefunc("LFGListSearchEntry_Update", function(entry) UpdateEntry(entry) end)
end

local events = CreateFrame("Frame")
events:RegisterEvent("PLAYER_LOGIN")
events:RegisterEvent("ADDON_LOADED")
events:SetScript("OnEvent", function(self, event, name)
  if event == "PLAYER_LOGIN" or name == "Blizzard_GroupFinder" then TryHook() end
  if hooked then self:UnregisterAllEvents() end
end)

local function Apply(isEnabled)
  enabled = isEnabled
  TryHook()
  RefreshShown()
end

LaifUI.RegisterModule({
  key      = MODULE,
  category = "dungeons",
  label    = L["LFG_LABEL"],
  tooltip  = L["LFG_TOOLTIP"],
  default  = true,
  options  = {
    { key = "specIcons",   label = L["LFG_OPT_SPEC"],   tooltip = L["LFG_OPT_SPEC_TIP"],   default = true },
    { key = "leader",      label = L["LFG_OPT_LEADER"], tooltip = L["LFG_OPT_LEADER_TIP"], default = true },
    { key = "leaderScore", label = L["LFG_OPT_SCORE"],  tooltip = L["LFG_OPT_SCORE_TIP"],  default = true },
    { key = "shortKeystone", label = L["LFG_OPT_SHORT"], tooltip = L["LFG_OPT_SHORT_TIP"], default = true },
  },
  OnOptionChanged = function() RefreshShown() end,
  Apply    = Apply,
})
