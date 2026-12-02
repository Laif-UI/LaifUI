local addonName, ns = ...
local L = ns.L

-- Tooltip style
-- * No border: the corner / edge pieces of the tooltip's border (NineSlice) are made
--   invisible, the background stays. Blizzard re-applies the border layout when a
--   tooltip is shown, so it is hidden again on every show.
-- * Flat health bar: the health bar below unit tooltips gets a flat texture instead of
--   the gradient, with a dark background.
-- Only the look of the tooltips is changed (alpha, texture); no tooltip code is touched.

local MODULE = "tooltipStyle"
local TOOLTIPS = { "GameTooltip", "ItemRefTooltip", "ShoppingTooltip1", "ShoppingTooltip2",
  "EmbeddedItemTooltip", "GameTooltipTooltip", "SmallTextTooltip" }
local FLAT = "Interface\\Buttons\\WHITE8X8"

local enabled = false
local hooked = {}
local barTexture        -- Blizzard's health bar texture (to restore)
local barBackground

local function Opt(key)
  return enabled and LaifUI.GetOption(MODULE, key)
end

local function StyleBorder(tooltip)
  local ns9 = type(tooltip) == "table" and tooltip.NineSlice
  if type(ns9) ~= "table" or not ns9.GetRegions then return end
  local alpha = Opt("noBorder") and 0 or 1
  for _, region in ipairs({ ns9:GetRegions() }) do
    if region ~= ns9.Center and region.SetAlpha then region:SetAlpha(alpha) end
  end
end

local function StyleHealthBar()
  local bar = GameTooltipStatusBar
  if not bar or not bar.GetStatusBarTexture then return end
  local tex = bar:GetStatusBarTexture()
  if Opt("flatHealthBar") then
    if barTexture == nil and tex then barTexture = tex:GetTexture() or false end
    bar:SetStatusBarTexture(FLAT)
    if not barBackground then
      barBackground = bar:CreateTexture(nil, "BACKGROUND", nil, -1)
      barBackground:SetAllPoints()
      barBackground:SetColorTexture(0, 0, 0, 0.6)
    end
    barBackground:Show()
  elseif barTexture ~= nil then
    if barTexture then bar:SetStatusBarTexture(barTexture) end
    barTexture = nil
    if barBackground then barBackground:Hide() end
  end
end

local function ApplyAll()
  for _, name in ipairs(TOOLTIPS) do
    local tooltip = _G[name]
    if tooltip and tooltip.HookScript then
      if not hooked[tooltip] then
        hooked[tooltip] = true
        tooltip:HookScript("OnShow", function(self) if enabled then StyleBorder(self) end end)
      end
      StyleBorder(tooltip)
    end
  end
  StyleHealthBar()
end

local loginFrame = CreateFrame("Frame")
loginFrame:RegisterEvent("PLAYER_LOGIN")
loginFrame:SetScript("OnEvent", function(self)
  self:UnregisterAllEvents()
  if enabled then ApplyAll() end
end)

local touched = false
local function Apply(isEnabled)
  enabled = isEnabled
  if not enabled and not touched then return end
  touched = true
  if IsLoggedIn() then ApplyAll() end
end

LaifUI.RegisterModule({
  key      = MODULE,
  category = "interface",
  label    = L["TT_LABEL"],
  tooltip  = L["TT_TOOLTIP"],
  default  = true,
  options  = {
    { key = "noBorder",      label = L["TT_OPT_BORDER"], tooltip = L["TT_OPT_BORDER_TIP"], default = true },
    { key = "flatHealthBar", label = L["TT_OPT_BAR"],    tooltip = L["TT_OPT_BAR_TIP"],    default = true },
  },
  OnOptionChanged = function() if enabled then ApplyAll() end end,
  Apply    = Apply,
})
