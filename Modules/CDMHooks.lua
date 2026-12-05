local addonName, ns = ...

-- Shared access to WoW's Cooldown Manager item frames (the icons of the Essential /
-- Utility cooldown bars and the tracked buffs). Modules register a function that is
-- called once for every item frame, including frames the Cooldown Manager creates later.
-- In combat WoW doesn't let addons read auras or cooldowns, but the Cooldown Manager
-- itself is Blizzard code: hooking what it does tells us which spell is active / ready.

local VIEWERS = { "EssentialCooldownViewer", "UtilityCooldownViewer", "BuffIconCooldownViewer", "BuffBarCooldownViewer" }

local callbacks = {}
local seen = setmetatable({}, { __mode = "k" })  -- item -> viewer name

local function Visit(viewer, name)
  local pool = viewer.itemFramePool
  if not (pool and pool.EnumerateActive) then return end
  for item in pool:EnumerateActive() do
    if not seen[item] then
      seen[item] = name
      for _, fn in ipairs(callbacks) do fn(item, name) end
    end
  end
end

local installed = false
local function Install()
  if installed or not _G[VIEWERS[1]] then return end
  installed = true
  for _, name in ipairs(VIEWERS) do
    local viewer = _G[name]
    if viewer then
      hooksecurefunc(viewer, "Layout", function() Visit(viewer, name) end)
      Visit(viewer, name)
    end
  end
end

-- fn(item, viewerName) for every Cooldown Manager item frame, now and later.
function LaifUI.OnCooldownManagerItem(fn)
  callbacks[#callbacks + 1] = fn
  for item, name in pairs(seen) do fn(item, name) end
  Install()
end

-- The spells of an item: override spell (talent / form version) and base spell.
function LaifUI.CooldownManagerItemSpells(item)
  local id = item.cooldownID
  if id == nil or (issecretvalue and issecretvalue(id)) then return end
  local info = C_CooldownViewer and C_CooldownViewer.GetCooldownViewerCooldownInfo(id)
  if not info then return end
  return info.overrideSpellID, info.spellID
end

local events = CreateFrame("Frame")
events:RegisterEvent("PLAYER_LOGIN")
events:RegisterEvent("ADDON_LOADED")
events:SetScript("OnEvent", function(_, event, name)
  if event == "ADDON_LOADED" and name ~= "Blizzard_CooldownViewer" then return end
  Install()
end)
