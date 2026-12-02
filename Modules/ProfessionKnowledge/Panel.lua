local _, ns = ...
local L = ns.L

-- Collection panel: for every profession this character has learned, its
-- treasures and knowledge books - missing first, collected below (grayed).
-- Clicking a missing entry sets a waypoint (treasure location / book vendor).

local GetItemIconByID = C_Item.GetItemIconByID
local ItemName, ZoneName = ns.ItemName, ns.ZoneName

local PANEL_NAME     = "LaifUIProfessionKnowledgePanel"
local PANEL_WIDTH    = 460
local PANEL_HEIGHT   = 560
local CONTENT_WIDTH  = PANEL_WIDTH - 46  -- room for the scroll bar
local HEADER_HEIGHT  = 30
local SUB_HEIGHT     = 22
local ITEM_HEIGHT    = 34
local PROF_SPACING   = 10

local ICON_READY     = "Interface\\RaidFrame\\ReadyCheck-Ready"
local ICON_NOT_READY = "Interface\\RaidFrame\\ReadyCheck-NotReady"
local ICON_UNKNOWN   = 134400  -- question mark

local panel, content, summaryText, emptyText

-------------------------------------------------------------------------------
-- Helpers
-------------------------------------------------------------------------------
local function IsDone(v)
  return C_QuestLog.IsQuestFlaggedCompleted(v.id)
end

