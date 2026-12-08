local _, ns = ...

-- Target Finder's page: search, the find list and what to pick from, with the settings
-- underneath, in one column centred on the page. It is built into the panel OneForAll hands
-- over (Host.lua), so it is one card in OneForAll's window; without OneForAll, into a window
-- of our own. The page scrolls when it's taller than the space it's given.
--
-- The magnifying glasses that target one mob are secure buttons, and a frame holding
-- secure buttons can't be shown, hidden or moved in combat. OneForAll's window must stay
-- free to do all three, so they are children of UIParent laid over the page's rows.

local module = ns.finder
local MAX_TARGETS = 5
local LIST_ROWS = 10
local SEARCH_LIMIT = 40
local ROW_HEIGHT = 20
local COLUMN = 280        -- the width of the column the finder and the settings share
local FINDER_HEIGHT = 470 -- down to the foot of the macro, share and clear buttons
local OFF_HEIGHT = 32     -- the note standing in for the finder while Target Finder is off
local TOP_PAD = 12
local GAP = 24            -- between the finder and the settings
local SCROLL_MARGIN = 26  -- either side of the column's view, so the scroll bar fits and it stays centred

local function Label(parent, text, template)
  local fs = parent:CreateFontString(nil, "ARTWORK", template or "GameFontHighlight")
  fs:SetText(text)
  fs:SetJustifyH("LEFT")
  return fs
end

local function Tip(frame, title, text)
  frame:SetScript("OnEnter", function(self)
    GameTooltip:SetOwner(self, "ANCHOR_TOP")
    GameTooltip:AddLine(title)
    if text then GameTooltip:AddLine(text, 1, 1, 1, true) end
    GameTooltip:Show()
  end)
  frame:SetScript("OnLeave", function() GameTooltip:Hide() end)
end

local page            -- the frame the page is built in, once built
local viewport        -- the scroll frame the page is drawn in
local targetRows = {}
local Refresh         -- redraws the page; nil until it's built

-- Whether a row is inside the scrolled view. The glasses aren't clipped by the scroll frame
-- (they belong to UIParent), so one over a row scrolled out of sight must be hidden.
local function InView(row)
  if not viewport then return true end
  local top, bottom = row:GetTop(), row:GetBottom()
  local viewTop, viewBottom = viewport:GetTop(), viewport:GetBottom()
  return top ~= nil and bottom ~= nil and viewTop ~= nil and viewBottom ~= nil
    and top <= viewTop + 1 and bottom >= viewBottom - 1
end

---------------------------------------------------------------------------
-- Magnifying glasses: one secure button per row of the find list
---------------------------------------------------------------------------

local findButtons = {}
for i = 1, MAX_TARGETS do
  local find = CreateFrame("Button", "OneForAllTargetFinderRowButton" .. i, UIParent, "SecureActionButtonTemplate")
  find:SetSize(ROW_HEIGHT, ROW_HEIGHT)
  find:SetFrameStrata("DIALOG")
  find:RegisterForClicks("AnyUp", "AnyDown")
  -- Runs a macro of its own, written for this mob as the click lands.
  find:SetAttribute("type1", "macro")
  find:SetAttribute("macro", module.SOLO_MACRO_NAME)
  find:SetScript("PreClick", function(self) module:Solo(self.name) end)
  local icon = find:CreateTexture(nil, "ARTWORK")
  icon:SetSize(14, 14)
  icon:SetPoint("CENTER")
  icon:SetTexture("Interface\\Common\\UI-Searchbox-Icon")
  find:SetHighlightTexture("Interface\\Buttons\\UI-Common-MouseHilight", "ADD")
  find:SetScript("OnEnter", function(self)
    GameTooltip:SetOwner(self, "ANCHOR_TOP")
    GameTooltip:AddLine("Target " .. (self.name or "this mob"))
    GameTooltip:AddLine("Targets only this one, whatever else is on your list.", 1, 1, 1, true)
    GameTooltip:Show()
  end)
  find:SetScript("OnLeave", function() GameTooltip:Hide() end)
  find:Hide()
  findButtons[i] = find
end

