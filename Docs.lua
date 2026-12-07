local addonName, ns = ...

-- Help & Guide: one page in the settings window that explains every module in plain
-- words (texts DOC_<module key> in the locale files; a module without one shows its
-- tooltip). Grouped like the settings, modules A-Z inside a group. A search box jumps
-- to the next entry that contains the word; the "?" on every module card in the
-- settings opens its entry (LaifUI.OpenDocs(key)).

local L = ns.L
local LaifUI = LaifUI

local docPage
local entries, entryByKey = {}, {}

local function JumpTo(y)
  local scroll = docPage.scroll
  -- After the page is shown and its height is known.
  C_Timer.After(0.05, function()
    local range = scroll:GetVerticalScrollRange() or 0
    scroll:SetVerticalScroll(math.max(0, math.min(range, y - 4)))
    scroll.UpdateBar()
  end)
end

function LaifUI.OpenDocs(key)
  if not docPage then return end
  LaifUI.OpenPage(docPage)
  local entry = key and entryByKey[key]
  JumpTo(entry and entry.y or 0)
end

local function Search(text)
  local query = text:lower()
  if query ~= docPage.lastQuery then docPage.lastQuery, docPage.lastIndex = query, 0 end
  -- Next match after the last one, so pressing Enter again walks through all of them.
  for n = 1, #entries do
    local i = (docPage.lastIndex + n - 1) % #entries + 1
    if entries[i].search:find(query, 1, true) then
      docPage.lastIndex = i
      JumpTo(entries[i].y)
      return false  -- keep the text
    end
  end
  LaifUI.Print(string.format(L["DOC_NOT_FOUND"], text))
  return false
end

-- Called by Core.lua once all modules are registered.
function LaifUI.BuildDocs()
  local F = LaifUI.FONTS
  local page = LaifUI.CreatePage(L["DOC_TITLE"])
  docPage = page
  page.navGroup, page.navIndent = "help", 0

  page:Text(L["DOC_INTRO"], { font = F.normal, height = "auto" })
  page:Space(4)
  page:Input(L["DOC_SEARCH"], L["DOC_SEARCH_TIP"], L["DOC_SEARCH_BUTTON"], Search)

  page:Header(L["DOC_BASICS"])
  page:Text(L["DOC_BASICS_TEXT"], { font = F.normal, height = "auto" })
  page:Header(L["DOC_COMMANDS"])
  page:Text(L["DOC_COMMANDS_TEXT"], { font = F.normal, height = "auto" })

  local known, byCategory = {}, {}
  for _, cat in ipairs(LaifUI.CATEGORIES) do known[cat.key] = true end
  for _, def in ipairs(LaifUI.GetModules()) do
    local cat = known[def.category] and def.category or "general"
    byCategory[cat] = byCategory[cat] or {}
    table.insert(byCategory[cat], def)
  end

  for _, cat in ipairs(LaifUI.CATEGORIES) do
    local list = byCategory[cat.key]
    if list then
      table.sort(list, function(a, b) return (a.label or "") < (b.label or "") end)
      page:Header(L[cat.label])
      for _, def in ipairs(list) do
        local text = L["DOC_" .. def.key] or def.tooltip or ""
        local y = page.y
        page:BeginCard()
        local title = page:Text(def.label, { font = F.cardTitle, height = 22 })
        local target = def.page or LaifUI.categoryPages[cat.key]
        if target then
          local link = LaifUI.CreateButton(page.content, L["DOC_TO_SETTINGS"], nil, 20)
          link:SetPoint("RIGHT", title, "RIGHT", 0, 0)
          link:SetScript("OnClick", function() LaifUI.OpenPage(target) end)
        end
        page:Text(text, { font = F.normal, height = "auto" })
        page:EndCard()
        local entry = { y = y, search = ((def.label or "") .. " " .. text):lower() }
        entries[#entries + 1] = entry
        entryByKey[def.key] = entry
      end
    end
  end
end
