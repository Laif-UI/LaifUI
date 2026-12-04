local addonName, ns = ...
local L = ns.L

-- Chat Copy
-- * Web addresses in chat become clickable links; a click opens them in a small
--   window, ready to copy with Ctrl+C (WoW can't open a browser).
-- * A small button in the corner of every chat window (and /lcopy) shows the
--   window's text in a copy window.
-- Chat received in instances can be secret: such messages are left alone and are
-- missing from the copy window.

local MODULE = "chatCopy"
local LINK_PREFIX = "addon:LaifUI:url:"
local LINK_COLOR = "ff3fbfff"

local enabled = false
local issecretvalue = issecretvalue or function() return false end

local function Opt(key) return enabled and LaifUI.GetOption(MODULE, key) end

-------------------------------------------------------------------------------
-- Copy window
-------------------------------------------------------------------------------
local window

local function CreateWindow()
  local f = CreateFrame("Frame", "LaifUIChatCopyFrame", UIParent, "BasicFrameTemplateWithInset")
  f:SetSize(620, 380)
  f:SetPoint("CENTER")
  f:SetFrameStrata("DIALOG")
  f:SetMovable(true)
  f:SetClampedToScreen(true)
  f:EnableMouse(true)
  f:RegisterForDrag("LeftButton")
  f:SetScript("OnDragStart", f.StartMoving)
  f:SetScript("OnDragStop", f.StopMovingOrSizing)
  tinsert(UISpecialFrames, "LaifUIChatCopyFrame")

  local scroll = CreateFrame("ScrollFrame", nil, f, "UIPanelScrollFrameTemplate")
  scroll:SetPoint("TOPLEFT", 12, -32)
  scroll:SetPoint("BOTTOMRIGHT", -32, 12)
  local box = CreateFrame("EditBox", nil, scroll)
  box:SetMultiLine(true)
  box:SetAutoFocus(false)
  box:SetFontObject("ChatFontNormal")
  box:SetWidth(570)
  box:SetScript("OnEscapePressed", function() f:Hide() end)
  -- Read only: typing restores the text, selecting and Ctrl+C still work.
  box:SetScript("OnTextChanged", function(self, user)
    if user then self:SetText(f.text or "") end
  end)
  scroll:SetScrollChild(box)
  f.scroll, f.box = scroll, box
  return f
end

-- Shows text in the copy window; selected = all text marked and focused (for a link).
local function ShowCopy(title, text, selected)
  window = window or CreateWindow()
  window.text = text
  if window.TitleText then window.TitleText:SetText(title) end
  window.box:SetText(text)
  window:Show()
  if selected then
    window.box:SetFocus()
    window.box:HighlightText()
  else
    window.box:HighlightText(0, 0)
    C_Timer.After(0, function() window.scroll:SetVerticalScroll(window.scroll:GetVerticalScrollRange()) end)
  end
end

-------------------------------------------------------------------------------
-- Clickable web addresses
-------------------------------------------------------------------------------
local urls, urlIndex = {}, {}   -- [n] = url, [url] = n

local function UrlLink(url)
  local n = urlIndex[url]
  if not n then
    n = #urls + 1
    urls[n], urlIndex[url] = url, n
  end
  return "|c" .. LINK_COLOR .. "|H" .. LINK_PREFIX .. n .. "|h[" .. url .. "]|h|r"
end

local function IsUrl(word)
  if word:find("|", 1, true) then return false end  -- part of a link or color code
  return word:find("^https?://%S") or word:find("^www%.[%w%-]+%.%a%a")
end

local function LinkUrls(text)
  return (text:gsub("%S+", function(word)
    if IsUrl(word) then return UrlLink(word) end
  end))
end

local CHAT_EVENTS = {
  "CHAT_MSG_SAY", "CHAT_MSG_YELL", "CHAT_MSG_WHISPER", "CHAT_MSG_WHISPER_INFORM",
  "CHAT_MSG_BN_WHISPER", "CHAT_MSG_BN_WHISPER_INFORM", "CHAT_MSG_PARTY", "CHAT_MSG_PARTY_LEADER",
  "CHAT_MSG_RAID", "CHAT_MSG_RAID_LEADER", "CHAT_MSG_INSTANCE_CHAT", "CHAT_MSG_INSTANCE_CHAT_LEADER",
  "CHAT_MSG_GUILD", "CHAT_MSG_OFFICER", "CHAT_MSG_CHANNEL", "CHAT_MSG_COMMUNITIES_CHANNEL",
}

local function Filter(_, _, msg, ...)
  if not Opt("urls") or type(msg) ~= "string" or issecretvalue(msg) then return false end
  if not (msg:find("://", 1, true) or msg:find("www.", 1, true)) then return false end
  return false, LinkUrls(msg), ...
end

local AddFilter = (ChatFrameUtil and ChatFrameUtil.AddMessageEventFilter) or ChatFrame_AddMessageEventFilter
local filtersAdded = false

local function OnLinkClicked(_, link)
  if type(link) ~= "string" or issecretvalue(link) then return end
  local n = tonumber(link:match("^" .. LINK_PREFIX .. "(%d+)$"))
  if n and urls[n] then ShowCopy(L["CC_URL_TITLE"], urls[n], true) end
end

-------------------------------------------------------------------------------
-- Copy chat
-------------------------------------------------------------------------------
-- Chat text without colors, icons and link markup.
local function Plain(text)
  text = text:gsub("|T.-|t", ""):gsub("|A.-|a", "")
  text = text:gsub("|H.-|h(.-)|h", "%1")
  text = text:gsub("|c%x%x%x%x%x%x%x%x", ""):gsub("|cn.-:", ""):gsub("|r", "")
  return text
end

local function CopyChat(chatFrame)
  chatFrame = chatFrame or SELECTED_CHAT_FRAME or DEFAULT_CHAT_FRAME
  local lines = {}
  for i = 1, chatFrame:GetNumMessages() do
    local text = chatFrame:GetMessageInfo(i)
    if type(text) == "string" and not issecretvalue(text) then lines[#lines + 1] = Plain(text) end
  end
  local name = chatFrame.name or (chatFrame.GetName and chatFrame:GetName()) or ""
  ShowCopy(string.format(L["CC_CHAT_TITLE"], name), table.concat(lines, "\n"), false)
end

local buttons = {}

local function CopyButton(chatFrame)
  local b = buttons[chatFrame]
  if b then return b end
  b = CreateFrame("Button", nil, chatFrame)
  b:SetSize(18, 18)
  b:SetPoint("TOPRIGHT", chatFrame, "TOPRIGHT", 0, 0)
  b:SetFrameLevel(chatFrame:GetFrameLevel() + 5)
  b:SetNormalTexture("Interface\\Buttons\\UI-GuildButton-PublicNote-Up")
  b:SetAlpha(chatFrame.hasBeenFaded and 1 or 0)
  b:SetScript("OnEnter", function(self)
    self:SetAlpha(1)
    GameTooltip:SetOwner(self, "ANCHOR_LEFT")
    GameTooltip:SetText(L["CC_BUTTON_TIP"])
    GameTooltip:Show()
  end)
  b:SetScript("OnLeave", function(self)
    -- hasBeenFaded: Blizzard's "the mouse is over the chat" (faded in) flag.
    self:SetAlpha(chatFrame.hasBeenFaded and 1 or 0)
    GameTooltip:Hide()
  end)
  b:SetScript("OnClick", function() CopyChat(chatFrame) end)
  buttons[chatFrame] = b
  return b
end

local function UpdateButtons()
  local show = Opt("button")
  for _, name in ipairs(CHAT_FRAMES or {}) do
    local chatFrame = _G[name]
    if chatFrame and (show or buttons[chatFrame]) then CopyButton(chatFrame):SetShown(show and true or false) end
  end
end

SLASH_LAIFUICHATCOPY1 = "/lcopy"
SlashCmdList["LAIFUICHATCOPY"] = function() if enabled then CopyChat() end end

-------------------------------------------------------------------------------
-- Module
-------------------------------------------------------------------------------
local hooked = false
local function Install()
  if not filtersAdded and AddFilter then
    filtersAdded = true
    for _, event in ipairs(CHAT_EVENTS) do AddFilter(event, Filter) end
  end
  if not hooked then
    hooked = true
    -- |Haddon:...|h links are handed to addons through this callback.
    EventRegistry:RegisterCallback("SetItemRef", OnLinkClicked, MODULE)
    -- Whisper windows are created later.
    if FCF_OpenTemporaryWindow then
      hooksecurefunc("FCF_OpenTemporaryWindow", function() if enabled then UpdateButtons() end end)
    end
    -- The button is invisible until the mouse is over the chat, like Blizzard's chat tabs.
    if FCF_FadeInChatFrame then
      hooksecurefunc("FCF_FadeInChatFrame", function(chatFrame)
        if buttons[chatFrame] then buttons[chatFrame]:SetAlpha(1) end
      end)
    end
    if FCF_FadeOutChatFrame then
      hooksecurefunc("FCF_FadeOutChatFrame", function(chatFrame)
        local b = buttons[chatFrame]
        if b and not b:IsMouseOver() then b:SetAlpha(0) end
      end)
    end
  end
end

local function Apply(isEnabled)
  enabled = isEnabled
  if enabled then Install() end
  UpdateButtons()
  if not enabled and window then window:Hide() end
end

-- Chat windows exist from login on.
local loginFrame = CreateFrame("Frame")
loginFrame:RegisterEvent("PLAYER_LOGIN")
loginFrame:SetScript("OnEvent", function(self)
  self:UnregisterAllEvents()
  UpdateButtons()
end)

LaifUI.RegisterModule({
  key      = MODULE,
  category = "interface",
  label    = L["CC_LABEL"],
  tooltip  = L["CC_TOOLTIP"],
  default  = true,
  options  = {
    { key = "urls",   label = L["CC_OPT_URLS"],   tooltip = L["CC_OPT_URLS_TIP"],   default = true },
    { key = "button", label = L["CC_OPT_BUTTON"], tooltip = L["CC_OPT_BUTTON_TIP"], default = true },
  },
  OnOptionChanged = function() UpdateButtons() end,
  Apply    = Apply,
})
