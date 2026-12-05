local addonName, ns = ...

-- Settings pages: the main "Laif UI" page and sub-pages ("Laif UI -> <page>") for
-- modules with many settings. A page is a scrollable list built top to bottom:
--
--   local page = LaifUI.CreatePage("Auto Consumables")
--   page:Header("Macros")
--   page:Check("Heal macro", "tooltip", getter, setter, { indent = 1, enabledIf = fn })
--   page:Slider("Width", "tooltip", 50, 400, 5, getter, setter, { format = "%d px" })
--   page:Dropdown("Texture", "tooltip", choices, getter, setter)   -- choices: { {value, text}, ... } or a function
--   page:Input("Spell ID", "tooltip", "Add", onSubmit)
--   local line = page:Text("")            -- e.g. a live preview, update it in page:OnRefresh
--   page:OnRefresh(function() line:SetText(...) end)
--
-- Every control reads its getter when the page is shown and after any change on the
-- page, so dependent controls (enabledIf) gray out immediately.

LaifUI = LaifUI or {}
local LaifUI = LaifUI

local PAGE_WIDTH   = 600
local INDENT       = 22


local PageMethods = {}
local PageMT = { __index = PageMethods }

local function Place(page, region, height, indent, x)
  region:SetPoint("TOPLEFT", page.content, "TOPLEFT", 4 + (indent or 0) * INDENT + (x or 0), -page.y)
  page.y = page.y + height
end

local function RefreshPage(page)
  for _, fn in ipairs(page.refreshers) do fn() end
  page.content:SetHeight(math.max(page.y + (page.extraHeight or 0) + 10, 1))
end

-- After a change: refresh this page (and the main page, which may show the same values).
local function Changed(page)
  RefreshPage(page)
  if LaifUI.mainPage and LaifUI.mainPage ~= page and LaifUI.mainPage.frame:IsVisible() then
    RefreshPage(LaifUI.mainPage)
  end
end

local function ShowTooltip(owner, title, text)
  GameTooltip:SetOwner(owner, "ANCHOR_RIGHT")
  GameTooltip:SetText(title, 1, 1, 1)
  if text then GameTooltip:AddLine(text, nil, nil, nil, true) end
  GameTooltip:Show()
end

local function TooltipOnEnter(self)
  ShowTooltip(self, self.tipTitle, self.tipText)
end

function PageMethods:Space(height)
  self.y = self.y + (height or 10)
end

function PageMethods:Header(text)
  self:Space(self.y > 0 and 12 or 0)
  local fs = self.content:CreateFontString(nil, "ARTWORK", "GameFontNormalLarge")
  fs:SetText(text)
  Place(self, fs, 24)
  local line = self.content:CreateTexture(nil, "ARTWORK")
  line:SetColorTexture(0.4, 0.4, 0.4, 0.5)
  line:SetSize(PAGE_WIDTH - 40, 1)
  Place(self, line, 6)
  return fs
end

function PageMethods:Text(text, opts)
  opts = opts or {}
  local fs = self.content:CreateFontString(nil, "ARTWORK", opts.font or "GameFontHighlightSmall")
  fs:SetWidth(PAGE_WIDTH - 50 - (opts.indent or 0) * INDENT)
  fs:SetJustifyH("LEFT")
  fs:SetText(text or "")
  Place(self, fs, opts.height or 16, opts.indent)
  return fs
end

local function IsOn(opts)
  return not opts.enabledIf or opts.enabledIf()
end

