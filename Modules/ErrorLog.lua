local addonName, ns = ...
local L = ns.L

-- Error Log: catches Lua errors and blocked actions and shows them in a window
-- with copyable text, instead of Blizzard's error popup.
--
-- * Installed while Laif UI loads (this file is loaded right after the core), so
--   errors of all modules and of every addon loaded later are caught. Errors of
--   addons that load before Laif UI are not.
-- * Identical errors are merged and counted, so an error firing every frame
--   costs one table lookup, no new entry and no chat spam.
-- * Kept in LaifUIDB.errorLogData for the last sessions (max. MAX_ERRORS entries).
-- * While the module is off, errors go to the previous handler (Blizzard's popup).

local MODULE        = "errorLog"
local MAX_ERRORS    = 200   -- stored entries over all sessions
local KEEP_SESSIONS = 5
local NOTICE_DELAY  = 10    -- seconds between chat notices

local enabled = true        -- catch from the start; Apply confirms or turns it off
local pending = {}          -- errors before LaifUIDB is loaded
local byKey = {}            -- dedupe key -> entry (current session)
local session
local previousHandler = geterrorhandler()
local inHandler = false
local lastNotice, noticeQueued = 0, false
local window                -- created on first open

local function Store()
  local db = LaifUIDB and LaifUIDB.errorLogData
  return db and db.errors or pending
end

-------------------------------------------------------------------------------
-- Capture
-------------------------------------------------------------------------------
local function Notice()
  noticeQueued = false
  lastNotice = GetTime()
  if LaifUI.Print then LaifUI.Print(L["ERR_NOTICE"]) end
  if window and window:IsShown() then window:Refresh() end
end

local function ScheduleNotice()
  if noticeQueued then return end
  noticeQueued = true
  local wait = math.max(0, NOTICE_DELAY - (GetTime() - lastNotice))
  C_Timer.After(wait > 0 and wait or 0.1, Notice)
end

local MAX_TEXT = 4000  -- characters kept of a message / stack

local function Trim(list)
  while #list > MAX_ERRORS do
    local old = table.remove(list, 1)
    if byKey[old.kind .. old.message] == old then byKey[old.kind .. old.message] = nil end
  end
end

local function Add(kind, message, stack)
  message = tostring(message or "?"):sub(1, MAX_TEXT)
  stack = stack and stack:sub(1, MAX_TEXT)
  local key = kind .. message
  local entry = byKey[key]
  if entry then
    entry.count = entry.count + 1
    entry.time = time()
    return
  end
  entry = {
    kind = kind, message = message, stack = stack or "",
    count = 1, time = time(), session = session or 0,
  }
  byKey[key] = entry
  local list = Store()
  list[#list + 1] = entry
  Trim(list)
  ScheduleNotice()
end

local function Handler(message)
  if not enabled then
    if previousHandler then return previousHandler(message) end
    return
  end
  if inHandler then return end  -- an error inside the log itself
  inHandler = true
  local ok = pcall(Add, "error", message, debugstack(3))
  inHandler = false
  if not ok and previousHandler then return previousHandler(message) end
end
seterrorhandler(Handler)

local events = CreateFrame("Frame")
events:RegisterEvent("ADDON_ACTION_BLOCKED")
events:RegisterEvent("ADDON_ACTION_FORBIDDEN")
events:RegisterEvent("LUA_WARNING")
events:SetScript("OnEvent", function(_, event, a, b)
  if not enabled then return end
  if event == "LUA_WARNING" then
    Add("warning", b or a)
  else
    Add(event == "ADDON_ACTION_FORBIDDEN" and "forbidden" or "blocked",
      string.format(L["ERR_BLOCKED"], tostring(a), tostring(b)), debugstack(2))
  end
end)

-------------------------------------------------------------------------------
-- Saved errors
-------------------------------------------------------------------------------
local function InitDB()
  local db = LaifUIDB.errorLogData
  if type(db) ~= "table" or type(db.errors) ~= "table" then
    db = { errors = {}, session = 0 }
    LaifUIDB.errorLogData = db
  end
  db.session = (db.session or 0) + 1
  session = db.session
  -- Drop old sessions.
  local keep = {}
  for _, e in ipairs(db.errors) do
    if e.session and e.session > session - KEEP_SESSIONS then keep[#keep + 1] = e end
  end
  db.errors = keep
  -- Errors caught while Laif UI was loading.
  for _, e in ipairs(pending) do
    e.session = session
    keep[#keep + 1] = e
  end
  wipe(pending)
  Trim(keep)
end

local function Entries(currentOnly)
  local out = {}
  for _, e in ipairs(Store()) do
    if not currentOnly or e.session == session then out[#out + 1] = e end
  end
  return out
end

-------------------------------------------------------------------------------
-- Window
-------------------------------------------------------------------------------
local KIND_COLOR = { error = "ffff5050", blocked = "ffffb000", forbidden = "ffffb000", warning = "ffffd200" }

local function Format(e, index, total)
  local head = string.format("|c%s%s|r  %d/%d  |cff888888%s  x%d%s|r",
    KIND_COLOR[e.kind] or "ffffffff", L["ERR_KIND_" .. e.kind] or e.kind, index, total,
    date("%H:%M:%S", e.time), e.count, e.session == session and "" or ("  " .. L["ERR_OLD_SESSION"]))
  return head, e.message .. (e.stack ~= "" and ("\n\n" .. e.stack) or "")
end

local function CreateWindow()
  local f = CreateFrame("Frame", "LaifUIErrorLogFrame", UIParent, "BasicFrameTemplateWithInset")
  f:SetSize(640, 420)
  f:SetPoint("CENTER")
  f:SetFrameStrata("DIALOG")
  f:SetMovable(true)
  f:SetClampedToScreen(true)
  f:EnableMouse(true)
  f:RegisterForDrag("LeftButton")
  f:SetScript("OnDragStart", f.StartMoving)
  f:SetScript("OnDragStop", f.StopMovingOrSizing)
  tinsert(UISpecialFrames, "LaifUIErrorLogFrame")
  if f.TitleText then f.TitleText:SetText(L["ERR_TITLE"]) end

  f.header = f:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
  f.header:SetPoint("TOPLEFT", 14, -32)

  local scroll = CreateFrame("ScrollFrame", nil, f, "UIPanelScrollFrameTemplate")
  scroll:SetPoint("TOPLEFT", 12, -54)
  scroll:SetPoint("BOTTOMRIGHT", -32, 42)
  local box = CreateFrame("EditBox", nil, scroll)
  box:SetMultiLine(true)
  box:SetAutoFocus(false)
  box:SetFontObject("ChatFontNormal")
  box:SetWidth(580)
  box:SetScript("OnEscapePressed", box.ClearFocus)
  -- Read only: typing restores the error text, selecting and Ctrl+C still work.
  box:SetScript("OnTextChanged", function(self, user) if user then f:Refresh() end end)
  scroll:SetScrollChild(box)
  f.box = box

  local function Button(text, point, x, onClick)
    local b = CreateFrame("Button", nil, f, "UIPanelButtonTemplate")
    b:SetSize(96, 22)
    b:SetPoint(point, f, point, x, 12)
    b:SetText(text)
    b:SetScript("OnClick", onClick)
    return b
  end
  f.index = 0
  f.currentOnly = true
  f.prev = Button(L["ERR_PREV"], "BOTTOMLEFT", 12, function() f.index = f.index - 1; f:Refresh() end)
  f.next = Button(L["ERR_NEXT"], "BOTTOMLEFT", 112, function() f.index = f.index + 1; f:Refresh() end)
  f.scope = Button(L["ERR_ALL_SESSIONS"], "BOTTOMLEFT", 212, function()
    f.currentOnly = not f.currentOnly
    f.index = 0
    f:Refresh()
  end)
  f.clear = Button(L["ERR_CLEAR"], "BOTTOMRIGHT", -12, function()
    wipe(Store())
    wipe(byKey)
    f.index = 0
    f:Refresh()
  end)

  -- index 0 = newest
  function f:Refresh()
    local list = Entries(self.currentOnly)
    local total = #list
    self.scope:SetText(self.currentOnly and L["ERR_ALL_SESSIONS"] or L["ERR_THIS_SESSION"])
    if total == 0 then
      self.header:SetText(L["ERR_NONE"])
      self.box:SetText("")
      self.prev:Disable()
      self.next:Disable()
      return
    end
    if self.index < 1 or self.index > total then self.index = total end
    local head, body = Format(list[self.index], self.index, total)
    self.header:SetText(head)
    self.box:SetText(body)
    self.box:HighlightText(0, 0)
    if self.index > 1 then self.prev:Enable() else self.prev:Disable() end
    if self.index < total then self.next:Enable() else self.next:Disable() end
  end
  f:SetScript("OnShow", f.Refresh)
  return f
end

function ns.ShowErrorLog()
  if not window then
    window = CreateWindow()
    window:Hide()
  end
  window.index = 0
  window:Show()
end

SLASH_LAIFUIERRORS1 = "/lerr"
SLASH_LAIFUIERRORS2 = "/laiferrors"
SlashCmdList["LAIFUIERRORS"] = function() ns.ShowErrorLog() end

-------------------------------------------------------------------------------
-- Module
-------------------------------------------------------------------------------
local function Apply(isEnabled)
  if not session then InitDB() end
  enabled = isEnabled
  if not enabled and window then window:Hide() end
end

LaifUI.RegisterModule({
  key      = MODULE,
  category = "general",
  label    = L["ERR_LABEL"],
  tooltip  = L["ERR_TOOLTIP"],
  default  = true,
  Apply    = Apply,
})
