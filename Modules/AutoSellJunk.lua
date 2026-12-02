local addonName, ns = ...
local L = ns.L

-- Auto Sell Junk: when a merchant window opens, all gray (poor quality) items are sold
-- with Blizzard's own "sell all junk" function. A chat line names the gold earned.
-- Holding Shift while opening the merchant skips the sale.

local MODULE = "autoSellJunk"
local POOR = Enum.ItemQuality and Enum.ItemQuality.Poor or 0

local enabled = false

-- Gold value of the junk in the bags (for the chat line).
local function JunkValue()
  local total, count = 0, 0
  for bag = 0, (NUM_TOTAL_EQUIPPED_BAG_SLOTS or NUM_BAG_SLOTS or 4) do
    for slot = 1, C_Container.GetContainerNumSlots(bag) do
      local info = C_Container.GetContainerItemInfo(bag, slot)
      if info and info.quality == POOR and not info.hasNoValue and info.hyperlink then
        local price = select(11, C_Item.GetItemInfo(info.hyperlink))
        total = total + (price or 0) * (info.stackCount or 1)
        count = count + 1
      end
    end
  end
  return total, count
end

local events = CreateFrame("Frame")
events:SetScript("OnEvent", function()
  if not enabled or IsShiftKeyDown() then return end
  local api = C_MerchantFrame
  if not (api and api.SellAllJunkItems and api.GetNumJunkItems) then return end
  if api.IsSellAllJunkEnabled and not api.IsSellAllJunkEnabled() then return end
  if api.GetNumJunkItems() == 0 then return end

  local value, count = JunkValue()
  api.SellAllJunkItems()
  if count > 0 and LaifUI.GetOption(MODULE, "report") then
    LaifUI.Print(string.format(L["JUNK_SOLD"], count, GetMoneyString(value, true)))
  end
end)

local function Apply(isEnabled)
  enabled = isEnabled
  if enabled then events:RegisterEvent("MERCHANT_SHOW") else events:UnregisterAllEvents() end
end

LaifUI.RegisterModule({
  key      = MODULE,
  category = "character",
  label    = L["JUNK_LABEL"],
  tooltip  = L["JUNK_TOOLTIP"],
  default  = true,
  options  = {
    { key = "report", label = L["JUNK_OPT_REPORT"], tooltip = L["JUNK_OPT_REPORT_TIP"], default = true },
  },
  Apply    = Apply,
})