-- opts: indent (levels), enabledIf (function), icon (texture for a spell/item row),
--       small (sub-option style)
function PageMethods:Check(label, tooltip, get, set, opts)
  opts = opts or {}
  local cb = CreateFrame("CheckButton", nil, self.content, "UICheckButtonTemplate")
  cb:SetSize(24, 24)
  Place(self, cb, 24, opts.indent)

  local anchor = cb
  if opts.icon then
    local icon = self.content:CreateTexture(nil, "ARTWORK")
    icon:SetSize(18, 18)
    icon:SetPoint("LEFT", cb, "RIGHT", 2, 0)
    icon:SetTexture(opts.icon)
    anchor = icon
  end
  local font = opts.small and "GameFontHighlightSmall" or "GameFontHighlight"
  local fontOff = opts.small and "GameFontDisableSmall" or "GameFontDisable"
  cb.label = self.content:CreateFontString(nil, "ARTWORK", font)
  cb.label:SetPoint("LEFT", anchor, "RIGHT", 4, 0)
  cb.label:SetText(label)
  cb.tipTitle, cb.tipText = opts.tipTitle or label, tooltip

  local page = self
  cb:SetScript("OnClick", function(btn)
    set(btn:GetChecked() and true or false)
    Changed(page)
  end)
  cb:SetScript("OnEnter", TooltipOnEnter)
  cb:SetScript("OnLeave", GameTooltip_Hide)

  self.refreshers[#self.refreshers + 1] = function()
    cb:SetChecked(get() and true or false)
    local on = IsOn(opts)
    cb:SetEnabled(on)
    cb.label:SetFontObject(on and font or fontOff)
  end
  return cb
end

-- Label on the left, slider with value text on the right.
-- opts: indent, enabledIf, format (string.format pattern or function)
function PageMethods:Slider(label, tooltip, minValue, maxValue, step, get, set, opts)
  opts = opts or {}
  local row = CreateFrame("Frame", nil, self.content)
  row:SetSize(PAGE_WIDTH - 40 - (opts.indent or 0) * INDENT, 30)
  Place(self, row, 32, opts.indent, 4)

  local text = row:CreateFontString(nil, "ARTWORK", "GameFontHighlight")
  text:SetPoint("LEFT", 0, 0)
  text:SetText(label)

  local slider = CreateFrame("Frame", nil, row, "MinimalSliderWithSteppersTemplate")
  slider:SetSize(250, 30)
  slider:SetPoint("LEFT", row, "LEFT", 220, 0)

  local value = row:CreateFontString(nil, "ARTWORK", "GameFontHighlight")
  value:SetPoint("LEFT", slider, "RIGHT", 8, 0)
  local fmt = opts.format or "%d"
  local function Format(v)
    if type(fmt) == "function" then return fmt(v) end
    return string.format(fmt, v)
  end

  local steps = math.max(1, math.floor((maxValue - minValue) / step + 0.5))
  -- Saved values are not loaded yet while pages are built: the first refresh sets it.
  slider:Init(minValue, minValue, maxValue, steps, {})

  local page, updating = self, false
  slider:RegisterCallback(MinimalSliderWithSteppersMixin.Event.OnValueChanged, function(_, v)
    v = math.floor(v / step + 0.5) * step
    value:SetText(Format(v))
    if updating or v == get() then return end
    set(v)
    Changed(page)
  end, row)

  row:EnableMouse(true)
  row.tipTitle, row.tipText = label, tooltip
  row:SetScript("OnEnter", TooltipOnEnter)
  row:SetScript("OnLeave", GameTooltip_Hide)

  self.refreshers[#self.refreshers + 1] = function()
    local v = get() or minValue
    updating = true
    slider:SetValue(v)
    updating = false
    value:SetText(Format(v))
    local on = IsOn(opts)
    slider:SetEnabled(on)
    text:SetFontObject(on and "GameFontHighlight" or "GameFontDisable")
    value:SetFontObject(on and "GameFontHighlight" or "GameFontDisable")
  end
  return slider
end

-- choices: array of { value = ..., text = ... } or a function returning one.
function PageMethods:Dropdown(label, tooltip, choices, get, set, opts)
  opts = opts or {}
  local row = CreateFrame("Frame", nil, self.content)
  row:SetSize(PAGE_WIDTH - 40 - (opts.indent or 0) * INDENT, 30)
  Place(self, row, 34, opts.indent, 4)

  local text = row:CreateFontString(nil, "ARTWORK", "GameFontHighlight")
  text:SetPoint("LEFT", 0, 0)
  text:SetText(label)

  local dropdown = CreateFrame("DropdownButton", nil, row, "WowStyle1DropdownTemplate")
  dropdown:SetWidth(240)
  dropdown:SetPoint("LEFT", row, "LEFT", 224, 0)

  local page = self
  local function List()
    return type(choices) == "function" and choices() or choices
  end
  dropdown:SetupMenu(function(_, root)
    for _, choice in ipairs(List()) do
      root:CreateRadio(choice.text,
        function() return get() == choice.value end,
        function()
          set(choice.value)
          Changed(page)
        end)
    end
  end)

  row:EnableMouse(true)
  row.tipTitle, row.tipText = label, tooltip
  row:SetScript("OnEnter", TooltipOnEnter)
  row:SetScript("OnLeave", GameTooltip_Hide)

  self.refreshers[#self.refreshers + 1] = function()
    dropdown:GenerateMenu()
    local on = IsOn(opts)
    dropdown:SetEnabled(on)
    text:SetFontObject(on and "GameFontHighlight" or "GameFontDisable")
  end
  return dropdown
end

-- Text input with a button; onSubmit(text) returns true to clear the input.
function PageMethods:Input(label, tooltip, buttonText, onSubmit, opts)
  opts = opts or {}
  local row = CreateFrame("Frame", nil, self.content)
  row:SetSize(PAGE_WIDTH - 40, 30)
  Place(self, row, 34, opts.indent, 4)

  local text = row:CreateFontString(nil, "ARTWORK", "GameFontHighlight")
  text:SetPoint("LEFT", 0, 0)
  text:SetText(label)

  local box = CreateFrame("EditBox", nil, row, "InputBoxTemplate")
  box:SetSize(200, 22)
  box:SetPoint("LEFT", row, "LEFT", 230, 0)
  box:SetAutoFocus(false)

  local button = CreateFrame("Button", nil, row, "UIPanelButtonTemplate")
  button:SetSize(90, 22)
  button:SetPoint("LEFT", box, "RIGHT", 8, 0)
  button:SetText(buttonText)

  local page = self
  local function Submit()
    local value = strtrim(box:GetText() or "")
    if value ~= "" and onSubmit(value) then box:SetText("") end
    box:ClearFocus()
    Changed(page)
  end
  button:SetScript("OnClick", Submit)
  box:SetScript("OnEnterPressed", Submit)
  box:SetScript("OnEscapePressed", box.ClearFocus)
  box:SetScript("OnEnter", function(self) ShowTooltip(self, label, tooltip) end)
  box:SetScript("OnLeave", GameTooltip_Hide)

  self.refreshers[#self.refreshers + 1] = function()
    local on = IsOn(opts)
    box:SetEnabled(on)
    button:SetEnabled(on)
    text:SetFontObject(on and "GameFontHighlight" or "GameFontDisable")
  end
  return box
end

-- A fixed-height frame at the current position for custom content (e.g. buttons).
function PageMethods:Frame(height, opts)
  opts = opts or {}
  local f = CreateFrame("Frame", nil, self.content)
  f:SetSize(PAGE_WIDTH - 40 - (opts.indent or 0) * INDENT, height)
  Place(self, f, height, opts.indent, 4)
  return f
end

-- A free area at the current position (e.g. a list that grows); the module sets
-- page.extraHeight to its height. Must be the last element of the page.
function PageMethods:Area()
  local area = CreateFrame("Frame", nil, self.content)
  area:SetSize(PAGE_WIDTH - 40, 1)
  Place(self, area, 0, nil, 4)
  return area
end

function PageMethods:OnRefresh(fn)
  self.refreshers[#self.refreshers + 1] = fn
end

function PageMethods:Refresh()
  if self.frame:IsVisible() then RefreshPage(self) end
end

local function NewPage(title)
  local frame = CreateFrame("Frame")
  frame.name = title
  -- Created hidden: the settings panel calls Show() when it displays the page, so
  -- OnShow (and with it the first refresh) also runs the first time.
  frame:Hide()

  local heading = frame:CreateFontString(nil, "ARTWORK", "GameFontNormalLarge")
  heading:SetPoint("TOPLEFT", 16, -16)
  heading:SetText(title)

  local subtitle = frame:CreateFontString(nil, "ARTWORK", "GameFontDisableSmall")
  subtitle:SetPoint("TOPLEFT", heading, "BOTTOMLEFT", 0, -2)

  local scroll = CreateFrame("ScrollFrame", nil, frame, "UIPanelScrollFrameTemplate")
  scroll:SetPoint("TOPLEFT", 10, -48)
  scroll:SetPoint("BOTTOMRIGHT", -30, 10)
  local content = CreateFrame("Frame", nil, scroll)
  content:SetSize(PAGE_WIDTH, 1)
  scroll:SetScrollChild(content)

  local page = setmetatable({ title = title, frame = frame, heading = heading, content = content, subtitle = subtitle,
    y = 0, refreshers = {} }, PageMT)
  frame:SetScript("OnShow", function() RefreshPage(page) end)
  frame.OnRefresh = function() if frame:IsVisible() then RefreshPage(page) end end
  return page
end

-------------------------------------------------------------------------------
-- Settings window: an own movable, resizable window with the pages in a list on
-- the left, so the game (bars, chat, nameplates) stays visible while settings change.
-- Blizzard's Settings > AddOns only gets an entry with a button that opens it.
-------------------------------------------------------------------------------
local pages = {}          -- main page first, then the module pages in creation order
LaifUI.pages = pages
local window, selected
local NAV_WIDTH = 180
local MIN_W, MIN_H = 820, 420

local function WindowDB()
  if type(LaifUIDB) ~= "table" then return {} end
  LaifUIDB.settingsWindow = type(LaifUIDB.settingsWindow) == "table" and LaifUIDB.settingsWindow or {}
  return LaifUIDB.settingsWindow
end

local function SavePosition()
  local db = WindowDB()
  local point, _, relPoint, x, y = window:GetPoint(1)
  db.point, db.relPoint, db.x, db.y = point, relPoint, x, y
  db.w, db.h = window:GetSize()
end

local function Select(page)
  if not window then return end
  selected = page
  for _, p in ipairs(pages) do
    if p ~= page then p.frame:Hide() end
    if p.navButton then p.navButton:SetSelected(p == page) end
  end
  page.frame:SetParent(window.content)
  page.frame:ClearAllPoints()
  page.frame:SetAllPoints(window.content)
  page.frame:Show()
  RefreshPage(page)
end

local NavMethods = {}
function NavMethods:SetSelected(on)
  self.selectedTex:SetShown(on)
  if self.sub then
    self.text:SetFontObject(on and "GameFontHighlightSmall" or "GameFontNormalSmall")
  else
    self.text:SetFontObject(on and "GameFontHighlight" or "GameFontNormal")
  end
end

local function BuildNav()
  -- "Laif UI" as a heading, all pages below it (the main page as "General").
  if not window.navHeading then
    window.navHeading = window.nav:CreateFontString(nil, "ARTWORK", "GameFontNormal")
    window.navHeading:SetPoint("TOPLEFT", window.nav, "TOPLEFT", 14, -12)
    window.navHeading:SetText(LaifUI.L and LaifUI.L["ADDON_NAME_COLORED"] or "Laif UI")
  end
  local y = 24
  for i, page in ipairs(pages) do
    local b = page.navButton
    if not b then
      b = CreateFrame("Button", nil, window.nav)
      b:SetSize(NAV_WIDTH - 12, 24)
      b.selectedTex = b:CreateTexture(nil, "BACKGROUND")
      b.selectedTex:SetAllPoints()
      b.selectedTex:SetColorTexture(0, 0.8, 1, 0.18)
      b.selectedTex:Hide()
      local hl = b:CreateTexture(nil, "HIGHLIGHT")
      hl:SetAllPoints()
      hl:SetColorTexture(1, 1, 1, 0.08)
      -- Category pages under "Laif UI", module pages one step further in.
      b.sub = (page.navIndent or 0) > 0
      b.text = b:CreateFontString(nil, "ARTWORK", b.sub and "GameFontNormalSmall" or "GameFontNormal")
      b.text:SetPoint("LEFT", b.sub and 32 or 18, 0)
      b.text:SetPoint("RIGHT", -4, 0)
      b.text:SetJustifyH("LEFT")
      b.text:SetText(page.navTitle or page.title)
      for k, fn in pairs(NavMethods) do b[k] = fn end
      b:SetScript("OnClick", function() Select(page) end)
      page.navButton = b
    end
    b:ClearAllPoints()
    b:SetHeight(b.sub and 20 or 24)
    b:SetPoint("TOPLEFT", window.nav, "TOPLEFT", 6, -6 - y)
    y = y + (b.sub and 21 or 26)
  end
end

local function CreateWindow()
  window = CreateFrame("Frame", "LaifUISettingsWindow", UIParent, "BackdropTemplate")
  window:SetFrameStrata("DIALOG")
  window:SetToplevel(true)
  window:SetClampedToScreen(true)
  window:SetMovable(true)
  window:SetResizable(true)
  window:SetResizeBounds(MIN_W, MIN_H)
  window:EnableMouse(true)
  window:SetBackdrop({
    bgFile = "Interface\\Buttons\\WHITE8X8", edgeFile = "Interface\\Buttons\\WHITE8X8", edgeSize = 1,
  })
  window:SetBackdropColor(0.06, 0.06, 0.07, 0.95)
  window:SetBackdropBorderColor(0, 0, 0, 1)

  local db = WindowDB()
  window:SetSize(db.w or 860, db.h or 620)
  if db.point then
    window:SetPoint(db.point, UIParent, db.relPoint or db.point, db.x or 0, db.y or 0)
  else
    window:SetPoint("CENTER")
  end

  -- Title bar: drag to move.
  local title = CreateFrame("Frame", nil, window)
  title:SetPoint("TOPLEFT")
  title:SetPoint("TOPRIGHT")
  title:SetHeight(28)
  title:EnableMouse(true)
  title:RegisterForDrag("LeftButton")
  title:SetScript("OnDragStart", function() window:StartMoving() end)
  title:SetScript("OnDragStop", function() window:StopMovingOrSizing() SavePosition() end)
  local titleBg = title:CreateTexture(nil, "BACKGROUND")
  titleBg:SetAllPoints()
  titleBg:SetColorTexture(0, 0, 0, 0.45)
  local titleText = title:CreateFontString(nil, "ARTWORK", "GameFontNormal")
  titleText:SetPoint("LEFT", 10, 0)
  titleText:SetText(LaifUI.L and LaifUI.L["ADDON_NAME_COLORED"] or "Laif UI")
  window.version = title:CreateFontString(nil, "ARTWORK", "GameFontDisableSmall")
  window.version:SetPoint("LEFT", titleText, "RIGHT", 6, 0)

  local close = CreateFrame("Button", nil, window, "UIPanelCloseButton")
  close:SetPoint("TOPRIGHT", 2, 2)

  -- Navigation (left) and page area (right).
  window.nav = CreateFrame("Frame", nil, window)
  window.nav:SetPoint("TOPLEFT", 0, -28)
  window.nav:SetPoint("BOTTOMLEFT", 0, 0)
  window.nav:SetWidth(NAV_WIDTH)
  local navBg = window.nav:CreateTexture(nil, "BACKGROUND")
  navBg:SetAllPoints()
  navBg:SetColorTexture(0, 0, 0, 0.3)

  window.content = CreateFrame("Frame", nil, window)
  window.content:SetPoint("TOPLEFT", window.nav, "TOPRIGHT", 0, 0)
  window.content:SetPoint("BOTTOMRIGHT", 0, 0)

  -- Resize grip (bottom right).
  local grip = CreateFrame("Button", nil, window)
  grip:SetSize(16, 16)
  grip:SetPoint("BOTTOMRIGHT", -2, 2)
  grip:SetNormalTexture("Interface\\ChatFrame\\UI-ChatIM-SizeGrabber-Up")
  grip:SetHighlightTexture("Interface\\ChatFrame\\UI-ChatIM-SizeGrabber-Highlight")
  grip:SetPushedTexture("Interface\\ChatFrame\\UI-ChatIM-SizeGrabber-Down")
  grip:SetScript("OnMouseDown", function() window:StartSizing("BOTTOMRIGHT") end)
  grip:SetScript("OnMouseUp", function() window:StopMovingOrSizing() SavePosition() end)

  -- Escape closes it.
  tinsert(UISpecialFrames, "LaifUISettingsWindow")
  window:Hide()
end

-- Navigation order: per group (category) its page first, then the module pages of
-- that group; pages without a group at the end.
function LaifUI.SortPages(groupOrder)
  local sorted, used = {}, {}
  for _, group in ipairs(groupOrder) do
    for _, indent in ipairs({ 0, 1 }) do
      for _, page in ipairs(pages) do
        if not used[page] and page.navGroup == group and (page.navIndent or 0) == indent then
          sorted[#sorted + 1] = page
          used[page] = true
        end
      end
    end
  end
  for _, page in ipairs(pages) do
    if not used[page] then sorted[#sorted + 1] = page end
  end
  for i, page in ipairs(sorted) do pages[i] = page end
  if window then BuildNav() end
end

-- Page creation: every page gets an entry in the window's list.
function LaifUI.CreatePage(title)
  local page = NewPage(title)
  pages[#pages + 1] = page
  if window then BuildNav() end
  return page
end

-- The main "Laif UI" page: first in the list.
function LaifUI.CreateMainPage(title)
  local page = NewPage(title)
  table.insert(pages, 1, page)
  return page
end

-- Kept for the core (nothing to register with Blizzard's settings any more).
function LaifUI.RegisterPendingPages() end

function LaifUI.OpenPage(page)
  if not window then CreateWindow() end
  BuildNav()
  if window.version and LaifUI.version then window.version:SetText("v" .. LaifUI.version) end
  window:Show()
  window:Raise()
  Select(page or selected or pages[1])
end

function LaifUI.ToggleSettings()
  if window and window:IsShown() then window:Hide() else LaifUI.OpenPage() end
end
