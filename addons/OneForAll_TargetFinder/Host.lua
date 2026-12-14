local _, ns = ...

-- Where Target Finder's pages live. With OneForAll loaded, they are two cards in the "3rd
-- party plugins" tab of its window: the finder, and its settings drawn by OneForAll from
-- rows in its own look. The find list is also an element on its info bar. This file is the
-- only one that touches OneForAll, and only through OneForAll_API (OneForAll's API.md);
-- everything else of OneForAll's is private.
--
-- OneForAll is an optional dependency: without it, the same page opens in a window of our own.

local module = ns.finder

local PAGE_KEY = "targetfinder_main"
local SETTINGS_KEY = "targetfinder_settings"
local INFOBAR_KEY = "targetfinder_list"
local ADDON_TITLE = "OneForAll - Target Finder"
local ICON = "Interface\\Icons\\Ability_Hunter_SniperShot"
ns.PAGE_KEY, ns.SETTINGS_KEY, ns.INFOBAR_KEY = PAGE_KEY, SETTINGS_KEY, INFOBAR_KEY

-- OneForAll's API, or nil without OneForAll (or one too old to have it).
local function API()
  local api = OneForAll_API
  if type(api) == "table" and type(api.version) == "number" and api.version >= 1
    and type(api.RegisterPanel) == "function" then
    return api
  end
end

local hosted = false -- whether the pages are registered with OneForAll

---------------------------------------------------------------------------
-- The settings page, as rows OneForAll draws in its own look
---------------------------------------------------------------------------

local function Toggle(key, label, desc, tooltip, after, extra)
  local row = { type = "toggle", label = label, desc = desc, tooltip = tooltip,
    get = function() return module.db[key] and true or false end,
    set = function(value)
      module.db[key] = value and true or false
      if after then after() end
    end }
  for k, v in pairs(extra or {}) do row[k] = v end
  return row
end

local function UpdateUI()
  if module.UpdateUI then module.UpdateUI() end
end

local function Changed()
  module:Changed()
end

local function Active()
  return module.active and true or false
end

-- The rows of the settings page. A function, so the tests can read them too.
function ns.SettingsRows()
  local markers = {}
  for i, marker in ipairs(module.MARKERS or {}) do markers[i] = { marker.key, marker.name } end
  local live = { enabled = Active, indent = true }
  return {
    { type = "heading", text = "Target Finder" },
    { type = "text", text = "Target Finder keeps the " .. module.MACRO_NAME .. " macro pointed at the mobs on "
      .. "your find list. Put the macro on an action bar, or use the floating target button: click it to "
      .. "target, right-click it to open Target Finder, and shift-click it for the nearest vendor or trainer. "
      .. "Type /tf help for every command." },
    Toggle("enabled", "Enable Target Finder", "The macro, the button and everything below.",
      "Unchecked, the macro is left as it is and nothing else of Target Finder shows.", ns.Refresh),
    { type = "button", label = "Find mobs", desc = "Search for mobs and build your find list.",
      text = "Open Target Finder", enabled = Active, onClick = function() ns.OpenPage() end },

    { type = "heading", text = "Targeting" },
    { type = "dropdown", label = "Mark the mob with", desc = "The raid marker the macro puts on the mob it finds.",
      values = markers, enabled = Active, indent = true,
      get = function() return module.db.marker end,
      set = function(value)
        module.db.marker = value
        Changed()
      end },
    { type = "button", label = "The " .. module.MACRO_NAME .. " macro",
      desc = "Drop it on an action bar: it always targets the mobs on your list.",
      tooltip = "The floating target button does the same, if you'd rather click.",
      text = "Pick up macro", enabled = Active, indent = true,
      onClick = function() module:PickUpMacro() end },
    Toggle("ping", "Ping the mob found", "The macro pings the mob it finds, so you and your group can see where it is.",
      "Uses the game's ping, which limits how often you can ping. To stay under the limit it only pings a mob "
        .. "it found, and not again for 5 seconds; in combat the macro can't change, so every press pings.",
      Changed, live),
    Toggle("allowDead", "Include dead mobs", "The macro targets corpses too, for skinning or looting.",
      nil, Changed, live),
    Toggle("unmarkTagged", "Unmark mobs tagged by another player",
      "The marker comes back off a mob someone else has tagged.",
      "The macro can't skip tagged mobs, so you move on yourself; "
        .. "the marker only stays on mobs you can get credit for.",
      nil, live),

    { type = "heading", text = "Floating target button" },
    Toggle("showButton", "Show the floating target button", "Click to target, right-click to open Target Finder.",
      "Shift-click finds the nearest vendor, trainer and so on. Shift-drag moves it.", UpdateUI, live),
    Toggle("keepButton", "Keep it when there's nothing to find", "Otherwise it shows only while your list has mobs.",
      nil, UpdateUI, { indent = true, enabled = function() return Active() and module.db.showButton end }),
    { type = "button", label = "Can't find the button?", desc = "Turns it on and puts it in the middle of your screen.",
      tooltip = "Shift-drag it where you want it afterwards. /tf button does the same.",
      text = "Show the button", enabled = Active, indent = true,
      onClick = function() if module.ShowButton then module.ShowButton() end end },

    { type = "heading", text = "Display" },
    Toggle("tooltip", "Show on mob tooltips", "Hovering a mob on your find list says so.", nil, nil, live),
    Toggle("targetButton", "Show a Find button on the target frame", nil, nil, UpdateUI, live),
    Toggle("targetMenu", "Add Find to the target's right-click menu", nil, nil, nil, live),
    Toggle("minimapPins", "Show spawn points on the minimap", "Where your mobs are known to spawn. Needs QuestieDB.",
      "Drawn with the marker you picked. If none is in range, the nearest one sits on the rim to point the way.",
      UpdateUI, live),

    { type = "heading", text = "Sharing" },
    Toggle("acceptShares", "Accept find lists shared by other players", "You're always asked first.",
      "Turn this off to ignore them. Lists from CrazyJackUtils players work too.", nil, live),
  }
end

-- The info bar element: the mob being found, and a menu for the list.
function ns.InfoBarText()
  local targets = module.db.targets
  if not module.active or #targets == 0 then return "Target Finder" end
  if #targets == 1 then return targets[1] end
  return ("%s +%d"):format(targets[1], #targets - 1)
end

function ns.InfoBarMenu()
  local entries = { { text = "Target Finder", header = true } }
  for _, name in ipairs(module.db.targets) do
    table.insert(entries, { text = "Stop finding " .. name, onClick = function() module:Remove(name) end })
  end
  if #module.db.targets > 0 then
    table.insert(entries, { text = "Clear the list", onClick = function() module:SetTargets({}) end })
  end
  table.insert(entries, { text = "Open Target Finder", onClick = function() ns.OpenPage() end })
  table.insert(entries, { text = "Settings", onClick = function() ns.OpenSettings() end })
  table.insert(entries, { text = "Show the target button", onClick = function()
    if module.ShowButton then module.ShowButton() end
  end })
  return entries
end

---------------------------------------------------------------------------
-- Without OneForAll: a window of our own holding the page and its settings
---------------------------------------------------------------------------

local window

local function Window()
  if window then return window end
  window = CreateFrame("Frame", "OneForAllTargetFinderWindow", UIParent, "BasicFrameTemplateWithInset")
  window:SetSize(ns.STANDALONE_WIDTH, ns.STANDALONE_HEIGHT + 40)
  window:SetPoint("CENTER")
  window:SetMovable(true)
  window:SetClampedToScreen(true)
  window:EnableMouse(true)
  window:RegisterForDrag("LeftButton")
  window:SetScript("OnDragStart", window.StartMoving)
  window:SetScript("OnDragStop", window.StopMovingOrSizing)
  window:Hide()
  table.insert(UISpecialFrames, window:GetName()) -- Escape closes it
  local title = window:CreateFontString(nil, "ARTWORK", "GameFontNormal")
  title:SetPoint("TOP", 0, -5)
  title:SetText("Target Finder")
  local content = CreateFrame("Frame", nil, window)
  content:SetPoint("TOPLEFT", 0, -24)
  content:SetPoint("BOTTOMRIGHT")
  ns.BuildPage(content, true)
  return window
end

---------------------------------------------------------------------------
-- Opening and closing
---------------------------------------------------------------------------

function ns.OpenPage()
  if hosted then
    API().OpenPanel(PAGE_KEY)
  else
    Window():Show()
  end
end

function ns.OpenSettings()
  if hosted then
    API().OpenPanel(SETTINGS_KEY)
  else
    Window():Show() -- the stand-alone window has the settings beside the finder
  end
end

-- /tf, and the floating button's right-click: open the page, or close it if it's up.
function module.ToggleWindow()
  local shown = ns.PageShown and ns.PageShown()
  if hosted then
    local api = API()
    if shown and api.IsWindowShown() then api.ToggleWindow() else api.OpenPanel(PAGE_KEY) end
  else
    local frame = Window()
    frame:SetShown(not frame:IsShown())
  end
end

-- Target Finder was turned on or off (a settings switch, or /tf on|off).
function ns.SettingsChanged()
  if hosted then API().RefreshPanel(SETTINGS_KEY) end
  if ns.RefreshPage then ns.RefreshPage() end
end

local refreshQueued = false
-- The find list changed: the info bar shows its first mob.
function ns.ListChanged()
  local api = hosted and API()
  if not (api and api.RefreshInfoBarElement) or refreshQueued then return end
  -- The bar gathers refreshes itself; this only avoids asking several times in one frame.
  refreshQueued = true
  C_Timer.After(0, function()
    refreshQueued = false
    api.RefreshInfoBarElement(INFOBAR_KEY)
  end)
end

-- Called once by Core.lua when the saved variables are ready.
function ns.InitHost()
  local api = API()
  if not api then
    ns.Debug("OneForAll's API isn't there: using a window of our own")
    return
  end
  local ok, why = api.RegisterPanel({
    addon = ADDON_TITLE, key = PAGE_KEY, label = "Target Finder", icon = ICON,
    desc = "Pick the mobs to find, including the rares in your zone; the target button targets them.",
    create = function(panel) ns.BuildPage(panel, false) end,
  })
  if not ok then
    ns.Print("OneForAll wouldn't take the Target Finder page (%s) - using a window of our own", tostring(why))
    return
  end
  hosted = true
  ok, why = api.RegisterPanel({
    addon = ADDON_TITLE, key = SETTINGS_KEY, label = "Target Finder settings",
    icon = "Interface\\Icons\\INV_Misc_Gear_01",
    desc = "The raid marker, the target button, tooltips, minimap pins and sharing.",
    settings = ns.SettingsRows(),
  })
  if not ok then ns.Print("OneForAll wouldn't take the settings page: %s", tostring(why)) end
  if api.RegisterInfoBarElement then
    ok, why = api.RegisterInfoBarElement({
      addon = ADDON_TITLE, key = INFOBAR_KEY, label = "Target Finder", icon = ICON,
      text = function() return ns.InfoBarText() end,
      tooltip = function(tooltip)
        tooltip:AddLine("Target Finder")
        for _, name in ipairs(module.db.targets) do tooltip:AddLine(name, 1, 1, 1) end
        if #module.db.targets == 0 then tooltip:AddLine("Nothing to find yet.", 1, 1, 1) end
        tooltip:AddLine("Click: open  Right-click: menu", 0.6, 0.6, 0.6)
      end,
      onClick = function(_, mouseButton)
        if mouseButton ~= "RightButton" then ns.OpenPage() end
      end,
      menu = function() return ns.InfoBarMenu() end,
    })
    if not ok then ns.Debug("info bar element refused: %s", tostring(why)) end
  end
end

function ns.IsHosted()
  return hosted
end
