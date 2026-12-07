local addonName, ns = ...

-- Settings window and pages, built from own widgets only (no Blizzard templates):
-- switches, sliders, dropdowns, inputs, buttons, scroll bars and tooltips are drawn
-- here in the Laif UI look.
--
--   local page = LaifUI.CreatePage("Auto Consumables")
--   page:Header("Macros")
--   page:Check("Heal macro", "tooltip", getter, setter, { indent = 1, enabledIf = fn })
--   page:Slider("Width", "tooltip", 50, 400, 5, getter, setter, { format = "%d px" })
--   page:Dropdown("Texture", "tooltip", choices, getter, setter)   -- choices: { {value, text}, ... } or a function
--   page:Input("Spell ID", "tooltip", "Add", onSubmit)
--   local line = page:Text("")            -- e.g. a live preview, update it in page:OnRefresh
--   page:OnRefresh(function() line:SetText(...) end)
--   page:BeginCard() ... page:EndCard()   -- a framed block (one per module on the category pages)
--
-- Every control reads its getter when the page is shown and after any change on the
-- page, so dependent controls (enabledIf) gray out immediately.

LaifUI = LaifUI or {}
local LaifUI = LaifUI

local PAGE_WIDTH = 600
local INDENT     = 22
local CARD_PAD   = 12

-------------------------------------------------------------------------------
-- Look
-------------------------------------------------------------------------------
local ACCENT = { 0, 0.8, 1 }
local COLOR = {
  window   = { 0.065, 0.065, 0.075, 0.97 },
  titleBar = { 0, 0, 0, 0.35 },
  nav      = { 0, 0, 0, 0.28 },
  card     = { 1, 1, 1, 0.03 },
  cardEdge = { 1, 1, 1, 0.07 },
  control  = { 0.14, 0.14, 0.16, 1 },
  controlHover = { 0.18, 0.18, 0.21, 1 },
  edge     = { 0, 0, 0, 1 },
  track    = { 0.24, 0.24, 0.27, 1 },
  knobOff  = { 0.62, 0.62, 0.66, 1 },
}

local function Font(name, size, r, g, b)
  local font = CreateFont(name)
  font:SetFont(STANDARD_TEXT_FONT, size, "")
  font:SetTextColor(r, g, b)
  font:SetShadowOffset(1, -1)
  font:SetShadowColor(0, 0, 0, 0.85)
  return name
end

local F = {
  title     = Font("LaifUIFontTitle", 17, 1, 1, 1),
  header    = Font("LaifUIFontHeader", 13, ACCENT[1], ACCENT[2], ACCENT[3]),
  cardTitle = Font("LaifUIFontCardTitle", 13, 1, 1, 1),
  normal    = Font("LaifUIFontNormal", 12, 0.9, 0.9, 0.9),
  white     = Font("LaifUIFontWhite", 12, 1, 1, 1),
  small     = Font("LaifUIFontSmall", 11, 0.82, 0.82, 0.84),
  note      = Font("LaifUIFontNote", 11, 0.55, 0.55, 0.6),
  disabled  = Font("LaifUIFontDisabled", 12, 0.4, 0.4, 0.44),
  smallDisabled = Font("LaifUIFontSmallDisabled", 11, 0.4, 0.4, 0.44),
  nav       = Font("LaifUIFontNav", 13, 0.93, 0.93, 0.96),     -- category (group head)
  navSub    = Font("LaifUIFontNavSub", 12, 0.74, 0.74, 0.79),  -- page below a category
  desc      = Font("LaifUIFontDesc", 11, 0.62, 0.62, 0.67),    -- module description on its card
}
LaifUI.FONTS = F

-- Blizzard font names modules pass to page:Text() -> ours.
local FONT_MAP = {
  GameFontDisableSmall = F.note, GameFontDisable = F.note, GameFontHighlightSmall = F.small,
  GameFontHighlight = F.normal, GameFontNormal = F.normal,
}

local function Color(t, c) t:SetColorTexture(c[1], c[2], c[3], c[4] or 1) end

local function Fill(frame, c, layer, sub)
  local t = frame:CreateTexture(nil, layer or "BACKGROUND", nil, sub)
  t:SetAllPoints()
  Color(t, c)
  return t
end

-- 1 px outline of four textures (no Backdrop).
local function Outline(frame, c, layer)
  local edges = {}
  for i, p in ipairs({ { "TOPLEFT", "TOPRIGHT" }, { "BOTTOMLEFT", "BOTTOMRIGHT" }, { "TOPLEFT", "BOTTOMLEFT" }, { "TOPRIGHT", "BOTTOMRIGHT" } }) do
    local t = frame:CreateTexture(nil, layer or "BORDER")
    t:SetPoint(p[1])
    t:SetPoint(p[2])
    if i <= 2 then t:SetHeight(1) else t:SetWidth(1) end
    Color(t, c)
    edges[i] = t
  end
  function edges:SetColor(r, g, b, a) for _, t in ipairs(self) do t:SetColorTexture(r, g, b, a or 1) end end
  return edges
end

-- A chevron of two short rotated lines ("v" pointing down, or ">" with right = true).
local function Chevron(frame, x, size, right)
  local lines = {}
  for i, sign in ipairs({ 1, -1 }) do
    local t = frame:CreateTexture(nil, "OVERLAY")
    t:SetColorTexture(0.8, 0.8, 0.82, 1)
    t:SetSize(size, 1.5)
    if right then
      t:SetPoint("CENTER", frame, "RIGHT", x, sign * size * 0.25)
      t:SetRotation(math.rad(-45 * sign))
    else
      t:SetPoint("CENTER", frame, "RIGHT", x + (i == 1 and -size * 0.32 or size * 0.32), 0)
      t:SetRotation(math.rad(-45 * sign))
    end
    lines[i] = t
  end
  return lines
