# Laif UI

## 1.29.0 (2026-12-07)

New:
- Settings: clearer menu - bigger category heads with lines between them, pages indented
  below their category, a short description on every module card and a new category
  "Bars & Frames" (action bar texts and cooldowns, nameplate stacking, personal resource
  display, group sort).
- Help & Guide (English and German): every module explained, all chat commands, a search
  and a "?" on every module card that opens its entry.
- Important Debuffs (replaces the Debuff Blacklist): a second debuff bar with only boss /
  dungeon mechanics (red timer) and debuffs your group can dispel, up to 60 seconds long.
  Blizzard's debuff bar keeps showing everything. The Deserter icon over the queue eye
  moved here. (WoW doesn't let addons filter player debuffs by name in combat.)
- Talent window: check box "Shared action bars for all loadouts" (per character, off by
  default) sets all loadouts of all specs to the same action bars, new ones too.
- Boss abilities timeline (Tweaks): bigger icons and the spell name in the last 5 seconds.
- Minimap: middle click opens the calendar.
- Chat: names without realm; "No timestamps" (Blizzard's setting, also in instances)
  replaces the 24-hour timestamps. Note: timestamps are now off by default; turn the
  option off to get your own format back.
- Group Sort: "Tank on top, then you" (the default in dungeons).

Changes:
- CVar profiles: PvP values only in arenas, battlegrounds and with War Mode on in the
  open world; PvE values everywhere else.
- Minimap: clock and coordinates in the color of the zone name; coordinates only while
  the mouse is over the map, closer to the clock; difficulty below the zone name.
- Chat messages of Laif UI start with "Laif UI:".

Fixes:
- Tooltip Style: error on forbidden tooltips.
- Buffs on the Character: error with secret aura keys.
- Group Sort: frames were not sorted again after a death.
- Minimap: error in instances where the zone name is secret; coordinates could sit on
  the clock right after login.

## 1.28.0 (2026-12-06)

New:
- Skip cutscenes in dungeons and raids (Tweaks): in-game cinematics and movies end right
  away, as if you pressed Escape and "Yes" - only ones the game lets you skip.
- XP and honor bars on hover (Tweaks): invisible until the mouse is over them.
- Chat: short channel names (P, PL, R, RL, I, IL, G, O, 2 instead of [2. Trade]) and
  24-hour timestamps without colon (1345). Names keep their brackets again.
- Debuff Blacklist: Deserter is on the list by default and shows see-through with its time
  left over the queue eye instead (not in instances).

Changes:
- Minimap: the clock sits on the bottom edge, the coordinates above it (no empty line in
  instances, where there are no coordinates).
- Debuff Blacklist: listed debuffs are also found in battlegrounds and arenas.
- "PvP CVars loaded" only shows when the profile really switches, not on every login.

Fixes:
- Buffs on the Character: errors in PvP combat when WoW keeps parts of an aura update secret.
- Group Finder Info: error when a listing is partly secret.
- Consumables: "You already have your own macro called AutoHeal" for Laif UI's own macro.
- Key Timer: Blizzard's objectives came back after a cutscene during the key.

## 1.27.0 (2026-12-05)

New:
- Group Sort: Blizzard's (raid style) party frames sorted in arena, dungeons and other
  groups - you on top, in the middle or at the bottom, the others by role or in Blizzard's
  order. Sorted out of combat (WoW protects the frames in combat).
- Macro placeholders: write [@tank], [@healer], [@dps1-3] or [@frame1-5] in a macro and
  Laif UI fills in the right unit (party2 ...) whenever the group changes; "none" if there
  is nobody, so [@tank,exists] simply falls through.
- Cooldown Pulse whitelist: only listed abilities pulse, by default your class's movement
  abilities (e.g. Disengage, Aspect of the Cheetah). Add more by spell ID or name, remove
  defaults, restore them with one click. Replaces the "Never pulse" list.

Changes:
- Buffs on the Character work in combat and in PvP: your own casts (Camouflage, Sprint ...)
  are followed to their buff, with timer, and it goes when the buff ends or breaks.
  Buffs from talents follow their cast (Disengage -> Posthaste, Power Word: Shield -> Body
  and Soul). Buffs that ran before combat stay until they end.
- Action Bar Cooldowns: abilities with charges show the recharge time as soon as a charge
  is used (Blizzard shows no number there), with the red last seconds; never two numbers.

Fixes:
- The Character Panel had the Cooldown Pulse's name and description in the module list.

## 1.26.0 (2026-12-05)

New:
- Recommended CVars (PvE / PvP): best-practice game settings, switched by content - PvP
  values in the open world and PvP instances, PvE values in dungeons, raids, scenarios
  and delves, with a chat line on each switch. Your own values are saved per character
  and come back with "Reset". All values with tooltips on the settings page, incl. the
  loss of control alerts and the smart targeting key.
- Defensive Display: one placeable icon with your strongest active defensive and its
  remaining time (immunity > external > own big defensive), opacity, exact X / Y.
- Loss of Control: WoW's stun / fear / silence alert in the Laif UI look (no dark
  background), scalable, docked above the Defensive Display or placed freely.
- Buffs on the Character: a row near your character with stealth / invisibility, movement
  speed buffs and buffs you add, with remaining time.
- Cooldown Pulse: an ability's icon flashes near your character when it is ready again.
- Action Bar Cooldowns: the last seconds (3 s, adjustable) of a cooldown on the action
  bars as a bigger red number, whole seconds by default.
- IDs in tooltips: spell, aura, item, NPC, currency, mount, toy, achievement and quest IDs,
  small and faint next to the name; action bar tooltips also show the keybind, macros a
  red "m".
- Buff icons in the Laif UI look: cropped icons with a thin black border, debuffs keep
  their dispel type color.

Changes:
- Chat messages without the "Laif UI:" prefix.

## 1.25.1 (2026-12-05)

Fixes:
- Auto Consumables never overwrites your own macros any more. Its macros are now called
  AutoHeal, AutoMana, AutoFood, AutoDrink, AutoBandage and AutoManaGem; Laif UI only edits
  or deletes a macro it made itself (its content is remembered). A macro of yours with one
  of these names is left alone, with a chat note.
- Laif UI's earlier macros ("LaifHeal" ..., and "Heal" ... of 1.25.0 if they hold nothing
  but Laif UI's lines) are renamed, so they stay on the action bars.

## 1.25.0 (2026-12-05)

New:
- German translation for German clients (all texts, menus and messages).
- Settings menu rebuilt with own widgets in the Laif UI look (no Blizzard templates
  left): switches, sliders, dropdowns, buttons, cards per module.
- Profession Knowledge is now "Knowledge Hunt": its panel has the Laif UI look, with a
  settings button in the title bar.

Changes:
- Minimap button: left click opens the Laif UI settings, right click the Knowledge Hunt
  panel.
- New defaults (current settings of the author): arena frames scale and position, spell
  history position and direction, key timer position, cursor ring, cooldown display
  spacing and zoom, only the Heal macro on by default.
- Debuff Blacklist: all 10-minute lockout debuffs of Bloodlust, Heroism, Time Warp,
  Primal Rage, Fury of the Aspects, drums and Ancient Hysteria are on the list (added
  once to existing lists too).
- Damage meter: the ability breakdown (click on a name) shows without Blizzard's frame.
- Auto Consumables macros are called Heal, Mana, Food, Drink, Bandage and ManaGem (old
  "Laif..." macros are renamed and stay on the action bars).
- Tooltip borders are removed from every tooltip (minimap buttons, addons, ...).
- Key Timer: "Reset position" puts it back to its default position.

Fixes:
- Interrupt colors: the cast bars could stay grey after your interrupt was ready again.
- Knowledge Hunt: professions are recognized in every client language.
- Character panel: long enchant names are never cut inside a letter (umlauts).
- Keystone short names of dungeons with umlauts in their name.
- Damage meter title bar fades smoothly after a pause.

Performance:
- Interrupt color worked out once for all cast bars (no cooldown event per module).
- Fewer per-frame updates in the damage meter fader, spell history, cursor ring and
  cooldown display warnings; no garbage per tick.
- Less state written onto Blizzard's frames (taint safety).

## 1.24.1 (2026-12-05)

Changes:
- Author shown in the addon list: "Laifo - the Boss - Heffernan".
- Releases are named after the version only (v1.24.1.zip), so WowUp shows a shorter
  version.

## 1.24.0 (2026-12-05)

New modules:
- Arena Frames (PvP): own enemy frames for arena1-3 in the Laif UI look (Blizzard's
  arena frames are hidden in arenas): spec icon, health in class color, trinket, DR,
  cast bar with interrupt colors (green = your kick is ready, grey = on cooldown,
  darkened = can't be interrupted, red frame on important casts), target / focus
  borders, dampening. Trinket used: flash and a spoken "Trinket" (or a sound).
  Left click targets, right click focuses. Size, spacing, scale, test mode and
  position in the settings (or /larena, /larena reset, /larena voice).
- Enemy Cast Bars & Nameplates (PvP): interrupt colors on the cast bars of target,
  focus and enemy nameplates; arena numbers 1 / 2 / 3 on the nameplates of arena
  opponents; enemy totems and minions show their important effect as a big icon.
- PvP Helper: match result in chat (win / loss, rating change, MMR), session stats
  per bracket and comp history for rated 2v2 / 3v3 (/lpvp, /lpvp comps); checks at
  queue pop (empty PvP talent slots, non-PvP loadout, no PvP trinket); gate countdown
  down to 11 s, Blizzard's timer bar hidden; objective tracker hidden in arenas;
  /gg surrenders the arena.
- Tweaks (General): smart targeting (the "Target Nearest Enemy" key targets only
  players in PvP), red error spam filtered, no hit numbers on the player / pet
  portraits, class icon portraits.

Changes:
- Settings: one page per category (General, Interface, Combat, Dungeons, PvP,
  Character), module pages listed below their category; sliders and buttons for
  options.
- New Laif UI icon.
- Minimap: calendar and tracking icons hidden (click the clock for the calendar, it
  turns yellow on pending invites; right click the map for tracking); clock above
  the coordinates; the zone name no longer blocks clicks on minimap buttons next to
  it. The 110 % map size option is removed.
- Bags: the upgrade track letter sits on the item level line, "PvP" above it.
- Queue Timer: queue pop also flashes the taskbar icon and plays its sound while
  WoW is in the background (option).

## 1.23.0 (2026-12-04)

Changes:
- Bags / Character Panel: PvP gear is marked with a red "PvP" above the upgrade track
  letter.
- Minimap: the instance difficulty banner is hidden; the difficulty follows the zone
  name instead, e.g. "(HC)", "(M)", "(M+12)", "(LFR)" (option). Zone name smaller,
  clock a bit higher, coordinates a bit lower.

## 1.22.0 (2026-12-04)

New module:
- Minimap layout: the bar above the minimap is gone and the map moves up. The zone
  name sits at the top inside the map; calendar, tracking and mail are stacked in its
  top right corner with the clock left of the calendar; the player coordinates are at
  the bottom inside the map. Clock and coordinates are small with a black outline. The
  addon compartment button is hidden. Optional: map at 110 % (off by default).

Changes:
- Chat: names without brackets ("Charx says: hi"); chat bubbles without border (both
  optional, outside instances only where WoW keeps things secret).
- PvP icons: also hidden at the target and focus portraits.
- Cooldown Display: tracked bars use the dark background without Blizzard's frame by
  default.
- Dark Theme: the backpack button keeps its own colors.

## 1.21.0 (2026-12-04)

New modules:
- Auto Repair: repairs everything at merchants, with guild funds first if allowed
  (optional), with a chat report. Hold Shift to skip.
- Mythic+ Helper: puts your keystone into the Font of Power, posts your new keystone in
  party chat after the run (once chat is no longer locked), and warns at the Font of
  Power / on ready checks in dungeons when an item is below 30% durability.
- Chat Copy: web addresses in chat become clickable and open in a copy window; a button
  in the corner of each chat window (only visible while the mouse is over the chat) and
  `/lcopy` show the chat text for copying.

Changes:
- Tooltip: item level of players in brackets behind the name. Other players are inspected
  on mouseover out of combat; their last level is saved (60 days, at most 20,000 players)
  and shown at once, refreshed after 5 minutes.
- Tooltip: player name and class line in class color; "Alliance" / "Horde" line in the
  faction color.
- Character Panel (and inspect): upgrade track letter on the items, as in the bags.
- Bags and Character Panel: track letters colored by track (Explorer grey ... Myth
  orange); crafted gear shows its crafting quality icon instead.
- LaifHeal: the sequence resets when a spell is ready again (on by default). The
  Healthstone fallback for a Warlock in the group (1.19.2) is removed - it showed a
  question mark and did not work reliably.

Fixes:
- Character Panel: error on inspect (InspectPaperDollFrame_SetLevel no longer exists).
- Damage Meter / Cooldown Display: "secret number" errors from the backdrop border;
  borders are now plain edge textures.
- Spell History: no more question-mark icons and passive spells.

## 1.20.7 (2026-12-02)

- Checked against WoW 12.1.7 (build 71240).
- Key Timer: the preview could not be moved - it was put back on the tracker 10 times a
  second while dragging. The position is now saved where you drop it.
- Class Reminders / Spell History: use C_SpellBook.IsSpellKnown and
  C_PaperDollInfo.GetTemporaryEnchantmentInfo instead of IsPlayerSpell /
  GetWeaponEnchantInfo, which are only deprecated wrappers in WoW 12.

## 1.20.6 (2026-12-01)

- Debuff Blacklist: blacklisted debuffs showed up again in combat. What was learned out of
  combat was thrown away after every fight and not used when WoW refuses the aura query.
  Now every debuff is learned whenever it can be read and stays hidden in later fights.

## 1.20.5 (2026-12-01)

- Bags: keystone short names Den of Nalorakk = DEN, Altar of Fangs = ALTAR.

## 1.20.4 (2026-12-01)

- Dark Theme: the parchment of NPC dialogs and quest windows stays light, so the dark
  text is easy to read again.

## 1.20.3 (2026-12-01)

- Bags: keystone short name for The Stonecore (SC), new in the Midnight Season 3 pool.

## 1.20.2 (2026-12-01)

- Bags: keystones also show the dungeon short name at the top (e.g. ARAK, FLOOD), where
  BoE / WuE are on other items.

## 1.20.1 (2026-12-01)

- Spell History: icons showed nothing - a new icon was removed again in the frame it was
  cast in (fade-in started at 0).
- Channel Ticks: error in combat ("arithmetic on a secret number value"): haste is secret
  in combat in WoW 12. The tick interval now comes from the channel duration (hasted too,
  not secret) and the unhasted duration (learned out of combat, else the game data).

## 1.20.0 (2026-12-01)

- New module **Key Timer** (Dungeons) with its own page: a Mythic+ timer in place of the
  objective tracker - key level, dungeon, affixes, timer with a bar and the +3 / +2 marks
  and the time left for each, deaths and the time they cost, bosses with kill times, enemy
  forces in percent and count. Blizzard's tracker fades out during the key. Unlock for a
  preview and to move it; scale, width, background, bar texture.

## 1.19.2 (2026-12-01)

- LaifHeal: with a Warlock in the group and no Healthstone in your bags, the Healthstone is
  kept at the end of the macro. Macros cannot change in combat, so stones handed out
  mid-fight now work right away instead of only after combat.

## 1.19.1 (2026-11-30)

- Cooldown Manager, last seconds: separate size for the red number on abilities (default
  18) and on buffs / DoTs (stays 24).

## 1.19.0 (2026-11-30)

- New module **Class Reminders** with its own page: big pulsing warnings when something
  your class / spec needs is missing - Shadowform (Shadow), Moonkin Form (Balance), Cat /
  Bear Form in combat (Feral / Guardian), the raid buff you can cast, Rogue poisons,
  Shaman weapon imbues, pet (Hunter, Warlock, Unholy). Not while dead, mounted, on a taxi
  or in a vehicle; buffs / poisons / pets out of combat and not while resting.

## 1.18.1 (2026-11-30)

- Cooldown Display, last seconds: fixed - Essential / Utility icons showed no timer at all.
  The red number now follows what the icon shows (spell cooldown, charge recharge or the
  aura the spell applied), and Blizzard's timer can no longer be hidden by an empty
  duration. New command /lcdwarn lists what it sees on the Essential icons.

## 1.18.0 (2026-11-30)

- Cooldown Display: **last seconds** - from 3 s (adjustable, 1 - 10) the cooldown timer of
  abilities becomes a bigger red number with one decimal place (font size adjustable).
  Buffs / DoTs turn red when the pandemic window starts (refreshing loses no time from
  then on). Works with WoW's secret combat values through Blizzard's duration objects and
  color curves.
- New module **Tooltip style** (on by default): tooltips without border, the health bar
  below unit tooltips flat (no gradient) on a dark background. Each part toggleable.

## 1.16.2 (2026-11-30)

- Cooldown Display: keybind texts on the Cooldown Manager icons are now off by default
  (like on the action bars); they can still be turned on on the Cooldown Display page.

## 1.16.1 (2026-11-30)

- Cursor & Crosshair: the character cross sits fixed at the exact screen center (where the
  camera keeps the character, like EllesmereUI); the height offset is gone, only the look
  can be set. New defaults: 40 px lines crossing without a gap.

## 1.16.0 (2026-11-30)

- New module **Spell History** (like TrufiGCD) with its own page: your last spells as a
  row of icons that slide in, move along and fade out. Unlock and drag the row anywhere,
  direction right / left / up / down, 1 - 12 icons, icon size, spacing, how long icons
  stay, only in combat, only known spells, own ignore list.

## 1.15.0 (2026-11-30)

- New module **Cursor & Crosshair** with its own page: a ring around the mouse cursor
  (size, thin / medium / thick, color, opacity, only in combat, hidden while turning the
  camera) and a cross at the character's position (size, line thickness, gap, height
  offset, color, opacity, black outline, only in combat).

## 1.14.1 (2026-11-30)

- Channel ticks: tick intervals taken from the WoW 12.1.5 game data. Fixed: Mind Flay:
  Insanity (0.375 s), Ray of Frost (0.5 s). New: Penance, Divine Hymn, Spinning Crane Kick,
  Arcane Missiles, Tranquility, Rapid Fire. Removed: Fists of Fury (its game timer is not
  the visible hits).

## 1.14.0 (2026-11-30)

- "Disintegrate ticks" is now **Channel ticks**: tick marks on the player cast bar for the
  channeled spells of your class (checked at login): Priest Mind Flay, Mind Flay:
  Insanity, Void Torrent; Evoker Disintegrate (with chaining, as before); Warlock Drain
  Life, Health Funnel; Monk Fists of Fury, Crackling Jade Lightning, Soothing Mist; Mage
  Ray of Frost. Haste is included, longer channels (talents) get more ticks. Chaining is
  recognized for every spell: when WoW carries the remaining time over into the recast,
  the first tick is the one that was due next. Settings are
  carried over.

## 1.13.0 (2026-11-30)

- New module **Disintegrate ticks (Evoker)** (category Combat): Devastation and
  Preservation see the damage ticks of Disintegrate on the player cast bar (also the one
  at the personal resource display), so chaining is easy to time. 4 / 5 ticks with Azure
  Celerity, Natural Convergence and haste included, chained channels keep the tick that
  was due next. Optionally in class color. Tick logic after "DisintegrateTicks" by
  ljosberinn (MIT).

## 1.12.1 (2026-11-29)

- Dark Theme: fixed a Lua error at login when Blizzard loads a window (e.g. the spellbook)
  during login. The bag buttons of the bag bar are tinted too.
- Action bar texts: keybinds on the pet bar and the stance bar are hidden too.
- Damage Meter: spec / class icons square with a thin frame (default) or round with a ring
  in the class color.

## 1.12.0 (2026-11-29)

- Damage Meter: the title bar (window title, timer, buttons) is hidden and fades in on
  mouse-over. Own page with bar options: bar texture, dark even background instead of
  Blizzard's shadow, thin black border.
- New module **Action bar texts** (on by default): hides the keybind text and the macro
  names on the action buttons, each toggleable.

## 1.11.0 (2026-11-29)

- New module **Dark Theme** with its own page: Blizzard's windows (character, bags, bank,
  merchant, mail, group finder, game menu, popups, map, spellbook / talents, collections,
  professions, ...) get dark borders, backgrounds and tabs. Style dark or class color,
  border and background brightness. Only Blizzard's own textures are tinted: no
  performance cost.

