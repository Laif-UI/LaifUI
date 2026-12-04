local addonName, ns = ...
local L = ns.L

-- PvP icons: hide the PvP icon / honor rank badge at the portraits of the player,
-- target and focus frames. Blizzard shows and hides these textures itself
-- (PlayerFrame_UpdatePvPStatus, TargetFrame:CheckFaction); they are only made
-- invisible (alpha 0), so Blizzard's logic, including the PvP flag sound, keeps
-- working unchanged and the secure unit frames stay untainted.

local PLAYER_ICONS = { "PVPIcon", "PrestigePortrait", "PrestigeBadge" }
local TARGET_ICONS = { "PvpIcon", "PrestigePortrait", "PrestigeBadge", "PvpBackgroundIcon" }
local touched = false

local function SetIcons(parent, keys, alpha)
  if not parent then return end
  for _, key in ipairs(keys) do
    local icon = parent[key]
    if icon then icon:SetAlpha(alpha) end
  end
end

-- Target and focus share Blizzard's TargetFrame template.
local function Contextual(frame)
  local content = frame and frame.TargetFrameContent
  return content and content.TargetFrameContentContextual
end

local function Apply(enabled)
  if not enabled and not touched then return end
  local alpha = enabled and 0 or 1
  SetIcons(PlayerFrame_GetPlayerFrameContentContextual and PlayerFrame_GetPlayerFrameContentContextual(), PLAYER_ICONS, alpha)
  SetIcons(Contextual(TargetFrame), TARGET_ICONS, alpha)
  SetIcons(Contextual(FocusFrame), TARGET_ICONS, alpha)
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
