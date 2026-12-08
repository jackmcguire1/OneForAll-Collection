local _, ns = ...

-- Target Finder's own frames: the floating button and its services menu, the Find button
-- and menu entries on the target frame, the tooltip line, the minimap and world map pins,
-- and the prompt for a shared find list. The window (search, the find list, settings) is
-- a page in OneForAll's window: Page.lua.

local module = ns.finder


local function Label(parent, text, template)
  local fs = parent:CreateFontString(nil, "ARTWORK", template or "GameFontHighlight")
  fs:SetText(text)
  fs:SetJustifyH("LEFT")
  return fs
end

-- Asked when another player shares their find list. Nothing changes unless you accept.
StaticPopupDialogs["ONEFORALLTARGETFINDER_SHARE"] = {
  text = "%s",
  button1 = "Replace mine",
  button2 = DECLINE,
  button3 = "Add to mine",
  OnAccept = function() ns.Safe("accept shared list", module.AcceptShare, module) end,
  OnAlt = function() ns.Safe("add shared list", module.AcceptShare, module, true) end,
  OnCancel = function() ns.Safe("decline shared list", module.DeclineShare, module) end, -- also on timeout
  timeout = 60,
  whileDead = true,
  hideOnEscape = true,
}

function module.ShowOffer(sender, names)
  StaticPopup_Show("ONEFORALLTARGETFINDER_SHARE",
    ("%s wants to share their find list with you:\n\n%s\n\nReplace yours with it, or add them to yours?")
      :format(sender, table.concat(names, ", ")))
end

---------------------------------------------------------------------------
-- Floating button: runs the macro, so it must be a secure button, and secure
-- buttons can't be shown, hidden or moved in combat.
---------------------------------------------------------------------------

local button = CreateFrame("Button", "OneForAllTargetFinderButton", UIParent,
  "SecureActionButtonTemplate,UIPanelButtonTemplate")
button:SetSize(150, 24)
button:SetPoint("CENTER", 0, -160)
button:SetMovable(true)
button:SetClampedToScreen(true)
button:RegisterForDrag("LeftButton")
-- Both, so it works whichever way "cast on key down" is set.
button:RegisterForClicks("AnyUp", "AnyDown")
button:SetAttribute("type1", "macro")
button:SetAttribute("macro", module.MACRO_NAME)
-- Not an action the game knows, so a shift-click targets nothing and PostClick opens the menu.
button:SetAttribute("shift-type1", "helper")
button:Hide()

-- The shift-click menu: find the nearest vendor, trainer and so on, and target it in the
-- same click. Only a secure button can target, so this is a panel of them and not one of
-- the game's menus. Each one finds its service as the click lands (which rewrites the
-- macro) and then runs the macro.
local MENU_ROW, MENU_COLUMN = 18, 124
local helperMenu = CreateFrame("Frame", "OneForAllTargetFinderMenu", UIParent)
helperMenu:SetFrameStrata("DIALOG")
helperMenu:SetClampedToScreen(true)
helperMenu:Hide()
local menuBack = helperMenu:CreateTexture(nil, "BACKGROUND")
menuBack:SetAllPoints()
menuBack:SetColorTexture(0, 0, 0, 0.9)

-- Behind the menu, covering the screen: a click anywhere else closes it.
local menuCatcher = CreateFrame("Button", nil, UIParent)
menuCatcher:SetAllPoints()
menuCatcher:SetFrameStrata("HIGH")
menuCatcher:RegisterForClicks("AnyUp")
menuCatcher:Hide()

local function HideHelperMenu()
  menuCatcher:Hide()
  if not InCombatLockdown() then helperMenu:Hide() end -- it holds secure buttons
end
menuCatcher:SetScript("OnClick", HideHelperMenu)

-- One column per service group, left to right, each headed by its title.
local MENU_GROUPS = {
  { "service", "Find the nearest" },
  { "vendor", "Vendor type" },
  { "profession", "Profession trainer" },
}