## 1.10.0 (2026-11-29)

- Settings in an own window: movable (drag the title bar), resizable (bottom right corner),
  position and size are saved. The pages are listed on the left. Opens with /laifui (again
  closes it) or Esc; Esc > Options > AddOns > Laif UI has a button that opens it. The game
  stays visible, so changes (e.g. to the cooldown bars) can be seen right away.

## 1.9.0 (2026-11-29)

- Cooldown Display: settings for the **buff bars** of the Cooldown Manager: gaps of hidden
  bars close up, spacing, bar height, square icons (zoom, border), bar texture, dark or no
  background, class color, hide the spark, name / timer font sizes.
- Group Finder Info: "(Mythic Keystone)" behind the dungeon name is shortened to "(M+)"
  (option).

## 1.8.0 (2026-11-29)

- New module **Nameplate Stacking** with its own page: stack enemy / friendly nameplates,
  vertical and horizontal spacing, stacking speed and keeping plates inside the top screen
  edge (WoW CVars). The previous values are restored when the module is turned off.

## 1.7.1 (2026-11-29)

- Group Finder Info: larger, sharper spec icons; the leader crown sits higher.

## 1.7.0 (2026-11-29)

- New module **Group Finder Info** (Premade Groups, dungeons): spec icons with a ring in the
  class color instead of the class icons, the group leader marked with a crown and the
  leader's Mythic+ rating next to the members. Each part toggleable.

