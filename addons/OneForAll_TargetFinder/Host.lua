local _, ns = ...

-- Where Target Finder's page lives. With OneForAll loaded, it is one card in the "3rd party
-- plugins" tab of its window (the finder with its settings underneath), and the find list is
-- an element on its info bar. This file is the only one that touches OneForAll, and only
-- through OneForAll_API (OneForAll's API.md); everything else of OneForAll's is private.
--
-- OneForAll is an optional dependency: without it, the same page opens in a window of our own.

local module = ns.finder

local PAGE_KEY = "targetfinder_main"
local INFOBAR_KEY = "targetfinder_list"
local ADDON_TITLE = "OneForAll - Target Finder"
local ICON = "Interface\\Icons\\Ability_Hunter_SniperShot"
ns.PAGE_KEY, ns.INFOBAR_KEY = PAGE_KEY, INFOBAR_KEY

-- OneForAll's API, or nil without OneForAll (or one too old to have it).
local function API()
  local api = OneForAll_API
  if type(api) == "table" and type(api.version) == "number" and api.version >= 1
    and type(api.RegisterPanel) == "function" then
    return api
  end
end

local hosted = false -- whether the page is registered with OneForAll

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
  ns.BuildPage(content)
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

-- The settings are on the same page, under the finder: open it scrolled down to them.
function ns.OpenSettings()
  if ns.ShowSettings then ns.ShowSettings() end
  ns.OpenPage()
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

-- Target Finder was turned on or off (the page's switch, or /tf on|off).
function ns.SettingsChanged()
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
    desc = "Pick the mobs to find; the " .. module.MACRO_NAME .. " macro targets them. Settings underneath.",
    create = function(panel) ns.BuildPage(panel) end,
  })
  if not ok then
    ns.Print("OneForAll wouldn't take the Target Finder page (%s) - using a window of our own", tostring(why))
    return
  end
  hosted = true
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