end

-------------------------------------------------------------------------------
-- Tooltip
-------------------------------------------------------------------------------
local tip
local TIP_WIDTH = 300

function LaifUI.ShowTip(owner, title, text)
  if not text or text == "" then return end
  if not tip then
    tip = CreateFrame("Frame", "LaifUISettingsTip", UIParent)
    tip:SetFrameStrata("TOOLTIP")
    tip:SetClampedToScreen(true)
    Fill(tip, { 0.035, 0.035, 0.04, 0.97 })
    Outline(tip, { ACCENT[1], ACCENT[2], ACCENT[3], 0.45 })
    tip.title = tip:CreateFontString(nil, "OVERLAY", F.white)
    tip.title:SetPoint("TOPLEFT", 10, -9)
    tip.title:SetJustifyH("LEFT")
    tip.text = tip:CreateFontString(nil, "OVERLAY", F.small)
    tip.text:SetPoint("TOPLEFT", tip.title, "BOTTOMLEFT", 0, -5)
    tip.text:SetJustifyH("LEFT")
    tip.text:SetSpacing(2)
  end
  tip.title:SetText(title or "")
  tip.text:SetText(text)
  local w = math.min(TIP_WIDTH, math.max(tip.title:GetUnboundedStringWidth(), tip.text:GetUnboundedStringWidth()) + 2)
  tip.title:SetWidth(w)
  tip.text:SetWidth(w)
  tip:SetSize(w + 20, tip.title:GetStringHeight() + tip.text:GetStringHeight() + 23)
  tip:ClearAllPoints()
  tip:SetPoint("TOPLEFT", owner, "TOPRIGHT", 10, 0)
  tip:Show()
end

function LaifUI.HideTip()
  if tip then tip:Hide() end
end

local function TipOnEnter(self) LaifUI.ShowTip(self, self.tipTitle, self.tipText) end

-------------------------------------------------------------------------------
-- Button (also used by modules: LaifUI.CreateButton)
-------------------------------------------------------------------------------
local function ButtonEnter(self)
  if self:IsEnabled() then
    Color(self.bg, COLOR.controlHover)
    self.edges:SetColor(ACCENT[1], ACCENT[2], ACCENT[3], 0.8)
  end
  if self.tipText then LaifUI.ShowTip(self, self.tipTitle or self:GetText(), self.tipText) end
end

local function ButtonLeave(self)
  Color(self.bg, COLOR.control)
  self.edges:SetColor(0, 0, 0, 1)
  LaifUI.HideTip()
end

-- tooltip: optional text shown on mouse-over.
function LaifUI.CreateButton(parent, text, width, height, tooltip)
  local b = CreateFrame("Button", nil, parent)
  b:SetSize(width or 120, height or 22)
  b.bg = Fill(b, COLOR.control)
  b.edges = Outline(b, COLOR.edge)
  local label = b:CreateFontString(nil, "OVERLAY")
  label:SetPoint("LEFT", 8, 0)
  label:SetPoint("RIGHT", -8, 0)
  label:SetWordWrap(false)
  b:SetFontString(label)
  b:SetNormalFontObject(F.normal)
  b:SetHighlightFontObject(F.white)
  b:SetDisabledFontObject(F.disabled)
  b:SetPushedTextOffset(0, -1)
  b:SetText(text or "")
  if not width then b:SetWidth(label:GetUnboundedStringWidth() + 26) end
  b.tipText = tooltip
  b:SetScript("OnEnter", ButtonEnter)
  b:SetScript("OnLeave", ButtonLeave)
  b:SetScript("OnDisable", ButtonLeave)
  return b
end

-------------------------------------------------------------------------------
-- Scroll frame with an own thin scroll bar
-------------------------------------------------------------------------------
-- child: optional scroll child (e.g. a multi-line EditBox); default an empty frame.
local function CreateScroll(parent, step, child)
  local scroll = CreateFrame("ScrollFrame", nil, parent)
  local content = child or CreateFrame("Frame", nil, scroll)
  if child then child:SetParent(scroll) else content:SetSize(1, 1) end
  scroll:SetScrollChild(content)

  local bar = CreateFrame("Slider", nil, parent)
  bar:SetOrientation("VERTICAL")
  bar:SetWidth(6)
  bar:SetPoint("TOPLEFT", scroll, "TOPRIGHT", 4, 0)
  bar:SetPoint("BOTTOMLEFT", scroll, "BOTTOMRIGHT", 4, 0)
  Fill(bar, { 1, 1, 1, 0.04 })
  local thumb = bar:CreateTexture(nil, "OVERLAY")
  thumb:SetColorTexture(ACCENT[1], ACCENT[2], ACCENT[3], 0.55)
  thumb:SetSize(6, 40)
  bar:SetThumbTexture(thumb)
  bar:SetMinMaxValues(0, 0)
  bar:SetValue(0)
  bar:Hide()
  bar:SetScript("OnValueChanged", function(_, v) scroll:SetVerticalScroll(v) end)

  local function UpdateBar()
    local range = scroll:GetVerticalScrollRange()
    if not range or range <= 0 then
      bar:Hide()
      scroll:SetVerticalScroll(0)
      return
    end
    local height = scroll:GetHeight()
    thumb:SetHeight(math.max(24, height * height / (height + range)))
    bar:SetMinMaxValues(0, range)
    bar:SetValue(math.min(scroll:GetVerticalScroll(), range))
    bar:Show()
  end
  scroll:SetScript("OnScrollRangeChanged", UpdateBar)
  scroll:SetScript("OnSizeChanged", UpdateBar)
  scroll:SetScript("OnVerticalScroll", function(_, offset) if bar:IsShown() then bar:SetValue(offset) end end)
  scroll:EnableMouseWheel(true)
  scroll:SetScript("OnMouseWheel", function(_, delta)
    local range = scroll:GetVerticalScrollRange() or 0
    local v = math.max(0, math.min(range, scroll:GetVerticalScroll() - delta * (step or 40)))
    scroll:SetVerticalScroll(v)
    bar:SetValue(v)
  end)
  scroll.bar, scroll.content, scroll.UpdateBar = bar, content, UpdateBar
  return scroll, content