-- Lays the magnifying glasses over their rows, or hides them. Secure buttons can't be
-- touched in combat, so this does nothing then; they come back when the fight ends.
local function PlaceFindButtons(hide)
  if InCombatLockdown() then return end
  for i, find in ipairs(findButtons) do
    local row = targetRows[i]
    local name = not hide and page and page:IsVisible() and row and row:IsVisible() and InView(row) and row.name
    local right, top = row and row:GetRight(), row and row:GetTop()
    if name and right and top then
      -- The page may be scaled differently from UIParent (OneForAll's window has its own scale).
      local scale = row:GetEffectiveScale() / UIParent:GetEffectiveScale()
      find.name = name
      find:ClearAllPoints()
      find:SetPoint("TOPRIGHT", UIParent, "BOTTOMLEFT", (right - 24) * scale, top * scale)
      find:Show()
    else
      find:Hide()
    end
  end
end

function ns.OnCombatPage()
  PlaceFindButtons(true)
end

-- The page moves with OneForAll's window, which we don't get told about. While the page
-- is up, the glasses follow it a few times a second (outside combat).
local follower = CreateFrame("Frame")
follower:Hide()
local sinceFollow = 0
follower:SetScript("OnUpdate", function(_, elapsed)
  sinceFollow = sinceFollow + elapsed
  if sinceFollow < 0.2 then return end
  sinceFollow = 0
  ns.Safe("finder page buttons", PlaceFindButtons)
end)

---------------------------------------------------------------------------
-- The finder column: search, the find list, then what to pick from
---------------------------------------------------------------------------

local function BuildFinder(parent)
  local width = COLUMN
  Label(parent, "Type a mob's name. Enter: find it  Shift+Enter: add it", "GameFontDisableSmall")
    :SetPoint("TOPLEFT", 0, -4)

  local search = CreateFrame("EditBox", nil, parent, "InputBoxTemplate")
  search:SetSize(width - 12, 20)
  search:SetPoint("TOPLEFT", 6, -18)
  search:SetAutoFocus(false)

  Label(parent, "Finding", "GameFontNormal"):SetPoint("TOPLEFT", 0, -48)
  local emptyNote = Label(parent, "Nothing yet.", "GameFontDisable")
  emptyNote:SetPoint("TOPLEFT", 0, -68)

  for i = 1, MAX_TARGETS do
    local row = CreateFrame("Frame", nil, parent)
    row:SetSize(width, ROW_HEIGHT)
    row:SetPoint("TOPLEFT", 0, -66 - (i - 1) * ROW_HEIGHT)
    row.text = Label(row, "")
    row.text:SetPoint("LEFT")
    row.text:SetPoint("RIGHT", -96, 0) -- room for the map, the arrows, the magnifying glass and the remove button
    row.text:SetWordWrap(false)
    -- Up and down: where the mob comes in the order the macro tries them.
    row.arrows = {}
    for index, arrow in ipairs({ { "Up", -1, -62 }, { "Down", 1, -46 } }) do
      local move = CreateFrame("Button", nil, row)
      move:SetSize(16, 16)
      move:SetPoint("RIGHT", arrow[3], 0)
      move:SetNormalTexture("Interface\\Buttons\\Arrow-" .. arrow[1] .. "-Up")
      move:SetPushedTexture("Interface\\Buttons\\Arrow-" .. arrow[1] .. "-Down")
      move:SetHighlightTexture("Interface\\Buttons\\UI-Common-MouseHilight", "ADD")
      move:SetScript("OnClick", function() module:Move(row.name, arrow[2]) end)
      Tip(move, arrow[2] < 0 and "Try this mob sooner" or "Try this mob later")
      row.arrows[index] = move
    end
    -- Opens the world map where this mob spawns.
    local map = CreateFrame("Button", nil, row)
    map:SetSize(16, 16)
    map:SetPoint("RIGHT", -78, 0)
    local mapIcon = map:CreateTexture(nil, "ARTWORK")
    mapIcon:SetSize(14, 14)
    mapIcon:SetPoint("CENTER")
    mapIcon:SetTexture("Interface\\Icons\\INV_Misc_Map_01")
    mapIcon:SetTexCoord(0.08, 0.92, 0.08, 0.92) -- trims the icon's border
    map:SetHighlightTexture("Interface\\Buttons\\UI-Common-MouseHilight", "ADD")
    map:SetScript("OnClick", function() module:ShowOnMap(row.name) end)
    Tip(map, "Show on the map", "Opens the map where this mob is known to spawn. The pins are spawn points, "
      .. "not the mob itself. Click again to clear them. Needs QuestieDB.")
    local remove = CreateFrame("Button", nil, row, "UIPanelCloseButton")
    remove:SetSize(22, 22)
    remove:SetPoint("RIGHT")
    remove:SetScript("OnClick", function() module:Remove(row.name) end)
    targetRows[i] = row
  end

  local overflowNote = Label(parent, "", "GameFontDisableSmall")
  overflowNote:SetPoint("TOPLEFT", 0, -68 - MAX_TARGETS * ROW_HEIGHT)

  -- Your quests, history, recently seen mobs and the nearest services as sections that
  -- open and close, or the search results while something is typed. Scrolls with the wheel.
  local listTop = -88 - MAX_TARGETS * ROW_HEIGHT
  local listTitle = Label(parent, "", "GameFontNormal")
  listTitle:SetPoint("TOPLEFT", 0, listTop)
  local listHint = Label(parent, "", "GameFontDisableSmall")
  listHint:SetPoint("TOPLEFT", 0, listTop - 16)
  listHint:SetWidth(width)
  listHint:SetWordWrap(false)

  local list = CreateFrame("Frame", nil, parent)
  list:SetSize(width, LIST_ROWS * ROW_HEIGHT)
  list:SetPoint("TOPLEFT", 0, listTop - 32)
  list:EnableMouseWheel(true)

  local entries, offset = {}, 0
  local RefreshList

  local listRows = {}
  for i = 1, LIST_ROWS do
    local row = CreateFrame("Button", nil, list)
    row:SetSize(width, ROW_HEIGHT)
    row:SetPoint("TOPLEFT", 0, -(i - 1) * ROW_HEIGHT)
    row:SetHighlightTexture("Interface\\QuestFrame\\UI-QuestTitleHighlight", "ADD")
    row.note = Label(row, "", "GameFontDisableSmall")
    row.note:SetPoint("RIGHT", -2, 0)
    row.text = Label(row, "")
    row.text:SetWordWrap(false)
    row:SetScript("OnClick", function()
      local entry = row.entry
      if entry.kind == "header" then
        if IsShiftKeyDown() and #entry.names > 0 then
          module:SetTargets(entry.names)
        else
          module.db.expanded[entry.key] = not entry.open
          RefreshList()
        end
      elseif IsShiftKeyDown() then
        module:Add(entry.name)
      elseif entry.service then
        module:FindNearest(entry.service) -- also says how far and which way
      else
        module:SetTargets({ entry.name })
        search:SetText("")
        search:ClearFocus()
      end
    end)
    -- Says what a click and a shift-click do, since one replaces the list and the other adds.
    function row.ShowTip()
      local entry = row.entry
      if not entry then return end
      GameTooltip:SetOwner(row, "ANCHOR_RIGHT")
      if entry.kind == "header" then
        GameTooltip:AddLine(entry.title)
        GameTooltip:AddLine("Click: " .. (entry.open and "close" or "open"), 1, 1, 1)
        if #entry.names > 0 then
          GameTooltip:AddLine("Shift-click: find all of its mobs, replacing your list", 1, 1, 1)
        end
      else
        GameTooltip:AddLine(entry.label or entry.name)
        if entry.listed then GameTooltip:AddLine("Already on your find list.", 0.6, 0.6, 0.6) end
        GameTooltip:AddLine(entry.service and "Click: find the nearest one, replacing your list"
          or "Click: find only this mob, replacing your list", 1, 1, 1)
        GameTooltip:AddLine("Shift-click: add it to your list", 1, 1, 1)
      end
      GameTooltip:Show()
    end
    row:SetScript("OnEnter", row.ShowTip)
    row:SetScript("OnLeave", function() GameTooltip:Hide() end)
    listRows[i] = row
  end

  local moreNote = Label(parent, "", "GameFontDisableSmall")
  moreNote:SetPoint("TOPLEFT", list, "BOTTOMLEFT", 0, -2)
  local listEmpty = Label(parent, "", "GameFontDisable")
  listEmpty:SetPoint("TOPLEFT", list, "TOPLEFT", 0, -2)
  listEmpty:SetWidth(width)

  function RefreshList()
    local query = search:GetText()
    local searching = query:match("%S") ~= nil
    entries = module:Browse(query, module.db.expanded, SEARCH_LIMIT)
    offset = math.max(0, math.min(offset, #entries - LIST_ROWS))
    for i, row in ipairs(listRows) do
      local entry = entries[i + offset]
      row.entry = entry
      row:SetShown(entry ~= nil)
      if entry then
        local header = entry.kind == "header"
        row.text:ClearAllPoints()
        row.text:SetPoint("LEFT", (header and 2 or 14) + (entry.level or 0) * 12, 0)
        row.text:SetPoint("RIGHT", row.note, "LEFT", -4, 0)
        if header then
          row.text:SetText(("|cffffd100%s %s|r"):format(entry.open and "-" or "+", entry.title))
          row.note:SetText(entry.count)
        else
          local text = entry.label or entry.name
          row.text:SetText(entry.listed and "|cff888888" .. text .. "|r" or text)
          row.note:SetText(entry.listed and "finding" or entry.note or "")
        end
      end
      -- The row under the cursor may now hold something else (scrolled, opened, clicked).
      if GameTooltip:IsOwned(row) then
        if entry then row.ShowTip() else GameTooltip:Hide() end
      end
    end
    local below = #entries - offset - LIST_ROWS
    moreNote:SetText(below > 0 and ("%d more - scroll down"):format(below) or "")
    listTitle:SetText(searching and "Search results" or "Pick from")
    listHint:SetText(searching and "Click to find, shift-click to add."
      or "Click a mob. Shift-click a quest: all its mobs.")

    local state = module:DatabaseState()
    local hint = "No known mob matches. Enter uses the name anyway."
    if state == "loading" then
      hint = "Loading mob names..."
    elseif not searching then
      hint = "Your quests' mobs, and mobs you see, appear here."
    elseif state == "missing" then
      hint = "No mob you've seen matches. Enter uses the name anyway.\n\n"
        .. "Install the QuestieDB addon to search every mob."
    end
    listEmpty:SetText(#entries == 0 and hint or "")
  end

  list:SetScript("OnMouseWheel", function(_, delta)
    offset = offset - delta * 3
    RefreshList()
  end)

  -- The macro, sharing and clearing, under the list.
  local macroButton = CreateFrame("Button", nil, parent, "UIPanelButtonTemplate")
  macroButton:SetSize(110, 22)
  macroButton:SetPoint("TOPLEFT", list, "BOTTOMLEFT", 0, -20)
  macroButton:SetText("Pick up macro")
  macroButton:SetScript("OnClick", function()
    if InCombatLockdown() then
      ns.Print("can't pick up the macro in combat")
      return
    end
    module:Sync(true)
    PickupMacro(module.MACRO_NAME)
  end)
  Tip(macroButton, module.MACRO_NAME .. " macro",
    "Click, then drop it on an action bar. It always targets the mobs listed here.")

  local shareButton = CreateFrame("Button", nil, parent, "UIPanelButtonTemplate")
  shareButton:SetSize(60, 22)
  shareButton:SetPoint("LEFT", macroButton, "RIGHT", 6, 0)
  shareButton:SetText("Share")
  shareButton:SetScript("OnClick", function() ns.Safe("share find list", module.ShareWithTarget, module) end)
  Tip(shareButton, "Share your find list", "Sends it to your target if that's a player, otherwise to your "
    .. "party or raid. They're asked before anything changes: replace theirs or add to it. "
    .. "/tf share <player> picks someone by name.")

  local clearButton = CreateFrame("Button", nil, parent, "UIPanelButtonTemplate")
  clearButton:SetSize(70, 22)
  clearButton:SetPoint("TOPRIGHT", list, "BOTTOMRIGHT", 0, -20)
  clearButton:SetText("Clear")
  clearButton:SetScript("OnClick", function() module:SetTargets({}) end)

  search:SetScript("OnTextChanged", function()
    offset = 0
    Refresh()
  end)
  search:SetScript("OnEscapePressed", search.ClearFocus)
  search:SetScript("OnEnterPressed", function(self)
    local text = self:GetText()
    if text:match("%S") then
      if IsShiftKeyDown() then module:Add(text) else module:SetTargets({ text }) end
    end
    self:SetText("")
    self:ClearFocus()
  end)

  return function()
    local db = module.db
    local _, used = module:MacroText()
    for i, row in ipairs(targetRows) do
      local name = db.targets[i]
      row.name = name
      row:SetShown(name ~= nil)
      if name then
        row.text:SetText(i > used and "|cff888888" .. name .. "|r" or name)
        -- Dimmed where there's nowhere to move to.
        row.arrows[1]:SetAlpha(i > 1 and 1 or 0.25)
        row.arrows[2]:SetAlpha(i < #db.targets and 1 or 0.25)
      end
    end
    emptyNote:SetShown(#db.targets == 0)
    overflowNote:SetText(used < #db.targets and ("Only the first %d fit in the macro."):format(used) or "")
    RefreshList()
  end
end

---------------------------------------------------------------------------
-- The settings, under the finder: what was CrazyJackUtils' options panel and the window's foot
---------------------------------------------------------------------------

local function Active()
  return module.active and true or false
end

local function BuildSettings(parent, width)
  local refreshers = {}
  local y = 0

  local function Heading(text)
    y = y - (y == 0 and 0 or 14)
    local heading = Label(parent, text, "GameFontNormal")
    heading:SetPoint("TOPLEFT", 0, y)
    local rule = parent:CreateTexture(nil, "ARTWORK")
    rule:SetColorTexture(1, 1, 1, 0.15)
    rule:SetHeight(1)
    rule:SetPoint("TOPLEFT", heading, "BOTTOMLEFT", 0, -3)
    rule:SetPoint("RIGHT", parent, "RIGHT", 0, 0)
    y = y - 22
  end

  -- A checkbox for module.db[key]. onChange runs after a click. opts.indent makes it a
  -- sub-option; opts.enabled, while it returns false, pales the box and it takes no clicks.
  local function Check(key, label, tooltip, onChange, opts)
    opts = opts or {}
    local indent = opts.indent and 16 or 0
    local box = CreateFrame("CheckButton", nil, parent, "UICheckButtonTemplate")
    box:SetSize(24, 24)
    box:SetPoint("TOPLEFT", -4 + indent, y)
    local text = Label(box, label, "GameFontHighlightSmall")
    text:SetPoint("LEFT", box, "RIGHT", 0, 1)
    text:SetWidth(width - 28 - indent)
    box:SetScript("OnClick", function(self)
      module.db[key] = self:GetChecked() and true or false
      if onChange then onChange() end
      ns.RefreshPage() -- a sub-option may follow this one
    end)
    Tip(box, label, tooltip)
    table.insert(refreshers, function()
      box:SetChecked(module.db[key])
      local on = not opts.enabled or opts.enabled()
      box:SetEnabled(on)
      text:SetAlpha(on and 1 or 0.5)
    end)
    y = y - 24
  end
  local live = { enabled = Active }

  -- A button across the column.
  local function Button(text, title, tooltip, onClick)
    local button = CreateFrame("Button", nil, parent, "UIPanelButtonTemplate")
    button:SetSize(190, 22)
    button:SetPoint("TOPLEFT", 0, y - 2)
    button:SetText(text)
    button:SetScript("OnClick", onClick)
    Tip(button, title, tooltip)
    table.insert(refreshers, function() button:SetEnabled(Active()) end)
    y = y - 30
  end

  Heading("Settings")
  Check("enabled", "Enable Target Finder", "Turns off the macro, the button and everything else when unchecked.",
    ns.Refresh)

  Heading("Targeting")
  -- The raid marker the macro puts on the mob it finds: one icon each, the chosen one lit.
  Label(parent, "Mark with"):SetPoint("TOPLEFT", 0, y - 3)
  local markerButtons = {}
  for i = 0, 8 do
    local pick = CreateFrame("Button", nil, parent)
    pick:SetSize(18, 18)
    pick:SetPoint("TOPLEFT", 64 + (i == 0 and 0 or 6 + i * 18), y)
    if i == 0 then
      local dash = Label(pick, "-", "GameFontHighlightLarge") -- no marker
      dash:SetPoint("CENTER")
    else
      local icon = pick:CreateTexture(nil, "ARTWORK")
      icon:SetAllPoints()
      icon:SetTexture("Interface\\TargetingFrame\\UI-RaidTargetingIcon_" .. i)
    end
    pick:SetScript("OnClick", function()
      module.db.marker = i
      module:Changed()
    end)
    Tip(pick, module.MARKERS[i + 1].name)
    markerButtons[i] = pick
  end
  table.insert(refreshers, function()
    for i, pick in pairs(markerButtons) do pick:SetAlpha(i == module.db.marker and 1 or 0.3) end
  end)
  y = y - 26
  Check("allowDead", "Include dead mobs", "The macro targets corpses too, for skinning or looting.",
    function() module:Changed() end, live)
  Check("unmarkTagged", "Unmark mobs tagged by another player",
    "When the mob found is tagged by another player, the marker is taken back off it. "
      .. "The macro can't skip tagged mobs.", nil, live)

  Heading("Display")
  Button("Show the target button", "Show the target button",
    "Brings the floating target button back to the middle of the screen, and keeps it there even "
      .. "with nothing to find. Shift-drag it where you want it. /tf button does the same.",
    function() if module.ShowButton then module.ShowButton() end end)
  Check("showButton", "Show the floating target button",
    "Click targets, right-click opens this page, shift-click finds a service, shift-drag moves it.",
    module.UpdateUI, live)
  Check("keepButton", "Keep the button when there's nothing to find", nil, module.UpdateUI,
    { indent = true, enabled = function() return Active() and module.db.showButton end })
  Check("tooltip", "Show on mob tooltips", "Hovering a mob on your find list says so, and whether it's the only one.",
    nil, live)
  Check("targetButton", "Show a Find button on the target frame", nil, module.UpdateUI, live)
  Check("targetMenu", "Add Find to the target's right-click menu", nil, nil, live)
  Check("minimapPins", "Show spawn points on the minimap",
    "Where your mobs are known to spawn, drawn with the marker you picked. Needs QuestieDB.", module.UpdateUI, live)

  Heading("Sharing")
  Check("acceptShares", "Accept find lists shared by other players",
    "You're always asked first. Turn this off to ignore them. Works with CrazyJackUtils players too.", nil, live)

  return function()
    for _, refresh in ipairs(refreshers) do refresh() end
  end, -y
end

---------------------------------------------------------------------------
-- The page
---------------------------------------------------------------------------

-- The size of the stand-alone window's page: the column, with room for the scroll bar.
ns.STANDALONE_WIDTH = COLUMN + 2 * SCROLL_MARGIN + 16
ns.STANDALONE_HEIGHT = 560

local settingsTop = 0       -- how far down the content the settings start
local wantSettings = false  -- scroll to the settings once the page is up
local ScrollToSettings      -- set once the page is built

-- Builds the page into `parent`. Called once, by Host.lua: into OneForAll's panel, or the
-- stand-alone window. The finder, then the settings, in one column centred in a scroll frame.
function ns.BuildPage(parent)
  page = parent
  local scroll = CreateFrame("ScrollFrame", nil, parent, "UIPanelScrollFrameTemplate")
  -- The same margin both sides, so the column centred in the view is centred on the page.
  scroll:SetPoint("TOPLEFT", SCROLL_MARGIN, -4)
  scroll:SetPoint("BOTTOMRIGHT", -SCROLL_MARGIN, 4)
  viewport = scroll
  local content = CreateFrame("Frame", nil, scroll)
  content:SetSize(COLUMN, 1)
  scroll:SetScrollChild(content)
  -- As wide as the view, so the column can centre in it.
  local function FitWidth()
    content:SetWidth(math.max(scroll:GetWidth() or 0, COLUMN))
  end
  scroll:HookScript("OnSizeChanged", FitWidth)
  scroll:HookScript("OnVerticalScroll", function() ns.Safe("finder page buttons", PlaceFindButtons) end)

  -- How it works, above the finder: what to do on this page, and what to press after.
  local intro = Label(content, ("|cffffd100How it works|r\n"
    .. "1. Add the mobs you're after: type a name and press Enter, or click one under Pick from. "
    .. "A click or Enter replaces your list; shift-click or Shift+Enter adds to it.\n"
    .. "2. Press the floating target button, or the %s macro (Pick up macro puts it on a bar). "
    .. "It targets the nearest mob on your list and marks it.\n"
    .. "3. Shift-click the button for the nearest vendor, trainer and so on; right-click it to come back here.\n"
    .. "No button? Show the target button, under Settings below."):format(module.MACRO_NAME),
    "GameFontHighlightSmall")
  intro:SetPoint("TOP", 0, -TOP_PAD)
  intro:SetWidth(COLUMN)
  intro:SetSpacing(2)

  local finder = CreateFrame("Frame", nil, content)
  finder:SetSize(COLUMN, FINDER_HEIGHT)
  local RefreshFinder = BuildFinder(finder)

  -- Shown in the finder's place while Target Finder is off; the switch is just below it.
  local offNote = Label(content, "Target Finder is off. Tick Enable Target Finder below, or type /tf on.",
    "GameFontDisable")
  offNote:SetWidth(COLUMN)

  local settings = CreateFrame("Frame", nil, content)
  local RefreshSettings, settingsHeight = BuildSettings(settings, COLUMN)
  settings:SetSize(COLUMN, settingsHeight)

  -- The settings sit right under the finder, or under the note while it's off, so the
  -- switch to turn it back on is never a long scroll away.
  local function Layout()
    local finderTop = TOP_PAD + math.ceil(intro:GetStringHeight() or 0) + GAP
    finder:ClearAllPoints()
    finder:SetPoint("TOP", 0, -finderTop)
    offNote:ClearAllPoints()
    offNote:SetPoint("TOP", 0, -finderTop - 4)
    settingsTop = finderTop + (module.active and FINDER_HEIGHT or OFF_HEIGHT) + GAP
    settings:ClearAllPoints()
    settings:SetPoint("TOP", 0, -settingsTop)
    content:SetHeight(settingsTop + settingsHeight + TOP_PAD)
  end

  function ScrollToSettings()
    wantSettings = false
    local range = scroll:GetVerticalScrollRange() or 0
    scroll:SetVerticalScroll(math.max(0, math.min(settingsTop - TOP_PAD, range)))
  end

  function Refresh()
    finder:SetShown(module.active)
    offNote:SetShown(not module.active)
    Layout()
    RefreshSettings()
    if module.active then RefreshFinder() end
    PlaceFindButtons()
  end

  parent:HookScript("OnShow", function()
    module:LoadDatabase()
    FitWidth()
    ns.Safe("finder page", Refresh)
    follower:Show()
    -- The rows have no position (and the scroll frame no range) until drawn once.
    C_Timer.After(0, function()
      if wantSettings then ns.Safe("finder page settings", ScrollToSettings) end
      ns.Safe("finder page buttons", PlaceFindButtons)
    end)
  end)
  parent:HookScript("OnHide", function()
    follower:Hide()
    PlaceFindButtons(true)
  end)
  if parent:IsVisible() then
    module:LoadDatabase()
    FitWidth()
    Refresh()
    follower:Show()
  end
end

-- Redraws the page if it's built and on screen.
function ns.RefreshPage()
  if Refresh and page and page:IsVisible() then Refresh() end
end

function ns.PageShown()
  return page ~= nil and page:IsVisible()
end

-- Scrolls the page down to the settings: now if it's up, or as soon as it opens.
function ns.ShowSettings()
  wantSettings = true
  if ScrollToSettings and page and page:IsVisible() then ns.Safe("finder page settings", ScrollToSettings) end
end
