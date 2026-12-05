local addonName, ns = ...
local L = ns.L

-- Bag Item Info: extra text on the item buttons of the bags and the bank.
-- * Item level of gear (bottom right, in the item's quality color).
-- * Binding of items that are not bound yet: BoE, BoU, WuE (Warbound until equipped).
-- * Upgrade track of gear as one letter (bottom left, e.g. "H" = Hero, "C" = Champion).
-- * Mythic+ keystone level.
--
-- How: post-hooks on the containers' UpdateItems (bags) and the bank panel's refresh.
-- The text sits on an own overlay frame per item button; Blizzard's buttons and data
-- are only read, never written, so clicking items (also in combat) stays untainted.

local MODULE = "bagItemInfo"
local FONT = STANDARD_TEXT_FONT
local FONT_SIZE = 11
local SMALL_SIZE = 9

local enabled = false
local overlays = {}      -- [itemButton] = overlay frame
local buttons = {}       -- item buttons we have seen: [itemButton] = getSlot function
local tooltipCache = {}  -- [hyperlink .. bound] = { bind = "BoE", track = "H" }
local cacheSize = 0
local pending = false

local function Opt(key)
  return enabled and LaifUI.GetOption(MODULE, key)
end

local function IsSecret(v)
  return issecretvalue and issecretvalue(v)
end

-------------------------------------------------------------------------------
-- Item data
-------------------------------------------------------------------------------
-- Equip slots without a meaningful item level.
local NO_ILVL = {
  [""] = true, INVTYPE_NON_EQUIP_IGNORE = true, INVTYPE_BAG = true, INVTYPE_QUIVER = true,
  INVTYPE_BODY = true, INVTYPE_TABARD = true, INVTYPE_AMMO = true,
}

-- Tooltip line -> binding label. Only lines of items that are not bound yet matter.
local BIND_LINES = {}
local function AddBindLine(text, label)
  if type(text) == "string" and text ~= "" then BIND_LINES[text] = label end
end
AddBindLine(ITEM_BIND_ON_EQUIP, "BoE")
AddBindLine(ITEM_BIND_ON_USE, "BoU")
AddBindLine(ITEM_ACCOUNTBOUND_UNTIL_EQUIP, "WuE")
AddBindLine(ITEM_BIND_TO_ACCOUNT_UNTIL_EQUIP, "WuE")
AddBindLine(ITEM_BIND_TO_BNETACCOUNT_UNTIL_EQUIP, "WuE")

local function ReadTooltip(bag, slot, link, isBound)
  local key = link .. (isBound and "#b" or "#u")
  local cached = tooltipCache[key]
  if cached then return cached end
  if not (C_TooltipInfo and C_TooltipInfo.GetBagItem) then return {} end
  local ok, data = pcall(C_TooltipInfo.GetBagItem, bag, slot)
  if not ok or type(data) ~= "table" or not data.lines then return {} end

  local result = {}
  for _, line in ipairs(data.lines) do
    local text = line.leftText
    if type(text) == "string" and not IsSecret(text) then
      if not isBound and not result.bind and BIND_LINES[text] then
        result.bind = BIND_LINES[text]
      end
      if not result.track then result.track = LaifUI.UpgradeTrackLetter(text) end
      if not result.pvp and LaifUI.PvPItemLevel(text) then result.pvp = true end
    end
  end
  if cacheSize > 1000 then wipe(tooltipCache) cacheSize = 0 end
  tooltipCache[key] = result
  cacheSize = cacheSize + 1
  return result
end

local function KeystoneLevel(link)
  return link:match("|Hkeystone:%d+:%d+:(%d+)")
end

-- Short dungeon names for keystones (the usual group finder / Raider.IO short forms).
local DUNGEON_SHORT = {
  -- Midnight (Thraegar's Stand, new in 12.2, not in the game data yet: initials "TS")
  [557] = "WS", [558] = "MT", [559] = "NPX", [560] = "MC", [584] = "BV", [585] = "VA",
  [586] = "DEN", [587] = "MR", [588] = "ALTAR",
  -- The War Within
  [499] = "PSF", [500] = "ROOK", [501] = "SV", [502] = "COT", [503] = "ARAK", [504] = "DFC",
  [505] = "DAWN", [506] = "BREW", [507] = "GB", [525] = "FLOOD", [542] = "EDA",
  -- Dragonflight
  [399] = "RLP", [400] = "NO", [401] = "AV", [402] = "AA", [403] = "ULD", [404] = "NELT",
  [405] = "BH", [406] = "HOI", [463] = "FALL", [464] = "RISE",
  -- Shadowlands
  [375] = "MISTS", [376] = "NW", [377] = "DOS", [378] = "HOA", [379] = "PF", [380] = "SD",
  [381] = "SOA", [382] = "TOP", [391] = "STRT", [392] = "GMBT",
  -- Battle for Azeroth
  [244] = "AD", [245] = "FH", [247] = "ML", [248] = "WM", [249] = "KR", [250] = "TOS",
  [251] = "UNDR", [353] = "SIEGE", [369] = "YARD", [370] = "WORK",
  -- Legion
  [198] = "DHT", [199] = "BRH", [200] = "HOV", [206] = "NL", [210] = "COS", [227] = "LOWR",
  [234] = "UPPR", [239] = "SEAT", [583] = "SEAT",
  -- Older dungeons
  [438] = "VP", [456] = "TOTT", [556] = "POS", [541] = "SC",   -- The Stonecore (Midnight Season 3)
  [161] = "SR", [163] = "BSM", [164] = "AUCH", [165] = "SBG", [166] = "GD", [167] = "UBRS",
  [168] = "EB", [169] = "ID",
  [2] = "TJS", [56] = "SB", [57] = "GSS", [58] = "SPM", [59] = "SNT", [60] = "MP",
  [76] = "SCHO", [77] = "SH", [78] = "SM",
}
-- Small words left out of the initials (English and German clients).
local SKIP_WORDS = { the = true, of = true, ["and"] = true,
  der = true, die = true, das = true, des = true, von = true, ["und"] = true, im = true, am = true }

-- Short name of the keystone's dungeon: from the table, else the initials of its name.
local function KeystoneDungeon(link)
  local mapID = tonumber(link:match("|Hkeystone:%d+:(%d+):"))
  if not mapID then return nil end
  if DUNGEON_SHORT[mapID] then return DUNGEON_SHORT[mapID] end
  local name = C_ChallengeMode.GetMapUIInfo(mapID)
  if type(name) ~= "string" then return nil end
  local short, letters = "", 0
  -- Words split at spaces and dashes; the first letter is taken as a whole UTF-8
  -- character (German names have umlauts, which %a doesn't match).
  for word in name:gmatch("[^%s%-:,]+") do
    local first = word:match("^[\192-\244][\128-\191]*") or word:match("^%w")
    if first and letters < 5 and not SKIP_WORDS[word:lower()] then
      short, letters = short .. first:upper(), letters + 1
    end
  end
  return short ~= "" and short or nil
end

-------------------------------------------------------------------------------
-- Overlay
-------------------------------------------------------------------------------
local function NewText(parent, point, size, x, y)
  local text = parent:CreateFontString(nil, "OVERLAY")
  text:SetFont(FONT, size, "OUTLINE")
  text:SetPoint(point, x, y)
  text:SetJustifyH(point:find("LEFT") and "LEFT" or "RIGHT")
  return text
end

local function GetOverlay(button)
  local overlay = overlays[button]
  if not overlay then
    overlay = CreateFrame("Frame", nil, button)
    overlay:SetAllPoints()
    overlay:SetFrameLevel(button:GetFrameLevel() + 5)
    overlay.level = NewText(overlay, "BOTTOMRIGHT", FONT_SIZE, -1, 2)
    overlay.bind  = NewText(overlay, "TOPRIGHT", SMALL_SIZE, -1, -2)
    -- Track letter: same size and line as the item level.
    overlay.track = NewText(overlay, "BOTTOMLEFT", FONT_SIZE, 2, 2)
    -- PvP gear: "PvP" above the track letter (it would cover the item level next to it).
    overlay.pvp   = NewText(overlay, "BOTTOMLEFT", SMALL_SIZE, 2, 3 + FONT_SIZE)
    overlay.pvp:SetText(LaifUI.PVP_MARK)
    overlays[button] = overlay
  end
  return overlay
end

local function ClearOverlay(button)
  local overlay = overlays[button]
  if overlay then overlay:Hide() end
end

local function UpdateButton(button, bag, slot)
  if not enabled or not bag or not slot then return ClearOverlay(button) end
  local info = C_Container.GetContainerItemInfo(bag, slot)
  local link = info and info.hyperlink
  if not link or IsSecret(link) then return ClearOverlay(button) end

  local levelText, levelColor, bindText, trackText, isPvP

  local keystone = Opt("keystone") and KeystoneLevel(link)
  if keystone then
    levelText = "+" .. keystone
    bindText = KeystoneDungeon(link)
  else
    local _, _, _, equipLoc = C_Item.GetItemInfoInstant(link)
    local isGear = equipLoc and not NO_ILVL[equipLoc]
    if isGear and Opt("itemLevel") then
      local location = ItemLocation:CreateFromBagAndSlot(bag, slot)
      local level = location and C_Item.DoesItemExist(location) and C_Item.GetCurrentItemLevel(location)
      if level and level > 1 then
        levelText = level
        local color = info.quality and ITEM_QUALITY_COLORS and ITEM_QUALITY_COLORS[info.quality]
        levelColor = color and color.color
      else
        pending = true  -- item data not loaded yet: retried on GET_ITEM_INFO_RECEIVED
      end
    end
    if (Opt("bind") and not info.isBound) or (isGear and Opt("upgradeTrack")) then
      local tip = ReadTooltip(bag, slot, link, info.isBound)
      if Opt("bind") then bindText = tip.bind end
      if isGear and Opt("upgradeTrack") then
        trackText = tip.track
        isPvP = tip.pvp
      end
    end
    if isGear and Opt("upgradeTrack") and not trackText then
      trackText = LaifUI.CraftedQualityMarkup(link, 14)
    end
  end

  if not (levelText or bindText or trackText or isPvP) then return ClearOverlay(button) end
  local overlay = GetOverlay(button)
  overlay.level:SetText(levelText or "")
  if levelColor then overlay.level:SetTextColor(levelColor:GetRGB())
  else overlay.level:SetTextColor(1, 1, 1) end
  overlay.bind:SetText(bindText or "")
  if keystone then overlay.bind:SetTextColor(1, 0.82, 0.2)
  else overlay.bind:SetTextColor(0.3, 0.85, 1) end
  overlay.track:SetText(trackText or "")
  overlay.track:SetTextColor(LaifUI.UpgradeTrackColor(trackText))
  overlay.pvp:SetShown(isPvP and true or false)
  overlay:Show()
end

-------------------------------------------------------------------------------
-- Blizzard frames
-------------------------------------------------------------------------------
local function ContainerSlot(button) return button:GetBagID(), button:GetID() end
local function BankSlot(button) return button:GetBankTabID(), button:GetContainerSlotID() end

local function UpdateContainer(frame)
  if not frame.EnumerateValidItems then return end
  for _, button in frame:EnumerateValidItems() do
    buttons[button] = ContainerSlot
    UpdateButton(button, ContainerSlot(button))
  end
end

local function UpdateBank()
  local panel = BankPanel
  if not (panel and panel.EnumerateValidItems and panel:IsShown()) then return end
  for button in panel:EnumerateValidItems() do
    buttons[button] = BankSlot
    UpdateButton(button, BankSlot(button))
  end
end

-- Redraws all buttons we know (own data only; no Blizzard update is triggered).
local function RefreshAll()
  for button, getSlot in pairs(buttons) do
    if button:IsVisible() then UpdateButton(button, getSlot(button)) else ClearOverlay(button) end
  end
end

local hookedContainers, hookedBank = {}, false
local function InstallHooks()
  local frames = { ContainerFrameCombinedBags }
  for i = 1, (NUM_CONTAINER_FRAMES or 13) do frames[#frames + 1] = _G["ContainerFrame" .. i] end
  for _, frame in ipairs(frames) do
    if frame and frame.UpdateItems and not hookedContainers[frame] then
      hookedContainers[frame] = true
      hooksecurefunc(frame, "UpdateItems", function(self) if enabled then UpdateContainer(self) end end)
    end
  end
  if not hookedBank and BankPanel then
    hookedBank = true
    for _, method in ipairs({ "RefreshAllItemsForSelectedTab", "GenerateItemSlotsForSelectedTab" }) do
      if BankPanel[method] then
        hooksecurefunc(BankPanel, method, function() if enabled then UpdateBank() end end)
      end
    end
  end
end

local events = CreateFrame("Frame")
local retryQueued = false
events:SetScript("OnEvent", function(_, event)
  if event == "PLAYER_LOGIN" then
    InstallHooks()
  elseif event == "GET_ITEM_INFO_RECEIVED" and pending and not retryQueued then
    -- Many items arrive at once: one redraw shortly after.
    retryQueued = true
    C_Timer.After(0.2, function()
      retryQueued = false
      pending = false
      if enabled then RefreshAll() end
    end)
  end
end)
events:RegisterEvent("PLAYER_LOGIN")

local function Apply(isEnabled)
  enabled = isEnabled
  if enabled then
    if IsLoggedIn() then InstallHooks() end
    events:RegisterEvent("GET_ITEM_INFO_RECEIVED")
  else
    events:UnregisterEvent("GET_ITEM_INFO_RECEIVED")
  end
  RefreshAll()
end

LaifUI.RegisterModule({
  key      = MODULE,
  category = "interface",
  label    = L["BAG_LABEL"],
  tooltip  = L["BAG_TOOLTIP"],
  default  = true,
  options  = {
    { key = "itemLevel",    label = L["BAG_OPT_ILVL"],     tooltip = L["BAG_OPT_ILVL_TIP"],     default = true },
    { key = "bind",         label = L["BAG_OPT_BIND"],     tooltip = L["BAG_OPT_BIND_TIP"],     default = true },
    { key = "upgradeTrack", label = L["BAG_OPT_TRACK"],    tooltip = L["BAG_OPT_TRACK_TIP"],    default = true },
    { key = "keystone",     label = L["BAG_OPT_KEYSTONE"], tooltip = L["BAG_OPT_KEYSTONE_TIP"], default = true },
  },
  OnOptionChanged = function() if enabled then RefreshAll() end end,
  Apply    = Apply,
})
