local wow = require("spec.helpers.wow")

-- Loads OneForAll - Target Finder and a fake macro list, units and quest log.
local function load(opts)
  opts = opts or {}
  local game = {
    combat = false,
    macros = {},        -- [index] = { name = ..., body = ... }
    macroListFull = false,
    units = {},         -- [unit] = { name = ..., player = bool, controlled = bool }
    quests = {},        -- list of lists of objectives
    now = 1000,
    loggedIn = true,
    timers = {},
    delays = {},        -- C_Timer.After's delay for each timer
    npcs = opts.npcs,   -- [id] = name: the QuestieDB addon's NPCs; nil if it isn't installed
    questDb = opts.questDb or {}, -- [questID] = QuestieDB objectives
    items = opts.items or {},     -- [itemID] = { name = ..., drops = { npc ids } }
    titles = {},        -- [questID] = title, else "Quest <id>"
    -- [npc id] = { flags = ..., title = ..., faction = "A" | "H" | "AH", spawns = { [area] = { { x, y } } } }
    npcInfo = opts.npcInfo or {},
    group = nil,        -- "party" or "raid" when grouped
    sentMessages = {},  -- addon messages sent: { prefix, text, channel, target }
    sendResult = 0,     -- what SendAddonMessage returns
    prefixes = {},      -- addon message prefixes registered
    ignored = {},       -- [name] = true
    secret = {}, -- stands in for a value the game withholds; issecretvalue knows it
    player = { n = 0, w = 0, continent = 0 }, -- nil where the game won't say
    instance = false,   -- IsInInstance's answer
    -- Vignettes on the minimap, in order: { guid = ..., info = GetVignetteInfo's table,
    -- at = { x, y } on map 1429 }. nil: a client without C_VignetteInfo.
    vignettes = {},
    map = 1429,         -- C_Map.GetBestMapForUnit("player"); nil where the game won't say
    mapInfo = {         -- C_Map.GetMapInfo
      [1429] = { name = "Elwynn Forest", mapType = 3, parentMapID = 1415 },
      [1411] = { name = "Durotar", mapType = 3, parentMapID = 1414 },
      [9001] = { name = "Goldshire", mapType = 5, parentMapID = 1429 },
    },
    facing = nil,
  }
  -- The fake world: each map is 1000 yards square, with x and y running east and south
  -- from its top left corner.
  local MAPS = {
    [1429] = { continent = 0, n = 1000, w = 1000 }, -- you start at its bottom right corner
    [1411] = { continent = 1, n = 1000, w = 1000 },
  }
  local function info(id, field) return game.npcInfo[id] and game.npcInfo[id][field] end
  local env = {
    InCombatLockdown = function() return game.combat end,
    IsLoggedIn = function() return game.loggedIn end,
    time = function() return game.now end,
    GetMacroIndexByName = function(name)
      for i, macro in ipairs(game.macros) do
        if macro.name == name then return i end
      end
      return 0
    end,
    CreateMacro = function(name, _, body)
      assert(not game.combat, "CreateMacro in combat")
      if game.macroListFull then error("macro list full") end
      table.insert(game.macros, { name = name, body = body })
      return #game.macros
    end,
    EditMacro = function(index, _, _, body)
      assert(not game.combat, "EditMacro in combat")
      game.macros[index].body = body
    end,
    issecretvalue = function(value) return value == game.secret end,
    IsInGroup = function() return game.group ~= nil end,
    IsInRaid = function() return game.group == "raid" end,
    UnitIsUnit = function(a, b)
      return game.units[a] ~= nil and game.units[b] ~= nil and game.units[a].name == game.units[b].name
    end,
    C_ChatInfo = {
      RegisterAddonMessagePrefix = function(prefix) table.insert(game.prefixes, prefix) end,
      SendAddonMessage = function(prefix, text, channel, target)
        table.insert(game.sentMessages, { prefix, text, channel, target })
        return game.sendResult
      end,
    },
    C_FriendList = { IsIgnored = function(name) return game.ignored[name] or false end },
    UnitExists = function(unit) return game.units[unit] ~= nil end,
    UnitName = function(unit) return game.units[unit] and game.units[unit].name end,
    UnitIsTapDenied = function(unit) return game.units[unit] and game.units[unit].tagged or false end,
    GetRaidTargetIndex = function(unit) return game.units[unit] and game.units[unit].marker end,
    SetRaidTarget = function(unit, index) game.units[unit].marker = index > 0 and index or nil end,
    UnitIsPlayer = function(unit) return game.units[unit].player or false end,
    UnitPlayerControlled = function(unit) return game.units[unit].controlled or false end,
    C_Timer = { After = function(delay, fn)
      table.insert(game.timers, fn)
      table.insert(game.delays, delay)
    end },
    GetTime = function() return game.now end,
    -- nil: a client without the ping system's cooldown. Else when it ends, in GetTime ms.
    C_Ping = opts.pingCooldownEnds and { GetCooldownInfo = function()
      if opts.pingCooldownEnds == "error" then error("no cooldown") end
      return { startTimeMs = 0, endTimeMs = opts.pingCooldownEnds }
    end } or nil,
    NpcDB = game.npcs and {
      GetAllIds = function()
        local ids = {}
        for id in pairs(game.npcs) do table.insert(ids, id) end
        table.sort(ids)
        return ids
      end,
      name = function(id)
        if game.npcs[id] == "error" then error("bad row") end
        return game.npcs[id]
      end,
      npcFlags = function(id) return info(id, "flags") end, -- nil where QuestieDB has none
      subName = function(id) return info(id, "title") end,
      friendlyToFaction = function(id) return info(id, "faction") end,
      spawns = function(id) return info(id, "spawns") end,
      rank = function(id) return info(id, "rank") end,
    } or nil,
    LibQuestieDB = game.npcs and not opts.noZones and {
      Support = { Get = function() return { private = {
        areaIdToUiMapId = "return { [12] = 1429, [14] = 9999, [17] = 1411 }",
        areaIdToUiMapIdOverride = "return { [14] = 1429 }",
      } } end },
    } or nil,
    C_Map = {
      GetWorldPosFromMapPos = function(map, at)
        local corner = assert(MAPS[map], "unknown map")
        return corner.continent, { x = corner.n - at.y * 1000, y = corner.w - at.x * 1000 }
      end,
      GetBestMapForUnit = function(unit)
        assert(unit == "player")
        if game.map == "error" then error("no map") end
        return game.map
      end,
      GetMapInfo = function(map) return game.mapInfo[map] end,
    },
    C_VignetteInfo = {
      GetVignettes = function()
        if game.vignettes == "error" then error("no vignettes") end
        local guids = {}
        for i, vignette in ipairs(game.vignettes) do guids[i] = vignette.guid end
        return guids
      end,
      GetVignetteInfo = function(guid)
        for _, vignette in ipairs(game.vignettes) do
          if vignette.guid == guid then return vignette.info end
        end
      end,
      GetVignettePosition = function(guid, map)
        assert(map == 1429, "vignette asked for on map " .. tostring(map))
        for _, vignette in ipairs(game.vignettes) do
          if vignette.guid == guid and vignette.at then return { x = vignette.at[1], y = vignette.at[2] } end
        end
      end,
    },
    IsInInstance = function()
      if game.instance == "error" then error("no answer") end
      return game.instance, game.instance and "party" or "none"
    end,
    UnitPosition = function()
      if not game.player then return nil end
      return game.player.n, game.player.w, 0, game.player.continent
    end,
    UnitClass = function() return "Warrior", "WARRIOR" end,
    UnitFactionGroup = function() return "Alliance" end,
    QuestDB = game.npcs and { objectives = function(id) return game.questDb[id] or {} end } or nil,
    ItemDB = game.npcs and {
      name = function(id) return game.items[id] and game.items[id].name end,
      npcDrops = function(id) return game.items[id] and game.items[id].drops end,
    } or nil,
    C_QuestLog = {
      GetNumQuestLogEntries = function() return #game.quests + 1 end,
      GetInfo = function(i)
        if i == 1 then return { isHeader = true } end
        return { questID = i, isHeader = false, title = game.titles[i] or ("Quest " .. i) }
      end,
      GetQuestObjectives = function(questID) return game.quests[questID - 1] end,
    },
  }
  local w = wow.load({
    addon = "OneForAll_TargetFinder",
    savedVariables = "OneForAllTargetFinderDB",
    files = { "Finder.lua" },
    env = env,
    db = opts.finder or opts.db,
  })
  w.game = game
  w.finder = w.ns.finder
  game.units.player = { name = "Me", player = true }
  function w:Tf(input) self.env.SlashCmdList.ONEFORALLTARGETFINDER(input) end
  function w:Macro() return game.macros[1] and game.macros[1].body end
  -- Runs timers until none are left, returning how many ran.
  function w:RunTimers()
    local ran = 0
    while game.timers[1] do
      table.remove(game.delays, 1)
      table.remove(game.timers, 1)()
      ran = ran + 1
    end
    return ran
  end
  -- Runs the oldest timer, returning its delay.
  function w:RunTimer()
    local delay = table.remove(game.delays, 1)
    table.remove(game.timers, 1)()
    return delay
  end
  function w:Names(query, limit)
    local names = {}
    for i, result in ipairs(self.finder:Search(query, limit or 10)) do
      names[i] = result.name .. " (" .. result.source .. ")"
    end
    return names
  end
  return w
end

local function lines(...) return table.concat({ ... }, "\n") end

