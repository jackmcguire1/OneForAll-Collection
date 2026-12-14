local _, ns = ...

-- Target Finder: keeps a macro that targets the mobs on your list. Addons can't target
-- units themselves, so the macro (and the button in FinderUI.lua that runs it) does it.

local MACRO_NAME = "OFAFind" -- not CrazyJackUtils' FUFind, so both addons can be installed
local SOLO_MACRO_NAME = "OFAFindOne" -- targets one mob: what the window's magnifying glasses run
local MACRO_ICON = "INV_MISC_QUESTIONMARK" -- shows the icon of whatever the macro would do
local MACRO_LIMIT = 255
local EMPTY_MACRO = "/tf" -- with nothing to find, the macro opens the window instead
local SEEN_LIMIT = 300
local HISTORY_LIMIT = 10
local DATABASE_BATCH = 500 -- names read per frame while loading QuestieDB's NPC list
local PING_GAP = 5         -- seconds the macro leaves out its ping after pinging a mob
local PING_GAP_MAX = 30    -- the longest it waits on the game's own ping cooldown

local module = ns.feature
module.defaults = {
  enabled = true,
  debug = false,
  targets = {},      -- names, in the order the macro tries them
  seen = {},         -- [npc name] = time() it was last seen, for search suggestions
  allowDead = false, -- also target corpses
  unmarkTagged = true, -- take the marker back off a mob found that another player has tagged
  marker = 1,        -- raid marker put on the mob found, 0 for none
  ping = true,       -- ping the mob found (the game's /ping, which it rate limits)
  showButton = true, -- the floating button
  keepButton = true, -- keep it on screen while there's nothing to find
  tooltip = true,    -- say so on the tooltip of a mob that's on the list
  targetButton = true, -- the Find button on the target frame
  targetMenu = true,   -- the entries in the target's right-click menu
  expanded = {},       -- [section key] = whether you left that section of the window open
  minimapPins = true,  -- show the mobs' known spawn points on the minimap
  history = {},        -- the last few mobs put on the find list, newest first
  acceptShares = true, -- ask before taking a find list another player shares with you
}
ns.finder = module
module.MACRO_NAME = MACRO_NAME
-- The raid markers the macro can put on the mob it finds.
module.MARKERS = {
  { key = 0, name = "No marker" },
  { key = 1, name = "Star" },
  { key = 2, name = "Circle" },
  { key = 3, name = "Diamond" },
  { key = 4, name = "Triangle" },
  { key = 5, name = "Moon" },
  { key = 6, name = "Square" },
  { key = 7, name = "Cross" },
  { key = 8, name = "Skull" },
}
module.SOLO_MACRO_NAME = SOLO_MACRO_NAME

local questGroups -- cached quests and their mobs; nil when the quest log has changed
local questNames  -- cached list of every mob name in questGroups
local SEEN_SHOWN = 30 -- how many recently seen mobs the window lists

-- Every NPC name from the QuestieDB addon, if it's installed (## OptionalDeps in the TOC).
local databaseState = "idle" -- idle | loading | ready | missing
local databaseLower = {}     -- lowercased names, sorted once loaded
local databaseNames = {}     -- [lowercased name] = name
local databaseIds = {}       -- [lowercased name] = NPC id, or a list of ids sharing the name
local servicePoints = {}     -- where vendors, trainers and the like stand: { c, n, w, service }
local targetPoints           -- where the mobs on the find list spawn; nil when the list changed
local areaMaps               -- [QuestieDB area id] = UiMapID; false if QuestieDB has no such table
local pendingNearest         -- service asked for while the NPC list was still loading
local rares = {}             -- QuestieDB's rare mobs: { id = ..., name = ..., elite = bool }
local zoneRares = {}         -- [UiMapID] = the rares that spawn on that map, with their spawn points

-- Classic's NPC flags, used if QuestieDB doesn't publish its own.
local FLAGS = {
  VENDOR = 4, FLIGHT_MASTER = 8, TRAINER = 16, INNKEEPER = 128, BANKER = 256,
  AUCTIONEER = 4096, STABLEMASTER = 8192, REPAIR = 16384,
}

-- The services Target Finder can find the nearest of. `class`: only your class's trainer.
-- `words`: the NPC's title must contain one of them (English clients). `group` is where the
-- menus list it: "service" (the default), "vendor" for a kind of vendor, or "profession"
-- for a trainer, which is what `words` without a group means.
local SERVICES = {
  { key = "vendor", name = "Vendor", flag = "VENDOR" },
  { key = "general", name = "General goods", flag = "VENDOR", group = "vendor",
    words = { "general goods", "general suppl" } },
  { key = "trade", name = "Trade goods", flag = "VENDOR", group = "vendor",
    words = { "trade goods", "trade suppl" } },
  { key = "reagents", name = "Reagents", flag = "VENDOR", group = "vendor", words = { "reagent" } },
  { key = "repair", name = "Repair", flag = "REPAIR" },
  { key = "banker", name = "Banker", flag = "BANKER" },
  { key = "innkeeper", name = "Innkeeper", flag = "INNKEEPER" },
  { key = "flight", name = "Flight master", flag = "FLIGHT_MASTER" },
  { key = "auctioneer", name = "Auctioneer", flag = "AUCTIONEER" },
  { key = "stable", name = "Stable master", flag = "STABLEMASTER" },
  { key = "class", name = "Class trainer", flag = "TRAINER", class = true },
  { key = "alchemy", name = "Alchemy", flag = "TRAINER", words = { "alchem" } },
  { key = "blacksmithing", name = "Blacksmithing", flag = "TRAINER", words = { "blacksmith" } },
  { key = "cooking", name = "Cooking", flag = "TRAINER", words = { "cook" } },
  { key = "enchanting", name = "Enchanting", flag = "TRAINER", words = { "enchant" } },
  { key = "engineering", name = "Engineering", flag = "TRAINER", words = { "engineer" } },
  { key = "firstaid", name = "First Aid", flag = "TRAINER", words = { "first aid", "physician", "surgeon" } },
  { key = "fishing", name = "Fishing", flag = "TRAINER", words = { "fish" } },
  { key = "herbalism", name = "Herbalism", flag = "TRAINER", words = { "herbalis" } },
  { key = "leatherworking", name = "Leatherworking", flag = "TRAINER", words = { "leatherwork" } },
  { key = "mining", name = "Mining", flag = "TRAINER", words = { "mining", "miner" } },
  { key = "skinning", name = "Skinning", flag = "TRAINER", words = { "skinn" } },
  { key = "tailoring", name = "Tailoring", flag = "TRAINER", words = { "tailor" } },
}
for _, service in ipairs(SERVICES) do
  service.group = service.group or (service.words and "profession" or "service")
end
module.SERVICES = SERVICES

local Plain = ns.Plain -- a value from the game, or nil if it's one of the game's secrets

local function IsSecret(value)
  return issecretvalue and issecretvalue(value)
end

-- A name safe to put in a macro: no macro syntax, tidy spacing. nil if nothing is left.
local function Clean(name)
  if IsSecret(name) or type(name) ~= "string" then return nil end
  name = name:gsub("[%[%];\r\n]", " "):gsub("%s+", " "):match("^ ?(.-) ?$")
  if name == "" then return nil end
  return name
end

---------------------------------------------------------------------------
-- The macro
---------------------------------------------------------------------------

-- The macro lines that mark the target, or nil with no marker chosen. Setting a marker a
-- mob already has takes it off, which is what pressing the macro twice on the same mob
-- would do, so the marker is cleared first and then set.
function module:MarkLines()
  local db = self.db
  if db.marker <= 0 then return nil end
  local condition = db.allowDead and "[exists]" or "[exists,nodead]"
  return ("/tm %s 0\n/tm %s %d"):format(condition, condition, db.marker)
end

-- The macro line that pings the target, or nil. The game limits how often you can ping, so
-- it only pings a mob it found, and is left out for a while after a ping (see Pinged).
-- "Ping" is no ping type the game knows, so it picks one for the mob, as from the ping key.
function module:PingLine()
  local db = self.db
  if not db.ping or self.pingResting then return nil end
  return db.allowDead and "/ping [@target,exists] Ping" or "/ping [@target,exists,nodead] Ping"
end

-- What the macro does once it has a target: mark it, ping it. nil if neither.
function module:TailText()
  local tail = {}
  tail[#tail + 1] = self:MarkLines()
  tail[#tail + 1] = self:PingLine()
  if #tail == 0 then return nil end
  return table.concat(tail, "\n")
end

-- The macro body, and how many of the targets fit in it.
function module:MacroText()
  local db = self.db
  local tail = self:TailText()
  -- Clearing first means a miss leaves you with no target, not the old one marked.
  local lines, used = { "/cleartarget" }, 0
  for i, name in ipairs(db.targets) do
    local added = { "/targetexact " .. (i > 1 and "[noexists] " or "") .. name }
    if not db.allowDead then added[2] = "/cleartarget [dead]" end
    local length = #table.concat(lines, "\n") + 1 + #table.concat(added, "\n") + (tail and #tail + 1 or 0)
    if length > MACRO_LIMIT then break end
    for _, line in ipairs(added) do table.insert(lines, line) end
    used = i
  end
  if used == 0 then return EMPTY_MACRO, 0 end
  if tail then table.insert(lines, tail) end
  return table.concat(lines, "\n"), used
end

-- A macro body that targets just `name`.
function module:MacroTextFor(name)
  local db = self.db
  local lines = { "/cleartarget", "/targetexact " .. name }
  if not db.allowDead then table.insert(lines, "/cleartarget [dead]") end
  local tail = self:TailText()
  if tail then table.insert(lines, tail) end
  return table.concat(lines, "\n")
end

-- How long until the game lets you ping again, in seconds; 0 if it won't say.
local function PingCooldown()
  if not (C_Ping and C_Ping.GetCooldownInfo and GetTime) then return 0 end
  local ok, info = pcall(C_Ping.GetCooldownInfo)
  if not ok or type(info) ~= "table" then return 0 end
  local ends = Plain(info.endTimeMs)
  if type(ends) ~= "number" then return 0 end
  return math.max(0, math.min(PING_GAP_MAX, ends / 1000 - GetTime()))
end

-- The macro has just found a mob, so it pinged it if pings are on. Pressing it again on
-- the same mob, as people do, would only ping it again and run into the game's limit, so
-- the ping comes out of both macros for PING_GAP seconds, or until the game's cooldown
-- ends. Macros can't change in combat, so there the game's own limit is all there is.
function module:Pinged()
  if not self.db.ping or self.pingResting or not C_Timer or InCombatLockdown() then return end
  self.pingResting = true
  self:Sync(false)
  C_Timer.After(math.max(PING_GAP, PingCooldown()), function()
    self.pingResting = nil
    self:Sync(false) -- in combat, left for PLAYER_REGEN_ENABLED
  end)
end

-- Writes the second macro, which targets just `name`. A magnifying glass calls this as
-- it's clicked, then runs that macro, so the main one always holds the whole list.
-- Made the first time it's needed. Returns false if it couldn't be written.
function module:Solo(name)
  if InCombatLockdown() then return false end
  self.soloName = name
  local text = self:MacroTextFor(name)
  local index = GetMacroIndexByName(SOLO_MACRO_NAME)
  if index and index > 0 then
    EditMacro(index, nil, nil, text)
    return true
  end
  local ok, result = pcall(CreateMacro, SOLO_MACRO_NAME, MACRO_ICON, text, nil)
  if not ok or not result then
    ns.Print("couldn't create the %s macro - is your general macro list full?", SOLO_MACRO_NAME)
    return false
  end
  return true
end

-- Puts the macro on the cursor, to drop on an action bar: made first if need be, since
-- this is a player action. Returns false, after saying why, in combat.
function module:PickUpMacro()
  if InCombatLockdown() then
    ns.Print("can't pick up the macro in combat")
    return false
  end
  self:Sync(true)
  PickupMacro(MACRO_NAME)
  return true
end

-- Writes the macro. Macros can't be changed in combat, so that waits until it ends.
-- create: make the macro if it doesn't exist. Never done at login, when the macro list
-- may not have loaded and a second copy would be made.
function module:Sync(create)
  self.pendingCreate = self.pendingCreate or create
  if InCombatLockdown() then
    self.dirty = true
    return
  end
  create, self.pendingCreate, self.dirty = self.pendingCreate, nil, nil
  local text = self:MacroText()
  local index = GetMacroIndexByName(MACRO_NAME)
  if index and index > 0 then
    EditMacro(index, nil, nil, text)
  elseif create then
    local ok, result = pcall(CreateMacro, MACRO_NAME, MACRO_ICON, text, nil)
    if not ok or not result then
      ns.Print("couldn't create the %s macro - is your general macro list full?", MACRO_NAME)
    end
  end
  ns.Debug("macro: %s", (text:gsub("\n", " | ")))
end

local function Changed(self)
  targetPoints = nil
  -- The world map stops showing a mob once it's off the find list.
  local pinned = self.mapPins
  if pinned then
    self.mapPins = nil
    for _, name in ipairs(self.db.targets) do
      if name == pinned.name then self.mapPins = pinned end
    end
  end
  self:Sync(#self.db.targets > 0)
  if self.UpdateUI then self.UpdateUI() end
  if ns.ListChanged then ns.ListChanged() end
end
module.Changed = Changed

---------------------------------------------------------------------------
-- The target list
---------------------------------------------------------------------------

local function IndexOf(list, name)
  name = name:lower()
  for i, other in ipairs(list) do
    if other:lower() == name then return i end
  end
end

-- Notes that `name` went on the find list, for the window's History section.
local function Remember(self, name)
  local history = self.db.history
  local at = IndexOf(history, name)
  if at then table.remove(history, at) end
  table.insert(history, 1, name)
  for i = #history, HISTORY_LIMIT + 1, -1 do history[i] = nil end
end

function module:SetTargets(names)
  local targets = {}
  for _, name in ipairs(names) do
    name = Clean(name)
    if name and not IndexOf(targets, name) then table.insert(targets, self:KnownName(name)) end
  end
  self.db.targets = targets
  for i = #targets, 1, -1 do Remember(self, targets[i]) end -- so the first ends up newest
  Changed(self)
end

function module:Add(name)
  name = Clean(name)
  if not name or IndexOf(self.db.targets, name) then return end
  name = self:KnownName(name)
  table.insert(self.db.targets, name)
  Remember(self, name)
  Changed(self)
end

-- Moves `name` up the list (direction -1), so the macro tries it sooner, or down (1).
-- Returns false if it isn't on the list or is already at that end.
function module:Move(name, direction)
  local targets = self.db.targets
  local from = Clean(name) and IndexOf(targets, Clean(name))
  if not from or not targets[from + direction] then return false end
  local to = from + direction
  targets[from], targets[to] = targets[to], targets[from]
  Changed(self)
  return true
end

function module:Remove(name)
  local index = Clean(name) and IndexOf(self.db.targets, Clean(name))
  if not index then return false end
  table.remove(self.db.targets, index)
  Changed(self)
  return true
end

-- The line for the tooltip of a mob called `name`, or nil if it isn't on the list.
function module:TooltipText(name)
  name = Clean(name)
  local targets = self.db.targets
  local index = name and IndexOf(targets, name)
  if not index then return nil end
  local _, used = self:MacroText()
  if index > used then return "Target Finder: on your list, but doesn't fit in the macro" end
  if #targets == 1 then return "Target Finder: the only mob you're finding" end
  return ("Target Finder: finding, %d of %d on your list"):format(index, #targets)
end

-- Whether `unit` is something to offer finding: it exists, has a name and isn't a player.
function module:CanFind(unit)
  if not Plain(UnitExists(unit)) or not Clean(UnitName(unit)) then return false end
  local isPlayer = UnitIsPlayer(unit)
  return not IsSecret(isPlayer) and not isPlayer
end

-- Finds `unit` by name: instead of the current list, or with `add` as well as it.
-- Returns false if there's no such unit.
function module:UseUnit(unit, add)
  local name = Plain(UnitExists(unit)) and Clean(UnitName(unit))
  if not name then return false end
  if add then self:Add(name) else self:SetTargets({ name }) end
  ns.Print("finding %s", table.concat(self.db.targets, ", "))
  return true
end

-- Finds whatever you're pointing at, or failing that your target.
function module:FindUnit()
  if not (self:UseUnit("mouseover") or self:UseUnit("target")) then
    ns.Print("hover over or target a mob first")
  end
end

---------------------------------------------------------------------------
-- Sharing the find list. An addon message carries the names; the receiver is asked
-- before anything changes, since the message comes from another player.
---------------------------------------------------------------------------

-- The same prefix and format as CrazyJackUtils, so players of either addon can share.
local SHARE_PREFIX = "CJUFind"
local SHARE_VERSION = "1"    -- first field of a message, so a later format can be told apart
local SHARE_BYTES = 250      -- an addon message holds 255
local SHARE_MAX_NAMES = 20
local SHARE_NAME_BYTES = 64
local SHARE_COOLDOWN = 10    -- seconds between offers from the same player
local SHARE_CHANNELS = { WHISPER = true, PARTY = true, RAID = true }
local SHARE_ECHO = 5         -- seconds a message we sent may take to come back to us
local lastOffer = {}         -- [sender] = time() of their last offer
local lastSent               -- { text = ..., at = time() } of the last list we sent

-- The addon message for the find list, and how many of the mobs fit in it.
function module:ShareText()
  local text, sent = SHARE_VERSION, 0
  for _, name in ipairs(self.db.targets) do
    if #text + 1 + #name > SHARE_BYTES then break end
    text = text .. ";" .. name
    sent = sent + 1
  end
  return text, sent
end

-- Sends the find list to `player`, or to your raid or party without one.
-- Returns false, after saying why, if it couldn't be sent.
function module:Share(player)
  if #self.db.targets == 0 then
    ns.Print("your find list is empty, so there's nothing to share")
    return false
  end
  local channel
  if player then
    channel = "WHISPER"
  elseif IsInRaid() then
    channel = "RAID"
  elseif IsInGroup() then
    channel = "PARTY"
  else
    ns.Print("you're not in a group - /tf share <player> sends it to one player")
    return false
  end
  local text, sent = self:ShareText()
  local result = C_ChatInfo.SendAddonMessage(SHARE_PREFIX, text, channel, player)
  -- Older clients return a boolean, newer ones Enum.SendAddonMessageResult (0 is success).
  if sent == 0 or result == false or (type(result) == "number" and result ~= 0) then
    ns.Print("couldn't send your find list%s", sent == 0 and " - the first name is too long" or "")
    return false
  end
  lastSent = { text = text, at = time() }
  ns.Print("sent your find list (%d of %d mobs) to %s, who'll be asked to accept it",
    sent, #self.db.targets, player or channel:lower())
  return true
end

-- The player you have targeted, as a name to whisper, or nil if it isn't another player.
local function TargetPlayer()
  if not Plain(UnitExists("target")) then return nil end
  if not Plain(UnitIsPlayer("target")) or Plain(UnitIsUnit("target", "player")) ~= false then return nil end
  local name, realm = UnitName("target")
  name, realm = Plain(name), Plain(realm)
  if type(name) ~= "string" then return nil end
  if type(realm) == "string" and realm ~= "" then return name .. "-" .. realm end
  return name
end

-- What the window's Share button does: your target if it's a player, else your group.
function module:ShareWithTarget()
  return self:Share(TargetPlayer())
end

-- Takes the names out of a message. nil if it isn't one of ours or holds no usable name.
local function ParseShare(text)
  local fields = {}
  for field in text:gmatch("[^;]+") do table.insert(fields, field) end
  if fields[1] ~= SHARE_VERSION then return nil end
  local names = {}
  for i = 2, #fields do
    if #names >= SHARE_MAX_NAMES then break end
    -- Control characters and "|" (colour and link codes) can't come from a real mob name.
    local name = #fields[i] <= SHARE_NAME_BYTES and Clean((fields[i]:gsub("[%c|]", " ")))
    if name and not IndexOf(names, name) then table.insert(names, name) end
  end
  if #names == 0 then return nil end
  return names
end

-- Whether a message from `sender` is one we sent, come back to us through the group.
-- By name first, then by being the text we just sent, so our own list isn't offered back
-- to us whatever name it arrives under.
local function FromSelf(sender, text)
  local me = Plain(UnitName("player"))
  local name = sender:match("^[^-]+")
  if type(me) == "string" and name and name:lower() == me:lower() then return true end
  return lastSent ~= nil and lastSent.text == text and time() - lastSent.at <= SHARE_ECHO
end

-- A find list arrived from `sender`. Holds it as the pending offer and, if the UI is
-- loaded, asks the player; nothing changes until AcceptShare.
function module:ReceiveShare(sender, text)
  if not self.db.acceptShares then return end
  if C_FriendList and C_FriendList.IsIgnored and C_FriendList.IsIgnored(sender) then return end
  local names = ParseShare(text)
  if not names then return end
  local now = time()
  if lastOffer[sender] and now - lastOffer[sender] < SHARE_COOLDOWN then return end
  lastOffer[sender] = now
  local from = sender:match("^[^-]+") or sender -- without their realm
  self.offer = { sender = from, names = names }
  ns.Print("%s wants to share their find list: %s", from, table.concat(names, ", "))
  if self.ShowOffer then self.ShowOffer(from, names) end
end

-- The player said yes: the shared list replaces yours, or with `add` goes in front of it.
-- Either way the sender's order is kept, since the macro tries mobs in list order.
function module:AcceptShare(add)
  local offer = self.offer
  self.offer = nil
  if not (offer and self.active) then return false end
  if add then
    -- Their mobs first; SetTargets drops any of yours that are already among them.
    local merged = {}
    for _, name in ipairs(offer.names) do table.insert(merged, name) end
    for _, name in ipairs(self.db.targets) do table.insert(merged, name) end
    self:SetTargets(merged)
  else
    self:SetTargets(offer.names)
  end
  ns.Print("finding %s, shared by %s", table.concat(self.db.targets, ", "), offer.sender)
  return true
end

function module:DeclineShare()
  self.offer = nil
end

---------------------------------------------------------------------------
-- Suggestions: mobs from your quests, then mobs you've seen
---------------------------------------------------------------------------

-- "Black Ooze slain: 3/10" or "3/10 Black Ooze slain" -> "Black Ooze" (English clients).
local function ObjectiveName(text)
  text = text:gsub("^%d+/%d+%s*", ""):gsub("%s*:%s*%d+/%d+$", "")
  text = text:gsub("%s+slain$", ""):gsub("%s+killed$", "")
  return Clean(text)
end

-- Mobs QuestieDB says quest `questID` needs: ones to kill, and ones that drop its items.
-- Each is { name = ..., item = the item it drops, if that's why it's here }.
local function DatabaseMobs(questID)
  local quests, npcs, items = QuestDB, NpcDB, ItemDB
  if not (type(quests) == "table" and quests.objectives and type(npcs) == "table" and npcs.name) then return {} end
  local mobs = {}
  local function add(npcID, item)
    local name = Clean(npcs.name(npcID))
    if name then table.insert(mobs, { name = name, item = item }) end
  end
  -- QuestieDB's objectives: [1] creatures, [3] items, [5] kill credits (several creatures count).
  local ok = pcall(function()
    local objectives = quests.objectives(questID) or {}
    for _, objective in ipairs(objectives[1] or {}) do add(objective[1]) end
    for _, objective in ipairs(objectives[5] or {}) do
      for _, npcID in ipairs(objective[1] or {}) do add(npcID) end
    end
    if type(items) == "table" and items.npcDrops then
      for _, objective in ipairs(objectives[3] or {}) do
        local item = items.name and Clean(items.name(objective[1])) or "an item"
        for _, npcID in ipairs(items.npcDrops(objective[1]) or {}) do add(npcID, item) end
      end
    end
  end)
  return ok and mobs or {}
end

-- Without QuestieDB: mob names read out of the unfinished kill objectives' text.
local function TextMobs(objectives)
  local mobs = {}
  for _, objective in ipairs(objectives) do
    local text = Plain(objective.text)
    if Plain(objective.type) == "monster" and not Plain(objective.finished) and type(text) == "string" then
      local name = ObjectiveName(text)
      if name then table.insert(mobs, { name = name }) end
    end
  end
  return mobs
end

-- Your unfinished quests that have mobs to find, in quest log order:
-- { key = "quest123", title = ..., mobs = { { name = ..., item = ... }, ... } }.
local function QuestGroups()
  if questGroups then return questGroups end
  questGroups = {}
  local log = C_QuestLog
  if not (log and log.GetNumQuestLogEntries and log.GetInfo and log.GetQuestObjectives) then return questGroups end
  for i = 1, log.GetNumQuestLogEntries() do
    local info = log.GetInfo(i)
    local questID = info and not Plain(info.isHeader) and Plain(info.questID)
    if info and questID then
      local objectives = log.GetQuestObjectives(questID) or {}
      local unfinished = #objectives == 0
      for _, objective in ipairs(objectives) do
        if not Plain(objective.finished) then unfinished = true end
      end
      local found = unfinished and DatabaseMobs(questID) or {}
      if unfinished and #found == 0 then found = TextMobs(objectives) end
      local mobs, have = {}, {}
      for _, mob in ipairs(found) do
        local lower = mob.name:lower()
        if not have[lower] then
          have[lower] = true
          table.insert(mobs, mob)
        end
      end
      table.sort(mobs, function(a, b) return a.name < b.name end)
      if #mobs > 0 then
        local title = Plain(info.title)
        title = type(title) == "string" and title or "Quest"
        table.insert(questGroups, { key = "quest" .. questID, title = title, mobs = mobs })
      end
    end
  end
  return questGroups
end

local function QuestNames()
  if questNames then return questNames end
  questNames = {}
  local have = {}
  for _, group in ipairs(QuestGroups()) do
    for _, mob in ipairs(group.mobs) do
      if not have[mob.name] then
        have[mob.name] = true
        table.insert(questNames, mob.name)
      end
    end
  end
  table.sort(questNames)
  return questNames
end

local function SeenNames(seen)
  local names = {}
  for name in pairs(seen) do table.insert(names, name) end
  table.sort(names, function(a, b)
    if seen[a] ~= seen[b] then return seen[a] > seen[b] end -- most recent first
    return a < b
  end)
  return names
end

function module:DatabaseState()
  return databaseState
end

---------------------------------------------------------------------------
-- Where NPCs are: QuestieDB's spawn points, as world positions in yards
---------------------------------------------------------------------------

-- A QuestieDB field of NPC `id`, or nil if it has none or this QuestieDB lacks the field.
local function Field(npcs, field, id)
  local read = npcs[field]
  if type(read) ~= "function" then return nil end
  local ok, value = pcall(read, id)
  return ok and value or nil
end

-- QuestieDB keys spawn points by area id; the game's map functions want UiMapIDs.
local function AreaMaps()
  if areaMaps ~= nil then return areaMaps end
  areaMaps = false
  local ok, zones = pcall(function() return LibQuestieDB.Support.Get("ZoneDB").private end)
  if not ok or type(zones) ~= "table" then return areaMaps end
  local maps = {}
  -- Both are Lua source for a table. The second corrects the first.
  for _, field in ipairs({ "areaIdToUiMapId", "areaIdToUiMapIdOverride" }) do
    local chunk = type(zones[field]) == "string" and loadstring(zones[field])
    local read, rows = pcall(chunk or error)
    if read and type(rows) == "table" then
      for area, map in pairs(rows) do maps[area] = map end
    end
  end
  if next(maps) then areaMaps = maps end
  return areaMaps
end

-- Every spawn point of NPC `id` as { c = continent, n = yards north, w = yards west,
-- map = its UiMapID, x = ..., y = ... }, x and y being 0 to 1 from the map's top left.
local function SpawnPoints(npcs, id)
  local points = {}
  local maps, api = AreaMaps(), C_Map
  local spawns = Field(npcs, "spawns", id)
  if not maps or type(spawns) ~= "table" or not (api and api.GetWorldPosFromMapPos) then return points end
  for area, coords in pairs(spawns) do
    local map = maps[area]
    if type(map) == "number" and map > 0 and type(coords) == "table" then
      for _, coord in ipairs(coords) do
        local x, y = coord[1], coord[2]
        if type(x) == "number" and type(y) == "number" and x >= 0 and y >= 0 then -- -1: in an instance
          local at = CreateVector2D and CreateVector2D(x / 100, y / 100) or { x = x / 100, y = y / 100 }
          local ok, continent, pos = pcall(api.GetWorldPosFromMapPos, map, at)
          if ok and type(pos) == "table" and type(pos.x) == "number" and type(pos.y) == "number" then
            table.insert(points, { c = continent, n = pos.x, w = pos.y, map = map, x = x / 100, y = y / 100 })
          end
        end
      end
    end
  end
  return points
end

-- Where you are, in the same terms: yards north, yards west, continent. nil where the
-- game won't say, such as inside instances.
function module:PlayerPosition()
  if not UnitPosition then return nil end
  local n, w, _, continent = UnitPosition("player")
  n, w, continent = Plain(n), Plain(w), Plain(continent)
  if type(n) ~= "number" or type(w) ~= "number" or continent == nil then return nil end
  return n, w, continent
end

local function HasFlag(flags, flag)
  return math.floor(flags / flag) % 2 == 1
end

local function FlagValue(name)
  local lib = LibQuestieDB
  local published = type(lib) == "table" and type(lib.Enum) == "table"
    and type(lib.Enum.npcFlags) == "table" and lib.Enum.npcFlags[name]
  return type(published) == "number" and published or FLAGS[name]
end

-- QuestieDB has some NPCs in the new Forever zones with no flags at all, flight masters
-- among them (Riverglades' two, for one). Their title still says what they do.
local TITLE_FLAGS = {
  { "FLIGHT_MASTER", { "flight master", "wind rider master", "gryphon master", "hippogryph master",
    "bat handler", "wyvern master" } },
  { "STABLEMASTER", { "stable master", "stablemaster" } },
  { "BANKER", { "banker" } },
  { "AUCTIONEER", { "auctioneer" } },
  { "INNKEEPER", { "innkeeper" } },
  { "VENDOR", { "trade goods", "general goods", "reagent" } },
}

-- The flags a title implies, or nil if it implies none.
local function TitleFlags(title)
  if not title then return nil end
  title = title:lower()
  local flags = 0
  for _, rule in ipairs(TITLE_FLAGS) do
    for _, word in ipairs(rule[2]) do
      if title:find(word, 1, true) then
        flags = flags + FlagValue(rule[1])
        break
      end
    end
  end
  return flags > 0 and flags or nil
end

-- The keys of the services an NPC with these flags and this title ("Warrior Trainer") offers.
local function ServiceKeys(flags, title, class)
  local keys = {}
  title = title and title:lower() or ""
  for _, service in ipairs(SERVICES) do
    local offers = HasFlag(flags, FlagValue(service.flag))
    if offers and service.class then
      offers = class ~= nil and title == class .. " trainer"
    elseif offers and service.words then
      offers = false
      for _, word in ipairs(service.words) do
        if title:find(word, 1, true) then offers = true end
      end
    end
    if offers then table.insert(keys, service.key) end
  end
  return keys
end

-- Notes where NPC `id` stands if it offers a service to your faction.
local function ReadService(npcs, id, name, faction, class)
  local flags = Field(npcs, "npcFlags", id)
  local title = Field(npcs, "subName", id)
  title = type(title) == "string" and title ~= "" and title or nil
  local friendly = Field(npcs, "friendlyToFaction", id)
  if type(flags) ~= "number" then
    -- No flags at all. Trust the title only for an NPC that's friendly to someone: with no
    -- faction either, it's more likely a hostile mob than a service.
    flags = type(friendly) == "string" and TitleFlags(title) or nil
    if not flags then return end
  elseif flags < 4 then
    return -- below 4: just gossip and quests
  end
  local keys = ServiceKeys(flags, title, class)
  if #keys == 0 then return end
  if faction and type(friendly) == "string" and not friendly:find(faction, 1, true) then return end
  local service = { name = name, title = title, keys = keys }
  for _, point in ipairs(SpawnPoints(npcs, id)) do
    point.service = service
    table.insert(servicePoints, point)
  end
end

local COMPASS = { "east", "north-east", "north", "north-west", "west", "south-west", "south", "south-east" }

local function Direction(east, north)
  return COMPASS[math.floor(math.atan2(north, east) / (math.pi / 4) + 0.5) % 8 + 1]
end

-- The nearest NPC offering each service on your continent:
-- [service key] = { name = ..., title = ..., distance = yards, direction = "north-east" }.
-- nil if the game won't say where you are.
function module:NearestServices()
  local n, w, continent = self:PlayerPosition()
  if not n then return nil end
  local best, bestPoint = {}, {}
  for _, point in ipairs(servicePoints) do
    if point.c == continent then
      local distance = (point.n - n) ^ 2 + (point.w - w) ^ 2
      for _, key in ipairs(point.service.keys) do
        if not best[key] or distance < best[key] then best[key], bestPoint[key] = distance, point end
      end
    end
  end
  local found = {}
  for key, point in pairs(bestPoint) do
    found[key] = { name = point.service.name, title = point.service.title,
      distance = math.sqrt(best[key]), direction = Direction(w - point.w, point.n - n) }
  end
  return found
end

local function ServiceNamed(text)
  text = text:lower()
  for _, service in ipairs(SERVICES) do
    if service.key == text or service.name:lower() == text then return service end
  end
end

-- Finds the nearest NPC offering service `key`, replacing the find list.
function module:FindNearest(key)
  local service = ServiceNamed(key)
  if not service then return end
  self:LoadDatabase()
  if databaseState == "loading" then
    pendingNearest = service.key
    ns.Print("reading QuestieDB's NPC list - one moment")
    return
  end
  if databaseState == "missing" or not AreaMaps() then
    ns.Print("finding the nearest %s needs the QuestieDB addon", service.name:lower())
    return
  end
  local found = self:NearestServices()
  local hit = found and found[service.key]
  if not found then
    ns.Print("the game doesn't say where you are in here, so the nearest one can't be worked out")
  elseif not hit then
    ns.Print("QuestieDB doesn't know a %s on this continent", service.name:lower())
  else
    self:SetTargets({ hit.name })
    ns.Print("nearest %s: %s%s, %d yards %s", service.name:lower(), hit.name,
      hit.title and (" <" .. hit.title .. ">") or "", hit.distance + 0.5, hit.direction)
  end
end

-- Where the mobs on the find list are known to spawn.
local function TargetPoints(self)
  if targetPoints then return targetPoints end
  if databaseState ~= "ready" then return {} end
  targetPoints = {}
  for _, name in ipairs(self.db.targets) do
    local ids = databaseIds[name:lower()]
    if type(ids) == "number" then ids = { ids } end
    for _, id in ipairs(ids or {}) do
      for _, point in ipairs(SpawnPoints(NpcDB, id)) do table.insert(targetPoints, point) end
    end
  end
  return targetPoints
end

-- Pins for the minimap: the find list's spawn points within `radius` yards of you, nearest
-- first, at most `limit`. Each is { x = ..., y = ... } in minimap radii right of and above
-- its centre. If none are that close, the nearest one, pushed out to the rim, with
-- edge = true. `facing`: your facing in radians if the minimap rotates with you.
function module:MinimapPins(radius, facing, limit)
  local pins = {}
  self:LoadDatabase()
  local n, w, continent = self:PlayerPosition()
  if not n then return pins end
  local nearest
  for _, point in ipairs(TargetPoints(self)) do
    if point.c == continent then
      local east, south = w - point.w, n - point.n
      local pin = { x = east / radius, y = -south / radius, distance = math.sqrt(east ^ 2 + south ^ 2) }
      if facing then
        local sin, cos = math.sin(facing), math.cos(facing)
        pin.x, pin.y = (east * cos - south * sin) / radius, -(south * cos + east * sin) / radius
      end
      if pin.distance <= radius then table.insert(pins, pin) end
      if not nearest or pin.distance < nearest.distance then nearest = pin end
    end
  end
  if #pins == 0 and nearest then
    nearest.x, nearest.y = nearest.x * radius / nearest.distance, nearest.y * radius / nearest.distance
    nearest.edge = true
    return { nearest }
  end
  table.sort(pins, function(a, b) return a.distance < b.distance end)
  for i = #pins, limit + 1, -1 do pins[i] = nil end
  return pins
end

-- Where to show mob `name` on the world map: the map holding its spawn point nearest you,
-- and that mob's spawn points on it as { x = ..., y = ... }, 0 to 1 from the top left.
-- Where the game won't say where you are, or the mob isn't on your continent, the map
-- with the most spawn points. nil if QuestieDB knows none, as for mobs inside dungeons.
function module:MapSpots(name)
  if databaseState ~= "ready" then return nil end
  local ids = databaseIds[name:lower()]
  if type(ids) == "number" then ids = { ids } end
  local byMap, best, bestDistance = {}, nil, nil
  local n, w, continent = self:PlayerPosition()
  for _, id in ipairs(ids or {}) do
    for _, point in ipairs(SpawnPoints(NpcDB, id)) do
      byMap[point.map] = byMap[point.map] or {}
      table.insert(byMap[point.map], { x = point.x, y = point.y })
      if n and point.c == continent then
        local distance = (w - point.w) ^ 2 + (n - point.n) ^ 2
        if not bestDistance or distance < bestDistance then best, bestDistance = point.map, distance end
      end
    end
  end
  if not best then
    for map, spots in pairs(byMap) do
      local most = best and #byMap[best] or 0
      if #spots > most or (#spots == most and map < best) then best = map end
    end
  end
  if not best then return nil end
  return best, byMap[best]
end

-- Opens the world map on the zone where mob `name` spawns, with its spawn points pinned.
-- Asked again for the mob whose pins are on screen, it clears them.
-- Returns whether there are now pins to show.
function module:ShowOnMap(name)
  if self.mapPins and self.mapPins.name == name and self.MapPinsShown and self.MapPinsShown() then
    self.mapPins = nil
    if self.UpdateUI then self.UpdateUI() end
    return false
  end
  self:LoadDatabase()
  if databaseState == "loading" then
    ns.Print("reading QuestieDB's NPC list - try again in a moment")
    return false
  end
  if databaseState == "missing" or not AreaMaps() then
    ns.Print("showing a mob on the map needs the QuestieDB addon")
    return false
  end
  local map, spots = self:MapSpots(name)
  if not map then
    ns.Print("QuestieDB doesn't know where %s spawns - it may be inside a dungeon", name)
    return false
  end
  self.mapPins = { name = name, map = map, spots = spots }
  if self.ShowMapPins then self.ShowMapPins() end
  return true
end

---------------------------------------------------------------------------
-- Rares in the zone you're in
---------------------------------------------------------------------------

-- QuestieDB's NPC ranks.
local RANK_RARE_ELITE, RANK_RARE = 2, 4
local UI_MAP_ZONE = 3 -- Enum.UIMapType.Zone: maps below it (micro maps, dungeons) climb to it

-- Whether you're inside a dungeon, raid, battleground or arena. There the game keeps your
-- map position to itself and QuestieDB has no spawn points, so there's no zone to list.
local function InInstance()
  if not IsInInstance then return false end
  local ok, inside = pcall(IsInInstance)
  -- A secret answer is treated as inside: that only happens where we'd have nothing to show.
  return not ok or IsSecret(inside) or inside == true or inside == 1
end

-- The zone map you're on, climbing from a city or cave map to its zone, and its name.
-- nil where the game won't say.
local function PlayerZone()
  local api = C_Map
  if not (api and api.GetBestMapForUnit) then return nil end
  local ok, map = pcall(api.GetBestMapForUnit, "player")
  map = ok and Plain(map) or nil
  if type(map) ~= "number" then return nil end
  local name
  for _ = 1, 5 do -- a few steps at most; the map tree is shallow
    local read, mapInfo = false, nil
    if api.GetMapInfo then read, mapInfo = pcall(api.GetMapInfo, map) end
    if not read or type(mapInfo) ~= "table" then break end
    name = Plain(mapInfo.name)
    local kind, parent = Plain(mapInfo.mapType), Plain(mapInfo.parentMapID)
    if type(kind) ~= "number" or kind <= UI_MAP_ZONE or type(parent) ~= "number" or parent <= 0 then break end
    map = parent
  end
  return map, type(name) == "string" and name or nil
end

-- The rares known to spawn on map `map`, with their spawn points there. Read once per map.
local function RaresOn(map)
  if zoneRares[map] then return zoneRares[map] end
  local found = {}
  for _, rare in ipairs(rares) do
    local points = {}
    for _, point in ipairs(SpawnPoints(NpcDB, rare.id)) do
      if point.map == map then table.insert(points, point) end
    end
    if #points > 0 then
      -- Two rares can share a name (one per faction's version of a zone); list it once.
      local same
      for _, other in ipairs(found) do
        if other.name == rare.name then same = other end
      end
      if same then
        for _, point in ipairs(points) do table.insert(same.points, point) end
      else
        table.insert(found, { name = rare.name, elite = rare.elite, points = points })
      end
    end
  end
  zoneRares[map] = found
  return found
end

-- The rares in the zone you're in: the zone's name and a list of
-- { name = ..., elite = bool, distance = yards to its nearest spawn point, or nil },
-- nearest first. Returns nil and why there's nothing to list:
--   "instance" inside a dungeon, raid, battleground or arena
--   "database" without QuestieDB, or while its NPC list is still loading
--   "zone"     where the game won't say which zone you're in
function module:ZoneRares()
  if InInstance() then return nil, "instance" end
  if databaseState ~= "ready" or not AreaMaps() then return nil, "database" end
  local map, zoneName = PlayerZone()
  if not map then return nil, "zone" end
  local n, w, continent = self:PlayerPosition()
  local list = {}
  for _, rare in ipairs(RaresOn(map)) do
    local best
    if n then
      for _, point in ipairs(rare.points) do
        if point.c == continent then
          local distance = math.sqrt((point.n - n) ^ 2 + (point.w - w) ^ 2)
          if not best or distance < best then best = distance end
        end
      end
    end
    table.insert(list, { name = rare.name, elite = rare.elite, distance = best })
  end
  table.sort(list, function(a, b)
    if a.distance and b.distance and a.distance ~= b.distance then return a.distance < b.distance end
    if (a.distance ~= nil) ~= (b.distance ~= nil) then return a.distance ~= nil end
    return a.name < b.name
  end)
  return list, zoneName
end

-- The game marks rares on the minimap with these vignettes: [lowercased atlas] = elite.
-- (Treasures and events use other atlases.)
local RARE_VIGNETTES = { vignettekill = false, vignettekillelite = true }

-- Rares the game is showing on your minimap right now, from its vignettes, the same thing
-- RareScanner watches. Needs no other addon. A list of
-- { name = ..., elite = bool, distance = yards, or nil }, nearest first, or nil and why:
--   "instance" inside a dungeon, raid, battleground or arena
--   "none"     on a client without vignettes
function module:NearbyRares()
  if InInstance() then return nil, "instance" end
  local api = C_VignetteInfo
  if not (api and api.GetVignettes and api.GetVignetteInfo) then return nil, "none" end
  local ok, guids = pcall(api.GetVignettes)
  local list = {}
  if not ok or type(guids) ~= "table" then return list end
  local map = PlayerZone()
  local n, w, continent = self:PlayerPosition()
  local listed = {}
  for _, guid in ipairs(guids) do
    guid = Plain(guid)
    local read, info = false, nil
    if guid ~= nil then read, info = pcall(api.GetVignetteInfo, guid) end
    if read and type(info) == "table" then
      local atlas, name = Plain(info.atlasName), Plain(info.name)
      local object, dead = Plain(info.objectGUID), Plain(info.isDead)
      local elite -- nil unless it's a rare's vignette
      if type(atlas) == "string" then elite = RARE_VIGNETTES[atlas:lower()] end
      -- A rare mob, not a treasure that borrowed the look: its object is a creature.
      local creature = type(object) ~= "string" or object:find("^Creature") or object:find("^Vehicle")
      if elite ~= nil and creature and dead ~= true and type(name) == "string" and name ~= ""
        and not listed[name] then
        listed[name] = true
        local distance
        if map and n and api.GetVignettePosition then
          local placed, pos = pcall(api.GetVignettePosition, guid, map)
          local x, y
          if placed and type(pos) == "table" then x, y = Plain(pos.x), Plain(pos.y) end
          if type(x) == "number" and type(y) == "number" and C_Map and C_Map.GetWorldPosFromMapPos then
            local at = CreateVector2D and CreateVector2D(x, y) or { x = x, y = y }
            local found, c, world = pcall(C_Map.GetWorldPosFromMapPos, map, at)
            if found and c == continent and type(world) == "table" and type(world.x) == "number"
              and type(world.y) == "number" then
              distance = math.sqrt((world.x - n) ^ 2 + (world.y - w) ^ 2)
            end
          end
        end
        table.insert(list, { name = name, elite = elite, distance = distance })
      end
    end
  end
  table.sort(list, function(a, b)
    if a.distance and b.distance and a.distance ~= b.distance then return a.distance < b.distance end
    if (a.distance ~= nil) ~= (b.distance ~= nil) then return a.distance ~= nil end
    return a.name < b.name
  end)
  return list
end

-- Takes one spawn point off the world map, or all of them without an index.
function module:RemoveMapPin(index)
  local pinned = self.mapPins
  if not pinned then return end
  if index then table.remove(pinned.spots, index) end
  if not index or #pinned.spots == 0 then self.mapPins = nil end
  if self.UpdateUI then self.UpdateUI() end
end

-- Reads every NPC name out of QuestieDB, a batch per frame so the game doesn't stall.
-- Called when the window first opens, so players who never search don't pay for it.
function module:LoadDatabase()
  if databaseState ~= "idle" then return end
  local npcs = NpcDB
  local ok, ids
  if type(npcs) == "table" and npcs.GetAllIds and npcs.name then ok, ids = pcall(npcs.GetAllIds) end
  if not ok or type(ids) ~= "table" then
    databaseState = "missing"
    return
  end
  databaseState = "loading"
  local index = 1
  local side = UnitFactionGroup and UnitFactionGroup("player")
  local faction = side == "Alliance" and "A" or side == "Horde" and "H" or nil
  local className = UnitClass and UnitClass("player")
  local class = type(className) == "string" and className:lower() or nil
  local function Step()
    local last = math.min(index + DATABASE_BATCH - 1, #ids)
    for i = index, last do
      local read, name = pcall(npcs.name, ids[i])
      if read and type(name) == "string" and name ~= "" then
        local lower = name:lower()
        local known = databaseIds[lower]
        if not known then
          databaseNames[lower] = name
          table.insert(databaseLower, lower)
          databaseIds[lower] = ids[i]
        elseif type(known) == "number" then
          databaseIds[lower] = { known, ids[i] }
        else
          table.insert(known, ids[i])
        end
        ReadService(npcs, ids[i], name, faction, class)
        local rank = Field(npcs, "rank", ids[i])
        if rank == RANK_RARE or rank == RANK_RARE_ELITE then
          table.insert(rares, { id = ids[i], name = name, elite = rank == RANK_RARE_ELITE })
        end
      end
    end
    index = last + 1
    if index <= #ids then
      C_Timer.After(0, Step)
      return
    end
    table.sort(databaseLower)
    databaseState = "ready"
    targetPoints = nil
    zoneRares = {}
    ns.Debug("loaded %d mob names, %d rares and %d service locations from QuestieDB", #databaseLower, #rares,
      #servicePoints)
    if pendingNearest then
      local key = pendingNearest
      pendingNearest = nil
      self:FindNearest(key)
    end
    if self.UpdateUI then self.UpdateUI() end
  end
  Step()
end

-- Names containing `query`, ignoring case and skipping ones already on the list.
-- Returns up to `limit` of { name = ..., source = "quest" | "seen" | "database" }.
-- Database names only appear once you've typed something, names starting with it first.
function module:Search(query, limit)
  query = (query or ""):lower():match("^%s*(.-)%s*$")
  local results, used = {}, {}
  for _, name in ipairs(self.db.targets) do used[name:lower()] = true end
  local function consider(names, source)
    for _, name in ipairs(names) do
      if #results >= limit then return end
      local lower = name:lower()
      if not used[lower] and (query == "" or lower:find(query, 1, true)) then
        used[lower] = true
        table.insert(results, { name = name, source = source })
      end
    end
  end
  consider(QuestNames(), "quest")
  consider(SeenNames(self.db.seen), "seen")
  if query ~= "" and #results < limit then
    local starts, contains = {}, {}
    for _, lower in ipairs(databaseLower) do
      local at = not used[lower] and lower:find(query, 1, true)
      if at == 1 then
        table.insert(starts, databaseNames[lower])
        if #starts >= limit then break end
      elseif at and #contains < limit then
        table.insert(contains, databaseNames[lower])
      end
    end
    consider(starts, "database")
    consider(contains, "database")
  end
  return results
end

-- What the window lists under the search box, as rows to draw:
--   { kind = "header", key = ..., title = ..., names = { every mob in it }, open = bool }
--   { kind = "mob", name = ..., note = ..., listed = already on the find list }
-- With something typed that's the search results. With nothing typed it's sections,
-- closed to start with: Quests, the rares on your minimap now (open to start with), with
-- QuestieDB the rares in your zone (neither inside instances), History (the last mobs you
-- put on the find list), mobs seen recently and, with QuestieDB, the nearest services and
-- profession trainers. Quests holds a section per quest, each open to start with, so
-- opening Quests shows every quest and its mobs. Rows inside Quests have level = 1, to be
-- drawn indented. `expanded` holds the sections you've opened or closed. A service's row
-- also has label = "Repair: <name>" to show and service = its key. Service headers have
-- names = {}: there's no finding them all at once.
function module:Browse(query, expanded, limit)
  local entries = {}
  if (query or ""):match("%S") then
    for _, result in ipairs(self:Search(query, limit)) do
      table.insert(entries, { kind = "mob", name = result.name,
        note = result.source ~= "database" and result.source or nil })
    end
    return entries
  end
  local function header(key, title, names, count, startsOpen, level)
    local open = expanded[key]
    if open == nil then open = startsOpen end
    open = open and true or false
    table.insert(entries, { kind = "header", key = key, title = title, names = names, count = count,
      open = open, level = level or 0 })
    return open
  end
  local function section(key, title, mobs, startsOpen, level)
    local names = {}
    for i, mob in ipairs(mobs) do names[i] = mob.name end
    if not header(key, title, names, #names, startsOpen, level) then return end
    for _, mob in ipairs(mobs) do
      table.insert(entries, { kind = "mob", name = mob.name, note = mob.item, level = level or 0,
        listed = IndexOf(self.db.targets, mob.name) ~= nil })
    end
  end
  local quests = QuestGroups()
  if #quests > 0 and header("quests", "Quests", {}, #quests, false) then
    for _, group in ipairs(quests) do section(group.key, group.title, group.mobs, true, 1) end
  end
  local function rareMobs(list)
    local mobs = {}
    for i, rare in ipairs(list) do
      local note = rare.elite and "elite" or "rare"
      if rare.distance then note = ("%s, %d yd"):format(note, rare.distance + 0.5) end
      mobs[i] = { name = rare.name, item = note }
    end
    return mobs
  end
  -- Live, and short, so open to start with.
  local nearbyRares = self:NearbyRares()
  if nearbyRares and #nearbyRares > 0 then
    section("nearby", "Rares nearby now", rareMobs(nearbyRares), true)
  end
  local zoneRareList, zoneName = self:ZoneRares()
  if zoneRareList and #zoneRareList > 0 then
    section("rares", zoneName and ("Rares in " .. zoneName) or "Rares in this zone", rareMobs(zoneRareList), false)
  end
  local history = {}
  for i, name in ipairs(self.db.history) do history[i] = { name = name } end
  if #history > 0 then section("history", "History", history, false) end
  local seen = {}
  for i, name in ipairs(SeenNames(self.db.seen)) do
    if i > SEEN_SHOWN then break end
    seen[i] = { name = name }
  end
  if #seen > 0 then section("seen", "Recently seen mobs", seen, false) end

  local nearest = databaseState == "ready" and self:NearestServices() or {}
  local function services(key, title, group)
    local rows = {}
    for _, service in ipairs(SERVICES) do
      local hit = service.group == group and nearest[service.key]
      if hit then
        table.insert(rows, { kind = "mob", name = hit.name, service = service.key, level = 0,
          label = service.name .. ": " .. hit.name, note = ("%d yd"):format(hit.distance + 0.5),
          listed = IndexOf(self.db.targets, hit.name) ~= nil })
      end
    end
    if #rows == 0 or not header(key, title, {}, #rows, false) then return end
    for _, row in ipairs(rows) do table.insert(entries, row) end
  end
  services("services", "Nearest services", "service")
  services("vendors", "Nearest vendor types", "vendor")
  services("professions", "Nearest profession trainers", "profession")
  return entries
end

-- `name` as the game spells it, if it's a mob we know.
function module:KnownName(name)
  local lower = name:lower()
  for _, known in ipairs(QuestNames()) do
    if known:lower() == lower then return known end
  end
  for known in pairs(self.db.seen) do
    if known:lower() == lower then return known end
  end
  for _, known in ipairs(self.db.history) do
    if known:lower() == lower then return known end
  end
  return databaseNames[lower] or name
end

local function See(self, unit)
  local name = Plain(UnitName(unit)) -- secret in instances: comparing it would be an error
  if type(name) ~= "string" or name == "" then return end
  local isPlayer, isControlled = UnitIsPlayer(unit), UnitPlayerControlled(unit)
  if IsSecret(isPlayer) or IsSecret(isControlled) or isPlayer or isControlled then return end
  self.db.seen[name] = time()
end

-- The macro can't tell a mob another player has tagged from one that's free, and an addon
-- can't change your target, so the most that can be done is to take the marker back off:
-- it then only stays on mobs you can get credit for.
-- Returns whether the target is a tagged mob from the find list.
function module:CheckTagged()
  if not self.db.unmarkTagged or not UnitIsTapDenied then return false end
  local name = Plain(UnitName("target"))
  if type(name) ~= "string" or not IndexOf(self.db.targets, name) then return false end
  if Plain(UnitIsTapDenied("target")) ~= true then return false end
  -- Only take off the marker the macro put on, never one somebody chose.
  local marker = self.db.marker
  if marker > 0 and SetRaidTarget and Plain(GetRaidTargetIndex("target")) == marker then
    SetRaidTarget("target", 0)
  end
  return true
end

-- Called as the target changes: whether the macro, or a magnifying glass, found it.
function module:CheckPinged()
  if not self.db.ping then return end
  local name = Plain(UnitName("target"))
  if type(name) ~= "string" then return end
  if name ~= self.soloName and not IndexOf(self.db.targets, name) then return end
  -- After this frame: the macro may still be running, and it's the macro we'd edit.
  C_Timer.After(0, function() ns.Safe("finder ping", function() self:Pinged() end) end)
end

---------------------------------------------------------------------------
-- Setup
---------------------------------------------------------------------------

-- Vignettes change often, a fight's worth at a time: redraw the page at most twice a second.
local refreshQueued = false
local function QueueRefresh()
  if refreshQueued or not (ns.RefreshPage and C_Timer) then return end
  refreshQueued = true
  C_Timer.After(0.5, function()
    refreshQueued = false
    ns.Safe("finder page", ns.RefreshPage)
  end)
end

module.events = {
  UPDATE_MOUSEOVER_UNIT = function(self) See(self, "mouseover") end,
  PLAYER_TARGET_CHANGED = function(self)
    See(self, "target")
    self:CheckTagged()
    if C_Timer then self:CheckPinged() end
    if self.UpdateUI then self.UpdateUI() end
  end,
  -- Someone tagging the mob you already have targeted arrives as this.
  UNIT_FACTION = function(self, unit)
    if unit == "target" then self:CheckTagged() end
  end,
  -- The macro marks the mob just after targeting it, which can be after the check above.
  RAID_TARGET_UPDATE = function(self) self:CheckTagged() end,
  NAME_PLATE_UNIT_ADDED = function(self, unit) See(self, unit) end,
  QUEST_LOG_UPDATE = function(self)
    questGroups, questNames = nil, nil
    if self.UpdateUI then self.UpdateUI() end
  end,
  PLAYER_ENTERING_WORLD = function(self)
    self:Sync(false)
    if ns.RefreshPage then ns.RefreshPage() end -- in or out of an instance: the zone's rares
  end,
  -- The finder page lists the rares in your zone, and those on your minimap now.
  ZONE_CHANGED_NEW_AREA = function() if ns.RefreshPage then ns.RefreshPage() end end,
  VIGNETTE_MINIMAP_UPDATED = function() QueueRefresh() end,
  VIGNETTES_UPDATED = function() QueueRefresh() end,
  -- In instances and combat any of these can be a secret value, which Plain turns to nil.
  CHAT_MSG_ADDON = function(self, prefix, text, channel, sender)
    prefix, text, channel, sender = Plain(prefix), Plain(text), Plain(channel), Plain(sender)
    if prefix ~= SHARE_PREFIX or not SHARE_CHANNELS[channel] then return end
    if type(text) ~= "string" or type(sender) ~= "string" then return end
    if FromSelf(sender, text) then return end -- our own group message
    self:ReceiveShare(sender, text)
  end,
  PLAYER_REGEN_DISABLED = function(self)
    if self.OnCombat then self.OnCombat() end
  end,
  PLAYER_REGEN_ENABLED = function(self)
    if self.dirty then self:Sync(false) end
    if self.UpdateUI then self.UpdateUI() end
  end,
}

function module:OnInit()
  -- Forget the mobs seen longest ago.
  local names = SeenNames(self.db.seen)
  for i = SEEN_LIMIT + 1, #names do self.db.seen[names[i]] = nil end
  if C_ChatInfo and C_ChatInfo.RegisterAddonMessagePrefix then
    C_ChatInfo.RegisterAddonMessagePrefix(SHARE_PREFIX)
  end
  if self.InitUI then self.InitUI() end
end

function module:OnEnable()
  if IsLoggedIn() then self:Sync(false) end
  if self.UpdateUI then self.UpdateUI() end
end

function module:OnDisable()
  if self.UpdateUI then self.UpdateUI() end
end

-- Key binding (Bindings.xml): find the mob under the cursor.
function OneForAllTargetFinder_FindHover()
  if module.active then module:FindUnit() end
end

BINDING_HEADER_ONEFORALLTARGETFINDER = "OneForAll - Target Finder"
BINDING_NAME_ONEFORALLTARGETFINDER_FIND_HOVER = "Find the mob under the cursor"
_G["BINDING_NAME_CLICK OneForAllTargetFinderButton:LeftButton"] = "Target a mob on the find list"

SLASH_ONEFORALLTARGETFINDER1 = "/tf"
SLASH_ONEFORALLTARGETFINDER2 = "/tfind"
SLASH_ONEFORALLTARGETFINDER3 = "/ofatf"

SlashCmdList.ONEFORALLTARGETFINDER = function(input)
  input = (input or ""):match("^%s*(.-)%s*$")
  local cmd, arg = input:match("^(%S*)%s*(.-)$")
  cmd = cmd:lower()
  -- These work while Target Finder is off, so it can be turned back on.
  if input:lower() == "on" or input:lower() == "off" then
    ns.SetEnabled(input:lower() == "on")
    return
  elseif input:lower() == "debug" then
    module.db.debug = not module.db.debug
    ns.Print("debug %s", module.db.debug and "on" or "off")
    return
  elseif input:lower() == "errors" then
    if #ns.errors == 0 then ns.Print("no errors caught this session") end
    for _, entry in ipairs(ns.errors) do ns.Print("%dx %s", entry.count, entry.text) end
    return
  end
  if not module.active then
    ns.Print("Target Finder is off - turn it on with /tf on")
    return
  end
  if input == "" then
    if module.ToggleWindow then module.ToggleWindow() end
  elseif input:lower() == "clear" then
    module:SetTargets({})
    ns.Print("find list cleared")
  elseif input:lower() == "list" then
    local _, used = module:MacroText()
    local targets = module.db.targets
    ns.Print("finding: %s", #targets > 0 and table.concat(targets, ", ") or "nothing")
    if used < #targets then ns.Print("only the first %d fit in the macro", used) end
  elseif input:lower() == "button" then
    if module.ShowButton then module.ShowButton() end
  elseif input:lower() == "hover" then
    module:FindUnit()
  elseif (cmd == "+" or cmd == "add") and arg ~= "" then
    module:Add(arg)
    ns.Print("finding: %s", table.concat(module.db.targets, ", "))
  elseif (cmd == "-" or cmd == "remove") and arg ~= "" then
    if not module:Remove(arg) then ns.Print("%s isn't on the find list", arg) end
  elseif cmd == "share" then
    -- With a name, to that player; without, to your target if it's a player, else your group.
    if arg ~= "" then module:Share(arg) else module:ShareWithTarget() end
  elseif cmd == "nearest" and ServiceNamed(arg) then
    module:FindNearest(arg)
  elseif cmd == "nearest" then
    local names = {}
    for i, service in ipairs(SERVICES) do names[i] = service.key end
    ns.Print("/tf nearest <one of: %s>", table.concat(names, ", "))
  elseif cmd == "help" or cmd == "?" then
    ns.Print("/tf - window | <name> | + <name> | - <name> | button | hover | list | clear | share [player] | "
      .. "nearest <service> | on | off | errors | debug")
  else
    module:SetTargets({ input })
    ns.Print("finding %s", table.concat(module.db.targets, ", "))
  end
end