-- Where a knowledge book is sold: vendor - faction - renown, or currency vendor.
local function BookSource(b)
  local parts = {}
  if b.vendor then parts[#parts + 1] = "|cffffe680" .. b.vendor .. "|r" end
  if b.faction then
    local data = C_Reputation and C_Reputation.GetFactionDataByID(b.faction)
    local locked = false
    if C_MajorFactions and C_MajorFactions.GetRenownLevels then
      local levels = C_MajorFactions.GetRenownLevels(b.faction)
      if levels and levels[b.renown] then locked = levels[b.renown].locked end
    end
    parts[#parts + 1] = (data and data.name) or b.factionName
    parts[#parts + 1] = (locked and "|cffff4444" or "|cff00ff00")
      .. string.format(L["PK_PANEL_RENOWN"], b.renown) .. "|r"
  elseif b.currency then
    local info = C_CurrencyInfo and C_CurrencyInfo.GetCurrencyInfo(b.currency)
    parts[#parts + 1] = string.format(L["PK_PANEL_CURRENCY_VENDOR"], (info and info.name) or b.currencyName)
  end
  if #parts == 0 then return L["PK_UNKNOWN_SOURCE"] end
  return table.concat(parts, " - ")
end

-- Waypoint target for a list entry (books point at their vendor).
local function WaypointTarget(v, isBook)
  if not isBook then return v end
  if not v.map or not v.vx then return nil end
  v._target = v._target or { id = v.id, itemId = v.itemId, name = v.name, map = v.map, x = v.vx, y = v.vy }
  return v._target
end

-- Sorted entries: missing first (by zone, then name), collected after.
local function BuildList(list, isBook)
  local entries, done = {}, 0
  for _, v in ipairs(list or {}) do
    local e = {
      v = v,
      isBook = isBook,
      done = IsDone(v),
      name = ItemName(v.itemId, v.name),
      zone = ZoneName(v.map),
    }
    if e.done then done = done + 1 end
    entries[#entries + 1] = e
  end
  table.sort(entries, function(a, b)
    if a.done ~= b.done then return not a.done end
    if a.zone ~= b.zone then return a.zone < b.zone end
    return a.name < b.name
  end)
  return entries, done
end

-------------------------------------------------------------------------------
-- Row pools
-------------------------------------------------------------------------------
local pools = { header = {}, sub = {}, item = {} }
local used  = { header = 0, sub = 0, item = 0 }

local function ItemRowOnEnter(self)
  GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
  GameTooltip:SetItemByID(self.entry.v.itemId)
  if not self.entry.done and self.target then
    GameTooltip:AddLine(" ")
    GameTooltip:AddLine(self.entry.isBook and L["PK_PANEL_CLICK_VENDOR"] or L["PK_PANEL_CLICK_WAYPOINT"],
      0.6, 0.6, 0.6, true)
  end
  GameTooltip:Show()
end

local function ItemRowOnClick(self)
  if self.entry.done or not self.target or not ns.RequestWaypoint then return end
  ns.RequestWaypoint({ v = self.target })
end

local function CreateItemRow()
  local r = CreateFrame("Button", nil, content)
  r:SetSize(CONTENT_WIDTH, ITEM_HEIGHT)
  r:RegisterForClicks("LeftButtonUp")

  local hl = r:CreateTexture(nil, "HIGHLIGHT")
  hl:SetAllPoints()
  hl:SetColorTexture(1, 1, 1, 0.06)

  r.status = r:CreateTexture(nil, "ARTWORK")
  r.status:SetSize(14, 14)
  r.status:SetPoint("LEFT", 12, 0)

  r.icon = r:CreateTexture(nil, "ARTWORK")
  r.icon:SetSize(26, 26)
  r.icon:SetPoint("LEFT", r.status, "RIGHT", 6, 0)

  r.name = r:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
  r.name:SetPoint("TOPLEFT", r.icon, "TOPRIGHT", 8, -1)
  r.name:SetPoint("RIGHT", r, "RIGHT", -4, 0)
  r.name:SetJustifyH("LEFT")
  r.name:SetWordWrap(false)

  r.info = r:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
  r.info:SetPoint("BOTTOMLEFT", r.icon, "BOTTOMRIGHT", 8, 1)
  r.info:SetPoint("RIGHT", r, "RIGHT", -4, 0)
  r.info:SetJustifyH("LEFT")
  r.info:SetWordWrap(false)

  r:SetScript("OnEnter", ItemRowOnEnter)
  r:SetScript("OnLeave", GameTooltip_Hide)
  r:SetScript("OnClick", ItemRowOnClick)
  return r
end

local function CreateHeaderRow()
  local r = CreateFrame("Frame", nil, content)
  r:SetSize(CONTENT_WIDTH, HEADER_HEIGHT)

  local bg = r:CreateTexture(nil, "BACKGROUND")
  bg:SetAllPoints()
  bg:SetColorTexture(1, 1, 1, 0.07)

  r.icon = r:CreateTexture(nil, "ARTWORK")
  r.icon:SetSize(22, 22)
  r.icon:SetPoint("LEFT", 4, 0)

  r.name = r:CreateFontString(nil, "OVERLAY", "GameFontNormalLarge")
  r.name:SetPoint("LEFT", r.icon, "RIGHT", 8, 0)

  r.progress = r:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
  r.progress:SetPoint("RIGHT", -8, 0)
  return r
end

local function CreateSubRow()
  local r = CreateFrame("Frame", nil, content)
  r:SetSize(CONTENT_WIDTH, SUB_HEIGHT)
  r.text = r:CreateFontString(nil, "OVERLAY", "GameFontNormal")
  r.text:SetPoint("BOTTOMLEFT", 10, 3)
  return r
end

local CREATORS = { header = CreateHeaderRow, sub = CreateSubRow, item = CreateItemRow }

local function Acquire(kind, y)
  used[kind] = used[kind] + 1
  local r = pools[kind][used[kind]]
  if not r then
    r = CREATORS[kind]()
    pools[kind][used[kind]] = r
  end
  r:ClearAllPoints()
  r:SetPoint("TOPLEFT", content, "TOPLEFT", 0, -y)
  r:Show()
  return r
end

local function ReleaseAll()
  for kind, pool in pairs(pools) do
    for i = 1, #pool do pool[i]:Hide() end
    used[kind] = 0
  end
end

-------------------------------------------------------------------------------
-- Content
-------------------------------------------------------------------------------
local function ProgressColor(done, total)
  if total > 0 and done == total then return "|cff00ff00" end
  return "|cffffd200"
end

local function FillItemRow(r, e)
  local v = e.v
  r.entry = e
  r.target = WaypointTarget(v, e.isBook)
  r.status:SetTexture(e.done and ICON_READY or ICON_NOT_READY)
  r.icon:SetTexture(GetItemIconByID(v.itemId) or ICON_UNKNOWN)
  r.icon:SetDesaturated(e.done)
  r.name:SetText(e.name)
  if e.done then
    r.name:SetTextColor(0.55, 0.55, 0.55)
    r.info:SetText(e.isBook and L["PK_PANEL_PURCHASED"] or L["PK_PANEL_COLLECTED"])
    r.info:SetTextColor(0.45, 0.45, 0.45)
  else
    r.name:SetTextColor(1, 1, 1)
    if e.isBook then
      r.info:SetText(BookSource(v))
    else
      r.info:SetText(string.format("|cffadd8e6%s|r  %.1f, %.1f", e.zone, v.x, v.y))
    end
    r.info:SetTextColor(0.75, 0.75, 0.75)
  end
end

-- What the panel shows, as one string: learned professions and every done flag.
local function CollectionSignature(profs)
  local parts = {}
  for _, profName in ipairs(profs) do
    parts[#parts + 1] = profName
    for _, list in ipairs({ ns.ProfData[profName], ns.BookData[profName] or {} }) do
      for _, v in ipairs(list) do parts[#parts + 1] = IsDone(v) and "1" or "0" end
    end
  end
  return table.concat(parts, ",")
end

local lastSignature

-- force: redraw even if nothing was collected (panel opened, item names arrived).
local function Refresh(force)
  if not panel or not panel:IsShown() then return end

  local profNames = ns.GetPlayerProfNames()
  local profs = {}
  for profName in pairs(ns.ProfData) do
    if profNames[profName] then profs[#profs + 1] = profName end
  end
  table.sort(profs)

  -- Bag and loot events arrive often while the panel is open; most change nothing.
  local signature = CollectionSignature(profs)
  if not force and signature == lastSignature then return end
  lastSignature = signature
  ReleaseAll()

  local y = 0
  local tDone, tTotal, bDone, bTotal = 0, 0, 0, 0

  for _, profName in ipairs(profs) do
    local treasures, treasuresDone = BuildList(ns.ProfData[profName], false)
    local books, booksDone = BuildList(ns.BookData[profName], true)
    tDone, tTotal = tDone + treasuresDone, tTotal + #treasures
    bDone, bTotal = bDone + booksDone, bTotal + #books

    local done, total = treasuresDone + booksDone, #treasures + #books
    local h = Acquire("header", y)
    local icon = profNames[profName]
    h.icon:SetTexture(type(icon) == "number" and icon or ICON_UNKNOWN)
    h.name:SetText(profName)
    h.progress:SetText(ProgressColor(done, total) .. done .. "/" .. total .. "|r")
    y = y + HEADER_HEIGHT

    local s = Acquire("sub", y)
    s.text:SetText(string.format(L["PK_PANEL_TREASURES"], ProgressColor(treasuresDone, #treasures),
      treasuresDone, #treasures))
    y = y + SUB_HEIGHT
    for _, e in ipairs(treasures) do
      FillItemRow(Acquire("item", y), e)
      y = y + ITEM_HEIGHT
    end

    if #books > 0 then
      s = Acquire("sub", y)
      s.text:SetText(string.format(L["PK_PANEL_BOOKS"], ProgressColor(booksDone, #books),
        booksDone, #books))
      y = y + SUB_HEIGHT
      for _, e in ipairs(books) do
        FillItemRow(Acquire("item", y), e)
        y = y + ITEM_HEIGHT
      end
    end
    y = y + PROF_SPACING
  end

  content:SetHeight(math.max(y, 1))
  emptyText:SetShown(#profs == 0)
  if #profs == 0 then
    summaryText:SetText("")
  else
    summaryText:SetText(string.format(L["PK_PANEL_SUMMARY"],
      ProgressColor(tDone, tTotal), tDone, tTotal, ProgressColor(bDone, bTotal), bDone, bTotal))
  end
end

-- Item names/icons arrive asynchronously: redraw once shortly after.
local refreshScheduled = false
local function ScheduleRefresh()
  if refreshScheduled then return end
  refreshScheduled = true
  C_Timer.After(0.3, function()
    refreshScheduled = false
    Refresh(true)  -- item names / icons changed, the collection did not
  end)
end

-- GET_ITEM_INFO_RECEIVED fires for every item the client loads (tooltips,
-- bags, chat links): only our own treasures and books trigger a redraw.
local trackedItems
local function OnItemInfoReceived(_, _, itemID)
  if not trackedItems then
    trackedItems = {}
    for _, list in pairs(ns.ProfData) do
      for _, v in ipairs(list) do trackedItems[v.itemId] = true end
    end
    for _, list in pairs(ns.BookData) do
      for _, v in ipairs(list) do trackedItems[v.itemId] = true end
    end
  end
  if trackedItems[itemID] then ScheduleRefresh() end
end

-------------------------------------------------------------------------------
-- Frame
-------------------------------------------------------------------------------
local function SavePosition()
  local point, _, relPoint, x, y = panel:GetPoint()
  ns.PKDB.panelPos = { point, relPoint, x, y }
end

local function RestorePosition()
  panel:ClearAllPoints()
  local p = ns.PKDB and ns.PKDB.panelPos
  if type(p) == "table" and p[1] then
    panel:SetPoint(p[1], UIParent, p[2], p[3], p[4])
  else
    panel:SetPoint("CENTER")
  end
end

local function CreatePanel()
  panel = CreateFrame("Frame", PANEL_NAME, UIParent, "BasicFrameTemplateWithInset")
  panel:SetSize(PANEL_WIDTH, PANEL_HEIGHT)
  panel:SetFrameStrata("HIGH")
  panel:SetClampedToScreen(true)
  panel:SetMovable(true)
  panel:EnableMouse(true)
  panel:RegisterForDrag("LeftButton")
  panel:SetScript("OnDragStart", panel.StartMoving)
  panel:SetScript("OnDragStop", function(self)
    self:StopMovingOrSizing()
    SavePosition()
  end)
  panel:Hide()
  tinsert(UISpecialFrames, PANEL_NAME)  -- close with Escape

  local title = panel.TitleText
  if not title then
    title = panel:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
    title:SetPoint("TOP", 0, -5)
  end
  title:SetText(L["PK_ADDON_NAME"])

  summaryText = panel:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
  summaryText:SetPoint("TOPLEFT", 16, -34)

  local scroll = CreateFrame("ScrollFrame", nil, panel, "UIPanelScrollFrameTemplate")
  scroll:SetPoint("TOPLEFT", 10, -56)
  scroll:SetPoint("BOTTOMRIGHT", -32, 10)

  content = CreateFrame("Frame", nil, scroll)
  content:SetSize(CONTENT_WIDTH, 1)
  scroll:SetScrollChild(content)

  emptyText = panel:CreateFontString(nil, "OVERLAY", "GameFontDisable")
  emptyText:SetPoint("CENTER", 0, 0)
  emptyText:SetWidth(PANEL_WIDTH - 60)
  emptyText:SetText(L["PK_PANEL_NO_PROFESSIONS"])
  emptyText:Hide()

  panel:SetScript("OnShow", function(self)
    self:RegisterEvent("GET_ITEM_INFO_RECEIVED")
    Refresh(true)
  end)
  panel:SetScript("OnHide", function(self)
    self:UnregisterEvent("GET_ITEM_INFO_RECEIVED")
  end)
  panel:SetScript("OnEvent", OnItemInfoReceived)

  RestorePosition()
end

function ns.TogglePanel()
  if not panel then CreatePanel() end
  panel:SetShown(not panel:IsShown())
end

function ns.HidePanel()
  if panel then panel:Hide() end
end

-- Called by MapPins.lua whenever collection state may have changed.
function ns.RefreshPanel()
  if panel and panel:IsShown() then Refresh() end
end