## 1.6.1 (2026-11-29)

- Bag Item Info: the upgrade track is only its first letter (e.g. "C" = Champion, "M" = Myth),
  so it no longer covers the item level.

## 1.6.0 (2026-11-29)

- Chat Reskin: tab names are hidden and fade in while the mouse is over the chat (option).
- Chat Reskin: the chat button bar (channels button, chat menu button, voice buttons) is
  removed (option).
- New module **Bag Item Info**: item level of gear, binding of unbound items (BoE / BoU /
  WuE), upgrade track (e.g. "H 3/6") and keystone level on the items in the bags and the
  bank. Each part toggleable.
- New module **Auto Sell Junk**: sells all gray items when a merchant opens (Shift skips it),
  chat line with the gold earned.

## 1.5.3 (2026-11-28)

- Debuff Blacklist: fixed a Lua error in combat ("Auras cannot be accessed when secret").
  While WoW keeps auras secret (combat, encounters, Mythic+, PvP) they are no longer
  queried; such debuffs stay visible until they can be read again. Adding a spell ID that
  WoW keeps secret in combat shows a note.
- Auto Consumables: a refused buff query in a restricted situation no longer raises an error.

## 1.5.2 (2026-11-28)

- Auto Consumables: the macros are shown as icons on the settings page and can be dragged
  from there onto the action bars (or clicked and then placed). The icon shows what the
  macro currently uses; macros that are off or not created yet are grayed out.

