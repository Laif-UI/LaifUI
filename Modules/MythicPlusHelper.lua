local addonName, ns = ...
local L = ns.L

-- Mythic+ Helper
-- * Puts your keystone into the Font of Power as soon as its window opens.
-- * Posts your new keystone in party chat after a run, once the key has changed.
--   Addons may not send chat while chat is locked down (during the run); the
--   message waits until that ends and is only printed for you if it never does.
-- * Raid-warning style alert when an equipped item is below LOW_DURABILITY at the
--   Font of Power or on a ready check inside a dungeon.

local MODULE = "mythicPlusHelper"
local LOW_DURABILITY = 0.3   -- fraction of max durability
local ANNOUNCE_TIMEOUT = 120 -- seconds to wait for the new key / for chat to unlock

local enabled = false
local events = CreateFrame("Frame")

local function Opt(key) return enabled and LaifUI.GetOption(MODULE, key) end

-------------------------------------------------------------------------------
-- Keystone in the bags
-------------------------------------------------------------------------------
local function IsKeystone(info)
  if C_Item.IsItemKeystoneByID and info.itemID and C_Item.IsItemKeystoneByID(info.itemID) then return true end
  return info.hyperlink and info.hyperlink:find("|Hkeystone:") ~= nil
end

local function FindKeystone()
  for bag = 0, (NUM_TOTAL_EQUIPPED_BAG_SLOTS or NUM_BAG_SLOTS or 4) do
    for slot = 1, C_Container.GetContainerNumSlots(bag) do
      local info = C_Container.GetContainerItemInfo(bag, slot)
      if info and IsKeystone(info) then return bag, slot, info.hyperlink end
    end
  end
end

local function SlotKeystone()
  if C_ChallengeMode.HasSlottedKeystone and C_ChallengeMode.HasSlottedKeystone() then return end
  if CursorHasItem() then return end  -- don't drop what the player is holding
  local bag, slot = FindKeystone()
  if not bag then return end
  C_Container.PickupContainerItem(bag, slot)
  if CursorHasItem() then C_ChallengeMode.SlotKeystone() end
end

-------------------------------------------------------------------------------
-- New key after a run
-------------------------------------------------------------------------------
local SendChat = (C_ChatInfo and C_ChatInfo.SendChatMessage) or SendChatMessage
local keyBefore            -- "mapID:level" when the run started
local announceUntil = 0    -- waiting for the new key while GetTime() < this
local announceTicker

local function OwnedKey()
  local mapID = C_MythicPlus.GetOwnedKeystoneChallengeMapID()
  local level = C_MythicPlus.GetOwnedKeystoneLevel()
  return mapID and level and (mapID .. ":" .. level) or nil
end

local function ChatLocked()
  return C_ChatInfo and C_ChatInfo.InChatMessagingLockdown and C_ChatInfo.InChatMessagingLockdown()
end

local function StopAnnounce()
  announceUntil = 0
  if announceTicker then announceTicker:Cancel() announceTicker = nil end
end

-- Called every few seconds after a run until the key changed and chat is free.
local function TryAnnounce()
  if GetTime() > announceUntil then
    StopAnnounce()
    return
  end
  local key = OwnedKey()
  if not key or key == keyBefore then return end  -- not your key that was run, or not updated yet
  local _, _, link = FindKeystone()
  if not link then return end
  if ChatLocked() then return end
  StopAnnounce()
  local message = string.format(L["MPH_NEW_KEY"], link)
  if not (IsInGroup() and pcall(SendChat, message, IsInGroup(LE_PARTY_CATEGORY_INSTANCE) and "INSTANCE_CHAT" or "PARTY")) then
    LaifUI.Print(message)
  end
end

local function StartAnnounce()
  StopAnnounce()
  announceUntil = GetTime() + ANNOUNCE_TIMEOUT
  announceTicker = C_Timer.NewTicker(2, TryAnnounce)
end

-------------------------------------------------------------------------------
-- Durability
-------------------------------------------------------------------------------
local function LowestDurability()
  local lowest
  for slot = INVSLOT_FIRST_EQUIPPED or 1, INVSLOT_LAST_EQUIPPED or 19 do
    local current, max = GetInventoryItemDurability(slot)
    if current and max and max > 0 then
      local pct = current / max
      if not lowest or pct < lowest then lowest = pct end
    end
  end
  return lowest
end

local function CheckDurability()
  local lowest = LowestDurability()
  if not lowest or lowest >= LOW_DURABILITY then return end
  local text = string.format(L["MPH_LOW_DURABILITY"], math.floor(lowest * 100 + 0.5))
  if RaidNotice_AddMessage and RaidWarningFrame then
    RaidNotice_AddMessage(RaidWarningFrame, text, ChatTypeInfo["RAID_WARNING"])
  end
  PlaySound(SOUNDKIT.RAID_WARNING)
  LaifUI.Print(text)
end

local function InDungeon()
  local inInstance, instanceType = IsInInstance()
  return inInstance and instanceType == "party"
end

-------------------------------------------------------------------------------
-- Events
-------------------------------------------------------------------------------
events:SetScript("OnEvent", function(_, event)
  if event == "CHALLENGE_MODE_KEYSTONE_RECEPTABLE_OPEN" then
    if Opt("durability") then CheckDurability() end
    if Opt("autoSlot") then SlotKeystone() end
  elseif event == "READY_CHECK" then
    if Opt("durability") and InDungeon() then CheckDurability() end
  elseif event == "CHALLENGE_MODE_START" then
    keyBefore = OwnedKey()
  elseif event == "CHALLENGE_MODE_COMPLETED" then
    if Opt("announce") then StartAnnounce() end
  end
end)

local function Apply(isEnabled)
  enabled = isEnabled
  events:UnregisterAllEvents()
  StopAnnounce()
  if not enabled then return end
  events:RegisterEvent("CHALLENGE_MODE_KEYSTONE_RECEPTABLE_OPEN")
  events:RegisterEvent("CHALLENGE_MODE_START")
  events:RegisterEvent("CHALLENGE_MODE_COMPLETED")
  events:RegisterEvent("READY_CHECK")
  keyBefore = OwnedKey()
end

LaifUI.RegisterModule({
  key      = MODULE,
  category = "dungeons",
  label    = L["MPH_LABEL"],
  tooltip  = L["MPH_TOOLTIP"],
  default  = true,
  options  = {
    { key = "autoSlot",   label = L["MPH_OPT_SLOT"],       tooltip = L["MPH_OPT_SLOT_TIP"],       default = true },
    { key = "announce",   label = L["MPH_OPT_ANNOUNCE"],   tooltip = L["MPH_OPT_ANNOUNCE_TIP"],   default = true },
    { key = "durability", label = L["MPH_OPT_DURABILITY"], tooltip = L["MPH_OPT_DURABILITY_TIP"], default = true },
  },
  Apply    = Apply,
})
