local addonName, ns = ...
local L = ns.L

-- Auto Repair: when a merchant who can repair opens, all items are repaired,
-- with guild funds first if that option is on and the guild allows enough.
-- Holding Shift while opening the merchant skips it (like Auto Sell Junk).

local MODULE = "autoRepair"

local enabled = false

-- Gold the player may still take from the guild bank for repairs.
local function GuildRepairAllowed(cost)
  if not (IsInGuild() and CanGuildBankRepair and CanGuildBankRepair()) then return false end
  local limit = GetGuildBankWithdrawMoney()
  return limit == -1 or limit >= cost  -- -1: no limit (guild master)
end

local events = CreateFrame("Frame")
events:SetScript("OnEvent", function()
  if not enabled or IsShiftKeyDown() or not CanMerchantRepair() then return end
  local cost, canRepair = GetRepairAllCost()
  if not canRepair or cost <= 0 then return end

  local report = LaifUI.GetOption(MODULE, "report")
  if LaifUI.GetOption(MODULE, "guild") and GuildRepairAllowed(cost) then
    RepairAllItems(true)
    if report then LaifUI.Print(string.format(L["REP_GUILD"], GetMoneyString(cost, true))) end
  elseif GetMoney() >= cost then
    RepairAllItems(false)
    if report then LaifUI.Print(string.format(L["REP_DONE"], GetMoneyString(cost, true))) end
  else
    LaifUI.Print(string.format(L["REP_NO_MONEY"], GetMoneyString(cost, true)))
  end
end)

local function Apply(isEnabled)
  enabled = isEnabled
  if enabled then events:RegisterEvent("MERCHANT_SHOW") else events:UnregisterAllEvents() end
end

LaifUI.RegisterModule({
  key      = MODULE,
  category = "character",
  label    = L["REP_LABEL"],
  tooltip  = L["REP_TOOLTIP"],
  default  = true,
  options  = {
    { key = "guild",  label = L["REP_OPT_GUILD"],  tooltip = L["REP_OPT_GUILD_TIP"],  default = true },
    { key = "report", label = L["REP_OPT_REPORT"], tooltip = L["REP_OPT_REPORT_TIP"], default = true },
  },
  Apply    = Apply,
})
