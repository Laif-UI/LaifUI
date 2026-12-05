local addonName, ns = ...

-- Auto Consumables: Retail spells.
-- default = ticked until the player changes it.

local S = {}
ns.ConsumableSpells = S

-- Class self-heals, in the order they are cast.
S.HEAL = {
  { id = 185311, class = "ROGUE",       default = true  }, -- Crimson Vial
  { id = 109304, class = "HUNTER",      default = true  }, -- Exhilaration
  { id = 12975,  class = "WARRIOR",     default = true  }, -- Last Stand
  { id = 19236,  class = "PRIEST",      default = true  }, -- Desperate Prayer
  { id = 322101, class = "MONK",        default = false }, -- Expel Harm
  { id = 122281, class = "MONK",        default = true, twice = true }, -- Healing Elixir (2 charges)
  { id = 108416, class = "WARLOCK",     default = true  }, -- Dark Pact
  { id = 55233,  class = "DEATHKNIGHT", default = false }, -- Vampiric Blood
  { id = 48743,  class = "DEATHKNIGHT", default = false }, -- Death Pact
}

-- Racials. A group is one ability with a spell ID per class: the first known member is cast.
S.RACIAL = {
  { group = { 59545, 59543, 59548, 416250, 121093, 59542, 59544, 370626, 59547, 28880 }, default = true }, -- Gift of the Naaru
  { id = 312411, default = true }, -- Bag of Tricks
}

-- Only usable out of combat: they get their own [nocombat] line, Quiet Contemplation preferred.
S.QUIET_CONTEMPLATION = { id = 461063, default = true }  -- Earthen racial
S.RECUPERATE          = { id = 1231411, default = true } -- not allowed in instanced PvP

-- Mana spells for the Mana macro, best restore first; none ticked by default.
S.MANA = {
  { id = 12051,  class = "MAGE",   default = false }, -- Evocation
  { id = 29166,  class = "DRUID",  default = false }, -- Innervate
  { id = 123040, class = "PRIEST", default = false }, -- Mindbender
  { id = 64901,  class = "PRIEST", default = false }, -- Symbol of Hope
}

-- Talents that shorten a heal's cooldown for good (for the castsequence reset timer).
S.COOLDOWN_TALENTS = {
  [238100]  = { spell = 19236,  seconds = 20 }, -- Angel's Mercy
  [270581]  = { spell = 109304, seconds = 30 }, -- Natural Mending
  [386686]  = { spell = 108416, seconds = 15 }, -- Frequent Donor
  [1266818] = { spell = 48743,  seconds = 30 }, -- Death Defiance
}

S.SOULBURN = 385899                -- Warlock: empowers the next Healthstone
S.HEARTSEEKING_INJECTOR = 452767   -- engineering tinker spell
S.TINKER_SLOTS = { 1, 9, 18 }      -- head, wrist, ranged