end
LaifUI.CreateScroll = CreateScroll

-------------------------------------------------------------------------------
-- Dropdown list (one shared popup)
-------------------------------------------------------------------------------
local MENU_ROWS, MENU_ROW_H = 12, 20
local menu, menuCatcher

local function CloseMenu()
  if menu then menu:Hide() end
  if menuCatcher then menuCatcher:Hide() end
end
LaifUI.CloseDropdown = CloseMenu

local function MenuRowClick(row)
  local m = row:GetParent()
  local choice = m.list[row.index]
  CloseMenu()
  if choice then m.onPick(choice) end
end

local function DrawMenu()
  local list, offset = menu.list, menu.offset
  for i, row in ipairs(menu.rows) do
    local choice = list[i + offset]
    row.index = i + offset
    if choice then
      row.text:SetText(choice.text)
      row.mark:SetShown(choice.value == menu.current)
      row:Show()
    else
      row:Hide()
    end
  end
end

local function OpenMenu(owner, list, current, onPick)
  if not menu then
    menuCatcher = CreateFrame("Button", nil, UIParent)
    menuCatcher:SetAllPoints(UIParent)
    menuCatcher:SetFrameStrata("FULLSCREEN_DIALOG")
    menuCatcher:RegisterForClicks("AnyUp")
    menuCatcher:SetScript("OnClick", CloseMenu)
    menu = CreateFrame("Frame", nil, UIParent)
    menu:SetFrameStrata("FULLSCREEN_DIALOG")
    menu:SetFrameLevel(menuCatcher:GetFrameLevel() + 10)
    menu:SetClampedToScreen(true)
    menu:EnableMouse(true)
    Fill(menu, { 0.09, 0.09, 0.1, 0.98 })
    Outline(menu, { ACCENT[1], ACCENT[2], ACCENT[3], 0.5 })
    menu.rows = {}
    for i = 1, MENU_ROWS do
      local row = CreateFrame("Button", nil, menu)
      row:SetHeight(MENU_ROW_H)
      row:SetPoint("TOPLEFT", 1, -1 - (i - 1) * MENU_ROW_H)
      row:SetPoint("TOPRIGHT", -1, -1 - (i - 1) * MENU_ROW_H)
      local hl = row:CreateTexture(nil, "HIGHLIGHT")
      hl:SetAllPoints()
      hl:SetColorTexture(ACCENT[1], ACCENT[2], ACCENT[3], 0.18)
      row.mark = row:CreateTexture(nil, "ARTWORK")
      row.mark:SetColorTexture(ACCENT[1], ACCENT[2], ACCENT[3], 1)
      row.mark:SetPoint("LEFT", 6, 0)
      row.mark:SetSize(5, 5)
      row.text = row:CreateFontString(nil, "OVERLAY", F.normal)
      row.text:SetPoint("LEFT", 18, 0)
      row.text:SetPoint("RIGHT", -8, 0)
      row.text:SetJustifyH("LEFT")
      row.text:SetWordWrap(false)
      row:SetScript("OnClick", MenuRowClick)
      menu.rows[i] = row
    end
    menu:EnableMouseWheel(true)
    menu:SetScript("OnMouseWheel", function(self, delta)
      local maxOffset = math.max(0, #self.list - MENU_ROWS)
      self.offset = math.max(0, math.min(maxOffset, self.offset - delta * 3))
      DrawMenu()
    end)
  end
  menu.list, menu.current, menu.onPick, menu.offset = list, current, onPick, 0
  for i, choice in ipairs(list) do
    if choice.value == current then menu.offset = math.max(0, math.min(#list - MENU_ROWS, i - 4)) end
  end
  menu:SetSize(owner:GetWidth(), math.min(#list, MENU_ROWS) * MENU_ROW_H + 2)
  menu:ClearAllPoints()
  menu:SetPoint("TOPLEFT", owner, "BOTTOMLEFT", 0, -2)
  DrawMenu()
  menuCatcher:Show()
  menu:Show()
end

-------------------------------------------------------------------------------
-- Pages
-------------------------------------------------------------------------------
local PageMethods = {}
local PageMT = { __index = PageMethods }

local function Inner(page, indent)
  return PAGE_WIDTH - 40 - (indent or 0) * INDENT - (page.cardPad or 0) * 2
end

local function Place(page, region, height, indent, x)
  region:SetPoint("TOPLEFT", page.content, "TOPLEFT",
    4 + (page.cardPad or 0) + (indent or 0) * INDENT + (x or 0), -page.y)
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

local function IsOn(opts)
  return not opts.enabledIf or opts.enabledIf()
end

function PageMethods:Space(height)
  self.y = self.y + (height or 10)
end

-- A framed block; everything until EndCard() sits inside it.
function PageMethods:BeginCard()
  self.cardTop = self.y
  self.cardPad = CARD_PAD
  self:Space(8)
end

function PageMethods:EndCard()
  if not self.cardTop then return end
  self:Space(8)
  local top, height = self.cardTop, self.y - self.cardTop
  local bg = self.content:CreateTexture(nil, "BACKGROUND")
  Color(bg, COLOR.card)
  bg:SetPoint("TOPLEFT", self.content, "TOPLEFT", 4, -top)
  bg:SetSize(PAGE_WIDTH - 32, height)
  local accent = self.content:CreateTexture(nil, "BORDER")
  accent:SetColorTexture(ACCENT[1], ACCENT[2], ACCENT[3], 0.6)
  accent:SetPoint("TOPLEFT", bg, "TOPLEFT")
  accent:SetPoint("BOTTOMLEFT", bg, "BOTTOMLEFT")
  accent:SetWidth(2)
  local edge = self.content:CreateTexture(nil, "BORDER")
  Color(edge, COLOR.cardEdge)
  edge:SetPoint("BOTTOMLEFT", bg, "BOTTOMLEFT", 2, 0)
  edge:SetPoint("BOTTOMRIGHT", bg, "BOTTOMRIGHT")
  edge:SetHeight(1)
  self.cardTop, self.cardPad = nil, nil
  self:Space(10)
end

function PageMethods:Header(text)
  self:Space(self.y > 0 and 14 or 0)
  local fs = self.content:CreateFontString(nil, "ARTWORK", F.header)
  fs:SetText(text)
  Place(self, fs, 20)
  local line = self.content:CreateTexture(nil, "ARTWORK")
  line:SetColorTexture(ACCENT[1], ACCENT[2], ACCENT[3], 0.25)
  line:SetSize(Inner(self) + 20, 1)
  Place(self, line, 8)
  return fs
end

-- opts: indent, height (number or "auto"), font, maxLines (longer text ends in "...").
function PageMethods:Text(text, opts)
  opts = opts or {}
  local fs = self.content:CreateFontString(nil, "ARTWORK", FONT_MAP[opts.font] or opts.font or F.small)
  fs:SetWidth(Inner(self, opts.indent) - 10)
  fs:SetJustifyH("LEFT")
  fs:SetSpacing(2)
  if opts.maxLines then fs:SetMaxLines(opts.maxLines) end
  fs:SetText(text or "")
  -- height "auto": as tall as the text (measured), plus a little air.
  local height = opts.height == "auto" and math.max(14, math.ceil(fs:GetStringHeight()) + 6) or opts.height or 16
  Place(self, fs, height, opts.indent)
  return fs
end

-- Switch: track with a knob, label right of it. The whole row is clickable.
-- opts: indent (levels), enabledIf (function), icon (texture for a spell/item row),
--       small (sub-option style), title (module name style), tipTitle
local function SetSwitch(row, on)
  row.checked = on
  row.knob:ClearAllPoints()
  if on then
    Color(row.track, { ACCENT[1], ACCENT[2], ACCENT[3], 1 })
    row.knob:SetPoint("RIGHT", row.track, "RIGHT", -2, 0)
    row.knob:SetColorTexture(1, 1, 1, 1)
  else
    Color(row.track, COLOR.track)
    row.knob:SetPoint("LEFT", row.track, "LEFT", 2, 0)
    Color(row.knob, COLOR.knobOff)
  end
end

local SwitchMethods = {}
function SwitchMethods:SetChecked(on) SetSwitch(self, on and true or false) end
function SwitchMethods:GetChecked() return self.checked end

function PageMethods:Check(label, tooltip, get, set, opts)
  opts = opts or {}
  local small = opts.small
  local height = opts.title and 26 or (small and 20 or 24)
  local row = CreateFrame("Button", nil, self.content)
  row:SetSize(Inner(self, opts.indent), height)
  Place(self, row, height + 2, opts.indent)
  for k, fn in pairs(SwitchMethods) do row[k] = fn end

  local w, h = small and 24 or 28, small and 12 or 14
  row.track = row:CreateTexture(nil, "ARTWORK")
  row.track:SetSize(w, h)
  row.track:SetPoint("LEFT", 0, 0)
  row.knob = row:CreateTexture(nil, "OVERLAY")
  row.knob:SetSize(h - 4, h - 4)

  local anchor, gap = row.track, 8
  if opts.icon then
    local icon = row:CreateTexture(nil, "ARTWORK")
    icon:SetSize(18, 18)
    icon:SetPoint("LEFT", row.track, "RIGHT", 8, 0)
    icon:SetTexture(opts.icon)
    icon:SetTexCoord(0.08, 0.92, 0.08, 0.92)
    anchor, gap = icon, 6
  end
  local font = opts.title and F.cardTitle or (small and F.small or F.normal)
  local fontOff = small and F.smallDisabled or F.disabled
  row.label = row:CreateFontString(nil, "OVERLAY", font)
  row.label:SetPoint("LEFT", anchor, "RIGHT", gap, 0)
  row.label:SetPoint("RIGHT", row, "RIGHT", opts.title and -150 or 0, 0)
  row.label:SetJustifyH("LEFT")
  row.label:SetWordWrap(false)
  row.label:SetText(label)
  local hl = row:CreateTexture(nil, "HIGHLIGHT")
  hl:SetPoint("TOPLEFT", -4, 0)
  hl:SetPoint("BOTTOMRIGHT", 4, 0)
  hl:SetColorTexture(1, 1, 1, 0.035)
  row.tipTitle, row.tipText = opts.tipTitle or label, tooltip

  local page = self
  row:SetScript("OnClick", function(btn)
    SetSwitch(btn, not btn.checked)
    set(btn.checked)
    Changed(page)
  end)
  row:SetScript("OnEnter", TipOnEnter)
  row:SetScript("OnLeave", LaifUI.HideTip)

  self.refreshers[#self.refreshers + 1] = function()
    SetSwitch(row, get() and true or false)
    local on = IsOn(opts)
    row:SetEnabled(on)
    row.track:SetAlpha(on and 1 or 0.35)
    row.knob:SetAlpha(on and 1 or 0.35)
    row.label:SetFontObject(on and font or fontOff)
  end
  return row
end

-- Small square button with "-" / "+" (slider steppers).
local function Stepper(parent, plus)
  local b = CreateFrame("Button", nil, parent)
  b:SetSize(16, 16)
  b.bg = Fill(b, COLOR.control)
  local h = b:CreateTexture(nil, "OVERLAY")
  h:SetColorTexture(0.85, 0.85, 0.88, 1)
  h:SetSize(7, 1.5)
  h:SetPoint("CENTER")
  if plus then
    local v = b:CreateTexture(nil, "OVERLAY")
    v:SetColorTexture(0.85, 0.85, 0.88, 1)
    v:SetSize(1.5, 7)
    v:SetPoint("CENTER")
  end
  local hl = b:CreateTexture(nil, "HIGHLIGHT")
  hl:SetAllPoints()
  hl:SetColorTexture(ACCENT[1], ACCENT[2], ACCENT[3], 0.25)
  return b
end

-- Label on the left, slider with value text on the right.
-- opts: indent, enabledIf, format (string.format pattern or function)
function PageMethods:Slider(label, tooltip, minValue, maxValue, step, get, set, opts)
  opts = opts or {}
  local row = CreateFrame("Frame", nil, self.content)
  row:SetSize(Inner(self, opts.indent), 26)
  Place(self, row, 28, opts.indent)

  local text = row:CreateFontString(nil, "ARTWORK", F.normal)
  text:SetPoint("LEFT", 0, 0)
  text:SetPoint("RIGHT", row, "LEFT", 200, 0)
  text:SetJustifyH("LEFT")
  text:SetWordWrap(false)
  text:SetText(label)

  local minus = Stepper(row, false)
  minus:SetPoint("LEFT", row, "LEFT", 206, 0)
  local slider = CreateFrame("Slider", nil, row)
  slider:SetOrientation("HORIZONTAL")
  slider:SetSize(200, 16)
  slider:SetPoint("LEFT", minus, "RIGHT", 8, 0)
  slider:SetHitRectInsets(-4, -4, -4, -4)
  slider:SetMinMaxValues(minValue, maxValue)
  slider:SetValueStep(step)
  slider:SetObeyStepOnDrag(true)
  local plus = Stepper(row, true)
  plus:SetPoint("LEFT", slider, "RIGHT", 8, 0)

  local track = slider:CreateTexture(nil, "BACKGROUND")
  track:SetHeight(4)
  track:SetPoint("LEFT")
  track:SetPoint("RIGHT")
  Color(track, COLOR.track)
  local thumb = slider:CreateTexture(nil, "OVERLAY")
  thumb:SetSize(8, 16)
  thumb:SetColorTexture(1, 1, 1, 1)
  slider:SetThumbTexture(thumb)
  local fill = slider:CreateTexture(nil, "ARTWORK")
  fill:SetHeight(4)
  fill:SetColorTexture(ACCENT[1], ACCENT[2], ACCENT[3], 1)
  fill:SetPoint("LEFT", track, "LEFT")
  fill:SetPoint("RIGHT", thumb, "CENTER")

  local value = row:CreateFontString(nil, "ARTWORK", F.white)
  value:SetPoint("LEFT", plus, "RIGHT", 10, 0)
  local fmt = opts.format or "%d"
  local function Format(v)
    if type(fmt) == "function" then return fmt(v) end
    return string.format(fmt, v)
  end
  local function Snap(v)
    v = math.floor((v - minValue) / step + 0.5) * step + minValue
    return math.max(minValue, math.min(maxValue, tonumber(string.format("%.4f", v))))
  end

  local page, updating = self, false
  slider:SetScript("OnValueChanged", function(_, v)
    v = Snap(v)
    value:SetText(Format(v))
    if updating or v == get() then return end
    set(v)
    Changed(page)
  end)
  minus:SetScript("OnClick", function() slider:SetValue(Snap((get() or minValue) - step)) end)
  plus:SetScript("OnClick", function() slider:SetValue(Snap((get() or minValue) + step)) end)

  row:EnableMouse(true)
  row.tipTitle, row.tipText = label, tooltip
  row:SetScript("OnEnter", TipOnEnter)
  row:SetScript("OnLeave", LaifUI.HideTip)

  self.refreshers[#self.refreshers + 1] = function()
    local v = get() or minValue
    updating = true
    slider:SetValue(v)
    updating = false
    value:SetText(Format(v))
    local on = IsOn(opts)
    if on then slider:Enable() else slider:Disable() end
    minus:SetEnabled(on)
    plus:SetEnabled(on)
    for _, part in ipairs({ slider, minus, plus }) do part:SetAlpha(on and 1 or 0.35) end
    text:SetFontObject(on and F.normal or F.disabled)
    value:SetFontObject(on and F.white or F.disabled)
  end
  return slider
end

-- choices: array of { value = ..., text = ... } or a function returning one.
function PageMethods:Dropdown(label, tooltip, choices, get, set, opts)
  opts = opts or {}
  local row = CreateFrame("Frame", nil, self.content)
  row:SetSize(Inner(self, opts.indent), 26)
  Place(self, row, 30, opts.indent)

  local text = row:CreateFontString(nil, "ARTWORK", F.normal)
  text:SetPoint("LEFT", 0, 0)
  text:SetPoint("RIGHT", row, "LEFT", 200, 0)
  text:SetJustifyH("LEFT")
  text:SetWordWrap(false)
  text:SetText(label)

  local button = CreateFrame("Button", nil, row)
  button:SetSize(256, 22)
  button:SetPoint("LEFT", row, "LEFT", 206, 0)
  button.bg = Fill(button, COLOR.control)
  button.edges = Outline(button, COLOR.edge)
  button.value = button:CreateFontString(nil, "OVERLAY", F.normal)
  button.value:SetPoint("LEFT", 8, 0)
  button.value:SetPoint("RIGHT", -24, 0)
  button.value:SetJustifyH("LEFT")
  button.value:SetWordWrap(false)
  Chevron(button, -12, 6)

  local page = self
  local function List()
    return type(choices) == "function" and choices() or choices
  end
  local function Current()
    local v = get()
    for _, choice in ipairs(List()) do
      if choice.value == v then return choice.text end
    end
    return tostring(v or "")
  end
  button:SetScript("OnClick", function(self)
    if menu and menu:IsShown() then CloseMenu() return end
    OpenMenu(self, List(), get(), function(choice)
      set(choice.value)
      Changed(page)
    end)
  end)
  button:SetScript("OnEnter", function(self)
    if self:IsEnabled() then self.edges:SetColor(ACCENT[1], ACCENT[2], ACCENT[3], 0.8) end
    LaifUI.ShowTip(row, label, tooltip)
  end)
  button:SetScript("OnLeave", function(self)
    self.edges:SetColor(0, 0, 0, 1)
    LaifUI.HideTip()
  end)

  row:EnableMouse(true)
  row.tipTitle, row.tipText = label, tooltip
  row:SetScript("OnEnter", TipOnEnter)
  row:SetScript("OnLeave", LaifUI.HideTip)

  self.refreshers[#self.refreshers + 1] = function()
    button.value:SetText(Current())
    local on = IsOn(opts)
    button:SetEnabled(on)
    button:SetAlpha(on and 1 or 0.4)
    text:SetFontObject(on and F.normal or F.disabled)
  end
  return button
end

-- Text input with a button; onSubmit(text) returns true to clear the input.
function PageMethods:Input(label, tooltip, buttonText, onSubmit, opts)
  opts = opts or {}
  local row = CreateFrame("Frame", nil, self.content)
  row:SetSize(Inner(self, opts.indent), 26)
  Place(self, row, 30, opts.indent)

  local text = row:CreateFontString(nil, "ARTWORK", F.normal)
  text:SetPoint("LEFT", 0, 0)
  text:SetPoint("RIGHT", row, "LEFT", 200, 0)
  text:SetJustifyH("LEFT")
  text:SetText(label)

  local box = CreateFrame("EditBox", nil, row)
  box:SetSize(180, 22)
  box:SetPoint("LEFT", row, "LEFT", 206, 0)
  box:SetAutoFocus(false)
  box:SetFontObject(F.white)
  box:SetTextInsets(7, 7, 0, 0)
  Fill(box, { 0.03, 0.03, 0.035, 1 })
  local edges = Outline(box, { 0.25, 0.25, 0.28, 1 })
  box:SetScript("OnEditFocusGained", function() edges:SetColor(ACCENT[1], ACCENT[2], ACCENT[3], 0.9) end)
  box:SetScript("OnEditFocusLost", function() edges:SetColor(0.25, 0.25, 0.28, 1) end)

  local button = LaifUI.CreateButton(row, buttonText, 90, 22)
  button:SetPoint("LEFT", box, "RIGHT", 8, 0)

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
  box:SetScript("OnEnter", function(self) LaifUI.ShowTip(self, label, tooltip) end)
  box:SetScript("OnLeave", LaifUI.HideTip)

  self.refreshers[#self.refreshers + 1] = function()
    local on = IsOn(opts)
    box:SetEnabled(on)
    box:SetAlpha(on and 1 or 0.4)
    button:SetEnabled(on)
    text:SetFontObject(on and F.normal or F.disabled)
  end
  return box
end

-- A fixed-height frame at the current position for custom content (e.g. buttons).
function PageMethods:Frame(height, opts)
  opts = opts or {}
  local f = CreateFrame("Frame", nil, self.content)
  f:SetSize(Inner(self, opts.indent), height)
  Place(self, f, height, opts.indent)
  return f
end

-- A row of buttons: { { text = ..., tooltip = ..., width = ..., onClick = fn }, ... }.
-- Returns the buttons in the same order.
function PageMethods:Buttons(list, opts)
  local row = self:Frame(28, opts)
  local buttons, prev = {}, nil
  for i, def in ipairs(list) do
    local b = LaifUI.CreateButton(row, def.text, def.width, 22, def.tooltip)
    if prev then b:SetPoint("LEFT", prev, "RIGHT", 8, 0) else b:SetPoint("LEFT", 0, 0) end
    b:SetScript("OnClick", def.onClick)
    buttons[i], prev = b, b
  end
  return unpack(buttons)
end

-- A free area at the current position (e.g. a list that grows); the module sets
-- page.extraHeight to its height. Must be the last element of the page.
function PageMethods:Area()
  local area = CreateFrame("Frame", nil, self.content)
  area:SetSize(Inner(self), 1)
  Place(self, area, 0)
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
  frame:Hide()

  local heading = frame:CreateFontString(nil, "ARTWORK", F.title)
  heading:SetPoint("TOPLEFT", 22, -18)
  heading:SetText(title)

  local subtitle = frame:CreateFontString(nil, "ARTWORK", F.note)
  subtitle:SetPoint("LEFT", heading, "RIGHT", 8, -1)

  local line = frame:CreateTexture(nil, "ARTWORK")
  line:SetColorTexture(1, 1, 1, 0.06)
  line:SetPoint("TOPLEFT", 18, -46)
  line:SetPoint("TOPRIGHT", -18, -46)
  line:SetHeight(1)

  local scroll, content = CreateScroll(frame, 48)
  scroll:SetPoint("TOPLEFT", 14, -56)
  scroll:SetPoint("BOTTOMRIGHT", -20, 10)
  content:SetSize(PAGE_WIDTH, 1)

  local page = setmetatable({ title = title, frame = frame, heading = heading, content = content, subtitle = subtitle,
    scroll = scroll, y = 0, refreshers = {} }, PageMT)
  frame:SetScript("OnShow", function() RefreshPage(page) end)
  return page
end

-------------------------------------------------------------------------------
-- Settings window: movable, resizable, the pages in a list on the left, so the game
-- (bars, chat, nameplates) stays visible while settings change.
-------------------------------------------------------------------------------
local pages = {}          -- main page first, then the module pages in creation order
LaifUI.pages = pages
local window, selected
local NAV_WIDTH = 196
local TITLE_HEIGHT = 34
local MIN_W, MIN_H = 840, 440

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
  CloseMenu()
  selected = page
  for _, p in ipairs(pages) do
    if p ~= page then p.frame:Hide() end
    if p.navButton then p.navButton:SetSelected(p == page) end
  end
  page.frame:SetParent(window.content)
  page.frame:ClearAllPoints()
  page.frame:SetAllPoints(window.content)
  -- Showing it refreshes it (OnShow); an already shown page is refreshed here.
  if page.frame:IsShown() then RefreshPage(page) else page.frame:Show() end
end

-- Navigation: each category is a group head (larger, bright, a line above it); the
-- pages that belong to it are listed below it, indented along a thin guide line.
local NavMethods = {}
function NavMethods:SetSelected(on)
  self.bar:SetShown(on)
  self.selectedTex:SetShown(on)
  local font = self.sub and F.navSub or F.nav
  self.text:SetFontObject(font)
  -- Same font object either way: set the color explicitly, or white would stay.
  if on then self.text:SetTextColor(1, 1, 1) else self.text:SetTextColor(_G[font]:GetTextColor()) end
end

local NAV_HEAD_H, NAV_SUB_H, NAV_GROUP_GAP = 28, 22, 9

local function BuildNav()
  local y = 4
  for i, page in ipairs(pages) do
    local b = page.navButton
    if not b then
      b = CreateFrame("Button", nil, window.navContent)
      b.sub = (page.navIndent or 0) > 0
      b.selectedTex = b:CreateTexture(nil, "BACKGROUND")
      b.selectedTex:SetAllPoints()
      b.selectedTex:SetColorTexture(ACCENT[1], ACCENT[2], ACCENT[3], 0.16)
      b.selectedTex:Hide()
      if b.sub then
        b.guide = b:CreateTexture(nil, "BORDER")
        b.guide:SetColorTexture(1, 1, 1, 0.09)
        b.guide:SetPoint("TOPLEFT", 16, 0)
        b.guide:SetPoint("BOTTOMLEFT", 16, 0)
        b.guide:SetWidth(1)
      else
        b.sep = b:CreateTexture(nil, "BORDER")
        b.sep:SetColorTexture(1, 1, 1, 0.07)
        b.sep:SetPoint("BOTTOMLEFT", b, "TOPLEFT", 8, NAV_GROUP_GAP / 2)
        b.sep:SetPoint("BOTTOMRIGHT", b, "TOPRIGHT", -4, NAV_GROUP_GAP / 2)
        b.sep:SetHeight(1)
      end
      b.bar = b:CreateTexture(nil, "ARTWORK")
      b.bar:SetColorTexture(ACCENT[1], ACCENT[2], ACCENT[3], 1)
      b.bar:SetPoint("TOPLEFT")
      b.bar:SetPoint("BOTTOMLEFT")
      b.bar:SetWidth(2)
      b.bar:Hide()
      local hl = b:CreateTexture(nil, "HIGHLIGHT")
      hl:SetAllPoints()
      hl:SetColorTexture(1, 1, 1, 0.05)
      b.text = b:CreateFontString(nil, "ARTWORK", b.sub and F.navSub or F.nav)
      b.text:SetPoint("LEFT", b.sub and 26 or 12, 0)
      b.text:SetPoint("RIGHT", -6, 0)
      b.text:SetJustifyH("LEFT")
      b.text:SetWordWrap(false)
      b.text:SetText(page.navTitle or page.title)
      for k, fn in pairs(NavMethods) do b[k] = fn end
      b:SetScript("OnClick", function() Select(page) end)
      page.navButton = b
    end
    if b.sep then b.sep:SetShown(i > 1) end
    if not b.sub and i > 1 then y = y + NAV_GROUP_GAP end  -- air and a line above each category
    b:ClearAllPoints()
    b:SetSize(NAV_WIDTH - 12, b.sub and NAV_SUB_H or NAV_HEAD_H)
    b:SetPoint("TOPLEFT", window.navContent, "TOPLEFT", 0, -y)
    y = y + (b.sub and NAV_SUB_H or NAV_HEAD_H)
  end
  window.navContent:SetSize(NAV_WIDTH - 12, y + 6)
end

-- An "X" of two rotated lines.
local function CloseButton(parent)
  local b = CreateFrame("Button", nil, parent)
  b:SetSize(TITLE_HEIGHT, TITLE_HEIGHT)
  local lines = {}
  for i, angle in ipairs({ 45, -45 }) do
    local t = b:CreateTexture(nil, "ARTWORK")
    t:SetColorTexture(0.75, 0.75, 0.78, 1)
    t:SetSize(13, 1.5)
    t:SetPoint("CENTER")
    t:SetRotation(math.rad(angle))
    lines[i] = t
  end
  b:SetScript("OnEnter", function() for _, t in ipairs(lines) do t:SetColorTexture(1, 0.35, 0.35, 1) end end)
  b:SetScript("OnLeave", function() for _, t in ipairs(lines) do t:SetColorTexture(0.75, 0.75, 0.78, 1) end end)
  return b
end

local function CreateWindow()
  window = CreateFrame("Frame", "LaifUISettingsWindow", UIParent)
  window:SetFrameStrata("DIALOG")
  window:SetToplevel(true)
  window:SetClampedToScreen(true)
  window:SetMovable(true)
  window:SetResizable(true)
  window:SetResizeBounds(MIN_W, MIN_H)
  window:EnableMouse(true)
  Fill(window, COLOR.window)
  Outline(window, COLOR.edge)

  local db = WindowDB()
  window:SetSize(math.max(db.w or 860, MIN_W), math.max(db.h or 620, MIN_H))
  if db.point then
    window:SetPoint(db.point, UIParent, db.relPoint or db.point, db.x or 0, db.y or 0)
  else
    window:SetPoint("CENTER", -250, -33)
  end

  -- Title bar: drag to move.
  local title = CreateFrame("Frame", nil, window)
  title:SetPoint("TOPLEFT", 1, -1)
  title:SetPoint("TOPRIGHT", -1, -1)
  title:SetHeight(TITLE_HEIGHT)
  title:EnableMouse(true)
  title:RegisterForDrag("LeftButton")
  title:SetScript("OnDragStart", function() window:StartMoving() end)
  title:SetScript("OnDragStop", function() window:StopMovingOrSizing() SavePosition() end)
  Fill(title, COLOR.titleBar)
  local accent = title:CreateTexture(nil, "ARTWORK")
  accent:SetColorTexture(ACCENT[1], ACCENT[2], ACCENT[3], 0.7)
  accent:SetPoint("BOTTOMLEFT")
  accent:SetPoint("BOTTOMRIGHT")
  accent:SetHeight(1)
  local logo = title:CreateTexture(nil, "ARTWORK")
  logo:SetTexture("Interface\\AddOns\\" .. addonName .. "\\Media\\LaifUI")
  logo:SetSize(20, 20)
  logo:SetPoint("LEFT", 10, 0)
  local titleText = title:CreateFontString(nil, "ARTWORK", F.cardTitle)
  titleText:SetPoint("LEFT", logo, "RIGHT", 8, 0)
  titleText:SetText(ns.L and ns.L["ADDON_NAME_COLORED"] or "Laif UI")
  window.version = title:CreateFontString(nil, "ARTWORK", F.note)
  window.version:SetPoint("LEFT", titleText, "RIGHT", 8, 0)

  local close = CloseButton(title)
  close:SetPoint("RIGHT", 0, 0)
  close:SetScript("OnClick", function() window:Hide() end)

  -- Navigation (left, scrollable) and page area (right).
  local navArea = CreateFrame("Frame", nil, window)
  navArea:SetPoint("TOPLEFT", title, "BOTTOMLEFT", 0, 0)
  navArea:SetPoint("BOTTOMLEFT", 1, 1)
  navArea:SetWidth(NAV_WIDTH)
  Fill(navArea, COLOR.nav)
  local navScroll, navContent = CreateScroll(navArea, 40)
  navScroll:SetPoint("TOPLEFT", 4, -6)
  navScroll:SetPoint("BOTTOMRIGHT", -8, 6)
  window.navContent = navContent

  window.content = CreateFrame("Frame", nil, window)
  window.content:SetPoint("TOPLEFT", navArea, "TOPRIGHT", 0, 0)
  window.content:SetPoint("BOTTOMRIGHT", -1, 1)

  -- Resize grip (bottom right): three short diagonal lines.
  local grip = CreateFrame("Button", nil, window)
  grip:SetSize(16, 16)
  grip:SetPoint("BOTTOMRIGHT", -2, 2)
  for i, len in ipairs({ 12, 8, 4 }) do
    local t = grip:CreateTexture(nil, "OVERLAY")
    t:SetColorTexture(0.5, 0.5, 0.55, 0.8)
    t:SetSize(len, 1.5)
    t:SetPoint("CENTER", grip, "BOTTOMRIGHT", -3 - (i - 1) * 2.2 - len * 0.35, 3 + (i - 1) * 2.2 + len * 0.35)
    t:SetRotation(math.rad(45))
  end
  grip:SetScript("OnMouseDown", function() window:StartSizing("BOTTOMRIGHT") end)
  grip:SetScript("OnMouseUp", function() window:StopMovingOrSizing() SavePosition() end)

  window:SetScript("OnHide", function()
    CloseMenu()
    LaifUI.HideTip()
  end)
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

-------------------------------------------------------------------------------
-- Simple movable window in the Laif UI look (copy window, error log, ...).
-- f.TitleText, f.closeButton; Escape closes it.
-------------------------------------------------------------------------------
function LaifUI.CreateWindow(name, title, width, height)
  local f = CreateFrame("Frame", name, UIParent)
  f:SetSize(width, height)
  f:SetPoint("CENTER")
  f:SetFrameStrata("DIALOG")
  f:SetToplevel(true)
  f:SetMovable(true)
  f:SetClampedToScreen(true)
  f:EnableMouse(true)
  Fill(f, COLOR.window)
  Outline(f, COLOR.edge)
  local bar = CreateFrame("Frame", nil, f)
  f.titleBar = bar
  bar:SetPoint("TOPLEFT", 1, -1)
  bar:SetPoint("TOPRIGHT", -1, -1)
  bar:SetHeight(28)
  bar:EnableMouse(true)
  bar:RegisterForDrag("LeftButton")
  bar:SetScript("OnDragStart", function() f:StartMoving() end)
  bar:SetScript("OnDragStop", function() f:StopMovingOrSizing() end)
  Fill(bar, COLOR.titleBar)
  local accent = bar:CreateTexture(nil, "ARTWORK")
  accent:SetColorTexture(ACCENT[1], ACCENT[2], ACCENT[3], 0.7)
  accent:SetPoint("BOTTOMLEFT")
  accent:SetPoint("BOTTOMRIGHT")
  accent:SetHeight(1)
  f.TitleText = bar:CreateFontString(nil, "ARTWORK", F.cardTitle)
  f.TitleText:SetPoint("LEFT", 10, 0)
  f.TitleText:SetText(title or "")
  f.closeButton = CloseButton(bar)
  f.closeButton:SetSize(28, 28)
  f.closeButton:SetPoint("RIGHT", 0, 0)
  f.closeButton:SetScript("OnClick", function() f:Hide() end)
  if name then tinsert(UISpecialFrames, name) end
  return f
end