## 1.5.1 (2026-11-28)

- Profession Knowledge: exact treasure positions. In range of a treasure WoW's exact
  position is read, the pin and the waypoint move there and the position is saved
  account-wide, so it is exact on all characters from then on.
- Profession Knowledge data: coordinates with two decimals; quest IDs of "Leftover
  Sanguithorn Pigment" and "Intrepid Explorer's Marker" were swapped (collecting one
  marked the other); "Star Metal Deposit" moved to Slayer's Rise (moved by Blizzard).

## 1.5.0 (2026-11-28)

- New module **Cooldown Display**: Blizzard's Cooldown Manager with centered icons without
  gaps, square icons (zoom, border), timer / count font sizes, keybind text, fade out of
  combat and hide while mounted. Own settings page.
- New module **Error Log** (category General): catches Lua errors and blocked actions,
  merges duplicates, chat notice, window with copyable text (`/lerr`), last 5 sessions.
- The profession module is now called **Profession Knowledge**, slash command `/lpk`
  (settings are carried over).
- The consumable macros are now called LaifHeal, LaifMana, LaifFood, LaifDrink,
  LaifBandage and LaifManaGem.

## 1.4.0 (2026-11-28)

- Fixed: the first time a Laif UI settings page was opened its checkboxes were all empty
  (the page only refreshed from the second time on).
