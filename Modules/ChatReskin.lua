local addonName, ns = ...
local L = ns.L

-- Chat Reskin
-- * Chat tabs without their background textures (only the tab text stays;
--   the "new message" glow is kept).
-- * Tab names hidden until the mouse is over the chat (they fade in together with
--   Blizzard's own chat fade-in and fade out again with it).
-- * Chat input box without its background / border textures.
-- * Hides the social (Quick Join / friends) button next to the chat.
-- * Hides the button bar next to the chat (channels button, chat menu button, voice
--   mute / deafen buttons, the bar of every chat window).
-- Textures are only set to alpha 0 (Blizzard switches them with Show/Hide), buttons are
-- hidden; Blizzard's fade functions are only post-hooked. No Blizzard code or data is
-- replaced, so nothing is tainted.

local MODULE = "chatReskin"

local TAB_TEXTURES = {
  "Left", "Middle", "Right",
  "ActiveLeft", "ActiveMiddle", "ActiveRight",
  "HighlightLeft", "HighlightMiddle", "HighlightRight",
}
local EDITBOX_NAMED   = { "Left", "Mid", "Right" }               -- $parentLeft etc.
local EDITBOX_KEYS    = { "focusLeft", "focusMid", "focusRight" } -- shown while typing
-- Bar buttons that are not children of a chat window's button frame.
local BAR_BUTTONS     = { "ChatFrameToggleVoiceDeafenButton", "ChatFrameToggleVoiceMuteButton" }
local TEXT_FADE_TIME  = 0.2

local enabled = false
local touched = false  -- only restore what we changed
local hooked = false

local function Opt(key)
  return enabled and LaifUI.GetOption(MODULE, key)
end

local function SetAlpha(region, alpha)
  if region and region.SetAlpha then region:SetAlpha(alpha) end
end

-------------------------------------------------------------------------------
-- Tab names: hidden until hover
-------------------------------------------------------------------------------
local textTarget = {}  -- [fontString] = alpha it fades to
local fader = CreateFrame("Frame")
fader:Hide()
fader:SetScript("OnUpdate", function(self, elapsed)
  local step = elapsed / TEXT_FADE_TIME
  for text, target in pairs(textTarget) do
    local alpha = text:GetAlpha()
    if alpha < target then alpha = math.min(target, alpha + step)
    else alpha = math.max(target, alpha - step) end
    text:SetAlpha(alpha)
    if alpha == target then textTarget[text] = nil end
  end
  if not next(textTarget) then self:Hide() end
end)

local function TabText(chatFrame)
  local tab = chatFrame and chatFrame.GetName and _G[chatFrame:GetName() .. "Tab"]
  return tab and tab.Text
end

local function SetTabTextShown(chatFrame, shown, instant)
  local text = TabText(chatFrame)
  if not text then return end
  local target = shown and 1 or 0
  if instant then
    textTarget[text] = nil
    text:SetAlpha(target)
  elseif text:GetAlpha() ~= target then
    textTarget[text] = target
    fader:Show()
  end
end

-------------------------------------------------------------------------------
-- Button bar
-------------------------------------------------------------------------------
local wantShown = {}   -- [frame] = Blizzard had it shown when we hid it
local barHooked = {}

local function BarFrames()
  local list = {}
  for _, name in ipairs(CHAT_FRAMES or {}) do
    local chatFrame = _G[name]
    if chatFrame and chatFrame.buttonFrame then list[#list + 1] = chatFrame.buttonFrame end
  end
  for _, name in ipairs(BAR_BUTTONS) do
    if _G[name] then list[#list + 1] = _G[name] end
  end
  return list
end

local function UpdateButtonBar()
  local hide = Opt("buttonBar")
  for _, frame in ipairs(BarFrames()) do
    if not barHooked[frame] then
      barHooked[frame] = true
      frame:HookScript("OnShow", function(self)
        if Opt("buttonBar") then
          wantShown[self] = true
          self:Hide()
        end
      end)
    end
    if hide then
      if frame:IsShown() then
        wantShown[frame] = true
        frame:Hide()
      end
    elseif wantShown[frame] then
      wantShown[frame] = nil
      frame:Show()
    end
  end
end

-------------------------------------------------------------------------------
-- Chat windows
-------------------------------------------------------------------------------
local function SkinChatFrame(name)
  local chatFrame = _G[name]
  local tab = _G[name .. "Tab"]
  if tab then
    local alpha = Opt("tabs") and 0 or 1
    for _, key in ipairs(TAB_TEXTURES) do SetAlpha(tab[key], alpha) end
  end
  if chatFrame then
    -- hasBeenFaded: Blizzard's "the chat is faded in right now" flag.
    SetTabTextShown(chatFrame, not Opt("tabFade") or chatFrame.hasBeenFaded, true)
  end
  local editBox = _G[name .. "EditBox"]
  if editBox then
    local alpha = Opt("editBox") and 0 or 1
    for _, suffix in ipairs(EDITBOX_NAMED) do SetAlpha(_G[name .. "EditBox" .. suffix], alpha) end
    for _, key in ipairs(EDITBOX_KEYS) do SetAlpha(editBox[key], alpha) end
  end
end

local function SocialButtonAllowed()
  return not (C_GameRules and C_GameRules.IsGameRuleActive and Enum.GameRule
    and Enum.GameRule.IngameFriendsListDisabled
    and C_GameRules.IsGameRuleActive(Enum.GameRule.IngameFriendsListDisabled))
end

local function UpdateSocialButton()
  local button = QuickJoinToastButton
  if not button then return end
  if Opt("socialButton") then
    button:Hide()
  elseif touched and SocialButtonAllowed() then
    button:Show()
  end
end

-------------------------------------------------------------------------------
-- Names without brackets: "[Charx] says: hi" -> "Charx says: hi".
-- Blizzard writes the brackets into the player link itself. After a message is added
-- (post-hook, so Blizzard's chat code stays untainted) the newest line of the chat
-- window is rewritten. Secret messages (instances) are left as they are.
-------------------------------------------------------------------------------
local issecretvalue = issecretvalue or function() return false end
local NAME_LINK = "(|HB?N?player[^|]*|h)%[(.-)%]|h"   -- player, BNplayer, *Community links

local hookedFrames = {}
local function HookNames(chatFrame)
  if not chatFrame or hookedFrames[chatFrame] or not chatFrame.historyBuffer then return end
  hookedFrames[chatFrame] = true
  hooksecurefunc(chatFrame, "AddMessage", function(self, message)
    if not Opt("nameBrackets") or type(message) ~= "string" or issecretvalue(message) then return end
    if not message:find("|h[", 1, true) then return end
    local entry = self.historyBuffer:GetEntryAtIndex(1)  -- the newest line
    if not entry or entry.message ~= message then return end
    local changed, n = message:gsub(NAME_LINK, "%1%2|h")
    if n > 0 then
      entry.message = changed
      self:MarkDisplayDirty()
    end
  end)
end

-------------------------------------------------------------------------------
-- Chat bubbles without border: corner and edge pieces of the bubble (a NineSlice)
-- and its tail are made invisible, the dark background stays. Bubbles in instances
-- are off limits for addons and keep Blizzard's look.
-------------------------------------------------------------------------------
local BUBBLE_EVENTS = { "CHAT_MSG_SAY", "CHAT_MSG_YELL", "CHAT_MSG_PARTY", "CHAT_MSG_PARTY_LEADER",
  "CHAT_MSG_MONSTER_SAY", "CHAT_MSG_MONSTER_YELL", "CHAT_MSG_MONSTER_PARTY" }
local bubbleFrame = CreateFrame("Frame")
local bubbleQueued = false
local bubbleAlpha = setmetatable({}, { __mode = "k" })  -- [bubble] = alpha set (not stored on Blizzard's frame)

local function StyleBubble(holder)
  local bubble = holder and select(1, holder:GetChildren())
  if not bubble then return end
  local alpha = Opt("bubbles") and 0 or 1
  if bubbleAlpha[bubble] == alpha then return end
  bubbleAlpha[bubble] = alpha
  for _, region in ipairs({ bubble:GetRegions() }) do
    if region ~= bubble.Center and region ~= bubble.String and region:IsObjectType("Texture") then
      region:SetAlpha(alpha)
    end
  end
end

local function StyleBubbles()
  bubbleQueued = false
  if not (C_ChatBubbles and C_ChatBubbles.GetAllChatBubbles) then return end
  for _, holder in ipairs(C_ChatBubbles.GetAllChatBubbles(false)) do
    if not (holder.IsForbidden and holder:IsForbidden()) then StyleBubble(holder) end
  end
end

-- A bubble appears a moment after its chat event.
bubbleFrame:SetScript("OnEvent", function()
  if bubbleQueued then return end
  bubbleQueued = true
  C_Timer.After(0.05, StyleBubbles)
end)

local function UpdateBubbleEvents()
  bubbleFrame:UnregisterAllEvents()
  if Opt("bubbles") or touched then
    for _, event in ipairs(BUBBLE_EVENTS) do bubbleFrame:RegisterEvent(event) end
  end
  StyleBubbles()
end

local function ApplyAll()
  if not enabled and not touched then return end
  for _, name in ipairs(CHAT_FRAMES or {}) do SkinChatFrame(name); HookNames(_G[name]) end
  UpdateBubbleEvents()
  UpdateSocialButton()
  UpdateButtonBar()
  touched = enabled
end

local hookedSocial = false
local function InstallHooks()
  if not hooked and FCF_OpenTemporaryWindow then
    hooked = true
    -- Whisper / pet battle windows are created later.
    hooksecurefunc("FCF_OpenTemporaryWindow", function()
      if enabled then ApplyAll() end
    end)
    -- Blizzard fades the tabs in while the mouse is over the chat and out again after.
    if FCF_FadeInChatFrame then
      hooksecurefunc("FCF_FadeInChatFrame", function(chatFrame)
        if Opt("tabFade") then SetTabTextShown(chatFrame, true) end
      end)
    end
    if FCF_FadeOutChatFrame then
      hooksecurefunc("FCF_FadeOutChatFrame", function(chatFrame)
        if Opt("tabFade") then SetTabTextShown(chatFrame, false) end
      end)
    end
  end
  if not hookedSocial and QuickJoinToastButton then
    hookedSocial = true
    QuickJoinToastButton:HookScript("OnShow", function(self)
      if Opt("socialButton") then self:Hide() end
    end)
  end
end

-- Chat windows and the social button are set up by Blizzard around login.
local loginFrame = CreateFrame("Frame")
loginFrame:RegisterEvent("PLAYER_LOGIN")
loginFrame:SetScript("OnEvent", function(self)
  self:UnregisterAllEvents()
  if enabled then
    InstallHooks()
    ApplyAll()
  end
end)

local function Apply(isEnabled)
  enabled = isEnabled
  if enabled then
    InstallHooks()
    touched = true
  end
  ApplyAll()
end

LaifUI.RegisterModule({
  key      = MODULE,
  category = "interface",
  label    = L["CHAT_LABEL"],
  tooltip  = L["CHAT_TOOLTIP"],
  default  = true,
  options  = {
    { key = "tabs",         label = L["CHAT_OPT_TABS"],    tooltip = L["CHAT_OPT_TABS_TIP"],    default = true },
    { key = "tabFade",      label = L["CHAT_OPT_TABFADE"], tooltip = L["CHAT_OPT_TABFADE_TIP"], default = true },
    { key = "editBox",      label = L["CHAT_OPT_EDITBOX"], tooltip = L["CHAT_OPT_EDITBOX_TIP"], default = true },
    { key = "socialButton", label = L["CHAT_OPT_SOCIAL"],  tooltip = L["CHAT_OPT_SOCIAL_TIP"],  default = true },
    { key = "buttonBar",    label = L["CHAT_OPT_BAR"],     tooltip = L["CHAT_OPT_BAR_TIP"],     default = true },
    { key = "nameBrackets", label = L["CHAT_OPT_NAMES"],   tooltip = L["CHAT_OPT_NAMES_TIP"],   default = true },
    { key = "bubbles",      label = L["CHAT_OPT_BUBBLES"], tooltip = L["CHAT_OPT_BUBBLES_TIP"], default = true },
  },
  OnOptionChanged = function() if enabled then ApplyAll() end end,
  Apply    = Apply,
})
