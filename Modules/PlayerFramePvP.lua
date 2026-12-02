local addonName, ns = ...
local L = ns.L

-- Player Frame: hide the PvP icon / honor rank badge at the player portrait.
-- Blizzard shows and hides PVPIcon, PrestigePortrait and PrestigeBadge itself
-- (PlayerFrame_UpdatePvPStatus); they are only made invisible (alpha 0), so
-- Blizzard's own logic, including the PvP flag sound, keeps working unchanged.

local ICONS = { "PVPIcon", "PrestigePortrait", "PrestigeBadge" }
local touched = false

local function Apply(enabled)
  if not enabled and not touched then return end
  local contextual = PlayerFrame_GetPlayerFrameContentContextual and PlayerFrame_GetPlayerFrameContentContextual()
  if not contextual then return end
  for _, key in ipairs(ICONS) do
    local icon = contextual[key]
    if icon then icon:SetAlpha(enabled and 0 or 1) end
  end
  touched = enabled
end

LaifUI.RegisterModule({
  key      = "playerPvPIcon",
  category = "interface",
  label    = L["PVP_LABEL"],
  tooltip  = L["PVP_TOOLTIP"],
  default  = true,
  Apply    = Apply,
})