- Main page sorted into categories (Interface, Combat, Dungeons & Queues, Character &
  Professions) and scrollable.
- New module **Chat Reskin**: chat tabs without background textures, chat input box without
  background, social (Quick Join) button removed - each part toggleable.
- New module **Hide PvP icon at the player portrait** (PvP / honor rank symbol).
- New module **Personal Resource Display** with its own page: bar background removed, bar
  texture selectable (built-in + LibSharedMedia), optional size override (width, health /
  power bar height, scale; applied after combat if changed in combat), optional own bar
  texts (format, font size; secret-value safe).
- New module **Debuff Blacklist** with its own page: debuffs on the list (spell ID or name)
  are hidden in the debuff frame, the others close the gap. Add by input or Alt + right-click
  on a debuff. Debuffs whose ID and name WoW hides from addons in combat stay visible.
- Settings pages support sliders, dropdowns and text input.

## 1.3.0 (2026-11-28)

- The profession module (now **Profession Knowledge**) is part of Laif UI: on/off switch on
  the main page, own settings page, settings saved account-wide in LaifUIDB. While off it
  shows no pins, no minimap button and listens to no events. Collection panel of treasures
  and knowledge books, world map / minimap pins with waypoints, map filter entries.

## 1.2.1 (2026-11-28)

