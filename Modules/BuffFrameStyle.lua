local addonName, ns = ...
local L = ns.L

-- Buff frame style: the buff and debuff icons at the top right (and weapon enchants) in
-- the Laif UI look: the icon's own frame edge cropped off, a thin black border.
-- Debuffs keep their dispel type color (magic blue, poison green ...) on the thin border:
-- Blizzard's thick colored border is made invisible and its color copied over.
-- Only the look changes (texture crop, alpha, our own border frame); Blizzard's buttons
-- keep working as before (tooltips, right-click to cancel).

local MODULE = "buffFrameStyle"
local CROP = 0.08

local enabled = false
local styled = setmetatable({}, { __mode = "k" })  -- button -> { border }

local function SetLook(button, s)
  local icon = button.Icon
  if enabled then
    icon:SetTexCoord(CROP, 1 - CROP, CROP, 1 - CROP)
  else
    icon:SetTexCoord(0, 1, 0, 1)
  end
  s.border:SetShown(enabled)
  local blizzBorder = button.Border or button.DebuffBorder
  if blizzBorder then blizzBorder:SetAlpha(enabled and 0 or 1) end
  local enchantBorder = button.TempEnchantBorder
  if enchantBorder then enchantBorder:SetAlpha(enabled and 0 or 1) end
end

local function Style(button)
  if type(button) ~= "table" or not button.Icon or button.isAuraAnchor then return end
  local s = styled[button]
  if not s then
    s = {}
    local border = LaifUI.CreateBorder(button, 1)
    border:SetPoint("TOPLEFT", button.Icon, "TOPLEFT", -1, 1)
    border:SetPoint("BOTTOMRIGHT", button.Icon, "BOTTOMRIGHT", 1, -1)
    border:SetFrameLevel(button:GetFrameLevel() + 2)
    border:SetBorderColor(0, 0, 0, 1)
    s.border = border
    -- Debuffs: Blizzard colors its border by dispel type; that color goes on ours.
    local blizzBorder = button.Border or button.DebuffBorder
    if blizzBorder and blizzBorder.SetVertexColor then
      hooksecurefunc(blizzBorder, "SetVertexColor", function(_, r, g, b)
        pcall(border.SetBorderColor, border, r, g, b, 1)
      end)
      if blizzBorder.Hide then
        -- A buff has no border: back to black.
        hooksecurefunc(blizzBorder, "Hide", function() border:SetBorderColor(0, 0, 0, 1) end)
      end
    end
    styled[button] = s
  end
  SetLook(button, s)
end

local function StyleFrame(frame)
  if not (frame and frame.auraFrames) then return end
  for _, button in ipairs(frame.auraFrames) do Style(button) end
end

local function StyleAll()
  StyleFrame(BuffFrame)
  StyleFrame(DebuffFrame)
end

local hookedFrames = {}
local function Hook()
  for _, frame in ipairs({ BuffFrame, DebuffFrame }) do
    if frame and frame.UpdateGridLayout and not hookedFrames[frame] then
      hookedFrames[frame] = true
      hooksecurefunc(frame, "UpdateGridLayout", function(self) if enabled then StyleFrame(self) end end)
    end
  end
end

local events = CreateFrame("Frame")
events:RegisterEvent("PLAYER_LOGIN")
events:RegisterEvent("ADDON_LOADED")
events:SetScript("OnEvent", function(_, event, name)
  if event == "ADDON_LOADED" and name ~= "Blizzard_BuffFrame" then return end
  if enabled then
    Hook()
    StyleAll()
  end
end)

local function Apply(isEnabled)
  enabled = isEnabled
  if enabled then Hook() end
  -- Turned off: what was styled goes back to Blizzard's look.
  if enabled then
    StyleAll()
  else
    for button, s in pairs(styled) do SetLook(button, s) end
  end
end

LaifUI.RegisterModule({
  key      = MODULE,
  category = "interface",
  label    = L["BFS_LABEL"],
  tooltip  = L["BFS_TOOLTIP"],
  default  = true,
  Apply    = Apply,
})