describe("the macro", function()
  it("targets a live mob, marks it and pings it", function()
    local w = load()
    w:Tf("Black Ooze")
    assert.equal(lines(
      "/cleartarget",
      "/targetexact Black Ooze",
      "/cleartarget [dead]",
      "/tm [exists,nodead] 0", "/tm [exists,nodead] 1",
      "/ping [@target,exists,nodead] Ping"), w:Macro())
    assert.equal("OFAFind", w.game.macros[1].name)
  end)

  it("tries each mob in turn until one is found", function()
    local w = load()
    w:Tf("Black Ooze")
    w:Tf("+ Green Ooze")
    assert.equal(lines(
      "/cleartarget",
      "/targetexact Black Ooze",
      "/cleartarget [dead]",
      "/targetexact [noexists] Green Ooze",
      "/cleartarget [dead]",
      "/tm [exists,nodead] 0", "/tm [exists,nodead] 1",
      "/ping [@target,exists,nodead] Ping"), w:Macro())
  end)

  it("can include dead mobs", function()
    local w = load({ finder = { allowDead = true } })
    w:Tf("Black Ooze")
    w:Tf("+ Green Ooze")
    assert.equal(lines(
      "/cleartarget",
      "/targetexact Black Ooze",
      "/targetexact [noexists] Green Ooze",
      "/tm [exists] 0", "/tm [exists] 1",
      "/ping [@target,exists] Ping"), w:Macro())
  end)

  it("uses the chosen marker, or none", function()
    local w = load({ finder = { marker = 8 } })
    w:Tf("Black Ooze")
    assert.matches("/tm [exists,nodead] 0\n/tm [exists,nodead] 8", w:Macro(), 1, true)
    w.finder.db.marker = 0
    w.finder:Changed()
    assert.is_nil(w:Macro():find("/tm", 1, true))
  end)

  it("can be written for one mob on its own", function()
    local w = load({ finder = { targets = { "Black Ooze", "Green Ooze" } } })
    assert.equal(lines("/cleartarget", "/targetexact Green Ooze", "/cleartarget [dead]",
      "/tm [exists,nodead] 0", "/tm [exists,nodead] 1", "/ping [@target,exists,nodead] Ping"),
      w.finder:MacroTextFor("Green Ooze"))
    w.db.allowDead, w.db.marker, w.db.ping = true, 0, false
    assert.equal(lines("/cleartarget", "/targetexact Green Ooze"), w.finder:MacroTextFor("Green Ooze"))
  end)

  it("has a second macro for one mob, leaving the main one alone", function()
    local w = load()
    w.finder:SetTargets({ "Black Ooze", "Green Ooze" })
    local whole = w:Macro()
    assert.is_true(w.finder:Solo("Green Ooze"))
    assert.equal(whole, w:Macro())
    assert.same({ name = "OFAFindOne", body = w.finder:MacroTextFor("Green Ooze") }, w.game.macros[2])
    w.finder:Solo("Black Ooze") -- rewritten, not made again
    assert.equal(2, #w.game.macros)
    assert.equal(w.finder:MacroTextFor("Black Ooze"), w.game.macros[2].body)
  end)

  it("leaves the second macro alone in combat, and says so if it can't be made", function()
    local w = load()
    w.finder:SetTargets({ "Black Ooze" })
    w.game.combat = true
    assert.is_false(w.finder:Solo("Black Ooze"))
    assert.equal(1, #w.game.macros)
    w.game.combat, w.game.macroListFull = false, true
    assert.is_false(w.finder:Solo("Black Ooze"))
    assert.matches("couldn't create the OFAFindOne macro", w.printed[#w.printed])
  end)

  it("is updated in place, never duplicated", function()
    local w = load()
    w:Tf("Black Ooze")
    w:Tf("Green Ooze")
    assert.equal(1, #w.game.macros)
    assert.matches("Green Ooze", w:Macro())
    assert.is_nil(w:Macro():find("Black Ooze"))
  end)

  it("opens the window when there's nothing to find", function()
    local w = load()
    w:Tf("Black Ooze")
    w:Tf("clear")
    assert.equal("/tf", w:Macro())
  end)

  it("isn't created until you pick something", function()
    local w = load()
    w:Fire("PLAYER_ENTERING_WORLD")
    w:Tf("clear")
    assert.same({}, w.game.macros)
  end)

  it("isn't created at login, when the macro list may not have loaded", function()
    local w = load({ finder = { targets = { "Black Ooze" } } })
    w:Fire("PLAYER_ENTERING_WORLD")
    assert.same({}, w.game.macros)
  end)

  it("is refreshed at login if it exists", function()
    local w = load({ finder = { targets = { "Black Ooze" } } })
    w.game.macros[1] = { name = "OFAFind", body = "stale" }
    w:Fire("PLAYER_ENTERING_WORLD")
    assert.matches("/targetexact Black Ooze", w:Macro(), 1, true)
  end)

  it("stays within 255 characters, leaving out the mobs that don't fit", function()
    local w = load()
    local names = {}
    for i = 1, 8 do names[i] = "A Rather Long Mob Name " .. i end
    w.finder:SetTargets(names)
    local text, used = w.finder:MacroText()
    assert.is_true(#text <= 255)
    assert.is_true(used >= 2 and used < 8)
    assert.matches("Mob Name " .. used, text, 1, true)
    assert.is_nil(text:find("Mob Name " .. used + 1, 1, true))
    assert.matches("/tm %[exists,nodead%] 0\n/tm %[exists,nodead%] 1\n/ping %[@target,exists,nodead%] Ping$", text)
    assert.equal(8, #w.finder.db.targets)
  end)

  it("waits for combat to end before changing", function()
    local w = load()
    w:Tf("Black Ooze")
    w.game.combat = true
    w:Tf("Green Ooze")
    assert.matches("Black Ooze", w:Macro())
    w.game.combat = false
    w:Fire("PLAYER_REGEN_ENABLED")
    assert.matches("Green Ooze", w:Macro())
  end)

  it("is created after combat if first asked for during it", function()
    local w = load()
    w.game.combat = true
    w:Tf("Black Ooze")
    assert.same({}, w.game.macros)
    w.game.combat = false
    w:Fire("PLAYER_REGEN_ENABLED")
    assert.matches("Black Ooze", w:Macro())
  end)

  it("says so when the macro list is full", function()
    local w = load()
    w.game.macroListFull = true
    w:Tf("Black Ooze")
    assert.matches("couldn't create the OFAFind macro", w.printed[1], 1, true)
    assert.same({ "Black Ooze" }, w.finder.db.targets)
  end)
end)

describe("pinging the mob found", function()
  local PING = "/ping [@target,exists,nodead] Ping"

  it("is on for a new player", function()
    local w = load()
    assert.is_true(w.db.ping)
  end)

  it("is on unless turned off, and comes after the marker", function()
    local w = load({ finder = { ping = false } })
    w:Tf("Black Ooze")
    assert.is_nil(w:Macro():find("/ping", 1, true))
    w.db.ping = true
    w.finder:Changed()
    assert.equal(lines(
      "/cleartarget",
      "/targetexact Black Ooze",
      "/cleartarget [dead]",
      "/tm [exists,nodead] 0", "/tm [exists,nodead] 1",
      PING), w:Macro())
    assert.equal(lines("/cleartarget", "/targetexact Black Ooze", "/cleartarget [dead]",
      "/tm [exists,nodead] 0", "/tm [exists,nodead] 1", PING), w.finder:MacroTextFor("Black Ooze"))
  end)

  it("pings corpses when dead mobs are included, and works with no marker", function()
    local w = load({ finder = { ping = true, allowDead = true, marker = 0 } })
    w:Tf("Black Ooze")
    assert.equal(lines("/cleartarget", "/targetexact Black Ooze", "/ping [@target,exists] Ping"), w:Macro())
  end)

  it("leaves room for the ping in the macro's 255 characters", function()
    local w = load({ finder = { ping = true } })
    local names = {}
    for i = 1, 20 do names[i] = "Mob Number " .. i end
    w.finder:SetTargets(names)
    local text, used = w.finder:MacroText()
    assert.is_true(#text <= 255)
    assert.is_true(used > 0 and used < 20)
    assert.equal(PING, text:match("[^\n]+$"))
  end)

  it("leaves the ping out for a few seconds after finding a mob from the list", function()
    local w = load({ finder = { ping = true } })
    w:Tf("Black Ooze")
    w.game.timers, w.game.delays = {}, {}
    w.game.units.target = { name = "Black Ooze" }
    w:Fire("PLAYER_TARGET_CHANGED")
    assert.matches(PING, w:Macro(), 1, true) -- not while the macro may still be running
    assert.equal(0, w:RunTimer())
    assert.is_nil(w:Macro():find("/ping", 1, true))
    -- Pressing it again on the same mob, now without the ping, doesn't start another wait.
    local rest = table.remove(w.game.timers, 1)
    assert.equal(5, table.remove(w.game.delays, 1))
    w:Fire("PLAYER_TARGET_CHANGED")
    assert.equal(0, w:RunTimer())
    assert.equal(0, #w.game.timers)
    rest()
    assert.matches(PING, w:Macro(), 1, true)
  end)

  it("waits for the game's ping cooldown when it's longer, up to 30 seconds", function()
    local w = load({ finder = { ping = true }, pingCooldownEnds = 1012 * 1000 })
    w:Tf("Black Ooze")
    w.game.timers, w.game.delays = {}, {}
    w.game.units.target = { name = "Black Ooze" }
    w:Fire("PLAYER_TARGET_CHANGED")
    w:RunTimer()
    assert.equal(12, w:RunTimer())

    w = load({ finder = { ping = true }, pingCooldownEnds = 5000 * 1000 })
    w:Tf("Black Ooze")
    w.game.timers, w.game.delays = {}, {}
    w.game.units.target = { name = "Black Ooze" }
    w:Fire("PLAYER_TARGET_CHANGED")
    w:RunTimer()
    assert.equal(30, w:RunTimer())

    w = load({ finder = { ping = true }, pingCooldownEnds = "error" })
    w:Tf("Black Ooze")
    w.game.timers, w.game.delays = {}, {}
    w.game.units.target = { name = "Black Ooze" }
    w:Fire("PLAYER_TARGET_CHANGED")
    w:RunTimer()
    assert.equal(5, w:RunTimer())
  end)

  it("counts the mob a magnifying glass found, even off the list", function()
    local w = load({ finder = { ping = true } })
    assert.is_true(w.finder:Solo("Hogger"))
    assert.matches(PING, w.game.macros[1].body, 1, true)
    w.game.units.target = { name = "Hogger" }
    w:Fire("PLAYER_TARGET_CHANGED")
    w:RunTimer()
    assert.is_true(w.finder:Solo("Hogger"))
    assert.is_nil(w.game.macros[1].body:find("/ping", 1, true))
  end)

  it("ignores other targets, and pings turned off", function()
    local w = load({ finder = { ping = true } })
    w:Tf("Black Ooze")
    w.game.timers, w.game.delays = {}, {}
    w.game.units.target = { name = "Rat" }
    w:Fire("PLAYER_TARGET_CHANGED")
    assert.equal(0, #w.game.timers)
    w.game.units.target = { name = w.game.secret }
    w:Fire("PLAYER_TARGET_CHANGED")
    assert.equal(0, #w.game.timers)
    w.db.ping = false
    w.game.units.target = { name = "Black Ooze" }
    w:Fire("PLAYER_TARGET_CHANGED")
    assert.equal(0, #w.game.timers)
  end)

  it("keeps pinging in combat, where the macro can't change", function()
    local w = load({ finder = { ping = true } })
    w:Tf("Black Ooze")
    w.game.timers, w.game.delays = {}, {}
    w.game.combat = true
    w.game.units.target = { name = "Black Ooze" }
    w:Fire("PLAYER_TARGET_CHANGED")
    w:RunTimer()
    assert.equal(0, #w.game.timers)
    assert.matches(PING, w:Macro(), 1, true)
  end)

  it("puts the ping back once combat ends if the wait ran out during it", function()
    local w = load({ finder = { ping = true } })
    w:Tf("Black Ooze")
    w.game.timers, w.game.delays = {}, {}
    w.game.units.target = { name = "Black Ooze" }
    w:Fire("PLAYER_TARGET_CHANGED")
    w:RunTimer()
    w.game.combat = true
    w:RunTimer()
    assert.is_nil(w:Macro():find("/ping", 1, true))
    w.game.combat = false
    w:Fire("PLAYER_REGEN_ENABLED")
    assert.matches(PING, w:Macro(), 1, true)
  end)
end)

describe("the find list", function()
  it("keeps macro syntax out of names", function()
    local w = load()
    w:Tf("  Black;   Ooze [dead]\n/quit ")
    assert.same({ "Black Ooze dead /quit" }, w.finder.db.targets)
  end)

  it("doesn't add the same mob twice", function()
    local w = load()
    w:Tf("Black Ooze")
    w:Tf("+ black ooze")
    w:Tf("add Green Ooze")
    assert.same({ "Black Ooze", "Green Ooze" }, w.finder.db.targets)
  end)

  it("moves a mob up or down the order the macro tries them in", function()
    local w = load()
    w.finder:SetTargets({ "Black Ooze", "Green Ooze", "Kobold" })
    assert.is_true(w.finder:Move("kobold", -1))
    assert.same({ "Black Ooze", "Kobold", "Green Ooze" }, w.db.targets)
    assert.matches("/targetexact Black Ooze.+/targetexact %[noexists%] Kobold.+Green Ooze", w:Macro())
    assert.is_true(w.finder:Move("Black Ooze", 1))
    assert.same({ "Kobold", "Black Ooze", "Green Ooze" }, w.db.targets)
    assert.is_false(w.finder:Move("Kobold", -1))     -- already first
    assert.is_false(w.finder:Move("Green Ooze", 1))  -- already last
    assert.is_false(w.finder:Move("Nobody", 1))
    assert.same({ "Kobold", "Black Ooze", "Green Ooze" }, w.db.targets)
  end)

  it("keeps a history of the last ten mobs found, newest first", function()
    local w = load()
    w.finder:SetTargets({ "Black Ooze", "Green Ooze" })
    w.finder:Add("Kobold")
    w.finder:Remove("Kobold")
    w.finder:SetTargets({ "green ooze" }) -- found again: moves to the front, isn't repeated
    assert.same({ "Green Ooze", "Kobold", "Black Ooze" }, w.db.history)
    for i = 1, 12 do w.finder:SetTargets({ "Mob " .. i }) end
    assert.equal(10, #w.db.history)
    assert.equal("Mob 12", w.db.history[1])
    assert.equal("Mob 3", w.db.history[10])
  end)

  it("removes a mob by name", function()
    local w = load()
    w.finder:SetTargets({ "Black Ooze", "Green Ooze" })
    w:Tf("- BLACK OOZE")
    assert.same({ "Green Ooze" }, w.finder.db.targets)
    w:Tf("remove Nobody")
    assert.matches("Nobody isn't on the find list", w.printed[#w.printed], 1, true)
  end)

  it("uses the game's spelling of a mob it knows", function()
    local w = load({ finder = { seen = { ["Black Ooze"] = 5 } } })
    w:Tf("black ooze")
    assert.same({ "Black Ooze" }, w.finder.db.targets)
  end)

  it("/tf hover finds the mob under the cursor, then your target", function()
    local w = load()
    w.game.units.target = { name = "Green Ooze" }
    w:Tf("hover")
    assert.same({ "Green Ooze" }, w.finder.db.targets)
    w.game.units.mouseover = { name = "Black Ooze" }
    w.env.OneForAllTargetFinder_FindHover()
    assert.same({ "Black Ooze" }, w.finder.db.targets)
  end)

  it("can add a unit to the list instead of replacing it", function()
    local w = load({ finder = { targets = { "Black Ooze" } } })
    w.game.units.target = { name = "Green Ooze" }
    assert.is_true(w.finder:UseUnit("target", true))
    assert.same({ "Black Ooze", "Green Ooze" }, w.finder.db.targets)
    assert.is_true(w.finder:UseUnit("target"))
    assert.same({ "Green Ooze" }, w.finder.db.targets)
    assert.is_false(w.finder:UseUnit("mouseover"))
  end)

  it("offers finding for mobs, not players or nothing", function()
    local w = load()
    assert.is_false(w.finder:CanFind("target"))
    w.game.units.target = { name = "Green Ooze" }
    assert.is_true(w.finder:CanFind("target"))
    w.game.units.target = { name = "Bob", player = true }
    assert.is_false(w.finder:CanFind("target"))
  end)

  it("/tf hover with nothing there changes nothing", function()
    local w = load({ finder = { targets = { "Black Ooze" } } })
    w:Tf("hover")
    assert.same({ "Black Ooze" }, w.finder.db.targets)
    assert.matches("hover over or target a mob first", w.printed[1], 1, true)
  end)

  it("/tf list shows what's being found", function()
    local w = load({ finder = { targets = { "Black Ooze", "Green Ooze" } } })
    w:Tf("list")
    assert.matches("finding: Black Ooze, Green Ooze", w.printed[1], 1, true)
  end)

  it("does nothing while Target Finder is off", function()
    local w = load({ finder = { enabled = false } })
    w:Tf("Black Ooze")
    w.game.units.mouseover = { name = "Black Ooze" }
    w.env.OneForAllTargetFinder_FindHover()
    assert.same({}, w.finder.db.targets)
    assert.matches("Target Finder is off", w.printed[1], 1, true)
  end)
end)

describe("suggestions", function()
  it("remembers mobs you hover, target or see nameplates for", function()
    local w = load()
    w.game.units.mouseover = { name = "Black Ooze" }
    w:Fire("UPDATE_MOUSEOVER_UNIT")
    w.game.now = 1001
    w.game.units.target = { name = "Green Ooze" }
    w:Fire("PLAYER_TARGET_CHANGED")
    w.game.now = 1002
    w.game.units.nameplate3 = { name = "Red Ooze" }
    w:Fire("NAME_PLATE_UNIT_ADDED", "nameplate3")
    assert.same({ "Red Ooze (seen)", "Green Ooze (seen)", "Black Ooze (seen)" }, w:Names(""))
  end)

  describe("a mob tagged by another player", function()
    it("loses the macro's marker", function()
      local w = load({ finder = { targets = { "Kobold" }, marker = 8 } })
      w.game.units.target = { name = "Kobold", tagged = true }
      w:Fire("PLAYER_TARGET_CHANGED")
      w.game.units.target.marker = 8 -- the macro's /tm lands after the target change
      w:Fire("RAID_TARGET_UPDATE")
      assert.is_nil(w.game.units.target.marker)
    end)

    it("loses it when the tag arrives after targeting", function()
      local w = load({ finder = { targets = { "Kobold" }, marker = 8 } })
      w.game.units.target = { name = "Kobold", marker = 8 }
      w:Fire("PLAYER_TARGET_CHANGED")
      assert.same(8, w.game.units.target.marker)
      w.game.units.target.tagged = true
      w:Fire("UNIT_FACTION", "player")
      assert.same(8, w.game.units.target.marker)
      w:Fire("UNIT_FACTION", "target")
      assert.is_nil(w.game.units.target.marker)
    end)

    it("leaves alone mobs off the list, other markers, and everything when turned off", function()
      local w = load({ finder = { targets = { "Kobold" }, marker = 8 } })
      w.game.units.target = { name = "Rat", tagged = true, marker = 8 }
      w:Fire("PLAYER_TARGET_CHANGED")
      assert.same(8, w.game.units.target.marker)
      w.game.units.target = { name = "Kobold", tagged = true, marker = 3 }
      w:Fire("RAID_TARGET_UPDATE")
      assert.same(3, w.game.units.target.marker)
      w.db.unmarkTagged = false
      w.game.units.target.marker = 8
      w:Fire("PLAYER_TARGET_CHANGED")
      assert.same(8, w.game.units.target.marker)
    end)

    it("does nothing when the game withholds the answer", function()
      local w = load({ finder = { targets = { "Kobold" } } })
      w.game.units.target = { name = "Kobold", tagged = w.game.secret, marker = 1 }
      w:Fire("PLAYER_TARGET_CHANGED")
      assert.same(1, w.game.units.target.marker)
      assert.same({}, w.ns.errors)
    end)
  end)

  it("ignores units whose names the game withholds, as in instances", function()
    local w = load({ finder = { targets = { "Kobold" } } })
    w.game.units.mouseover = { name = w.game.secret }
    w.game.units.target = { name = w.game.secret }
    w.game.units.nameplate1 = { name = "Rat", player = w.game.secret }
    w:Fire("UPDATE_MOUSEOVER_UNIT")
    w:Fire("PLAYER_TARGET_CHANGED")
    w:Fire("NAME_PLATE_UNIT_ADDED", "nameplate1")
    assert.same({}, w.db.seen)
    assert.is_false(w.finder:CanFind("target"))
    assert.is_nil(w.finder:TooltipText(w.game.secret))
    w:Tf("hover")
    assert.same({ "Kobold" }, w.db.targets)
    assert.same({}, w.ns.errors)
  end)

  it("doesn't remember players or their pets", function()
    local w = load()
    w.game.units.mouseover = { name = "Bob", player = true, controlled = true }
    w:Fire("UPDATE_MOUSEOVER_UNIT")
    w.game.units.target = { name = "Bob's Wolf", controlled = true }
    w:Fire("PLAYER_TARGET_CHANGED")
    w.game.units.target = nil
    w:Fire("PLAYER_TARGET_CHANGED")
    assert.same({}, w:Names(""))
  end)

  it("reads mob names from unfinished kill objectives, in either format", function()
    local w = load()
    w.game.quests = {
      {
        { type = "monster", text = "Black Ooze slain: 3/10" },
        { type = "item", text = "Ooze Sample: 0/5" },
        { type = "monster", text = "10/10 Green Ooze slain", finished = true },
      },
      { { type = "monster", text = "0/1 Speak with Bob killed" }, { type = "monster", text = "2/8 Red Ooze" } },
    }
    assert.same({ "Black Ooze (quest)", "Red Ooze (quest)", "Speak with Bob (quest)" }, w:Names(""))
  end)

  it("rereads the quest log when it changes", function()
    local w = load()
    assert.same({}, w:Names(""))
    w.game.quests = { { { type = "monster", text = "Black Ooze slain: 0/4" } } }
    assert.same({}, w:Names(""))
    w:Fire("QUEST_LOG_UPDATE")
    assert.same({ "Black Ooze (quest)" }, w:Names(""))
  end)

  it("matches any part of the name, ignoring case, quest mobs first", function()
    local w = load({ finder = { seen = { ["Green Ooze"] = 9, ["Black Ooze"] = 5, ["Kobold"] = 7 } } })
    w.game.quests = { { { type = "monster", text = "Black Ooze slain: 0/4" } } }
    assert.same({ "Black Ooze (quest)", "Green Ooze (seen)" }, w:Names(" OOZ "))
    assert.same({ "Kobold (seen)" }, w:Names("kob"))
    assert.same({}, w:Names("murloc"))
  end)

  it("leaves out mobs already on the list, and stops at the limit", function()
    local w = load({ finder = { targets = { "Black Ooze" }, seen = { ["Black Ooze"] = 5, A = 4, B = 3, C = 2 } } })
    assert.same({ "A (seen)", "B (seen)" }, w:Names("", 2))
  end)

  it("forgets the mobs seen longest ago", function()
    local seen = {}
    for i = 1, 320 do seen["Mob " .. i] = i end
    local w = load({ finder = { seen = seen } })
    local count = 0
    for _ in pairs(w.finder.db.seen) do count = count + 1 end
    assert.equal(300, count)
    assert.is_nil(w.finder.db.seen["Mob 20"])
    assert.equal(21, w.finder.db.seen["Mob 21"])
  end)
end)

describe("the QuestieDB mob list", function()
  local NPCS = {
    [1] = "Black Ooze", [2] = "Blackrock Grunt", [3] = "Green Ooze", [4] = "Black Ooze",
    [5] = "Ooze Covered Bag", [6] = "", [7] = "error", [9] = "Kobold",
  }

  it("is searched once you type something, names starting with it first", function()
    local w = load({ npcs = NPCS })
    w.finder:LoadDatabase()
    assert.equal("ready", w.finder:DatabaseState())
    assert.same({}, w:Names(""))
    assert.same({ "Ooze Covered Bag (database)", "Black Ooze (database)", "Green Ooze (database)" }, w:Names("ooze"))
    assert.same({ "Black Ooze (database)", "Blackrock Grunt (database)" }, w:Names("BLACK"))
  end)

  it("comes after quest mobs and mobs you've seen, without repeating them", function()
    local w = load({ npcs = NPCS, finder = { seen = { ["Green Ooze"] = 5 }, targets = { "Black Ooze" } } })
    w.finder:LoadDatabase()
    assert.same({ "Green Ooze (seen)", "Ooze Covered Bag (database)" }, w:Names("ooze"))
    assert.same({ "Green Ooze (seen)" }, w:Names("ooze", 1))
  end)

  it("gives typed names the game's spelling", function()
    local w = load({ npcs = NPCS })
    w.finder:LoadDatabase()
    w:Tf("blackrock grunt")
    assert.same({ "Blackrock Grunt" }, w.finder.db.targets)
  end)

  it("loads a batch per frame", function()
    local npcs = {}
    for i = 1, 1200 do npcs[i] = "Mob " .. i end
    local w = load({ npcs = npcs })
    w.finder:LoadDatabase()
    assert.equal("loading", w.finder:DatabaseState())
    assert.same({}, w:Names("mob 1200"))
    w.finder:LoadDatabase() -- a second call while loading starts nothing new
    assert.equal(2, w:RunTimers())
    assert.equal("ready", w.finder:DatabaseState())
    assert.same({ "Mob 1200 (database)" }, w:Names("mob 1200"))
  end)

  it("isn't read until asked for", function()
    local w = load({ npcs = NPCS })
    assert.equal("idle", w.finder:DatabaseState())
    assert.same({}, w:Names("ooze"))
  end)

  it("is skipped when QuestieDB isn't installed", function()
    local w = load({ finder = { seen = { ["Green Ooze"] = 5 } } })
    w.finder:LoadDatabase()
    assert.equal("missing", w.finder:DatabaseState())
    assert.same({ "Green Ooze (seen)" }, w:Names("ooze"))
  end)
end)

describe("the tooltip line", function()
  it("says a mob is the only one you're finding", function()
    local w = load({ finder = { targets = { "Black Ooze" } } })
    assert.equal("Target Finder: the only mob you're finding", w.finder:TooltipText("black ooze"))
  end)

  it("says where a mob is on a longer list", function()
    local w = load({ finder = { targets = { "Black Ooze", "Green Ooze", "Red Ooze" } } })
    assert.equal("Target Finder: finding, 2 of 3 on your list", w.finder:TooltipText("Green Ooze"))
  end)

  it("says when a mob is on the list but left out of the macro", function()
    local names = {}
    for i = 1, 8 do names[i] = "A Rather Long Mob Name " .. i end
    local w = load({ finder = { targets = names } })
    assert.matches("finding, 1 of 8", w.finder:TooltipText(names[1]), 1, true)
    assert.matches("doesn't fit in the macro", w.finder:TooltipText(names[8]), 1, true)
  end)

  it("is absent for other mobs, and for nothing at all", function()
    local w = load({ finder = { targets = { "Black Ooze" } } })
    assert.is_nil(w.finder:TooltipText("Kobold"))
    assert.is_nil(w.finder:TooltipText(nil))
    assert.is_nil(w.finder:TooltipText(""))
  end)
end)

describe("the window's list", function()
  -- Rows as text, indented two spaces a level: "+ Title (n)" for a closed section, "- Title (n)" for an open one,
  -- "  Name [note]" for a mob, with * after mobs already on the find list.
  local function rows(w, query, expanded)
    local out = {}
    for i, entry in ipairs(w.finder:Browse(query, expanded or {}, 10)) do
      if entry.kind == "header" then
        out[i] = ("%s%s %s (%d)"):format(("  "):rep(entry.level), entry.open and "-" or "+", entry.title, entry.count)
      else
        out[i] = ("  "):rep((entry.level or 0) + 1) .. entry.name
          .. (entry.note and " [" .. entry.note .. "]" or "") .. (entry.listed and " *" or "")
      end
    end
    return out
  end

  local function quests(w)
    -- Quest ids are 2 and 3: the fake quest log's first entry is a zone header.
    w.game.quests = {
      { { type = "monster", text = "Black Ooze slain: 3/10" }, { type = "monster", text = "Green Ooze slain: 0/4" } },
      { { type = "item", text = "Kobold Candle: 0/8" } },
    }
    w.game.titles = { [2] = "Ooze Trouble", [3] = "Candles" }
    w:Fire("QUEST_LOG_UPDATE")
  end

  it("starts with Quests and recently seen mobs, both closed", function()
    local w = load({ finder = { seen = { Kobold = 5 } } })
    quests(w)
    assert.same({ "+ Quests (1)", "+ Recently seen mobs (1)" }, rows(w, ""))
  end)

  it("shows every quest and its mobs once Quests is opened, and remembers what you close", function()
    local w = load({ finder = { seen = { Kobold = 5 }, targets = { "Green Ooze" } } })
    quests(w)
    assert.same({ "- Quests (1)", "  - Ooze Trouble (2)", "    Black Ooze", "    Green Ooze *",
      "+ Recently seen mobs (1)" }, rows(w, " ", { quests = true }))
    assert.same({ "- Quests (1)", "  + Ooze Trouble (2)", "- Recently seen mobs (1)", "  Kobold" },
      rows(w, "", { quests = true, quest2 = false, seen = true }))
  end)

  it("gives a section every mob name, to find them all at once", function()
    local w = load()
    quests(w)
    assert.same({ "Black Ooze", "Green Ooze" }, w.finder:Browse("", { quests = true }, 10)[2].names)
  end)

  it("lists the history after the quests, marking mobs still being found", function()
    local w = load()
    w.finder:SetTargets({ "Black Ooze" })
    w.finder:SetTargets({ "Kobold" })
    assert.same({ "+ History (2)" }, rows(w, ""))
    assert.same({ "- History (2)", "  Kobold *", "  Black Ooze" }, rows(w, "", { history = true }))
  end)

  it("shows search results instead while something is typed", function()
    local w = load({ finder = { seen = { Kobold = 5 } } })
    quests(w)
    assert.same({ "  Black Ooze [quest]", "  Green Ooze [quest]" }, rows(w, "ooze", { quest2 = true }))
  end)

  it("leaves out finished quests", function()
    local w = load()
    w.game.quests = { { { type = "monster", text = "Black Ooze slain: 10/10", finished = true } } }
    w:Fire("QUEST_LOG_UPDATE")
    assert.same({}, rows(w, ""))
  end)

  describe("with QuestieDB", function()
    local NPCS = { [10] = "Kobold Miner", [11] = "Kobold Digger", [12] = "Black Ooze", [13] = "Ooze Lord" }
    local QUEST_DB = {
      [2] = { [1] = { { 12 } }, [5] = { { { 13, 12 }, 13 } } },
      [3] = { [3] = { { 500 } } },
    }
    local ITEMS = { [500] = { name = "Kobold Candle", drops = { 11, 10 } } }

    it("lists the mobs to kill and the mobs that drop quest items", function()
      local w = load({ npcs = NPCS, questDb = QUEST_DB, items = ITEMS })
      quests(w)
      assert.same({
        "- Quests (2)",
        "  - Ooze Trouble (2)", "    Black Ooze", "    Ooze Lord",
        "  - Candles (2)", "    Kobold Digger [Kobold Candle]", "    Kobold Miner [Kobold Candle]",
      }, rows(w, "", { quests = true }))
    end)

    it("offers those mobs when searching, too", function()
      local w = load({ npcs = NPCS, questDb = QUEST_DB, items = ITEMS })
      quests(w)
      assert.same({ "Kobold Digger (quest)", "Kobold Miner (quest)" }, w:Names("kob"))
    end)

    it("falls back to the objective text for a quest it doesn't know", function()
      local w = load({ npcs = NPCS, questDb = {}, items = ITEMS })
      quests(w)
      assert.same({ "- Quests (1)", "  - Ooze Trouble (2)", "    Black Ooze", "    Green Ooze" },
        rows(w, "", { quests = true }))
    end)
  end)
end)

describe("rares in your zone", function()
  local NPCS = { [1] = "Mother Fang", [2] = "Gruff Swiftbite", [3] = "Kobold Miner", [4] = "Faraway Rare",
    [5] = "Cave Rare", [6] = "Mother Fang" }
  -- You stand at the bottom right corner of area 12's map (1429): { 90, 100 } is 100 yards west.
  local INFO = {
    [1] = { rank = 4, spawns = { [12] = { { 90, 100 } } } },
    [2] = { rank = 2, spawns = { [12] = { { 100, 70 }, { 100, 80 } } } },
    [3] = { rank = 0, spawns = { [12] = { { 99, 99 } } } },
    [4] = { rank = 4, spawns = { [17] = { { 50, 50 } } } },
    [5] = { rank = 4, spawns = { [12] = { { -1, -1 } } } }, -- inside an instance
    [6] = { rank = 4, spawns = { [14] = { { 95, 100 } } } }, -- same name, another area on the same map
  }

  local function ready(opts)
    local w = load({ npcs = NPCS, npcInfo = INFO, noZones = opts and opts.noZones })
    w.finder:LoadDatabase()
    w:RunTimers()
    return w
  end

  local function names(list)
    local out = {}
    for i, rare in ipairs(list) do
      out[i] = rare.name .. (rare.elite and " (elite)" or "")
        .. (rare.distance and (" %d"):format(rare.distance + 0.5) or "")
    end
    return out
  end

  it("lists the zone's rares, nearest first, with how far their nearest spawn point is", function()
    local w = ready()
    local list, zone = w.finder:ZoneRares()
    assert.equal("Elwynn Forest", zone)
    assert.same({ "Mother Fang 50", "Gruff Swiftbite (elite) 200" }, names(list))
  end)

  it("lists another zone's rares once you're there", function()
    local w = ready()
    w.game.map = 1411
    w.game.player = { n = 1000, w = 1000, continent = 1 } -- map 1411's top left corner
    local list, zone = w.finder:ZoneRares()
    assert.equal("Durotar", zone)
    assert.same({ "Faraway Rare 707" }, names(list))
  end)

  it("climbs from a town's map to its zone", function()
    local w = ready()
    w.game.map = 9001
    local list, zone = w.finder:ZoneRares()
    assert.equal("Elwynn Forest", zone)
    assert.equal(2, #list)
  end)

  it("sorts by name where the game won't say where you are", function()
    local w = ready()
    w.game.player = nil
    assert.same({ "Gruff Swiftbite (elite)", "Mother Fang" }, names((w.finder:ZoneRares())))
  end)

  it("lists nothing inside an instance, and doesn't ask for the map there", function()
    local w = ready()
    w.game.instance = true
    w.game.map = "error"
    assert.same({ nil, "instance" }, { w.finder:ZoneRares() })
  end)

  it("treats a secret or failing instance check as inside", function()
    local w = ready()
    w.game.instance = w.game.secret
    assert.same({ nil, "instance" }, { w.finder:ZoneRares() })
    w.game.instance = "error"
    assert.same({ nil, "instance" }, { w.finder:ZoneRares() })
  end)

  it("lists nothing where the game won't say which map you're on", function()
    local w = ready()
    w.game.map = nil
    assert.same({ nil, "zone" }, { w.finder:ZoneRares() })
    w.game.map = w.game.secret
    assert.same({ nil, "zone" }, { w.finder:ZoneRares() })
    w.game.map = "error"
    assert.same({ nil, "zone" }, { w.finder:ZoneRares() })
  end)

  it("needs QuestieDB, loaded, with its zone table", function()
    local w = load({ npcs = NPCS, npcInfo = INFO })
    assert.same({ nil, "database" }, { w.finder:ZoneRares() }) -- not loaded yet
    assert.same({ nil, "database" }, { ready({ noZones = true }).finder:ZoneRares() })
    assert.same({ nil, "database" }, { load().finder:ZoneRares() })
  end)

  it("is a section of the window's list, closed to start with", function()
    local w = ready()
    local entries = w.finder:Browse("", {}, 10)
    assert.same({ kind = "header", key = "rares", title = "Rares in Elwynn Forest",
      names = { "Mother Fang", "Gruff Swiftbite" }, count = 2, open = false, level = 0 }, entries[1])
    entries = w.finder:Browse("", { rares = true }, 10)
    assert.equal("rare, 50 yd", entries[2].note)
    assert.equal("elite, 200 yd", entries[3].note)
  end)

  it("isn't in the window's list inside an instance", function()
    local w = ready()
    w.game.instance = true
    for _, entry in ipairs(w.finder:Browse("", { rares = true }, 10)) do
      assert.are_not.equal("rares", entry.key)
    end
  end)
end)

describe("rares on the minimap now", function()
  local function vignette(guid, name, atlas, at, extra)
    local info = { name = name, atlasName = atlas, objectGUID = "Creature-0-1-2-3-" .. guid, isDead = false }
    for k, v in pairs(extra or {}) do info[k] = v end
    return { guid = guid, info = info, at = at }
  end

  local function names(list)
    local out = {}
    for i, rare in ipairs(list) do
      out[i] = rare.name .. (rare.elite and " (elite)" or "")
        .. (rare.distance and (" %d"):format(rare.distance + 0.5) or "")
    end
    return out
  end

  -- You stand at map 1429's bottom right corner: x 0.9 is 100 yards west.
  it("lists rare vignettes, nearest first, skipping treasures, events and the dead", function()
    local w = load()
    w.game.vignettes = {
      vignette("a", "Gruff Swiftbite", "VignetteKillElite", { 1, 0.7 }),
      vignette("b", "Mother Fang", "VignetteKill", { 0.9, 1 }),
      vignette("c", "Battered Chest", "VignetteLoot", { 0.99, 1 }),
      vignette("d", "Odd Event", "VignetteEvent", { 0.99, 1 }),
      vignette("e", "Dead Rare", "VignetteKill", { 0.99, 1 }, { isDead = true }),
      vignette("f", "Rare Object", "VignetteKill", { 0.99, 1 }, { objectGUID = "GameObject-0-1-2-3-f" }),
      vignette("g", "Mother Fang", "VignetteKill", { 0.5, 1 }), -- listed once
    }
    assert.same({ "Mother Fang 100", "Gruff Swiftbite (elite) 300" }, names(w.finder:NearbyRares()))
  end)

  it("needs no QuestieDB, and lists without distances where the game won't say where you are", function()
    local w = load()
    w.game.player = nil
    w.game.vignettes = { vignette("b", "Mother Fang", "VignetteKill", { 0.9, 1 }) }
    assert.same({ "Mother Fang" }, names(w.finder:NearbyRares()))
  end)

  it("skips secret values and a vignette list it can't read", function()
    local w = load()
    w.game.vignettes = {
      vignette("a", w.game.secret, "VignetteKill", { 0.9, 1 }),
      vignette("b", "Mother Fang", w.game.secret, { 0.9, 1 }),
      vignette("c", "Gruff Swiftbite", "VignetteKill", { w.game.secret, 1 }),
    }
    assert.same({ "Gruff Swiftbite" }, names(w.finder:NearbyRares()))
    w.game.vignettes = "error"
    assert.same({}, w.finder:NearbyRares())
  end)

  it("lists nothing inside an instance", function()
    local w = load()
    w.game.instance = true
    w.game.vignettes = "error" -- not even asked
    assert.same({ nil, "instance" }, { w.finder:NearbyRares() })
  end)

  it("lists nothing on a client without vignettes", function()
    local w = load()
    w.env.C_VignetteInfo = nil
    assert.same({ nil, "none" }, { w.finder:NearbyRares() })
  end)

  it("is a section of the window's list under Quests, open to start with", function()
    local w = load()
    w.game.vignettes = { vignette("b", "Mother Fang", "VignetteKill", { 0.9, 1 }) }
    local entries = w.finder:Browse("", {}, 10)
    assert.same({ kind = "header", key = "nearby", title = "Rares nearby now", names = { "Mother Fang" },
      count = 1, open = true, level = 0 }, entries[1])
    assert.equal("rare, 100 yd", entries[2].note)
    -- With quests in the log, Quests stays on top.
    w.game.quests = { { { type = "monster", text = "Black Ooze slain: 3/10" } } }
    w:Fire("QUEST_LOG_UPDATE")
    entries = w.finder:Browse("", {}, 10)
    assert.equal("quests", entries[1].key)
    assert.equal("nearby", entries[2].key)
  end)

  it("redraws the page when the minimap's vignettes change, at most twice a second", function()
    local w = load()
    local drawn = 0
    w.ns.RefreshPage = function() drawn = drawn + 1 end
    w:Fire("VIGNETTE_MINIMAP_UPDATED", "a", true)
    w:Fire("VIGNETTES_UPDATED")
    assert.equal(1, w:RunTimers())
    assert.equal(1, drawn)
  end)
end)

describe("the nearest service", function()
  local VENDOR, TRAINER, BANKER, REPAIR = 4, 16, 256, 16384
  local NPCS = {
    [1] = "Near Vendor", [2] = "Far Smith", [3] = "Near Smith", [4] = "Horde Smith", [5] = "Abroad Smith",
    [6] = "Warrior Guy", [7] = "Mage Guy", [8] = "Herb Lady", [9] = "Plain Mob", [10] = "Dungeon Banker",
  }
  -- Spawns are map percentages. You stand at the bottom right corner of area 12's map,
  -- so { 90, 100 } is 100 yards west of you and { 100, 50 } is 500 yards north.
  local INFO = {
    [1] = { flags = VENDOR, faction = "AH", spawns = { [12] = { { 95, 100 } } } },
    [2] = { flags = VENDOR + REPAIR, title = "Weaponsmith", faction = "A", spawns = { [12] = { { 100, 50 } } } },
    [3] = { flags = VENDOR + REPAIR, title = "Armorer", faction = "A", spawns = { [14] = { { 90, 90 } } } },
    [4] = { flags = VENDOR + REPAIR, faction = "H", spawns = { [12] = { { 99, 99 } } } },
    [5] = { flags = VENDOR + REPAIR, faction = "A", spawns = { [17] = { { 100, 100 } } } },
    [6] = { flags = TRAINER, title = "Warrior Trainer", faction = "A", spawns = { [12] = { { 100, 80 } } } },
    [7] = { flags = TRAINER, title = "Mage Trainer", faction = "A", spawns = { [12] = { { 100, 99 } } } },
    [8] = { flags = TRAINER, title = "Herbalism Trainer", faction = "A", spawns = { [12] = { { 80, 100 } } } },
    [9] = { flags = 0, spawns = { [12] = { { 100, 100 } } } },
    [10] = { flags = BANKER, faction = "AH", spawns = { [12] = { { -1, -1 } } } },
  }

  local function ready(opts)
    opts = opts or {}
    opts.npcs, opts.npcInfo = opts.npcs or NPCS, opts.npcInfo or INFO
    local w = load(opts)
    w.finder:LoadDatabase()
    w:RunTimers()
    return w
  end

  it("goes on the find list, with how far and which way", function()
    local w = ready({ finder = { targets = { "Kobold" } } })
    w.finder:FindNearest("repair")
    assert.same({ "Near Smith" }, w.db.targets)
    assert.matches("nearest repair: Near Smith <Armorer>, 141 yards north%-west", w.printed[#w.printed])
  end)

  it("is the closest one of any that sell", function()
    local w = ready()
    w.finder:FindNearest("vendor")
    assert.same({ "Near Vendor" }, w.db.targets)
    assert.matches("50 yards west", w.printed[#w.printed])
  end)

  it("changes as you move", function()
    local w = ready()
    w.game.player = { n = 500, w = 0, continent = 0 }
    w.finder:FindNearest("repair")
    assert.same({ "Far Smith" }, w.db.targets)
  end)

  it("leaves out the other faction's, and other continents'", function()
    local w = ready()
    local found = w.finder:NearestServices()
    assert.equal("Near Smith", found.repair.name)
    w.game.player = { n = 0, w = 0, continent = 1 }
    assert.equal("Abroad Smith", w.finder:NearestServices().repair.name)
  end)

  it("picks your own class's trainer", function()
    local w = ready()
    w.finder:FindNearest("class")
    assert.same({ "Warrior Guy" }, w.db.targets)
  end)

  it("picks profession trainers by their title", function()
    local w = ready()
    local found = w.finder:NearestServices()
    assert.equal("Herb Lady", found.herbalism.name)
    assert.is_nil(found.mining)
  end)

  it("says so when there's none it knows where to find", function()
    local w = ready({ finder = { targets = { "Kobold" } } })
    w.finder:FindNearest("banker") -- the only one is inside an instance
    assert.same({ "Kobold" }, w.db.targets)
    assert.matches("doesn't know a banker", w.printed[#w.printed])
  end)

  it("says so where the game won't say where you are", function()
    local w = ready()
    w.game.player = nil
    w.finder:FindNearest("repair")
    assert.same({}, w.db.targets)
    assert.matches("doesn't say where you are", w.printed[#w.printed])
  end)

  it("needs QuestieDB, and its zone maps", function()
    local w = load()
    w.finder:FindNearest("repair")
    assert.matches("needs the QuestieDB addon", w.printed[#w.printed])
    w = ready({ noZones = true })
    w.finder:FindNearest("repair")
    assert.matches("needs the QuestieDB addon", w.printed[#w.printed])
  end)

  it("is found once the NPC list has loaded, if asked for sooner", function()
    local npcs, npcInfo = {}, {}
    for id = 1, 1200 do npcs[id] = "Mob " .. id end
    npcs[1200], npcInfo[1200] = "Late Smith", INFO[3]
    local w = load({ npcs = npcs, npcInfo = npcInfo })
    w.finder:FindNearest("repair")
    assert.same({}, w.db.targets)
    assert.matches("one moment", w.printed[#w.printed])
    w:RunTimers()
    assert.same({ "Late Smith" }, w.db.targets)
  end)

  it("/tf nearest finds one, or lists what it can find", function()
    local w = ready()
    w:Tf("nearest Repair")
    assert.same({ "Near Smith" }, w.db.targets)
    w:Tf("nearest pizza")
    assert.matches("/tf nearest <one of: vendor, general, trade, reagents, repair, banker", w.printed[#w.printed])
    assert.same({ "Near Smith" }, w.db.targets)
  end)

  describe("kinds of vendor", function()
    local VENDOR_NPCS = {
      [1] = "Plain Vendor", [2] = "Goods Lady", [3] = "Trade Guy", [4] = "Reagent Gal",
      [5] = "Horde Goods", [6] = "Smith Supplies",
    }
    local VENDOR_INFO = {
      [1] = { flags = VENDOR, faction = "AH", spawns = { [12] = { { 99, 100 } } } },
      [2] = { flags = VENDOR, title = "General Goods", faction = "A", spawns = { [12] = { { 90, 100 } } } },
      [3] = { flags = VENDOR, title = "Trade Supplies", faction = "AH", spawns = { [12] = { { 80, 100 } } } },
      [4] = { flags = VENDOR, title = "Reagent Vendor", faction = "A", spawns = { [12] = { { 70, 100 } } } },
      [5] = { flags = VENDOR, title = "General Goods Vendor", faction = "H", spawns = { [12] = { { 98, 100 } } } },
      [6] = { flags = VENDOR, title = "Blacksmithing Supplies", faction = "A", spawns = { [12] = { { 97, 100 } } } },
    }
    local function nearest(key)
      local w = ready({ npcs = VENDOR_NPCS, npcInfo = VENDOR_INFO })
      w.finder:FindNearest(key)
      return w.db.targets[1], w
    end

    it("finds the nearest of each by its title", function()
      assert.equal("Goods Lady", nearest("general"))
      assert.equal("Trade Guy", nearest("trade"))
      assert.equal("Reagent Gal", nearest("reagents"))
    end)

    it("still finds the nearest vendor of any kind", function()
      assert.equal("Plain Vendor", nearest("vendor"))
    end)

    it("is the name as well as the key", function()
      assert.equal("Goods Lady", nearest("General goods"))
    end)

    it("skips the other faction's, and says so when there's none", function()
      local w = ready({ npcs = VENDOR_NPCS, npcInfo = {
        [5] = VENDOR_INFO[5], [1] = VENDOR_INFO[1],
      } })
      w.finder:FindNearest("general")
      assert.same({}, w.db.targets)
      assert.matches("doesn't know a general goods", w.printed[#w.printed])
    end)

    it("is listed in the window, apart from the other services", function()
      local w = ready({ npcs = VENDOR_NPCS, npcInfo = VENDOR_INFO })
      local out = {}
      for i, entry in ipairs(w.finder:Browse("", { services = true, vendors = true }, 10)) do
        out[i] = entry.kind == "header" and ("%s (%d)"):format(entry.title, entry.count)
          or ("  %s [%s]"):format(entry.label, entry.note)
      end
      assert.same({
        "Nearest services (1)",
        "  Vendor: Plain Vendor [10 yd]",
        "Nearest vendor types (3)",
        "  General goods: Goods Lady [100 yd]",
        "  Trade goods: Trade Guy [200 yd]",
        "  Reagents: Reagent Gal [300 yd]",
      }, out)
    end)
  end)

  describe("an NPC QuestieDB gives no flags", function()
    local FLIGHT = 8
    local NAMES = {
      [1] = "Gryphon Lady", [2] = "Horde Rider", [3] = "Hostile Rider", [4] = "Flagged Master",
      [5] = "Stable Hand", [6] = "Goods Peddler", [7] = "Quest Giver",
    }
    local FLAGLESS = {
      [1] = { title = "Gryphon Master", faction = "A", spawns = { [12] = { { 100, 70 } } } },
      [2] = { title = "Wind Rider Master", faction = "H", spawns = { [12] = { { 100, 95 } } } },
      [3] = { title = "Gryphon Master", spawns = { [12] = { { 100, 99 } } } },
      [4] = { flags = FLIGHT, title = "Flight Master", faction = "A", spawns = { [12] = { { 100, 10 } } } },
      [5] = { title = "Stable Master", faction = "AH", spawns = { [12] = { { 90, 100 } } } },
      [6] = { title = "Trade Goods", faction = "AH", spawns = { [12] = { { 80, 100 } } } },
      [7] = { title = "Quest Giver", faction = "A", spawns = { [12] = { { 100, 100 } } } },
    }
    local function nearest(key)
      local w = ready({ npcs = NAMES, npcInfo = FLAGLESS })
      w.finder:FindNearest(key)
      return w.db.targets[1]
    end

    it("is read from its title, so a flight master is found", function()
      -- The Horde's is closer, and so is a faction-less one, but neither is yours.
      assert.equal("Gryphon Lady", nearest("flight"))
    end)

    it("is still beaten by a closer, properly flagged one", function()
      FLAGLESS[4].spawns = { [12] = { { 100, 90 } } }
      local found = nearest("flight")
      FLAGLESS[4].spawns = { [12] = { { 100, 10 } } }
      assert.equal("Flagged Master", found)
    end)

    it("covers stable masters and vendors by kind too", function()
      assert.equal("Stable Hand", nearest("stable"))
      assert.equal("Goods Peddler", nearest("trade"))
      assert.equal("Goods Peddler", nearest("vendor"))
    end)

    it("is ignored when its title is nothing to find", function()
      assert.is_nil(nearest("banker"))
    end)
  end)

  it("is listed in the window, services and profession trainers apart", function()
    local w = ready({ finder = { targets = { "Near Vendor" } } })
    local out = {}
    for i, entry in ipairs(w.finder:Browse("", { services = true }, 10)) do
      out[i] = entry.kind == "header" and ("%s (%d)"):format(entry.title, entry.count)
        or ("  %s [%s]%s"):format(entry.label, entry.note, entry.listed and " *" or "")
    end
    assert.same({
      "Nearest services (3)",
      "  Vendor: Near Vendor [50 yd] *",
      "  Repair: Near Smith [141 yd]",
      "  Class trainer: Warrior Guy [200 yd]",
      "Nearest profession trainers (1)",
    }, out)
  end)

  it("isn't listed in the window where the game won't say where you are", function()
    local w = ready()
    w.game.player = nil
    assert.same({}, w.finder:Browse("", { services = true }, 10))
  end)
end)

describe("minimap pins", function()
  local NPCS = { [1] = "Black Ooze", [2] = "Black Ooze", [3] = "Green Ooze", [4] = "Abroad Ooze" }
  -- You stand at the bottom right corner of area 12's map: { 90, 100 } is 100 yards west.
  local INFO = {
    [1] = { spawns = { [12] = { { 90, 100 }, { 100, 95 } } } },
    [2] = { spawns = { [12] = { { 100, 60 } }, [99] = { { 50, 50 } } } },
    [3] = { spawns = { [12] = { { 98, 100 } } } },
    [4] = { spawns = { [17] = { { 100, 100 } } } },
  }

  local function ready(targets)
    local w = load({ npcs = NPCS, npcInfo = INFO, finder = { targets = targets } })
    w.finder:LoadDatabase()
    w:RunTimers()
    return w
  end

  -- Pins as "x,y" in tenths of the minimap's radius, with ! for one pushed to the rim.
  local function pins(w, radius, facing, limit)
    local out = {}
    for i, pin in ipairs(w.finder:MinimapPins(radius, facing, limit or 10)) do
      out[i] = ("%d,%d%s"):format(math.floor(pin.x * 10 + 0.5), math.floor(pin.y * 10 + 0.5), pin.edge and "!" or "")
    end
    return out
  end

  describe("on the world map", function()
    local function spots(list)
      local out = {}
      for i, spot in ipairs(list) do out[i] = ("%d,%d"):format(spot.x * 100 + 0.5, spot.y * 100 + 0.5) end
      table.sort(out)
      return out
    end

    it("show a mob's spawn points on the map holding the nearest one", function()
      local w = ready({ "Black Ooze" })
      local map, list = w.finder:MapSpots("Black Ooze")
      assert.same(1429, map)
      assert.same({ "100,60", "100,95", "90,100" }, spots(list))
    end)

    it("fall back to the map with the most when the game won't say where you are", function()
      local w = ready({ "Black Ooze" })
      w.game.player = nil
      assert.same(1429, (w.finder:MapSpots("Black Ooze")))
    end)

    it("are remembered until the mob leaves the find list", function()
      local w = ready({ "Black Ooze", "Green Ooze" })
      local shown = 0
      w.finder.ShowMapPins = function() shown = shown + 1 end
      assert.is_true(w.finder:ShowOnMap("Green Ooze"))
      assert.same(1, shown)
      assert.same("Green Ooze", w.finder.mapPins.name)
      w.finder:Remove("Black Ooze")
      assert.is_table(w.finder.mapPins)
      w.finder:Remove("Green Ooze")
      assert.is_nil(w.finder.mapPins)
    end)

    it("are cleared by asking again while they're on screen", function()
      local w = ready({ "Green Ooze" })
      local visible = false
      w.finder.MapPinsShown = function() return visible end
      assert.is_true(w.finder:ShowOnMap("Green Ooze"))
      assert.is_true(w.finder:ShowOnMap("Green Ooze")) -- the map was closed: show them again
      visible = true
      assert.is_false(w.finder:ShowOnMap("Green Ooze"))
      assert.is_nil(w.finder.mapPins)
    end)

    it("can be removed one at a time, or all at once", function()
      local w = ready({ "Black Ooze" })
      w.finder:ShowOnMap("Black Ooze")
      local first = w.finder.mapPins.spots[1]
      w.finder:RemoveMapPin(2)
      assert.same(2, #w.finder.mapPins.spots)
      assert.equal(first, w.finder.mapPins.spots[1])
      w.finder:RemoveMapPin(1)
      w.finder:RemoveMapPin(1)
      assert.is_nil(w.finder.mapPins) -- the last one went
      w.finder:ShowOnMap("Black Ooze")
      w.finder:RemoveMapPin()
      assert.is_nil(w.finder.mapPins)
    end)

    it("say so when nowhere is known", function()
      local w = ready({ "Mystery Ooze" })
      assert.is_false(w.finder:ShowOnMap("Mystery Ooze"))
      assert.is_nil(w.finder.mapPins)
      assert.truthy(w.printed[#w.printed]:find("doesn't know where Mystery Ooze spawns", 1, true))
    end)
  end)

  it("show the spawn points in range, nearest first, for every mob of that name", function()
    local w = ready({ "Black Ooze" })
    assert.same({ "0,3", "-5,0" }, pins(w, 200))
    assert.same({ "0,1", "-2,0", "0,8" }, pins(w, 500))
  end)

  it("cover every mob on the find list", function()
    local w = ready({ "Black Ooze", "Green Ooze" })
    assert.same({ "-1,0", "0,3", "-5,0" }, pins(w, 200))
  end)

  it("stop at the limit", function()
    local w = ready({ "Black Ooze", "Green Ooze" })
    assert.same({ "-1,0", "0,3" }, pins(w, 200, nil, 2))
  end)

  it("put the nearest one on the rim when none is in range", function()
    local w = ready({ "Black Ooze" })
    assert.same({ "0,10!" }, pins(w, 40))
  end)

  it("turn with you when the minimap rotates", function()
    local w = ready({ "Black Ooze" })
    assert.same({ "3,0", "0,5" }, pins(w, 200, math.pi / 2)) -- facing west: north is to your right
  end)

  it("follow the find list", function()
    local w = ready({ "Black Ooze" })
    w.finder:SetTargets({ "Green Ooze" })
    assert.same({ "-1,0" }, pins(w, 200))
    w.finder:SetTargets({})
    assert.same({}, pins(w, 200))
  end)

  it("are absent on another continent, or where the game won't say where you are", function()
    local w = ready({ "Abroad Ooze" })
    assert.same({}, pins(w, 200))
    w.game.player = { n = 0, w = 0, continent = 1 }
    assert.same({ "0,0" }, pins(w, 200))
    w.game.player = nil
    assert.same({}, pins(w, 200))
  end)

  it("read QuestieDB's NPC list themselves if nothing else has", function()
    local w = load({ npcs = NPCS, npcInfo = INFO, finder = { targets = { "Green Ooze" } } })
    assert.same({ "-1,0" }, pins(w, 200))
  end)

  it("are absent without QuestieDB", function()
    local w = load({ finder = { targets = { "Green Ooze" } } })
    assert.same({}, pins(w, 200))
  end)
end)

describe("sharing the find list", function()
  local function last(w) return w.game.sentMessages[#w.game.sentMessages] end
  -- Delivers `text` as an addon message from `sender`.
  local function receive(w, text, sender, channel, prefix)
    w:Fire("CHAT_MSG_ADDON", prefix or "CJUFind", text, channel or "WHISPER", sender or "Bob-Realm")
  end
  local function popups(w)
    local shown = {}
    w.finder.ShowOffer = function(sender, names) table.insert(shown, { sender = sender, names = names }) end
    return shown
  end

  it("registers its message prefix", function()
    assert.same({ "CJUFind" }, load().game.prefixes)
  end)

  describe("sending", function()
    it("whispers the list to a named player", function()
      local w = load({ finder = { targets = { "Black Ooze", "Green Ooze" } } })
      w:Tf("share Bob")
      assert.same({ "CJUFind", "1;Black Ooze;Green Ooze", "WHISPER", "Bob" }, last(w))
    end)

    it("sends to the raid, else the party, when no one is named", function()
      local w = load({ finder = { targets = { "Black Ooze" } } })
      w.game.group = "party"
      w:Tf("share")
      assert.equal("PARTY", last(w)[3])
      w.game.group = "raid"
      w:Tf("share")
      assert.equal("RAID", last(w)[3])
    end)

    it("prefers a targeted player over the group", function()
      local w = load({ finder = { targets = { "Black Ooze" } } })
      w.game.group = "party"
      w.game.units.target = { name = "Bob", player = true }
      w:Tf("share")
      assert.same({ "CJUFind", "1;Black Ooze", "WHISPER", "Bob" }, last(w))
    end)

    it("whispers a player on another realm by name and realm", function()
      local w = load({ finder = { targets = { "Black Ooze" } } })
      w.env.UnitName = function(unit)
        if unit == "target" then return "Bob", "Realm" end
        return "Me"
      end
      w.game.units.target = { name = "Bob", player = true }
      w:Tf("share")
      assert.equal("Bob-Realm", last(w)[4])
    end)

    it("ignores a target that is a mob or yourself", function()
      local w = load({ finder = { targets = { "Black Ooze" } } })
      w.game.units.target = { name = "Black Ooze" }
      w:Tf("share")
      assert.is_nil(last(w))
      w.game.units.target = { name = "Me", player = true }
      w:Tf("share")
      assert.is_nil(last(w))
    end)

    it("says so when there's no one to send to", function()
      local w = load({ finder = { targets = { "Black Ooze" } } })
      w:Tf("share")
      assert.is_nil(last(w))
      assert.matches("not in a group", w.printed[#w.printed])
    end)

    it("won't send an empty list", function()
      local w = load()
      w:Tf("share Bob")
      assert.is_nil(last(w))
      assert.matches("nothing to share", w.printed[#w.printed])
    end)

    it("leaves out the mobs that don't fit in one message", function()
      local names = {}
      for i = 1, 20 do names[i] = ("Some Very Long Mob Name Number %02d"):format(i) end
      local w = load({ finder = { targets = names } })
      w:Tf("share Bob")
      assert.is_true(#last(w)[2] <= 250)
      assert.matches("^1;Some Very Long Mob Name Number 01;", last(w)[2])
      assert.matches("%(%d of 20 mobs%)", w.printed[#w.printed])
    end)

    it("reports a failed send", function()
      local w = load({ finder = { targets = { "Black Ooze" } } })
      w.game.sendResult = 3 -- Enum.SendAddonMessageResult.AddonMessageThrottle
      w:Tf("share Bob")
      assert.matches("couldn't send", w.printed[#w.printed])
      w.game.sendResult = false
      w:Tf("share Bob")
      assert.matches("couldn't send", w.printed[#w.printed])
    end)
  end)

  describe("receiving", function()
    it("asks first and changes nothing until accepted", function()
      local w = load({ finder = { targets = { "Mine" } } })
      local shown = popups(w)
      receive(w, "1;Black Ooze;Green Ooze")
      assert.same({ { sender = "Bob", names = { "Black Ooze", "Green Ooze" } } }, shown)
      assert.same({ "Mine" }, w.db.targets)
      assert.is_nil(w:Macro())
    end)

    it("replaces the list when accepted", function()
      local w = load({ finder = { targets = { "Mine" } } })
      popups(w)
      receive(w, "1;Black Ooze;Green Ooze")
      assert.is_true(w.finder:AcceptShare())
      assert.same({ "Black Ooze", "Green Ooze" }, w.db.targets)
      assert.matches("/targetexact Black Ooze", w:Macro())
    end)

    it("keeps the sender's order when replacing", function()
      local w = load({ finder = { targets = { "Mine" } } })
      popups(w)
      receive(w, "1;Zed;Alpha;Mid")
      w.finder:AcceptShare()
      assert.same({ "Zed", "Alpha", "Mid" }, w.db.targets)
    end)

    it("keeps the sender's order when adding, putting their mobs first", function()
      local w = load({ finder = { targets = { "Mine", "Mid", "Other" } } })
      popups(w)
      receive(w, "1;Zed;Alpha;Mid")
      assert.is_true(w.finder:AcceptShare(true))
      assert.same({ "Zed", "Alpha", "Mid", "Mine", "Other" }, w.db.targets)
      assert.matches("/targetexact Zed\n/cleartarget %[dead%]\n/targetexact %[noexists%] Alpha", w:Macro())
    end)

    it("keeps the list when declined, and can't be accepted afterwards", function()
      local w = load({ finder = { targets = { "Mine" } } })
      popups(w)
      receive(w, "1;Black Ooze")
      w.finder:DeclineShare()
      assert.is_false(w.finder:AcceptShare())
      assert.same({ "Mine" }, w.db.targets)
    end)

    it("only takes the newest offer", function()
      local w = load()
      popups(w)
      receive(w, "1;Black Ooze", "Bob-Realm")
      receive(w, "1;Green Ooze", "Eve-Realm")
      w.finder:AcceptShare()
      assert.same({ "Green Ooze" }, w.db.targets)
    end)

    it("accepts group messages but not other channels", function()
      local w = load()
      local shown = popups(w)
      receive(w, "1;Black Ooze", "Bob-Realm", "GUILD")
      receive(w, "1;Black Ooze", "Bob-Realm", "SAY")
      assert.equal(0, #shown)
      receive(w, "1;Black Ooze", "Bob-Realm", "PARTY")
      assert.equal(1, #shown)
    end)

    it("ignores other prefixes, your own messages and other versions", function()
      local w = load()
      local shown = popups(w)
      receive(w, "1;Black Ooze", "Bob-Realm", "WHISPER", "Other")
      receive(w, "1;Black Ooze", "Me-Realm", "PARTY")
      receive(w, "2;Black Ooze")
      receive(w, "Black Ooze")
      receive(w, "1")
      assert.equal(0, #shown)
    end)

    it("ignores your own name in any case, with or without a realm", function()
      local w = load()
      local shown = popups(w)
      receive(w, "1;Black Ooze", "Me", "PARTY")
      receive(w, "1;Black Ooze", "ME-Other Realm", "RAID")
      receive(w, "1;Black Ooze", "me-Realm", "WHISPER")
      assert.equal(0, #shown)
    end)

    it("ignores the list you just sent coming back to you under another name", function()
      local w = load({ finder = { targets = { "Black Ooze", "Green Ooze" } } })
      local shown = popups(w)
      w.game.group = "party"
      w:Tf("share")
      receive(w, "1;Black Ooze;Green Ooze", "Someone-Realm", "PARTY")
      assert.equal(0, #shown)
      -- A different list from them is still offered, as is the same one later on.
      receive(w, "1;Red Ooze", "Bob-Realm", "PARTY")
      assert.equal(1, #shown)
      w.game.now = w.game.now + 6
      receive(w, "1;Black Ooze;Green Ooze", "Eve-Realm", "PARTY")
      assert.equal(2, #shown)
    end)

    it("still works when your own name is secret", function()
      local w = load()
      local shown = popups(w)
      w.env.UnitName = function() return w.game.secret end
      receive(w, "1;Black Ooze")
      assert.equal(1, #shown)
      assert.same({}, w.ns.errors)
    end)

    it("ignores secret values", function()
      local w = load()
      local shown = popups(w)
      w:Fire("CHAT_MSG_ADDON", "CJUFind", w.game.secret, "WHISPER", "Bob")
      w:Fire("CHAT_MSG_ADDON", "CJUFind", "1;Black Ooze", "WHISPER", w.game.secret)
      w:Fire("CHAT_MSG_ADDON", w.game.secret, "1;Black Ooze", "WHISPER", "Bob")
      assert.equal(0, #shown)
      assert.same({}, w.ns.errors)
    end)

    it("ignores players you have ignored", function()
      local w = load()
      local shown = popups(w)
      w.game.ignored["Bob-Realm"] = true
      receive(w, "1;Black Ooze")
      assert.equal(0, #shown)
    end)

    it("ignores everything when turned off", function()
      local w = load({ finder = { acceptShares = false } })
      local shown = popups(w)
      receive(w, "1;Black Ooze")
      assert.equal(0, #shown)
    end)

    it("limits how often one player can ask", function()
      local w = load()
      local shown = popups(w)
      receive(w, "1;Black Ooze")
      receive(w, "1;Green Ooze")
      assert.equal(1, #shown)
      w.game.now = w.game.now + 11
      receive(w, "1;Green Ooze")
      assert.equal(2, #shown)
    end)

    it("cleans names so a sender can't smuggle in macro or link codes", function()
      local w = load()
      popups(w)
      receive(w, "1;|cffff0000Red|r Mob;Bad [Mob];Tab\tName;" .. ("x"):rep(65) .. ";Black Ooze;black ooze")
      w.finder:AcceptShare()
      assert.same({ "cffff0000Red r Mob", "Bad Mob", "Tab Name", "Black Ooze" }, w.db.targets)
    end)

    it("takes at most twenty names", function()
      local names = {}
      for i = 1, 30 do names[i] = "Mob " .. i end
      local w = load()
      popups(w)
      receive(w, "1;" .. table.concat(names, ";"))
      w.finder:AcceptShare()
      assert.equal(20, #w.db.targets)
    end)

    it("still reports the offer in chat without the UI loaded", function()
      local w = load()
      receive(w, "1;Black Ooze")
      assert.matches("Bob wants to share", w.printed[#w.printed])
    end)

    it("won't be accepted once the module is off", function()
      local w = load()
      popups(w)
      receive(w, "1;Black Ooze")
      w:Tf("off")
      assert.is_false(w.finder:AcceptShare())
      assert.same({}, w.db.targets)
    end)
  end)
end)