- Own icon (addon list, settings) and the name "Laif UI" in blue in the WoW settings.
- A module that runs into an error no longer stops the modules after it.
- Queue Timer: a dungeon and a PvP invite open at the same time both get their countdown
  and their own 5-second warning.
- Dungeon Teleports: no longer relies on the deprecated IsSpellKnown / IsPlayerSpell
  globals (only present with the deprecation fallbacks CVar).
- Auto Consumables: the heal macro never exceeds WoW's 255 characters (entries are
  dropped from the end instead of the macro being cut mid-entry); macros are not rewritten
  repeatedly if WoW normalizes their text; Soulburn only with a Healthstone still in.
- Character Panel: the inspect window no longer shows your own durability.
- Damage Meter Reskin: while off it no longer touches Blizzard's windows at all.

## 1.2.0 (2026-11-28)

- New module **Auto Consumables**: keeps macros for heals, mana, food, drink, bandages and
  mana gems up to date. Own settings page with a live preview, every macro can be turned
  off (deletes it), Healthstones and potions can be turned off separately, buff food can be
  limited to the stats you want. Macros are only rewritten when their text changes;
  optional features only listen to events while they are on; buff checks are skipped in
  combat.
- New module **Character Panel**: item level, enchants, gems, durability and wrong-stat
  markers on the character and inspect frames, every part toggleable. Identical items in
  two slots both update, one cached tooltip scan per item, inventory changes are batched.
- Settings sub-pages for modules with many settings.
- Old saved data from an earlier, unrelated "LaifUI" addon is cleared once.

## 1.1.0 (2026-11-28)

- New module **Queue Timer**: countdown on dungeon finder and PvP invites, wait time in
  chat, pop sound, 5-second warning, hides other timer bars. Sub-options can be toggled
  individually.
- New module **Mythic+ Dungeon Teleports**: click a dungeon portrait in the Mythic+
  Dungeons window to teleport there.
- Options page: sub-options per module, grayed out while the module is off.

## 1.0.0 (2026-11-28)

- Laif UI core with the "Laif UI" options page (`/laifui`).
- Module **Blizzard Damage Meter Reskin**: no title bar background, windows at 60% opacity.