do
  local counts, columns = {}, {} -- rows so far in each group's column, and its column number
  for i, group in ipairs(MENU_GROUPS) do
    counts[group[1]], columns[group[1]] = 0, i - 1
    local title = Label(helperMenu, group[2], "GameFontNormalSmall")
    title:SetPoint("TOPLEFT", 8 + (i - 1) * MENU_COLUMN, -8)
  end
  for _, service in ipairs(module.SERVICES) do
    local row = counts[service.group] + 1
    counts[service.group] = row
    local pick = CreateFrame("Button", nil, helperMenu, "SecureActionButtonTemplate")
    pick:SetSize(MENU_COLUMN - 8, MENU_ROW)
    pick:SetPoint("TOPLEFT", 6 + columns[service.group] * MENU_COLUMN, -8 - row * MENU_ROW)
    pick:RegisterForClicks("AnyUp", "AnyDown")
    pick:SetAttribute("type1", "macro")
    pick:SetAttribute("macro", module.MACRO_NAME)
    pick:SetHighlightTexture("Interface\\QuestFrame\\UI-QuestTitleHighlight", "ADD")
    Label(pick, service.name):SetPoint("LEFT", 4, 0)
    -- On the way down, so the macro is ready whichever half of the click the game acts on.
    pick:SetScript("PreClick", function(_, _, down)
      if down then module:FindNearest(service.key) end
    end)
    pick:SetScript("PostClick", function(_, _, down)
      if not down then HideHelperMenu() end
    end)
  end
  local tallest = 0
  for _, rows in pairs(counts) do tallest = math.max(tallest, rows) end
  helperMenu:SetSize(MENU_COLUMN * #MENU_GROUPS + 8, 16 + (tallest + 1) * MENU_ROW)
end

-- In combat the panel can't be shown, so there it's one of the game's menus: it finds
-- the service but can't target it for you.
local function ShowPlainMenu(owner)
  if not (MenuUtil and MenuUtil.CreateContextMenu) then
    module.ToggleWindow()
    return
  end
  MenuUtil.CreateContextMenu(owner, function(_, root)
    root:CreateTitle("Find the nearest")
    local submenus = {} -- [group] = its submenu, made when its first service comes up
    for _, service in ipairs(module.SERVICES) do
      local function find() module:FindNearest(service.key) end
      if service.group == "service" then
        root:CreateButton(service.name, find)
      else
        local group = service.group
        if not submenus[group] then
          submenus[group] = root:CreateButton(group == "vendor" and "Vendor type" or "Profession trainer")
        end
        submenus[group]:CreateButton(service.name, find)
      end
    end
  end)
end

module.HideMenu = HideHelperMenu

-- A fight is starting: put away the secure frames that can't stay up through it.
function module.OnCombat()
  HideHelperMenu()
  if ns.OnCombatPage then ns.OnCombatPage() end
end

local function ShowHelperMenu(owner)
  if InCombatLockdown() then
    ShowPlainMenu(owner)
    return
  end
  if helperMenu:IsShown() then
    HideHelperMenu()
    return
  end
  module:LoadDatabase() -- so the NPC list is ready by the time you pick
  helperMenu:ClearAllPoints()
  helperMenu:SetPoint("BOTTOMLEFT", owner, "TOPLEFT", 0, 4)
  menuCatcher:Show()
  helperMenu:Show()
end

button:SetScript("PostClick", function(self, mouseButton, down)
  if down then return end
  if mouseButton == "RightButton" then
    module.ToggleWindow()
  elseif mouseButton == "LeftButton" and IsShiftKeyDown() then
    ShowHelperMenu(self)
  elseif mouseButton == "LeftButton" and #module.db.targets == 0
    and (GetMacroIndexByName(module.MACRO_NAME) or 0) == 0 then
    -- Nothing to find and no macro yet. (An existing macro opens the window itself.)
    module.ToggleWindow()
  end
end)
button:SetScript("OnDragStart", function(self)
  if IsShiftKeyDown() and not InCombatLockdown() then self:StartMoving() end
end)
button:SetScript("OnDragStop", function(self)
  self:StopMovingOrSizing()
  local point, _, relativePoint, x, y = self:GetPoint()
  module.db.buttonPoint = { point, relativePoint, x, y }
end)
button:SetScript("OnEnter", function(self)
  GameTooltip:SetOwner(self, "ANCHOR_TOP")
  GameTooltip:AddLine("Target Finder")
  local targets = module.db.targets
  for _, name in ipairs(targets) do GameTooltip:AddLine(name, 1, 1, 1) end
  if #targets == 0 then GameTooltip:AddLine("Nothing to find yet.", 1, 1, 1) end
  GameTooltip:AddLine(#targets > 0 and "Click: target  Right-click: edit" or "Click: pick a mob", 0.6, 0.6, 0.6)
  GameTooltip:AddLine("Shift-click: nearest vendor, trainer...  Shift-drag: move", 0.6, 0.6, 0.6)
  GameTooltip:Show()
end)
button:SetScript("OnLeave", function() GameTooltip:Hide() end)

---------------------------------------------------------------------------
-- Target frame: a Find button on it, and entries in its right-click menu.
---------------------------------------------------------------------------

local targetButton
if TargetFrame then
  -- A child of the target frame, so it comes and goes with it, and disappears if a
  -- unit frame addon hides Blizzard's.
  targetButton = CreateFrame("Button", "OneForAllTargetFinderTargetButton", TargetFrame, "UIPanelButtonTemplate")
  targetButton:SetSize(64, 20)
  targetButton:SetPoint("BOTTOMLEFT", TargetFrame, "TOPLEFT", 24, -14)
  targetButton:Hide()
  targetButton:SetScript("OnClick", function() module:UseUnit("target", IsShiftKeyDown()) end)
  targetButton:SetScript("OnEnter", function(self)
    GameTooltip:SetOwner(self, "ANCHOR_TOP")
    GameTooltip:AddLine("Target Finder")
    GameTooltip:AddLine("Click: find only this mob", 1, 1, 1)
    GameTooltip:AddLine("Shift-click: add it to your find list", 1, 1, 1)
    GameTooltip:Show()
  end)
  targetButton:SetScript("OnLeave", function() GameTooltip:Hide() end)
end

local function UpdateTargetButton()
  if not targetButton then return end
  local show = module.active and module.db.targetButton and module:CanFind("target")
  targetButton:SetShown(show)
  if show then
    local onList = module:TooltipText(UnitName("target")) ~= nil
    targetButton:SetText(onList and "Finding" or "Find")
    targetButton:SetEnabled(not onList)
  end
end

if Menu and Menu.ModifyMenu then
  Menu.ModifyMenu("MENU_UNIT_TARGET", function(_, root)
    ns.Safe("finder target menu", function()
      if not (module.active and module.db.targetMenu and module:CanFind("target")) then return end
      root:CreateDivider()
      root:CreateTitle("Target Finder")
      root:CreateButton("Find this mob", function() module:UseUnit("target") end)
      root:CreateButton("Add to find list", function() module:UseUnit("target", true) end)
    end)
  end)
end

---------------------------------------------------------------------------
-- Mob tooltips: a line on mobs that are on the find list. Only ever adds a line,
-- so it sits alongside whatever other addons add.
---------------------------------------------------------------------------

local function AddTooltipLine(tooltip)
  if tooltip ~= GameTooltip or not module.active or not module.db.tooltip then return end
  local text = module:TooltipText(UnitName("mouseover"))
  if text then tooltip:AddLine(text, 0.2, 0.8, 1) end
end

-- Other addons share this hook, and in instances the game withholds unit names. Whatever
-- goes wrong here is skipped, never raised into the tooltip.
local function OnUnitTooltip(tooltip)
  ns.Safe("finder tooltip", AddTooltipLine, tooltip)
end

if TooltipDataProcessor and TooltipDataProcessor.AddTooltipPostCall and Enum and Enum.TooltipDataType then
  TooltipDataProcessor.AddTooltipPostCall(Enum.TooltipDataType.Unit, OnUnitTooltip)
else
  GameTooltip:HookScript("OnTooltipSetUnit", OnUnitTooltip) -- older clients
end

---------------------------------------------------------------------------
-- Minimap pins: where the mobs on the find list are known to spawn, drawn with the raid
-- marker the macro uses. Addons can't see where a mob actually is.
---------------------------------------------------------------------------

local MAX_PINS = 30
local PIN_INTERVAL = 0.1 -- seconds between redraws
-- Yards from the centre of the minimap to its edge at each zoom level, outdoors.
local ZOOM_YARDS = { [0] = 233.3, 200, 166.7, 133.3, 100, 66.7 }

local pinFrame = CreateFrame("Frame", nil, Minimap)
pinFrame:SetAllPoints()
pinFrame:SetFrameLevel(Minimap:GetFrameLevel() + 5)
pinFrame:Hide()
local pins = {}

local function UpdatePins()
  local view = ns.Plain(C_Minimap and C_Minimap.GetViewRadius and C_Minimap.GetViewRadius())
  if type(view) ~= "number" or view <= 0 then view = ZOOM_YARDS[Minimap:GetZoom()] or ZOOM_YARDS[0] end
  local facing = GetCVar("rotateMinimap") == "1" and ns.Plain(GetPlayerFacing()) or nil
  if type(facing) ~= "number" then facing = nil end
  local radius = Minimap:GetWidth() / 2 - 4
  local marker = module.db.marker
  local found = module:MinimapPins(view, facing, MAX_PINS)
  for i, pin in ipairs(found) do
    local texture = pins[i] or pinFrame:CreateTexture(nil, "OVERLAY")
    pins[i] = texture
    if marker > 0 then
      texture:SetTexture("Interface\\TargetingFrame\\UI-RaidTargetingIcon_" .. marker)
      texture:SetVertexColor(1, 1, 1)
      texture:SetSize(pin.edge and 12 or 14, pin.edge and 12 or 14)
    else
      texture:SetColorTexture(1, 0.82, 0) -- no marker chosen: a gold dot
      texture:SetSize(5, 5)
    end
    texture:SetAlpha(pin.edge and 0.7 or 1)
    texture:ClearAllPoints()
    texture:SetPoint("CENTER", Minimap, "CENTER", pin.x * radius, pin.y * radius)
    texture:Show()
  end
  for i = #found + 1, #pins do pins[i]:Hide() end
end

local sinceUpdate = 0
pinFrame:SetScript("OnUpdate", function(_, elapsed)
  sinceUpdate = sinceUpdate + elapsed
  if sinceUpdate < PIN_INTERVAL then return end
  sinceUpdate = 0
  ns.Safe("finder minimap pins", UpdatePins)
end)

-- Brings the floating button back: on, kept up with nothing to find, and in the middle of
-- the screen where it can't be missed. From the page's settings, the info bar and /tf button.
function module.ShowButton()
  if InCombatLockdown() then
    ns.Print("can't bring the button out in combat - try again after the fight")
    return
  end
  module.db.showButton, module.db.keepButton = true, true
  module.db.buttonPoint = nil
  button:ClearAllPoints()
  button:SetPoint("CENTER", 0, -160)
  module.UpdateUI()
  ns.Print("the target button is in the middle of your screen - shift-drag it to move it")
end

function module.InitUI()
  local saved = module.db.buttonPoint
  if type(saved) == "table" and saved[1] then
    button:ClearAllPoints()
    button:SetPoint(saved[1], UIParent, saved[2], saved[3], saved[4])
  end
end

-- World map pins: the spawn points of the mob whose map button was clicked, drawn on the
-- map's canvas so they move and scale with it. Only on the map they belong to.
local MAX_MAP_PINS = 200
local mapPinFrame, mapPins = nil, {}

-- The game's own map pin, the one it draws for a waypoint. Not every client has it, so
-- this is the first of these it knows, or false: then the pins are the raid marker.
local PIN_ATLASES = { "Waypoint-MapPin-Untracked", "Waypoint-MapPin-Tracked" }
local pinAtlas
local function PinAtlas()
  if pinAtlas ~= nil then return pinAtlas end
  pinAtlas = false
  local info = C_Texture and C_Texture.GetAtlasInfo
  for _, atlas in ipairs(PIN_ATLASES) do
    local ok, found = pcall(info or error, atlas)
    if ok and found then
      pinAtlas = atlas
      break
    end
  end
  return pinAtlas
end

local UpdateMapPins

-- A pin is a frame so it can have a tooltip and take a shift-click. Clicks are passed on
-- to the map underneath as well, where the client allows, so pins don't get in its way.
local function PassClicks(pin)
  if pin.passes or InCombatLockdown() or not pin.SetPropagateMouseClicks then return end
  pin.passes = pcall(pin.SetPropagateMouseClicks, pin, true)
end

local function NewMapPin(index)
  local pin = CreateFrame("Frame", nil, mapPinFrame)
  pin.texture = pin:CreateTexture(nil, "OVERLAY")
  pin.texture:SetAllPoints()
  pin:EnableMouse(true)
  pin:SetScript("OnEnter", function(self)
    local shown = module.mapPins
    local spot = shown and shown.spots[index]
    if not spot then return end
    GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
    GameTooltip:AddLine(shown.name)
    GameTooltip:AddLine(("Known spawn point at %.1f, %.1f"):format(spot.x * 100, spot.y * 100), 1, 1, 1)
    if #shown.spots > 1 then
      GameTooltip:AddLine(("One of %d here. It may not be at this one."):format(#shown.spots), 1, 1, 1)
    end
    GameTooltip:AddLine("Shift-click: remove this pin", 0.6, 0.6, 0.6)
    GameTooltip:AddLine("Shift-right-click: remove them all", 0.6, 0.6, 0.6)
    GameTooltip:Show()
  end)
  pin:SetScript("OnLeave", function() GameTooltip:Hide() end)
  pin:SetScript("OnMouseUp", function(_, mouseButton)
    if not IsShiftKeyDown() then return end
    GameTooltip:Hide()
    module:RemoveMapPin(mouseButton ~= "RightButton" and index or nil)
  end)
  return pin
end

function UpdateMapPins()
  local shown = module.active and module.mapPins
  local canvas = WorldMapFrame and WorldMapFrame.GetCanvas and WorldMapFrame:GetCanvas()
  if not canvas then return end
  if not mapPinFrame then
    if not shown then return end
    mapPinFrame = CreateFrame("Frame", nil, canvas)
    mapPinFrame:SetAllPoints()
    mapPinFrame:SetFrameStrata("HIGH") -- above the map's own pins
  end
  local onThisMap = shown and WorldMapFrame:GetMapID() == shown.map
  mapPinFrame:SetShown(onThisMap and true or false)
  if not onThisMap then return end
  local width, height = canvas:GetWidth(), canvas:GetHeight()
  -- The canvas is scaled to fit the window; undo that so pins stay a readable size.
  local scale = canvas:GetEffectiveScale() / UIParent:GetEffectiveScale()
  local size = 16 / (scale > 0 and scale or 1)
  local marker = module.db.marker
  local atlas = PinAtlas()
  local count = math.min(#shown.spots, MAX_MAP_PINS)
  for i = 1, count do
    local spot = shown.spots[i]
    local pin = mapPins[i] or NewMapPin(i)
    mapPins[i] = pin
    PassClicks(pin)
    local texture = pin.texture
    if atlas then
      texture:SetAtlas(atlas)
      pin:SetSize(size * 1.4, size * 1.4)
    elseif marker > 0 then
      texture:SetTexture("Interface\\TargetingFrame\\UI-RaidTargetingIcon_" .. marker)
      texture:SetVertexColor(1, 1, 1)
      pin:SetSize(size, size)
    else
      texture:SetColorTexture(1, 0.82, 0) -- no marker chosen: a gold dot
      pin:SetSize(size / 2, size / 2)
    end
    pin:ClearAllPoints()
    -- A pin points at the spot with its tip; the other shapes sit on it.
    pin:SetPoint(atlas and "BOTTOM" or "CENTER", mapPinFrame, "TOPLEFT", spot.x * width, -spot.y * height)
    pin:Show()
  end
  for i = count + 1, #mapPins do mapPins[i]:Hide() end
end

-- Whether the pins are on screen now, so a second click on the map button can clear them.
function module.MapPinsShown()
  return mapPinFrame ~= nil and mapPinFrame:IsVisible()
end

local mapHooked = false
function module.ShowMapPins()
  if not WorldMapFrame then return end
  if not mapHooked then
    mapHooked = true
    local function Refresh() ns.Safe("finder map pins", UpdateMapPins) end
    WorldMapFrame:HookScript("OnShow", Refresh)
    if WorldMapFrame.OnMapChanged then hooksecurefunc(WorldMapFrame, "OnMapChanged", Refresh) end
  end
  local shown = module.mapPins
  -- Opening a panel from addon code is blocked in combat; the pins are there when you open it.
  if InCombatLockdown() and not WorldMapFrame:IsShown() then
    ns.Print("open your map to see where %s spawns", shown.name)
    return
  end
  if not WorldMapFrame:IsShown() then ToggleWorldMap() end
  WorldMapFrame:SetMapID(shown.map)
  ns.Safe("finder map pins", UpdateMapPins)
end

local function UpdateUI()
  local db = module.db
  local targets = db.targets
  if targets[1] then
    button:SetText(#targets > 1 and ("%s +%d"):format(targets[1], #targets - 1) or targets[1])
  else
    button:SetText("Target Finder")
  end
  -- Left for PLAYER_REGEN_ENABLED, which calls this again, when in combat.
  if not InCombatLockdown() then
    button:SetShown(module.active and db.showButton and (db.keepButton or #targets > 0))
  end
  UpdateTargetButton()
  pinFrame:SetShown(module.active and db.minimapPins and #targets > 0)
  UpdateMapPins() -- the mob may have left the list, or the marker changed
  if not module.active then
    module.offer = nil
    StaticPopup_Hide("ONEFORALLTARGETFINDER_SHARE")
  end
  if ns.RefreshPage then ns.RefreshPage() end
end

-- Called from events, including in combat and in instances: an error is noted, not raised.
function module.UpdateUI()
  ns.Safe("finder frames", UpdateUI)
end
