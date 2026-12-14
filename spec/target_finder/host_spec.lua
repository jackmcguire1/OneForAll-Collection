local wow = require("spec.helpers.wow")

-- A stand-in for OneForAll_API (OneForAll 6.10.0's API.md), checking what it's handed the
-- way the real one says it does, so a row it would refuse fails here.
local function FakeOneForAll()
  local api = { version = 1, panels = {}, opened = {}, refreshed = {}, infoBar = {}, infoBarRefreshed = {},
    windowShown = false, toggled = 0 }
  local ROW_TYPES = { heading = true, text = true, toggle = true, slider = true, dropdown = true, color = true,
    button = true, custom = true }
  local function check(def)
    if type(def.addon) ~= "string" or def.addon == "" then return false, "addon" end
    if type(def.key) ~= "string" or not def.key:match("^[%w_]+$") or #def.key > 40 then return false, "key" end
    if type(def.label) ~= "string" or #def.label < 1 or #def.label > 40 then return false, "label" end
    if def.desc ~= nil and (type(def.desc) ~= "string" or #def.desc > 120) then return false, "desc" end
    return true
  end
  local function checkRow(i, row)
    local function fail(what) return false, ("settings[%d]: %s"):format(i, what) end
    if not ROW_TYPES[row.type] then return fail("type") end
    if row.type == "heading" or row.type == "text" then
      if type(row.text) ~= "string" then return fail("text") end
      if row.type == "text" and #row.text > 600 then return fail("text too long") end
      return true
    end
    if row.type == "custom" then return true end
    if type(row.label) ~= "string" or #row.label > 60 then return fail("label") end
    if row.desc ~= nil and #row.desc > 120 then return fail("desc") end
    if row.tooltip ~= nil and #row.tooltip > 400 then return fail("tooltip") end
    if row.enabled ~= nil and type(row.enabled) ~= "function" then return fail("enabled") end
    if row.type == "button" then
      if type(row.onClick) ~= "function" or type(row.text) ~= "string" then return fail("button") end
      return true
    end
    if type(row.get) ~= "function" then return fail("get: function() returning the value") end
    if type(row.set) ~= "function" then return fail("set") end
    if row.type == "dropdown" then
      if type(row.values) ~= "table" or #row.values < 1 or #row.values > 40 then return fail("values") end
      for _, value in ipairs(row.values) do
        if type(value[2]) ~= "string" then return fail("values text") end
      end
    end
    return true
  end
  function api.RegisterPanel(def)
    local ok, why = check(def)
    if not ok then return false, why end
    if api.panels[def.key] then return false, "key taken" end
    if (def.create == nil) == (def.settings == nil) then return false, "create or settings" end
    if def.settings then
      if #def.settings > 200 then return false, "too many rows" end
      for i, row in ipairs(def.settings) do
        ok, why = checkRow(i, row)
        if not ok then return false, why end
      end
    end
    api.panels[def.key] = def
    return true
  end
  function api.OpenPanel(key)
    if not api.panels[key] then return false end
    table.insert(api.opened, key)
    api.windowShown = true
    return true
  end
  function api.RefreshPanel(key) table.insert(api.refreshed, key) end
  function api.RegisterInfoBarElement(def)
    local ok, why = check(def)
    if not ok then return false, why end
    api.infoBar[def.key] = def
    return true
  end
  function api.RefreshInfoBarElement(key) table.insert(api.infoBarRefreshed, key) end
  function api.IsWindowShown() return api.windowShown end
  function api.ToggleWindow()
    api.toggled = api.toggled + 1
    api.windowShown = not api.windowShown
  end
  return api
end

local function load(opts)
  opts = opts or {}
  local timers = {}
  local picked = {}
  local api = opts.api == nil and FakeOneForAll() or opts.api or nil
  local w = wow.load({
    addon = "OneForAll_TargetFinder",
    savedVariables = "OneForAllTargetFinderDB",
    files = { "Finder.lua", "Host.lua" },
    db = opts.db,
    env = {
      OneForAll_API = api,
      InCombatLockdown = function() return false end,
      IsLoggedIn = function() return false end,
      GetMacroIndexByName = function() return 0 end,
      CreateMacro = function() return 1 end,
      C_ChatInfo = { RegisterAddonMessagePrefix = function() end },
      C_Timer = { After = function(_, fn) table.insert(timers, fn) end },
      C_QuestLog = {},
      PickupMacro = function(name) table.insert(picked, name) end,
    },
  })
  w.api = api
  w.picked = picked
  w.finder = w.ns.finder
  -- The page isn't built in tests; say whether it's "on screen", and note what's asked of it.
  w.pageShown = false
  w.ns.PageShown = function() return w.pageShown end
  w.pageRefreshed = 0
  w.ns.RefreshPage = function() w.pageRefreshed = w.pageRefreshed + 1 end
  function w:RunTimers()
    while timers[1] do table.remove(timers, 1)() end
  end
  function w:Tf(input) self.env.SlashCmdList.ONEFORALLTARGETFINDER(input) end
  function w:Row(label)
    for _, row in ipairs(self.api.panels[self.ns.SETTINGS_KEY].settings) do
      if row.label == label then return row end
    end
    error("no row " .. label)
  end
  return w
end

describe("with OneForAll", function()
  it("registers the page, the settings page OneForAll draws, and the info bar element", function()
    local w = load()
    assert.is_true(w.ns.IsHosted())
    assert.is_table(w.api.panels.targetfinder_settings.settings)
    local page = w.api.panels.targetfinder_main
    assert.equal("Target Finder", page.label)
    assert.equal("OneForAll - Target Finder", page.addon)
    assert.is_function(page.create)
    assert.is_table(w.api.infoBar.targetfinder_list)
    assert.same({}, w.printed)
  end)

  it("opens the page from /tf, and closes the window when the page is up", function()
    local w = load()
    w:Tf("")
    assert.same({ "targetfinder_main" }, w.api.opened)
    w.pageShown = true
    w:Tf("")
    assert.equal(1, w.api.toggled)
    assert.is_false(w.api.windowShown)
  end)

  it("opens the page when OneForAll's window shows another page", function()
    local w = load()
    w.api.windowShown = true
    w:Tf("")
    assert.same({ "targetfinder_main" }, w.api.opened)
    assert.equal(0, w.api.toggled)
  end)

  describe("the settings page", function()
    it("reads and writes the saved settings", function()
      local w = load()
      local row = w:Row("Include dead mobs")
      assert.is_false(row.get())
      row.set(true)
      assert.is_true(w.db.allowDead)
    end)

    it("rewrites the macro when the marker changes", function()
      local w = load()
      w:Tf("Kobold")
      local row = w:Row("Mark the mob with")
      assert.equal(1, row.get())
      row.set(8)
      assert.equal(8, w.db.marker)
      assert.matches("/tm %[exists,nodead%] 8", w.finder:MacroText())
    end)

    it("turns pinging off and on, rewriting the macro", function()
      local w = load()
      w:Tf("Kobold")
      local row = w:Row("Ping the mob found")
      assert.is_true(row.get())
      row.set(false)
      assert.is_false(w.db.ping)
      assert.is_nil(w.finder:MacroText():find("/ping", 1, true))
      row.set(true)
      assert.matches("/ping [@target,exists,nodead] Ping", w.finder:MacroText(), 1, true)
    end)

    it("offers every marker", function()
      local values = load():Row("Mark the mob with").values
      assert.equal(9, #values)
      assert.same({ 0, "No marker" }, values[1])
      assert.same({ 8, "Skull" }, values[9])
    end)

    it("turns Target Finder off and on", function()
      local w = load()
      local row = w:Row("Enable Target Finder")
      row.set(false)
      assert.is_false(w.finder.active)
      assert.is_false(w:Row("Include dead mobs").enabled())
      row.set(true)
      assert.is_true(w.finder.active)
    end)

    it("pales the keep-button switch while the button is off", function()
      local w = load()
      local keep = w:Row("Keep it when there's nothing to find")
      assert.is_true(keep.enabled())
      w:Row("Show the floating target button").set(false)
      assert.is_false(keep.enabled())
    end)

    it("is redrawn, with the page, when /tf turns Target Finder off", function()
      local w = load()
      w.api.refreshed, w.pageRefreshed = {}, 0
      w:Tf("off")
      assert.same({ "targetfinder_settings" }, w.api.refreshed)
      assert.is_true(w.pageRefreshed > 0)
    end)

    it("picks up the macro from its button", function()
      local w = load()
      w:Row("The OFAFind macro").onClick()
      assert.same({ "OFAFind" }, w.picked)
    end)

    it("won't pick up the macro in combat", function()
      local w = load()
      w.env.InCombatLockdown = function() return true end
      w:Row("The OFAFind macro").onClick()
      assert.same({}, w.picked)
      assert.matches("in combat", w.printed[#w.printed], 1, true)
    end)

    it("opens the finder page from its button", function()
      local w = load()
      w:Row("Find mobs").onClick()
      assert.same({ "targetfinder_main" }, w.api.opened)
    end)

    it("is opened from the info bar menu", function()
      local w = load()
      for _, entry in ipairs(w.api.infoBar.targetfinder_list.menu()) do
        if entry.text == "Settings" then entry.onClick() end
      end
      assert.same({ "targetfinder_settings" }, w.api.opened)
    end)
  end)

  describe("the target button", function()
    it("is brought back by /tf button", function()
      local w = load()
      local shown = 0
      w.finder.ShowButton = function() shown = shown + 1 end
      w:Tf("button")
      assert.equal(1, shown)
      assert.same({}, w.db.targets) -- not taken for a mob called "button"
    end)

    it("is brought back from the settings page", function()
      local w = load()
      local shown = 0
      w.finder.ShowButton = function() shown = shown + 1 end
      w:Row("Can't find the button?").onClick()
      assert.equal(1, shown)
    end)

    it("is brought back from the info bar menu", function()
      local w = load()
      local shown = 0
      w.finder.ShowButton = function() shown = shown + 1 end
      for _, entry in ipairs(w.api.infoBar.targetfinder_list.menu()) do
        if entry.text == "Show the target button" then entry.onClick() end
      end
      assert.equal(1, shown)
    end)
  end)

  describe("the info bar element", function()
    it("shows the first mob and how many more", function()
      local w = load()
      local text = w.api.infoBar.targetfinder_list.text
      assert.equal("Target Finder", text())
      w:Tf("Kobold")
      assert.equal("Kobold", text())
      w:Tf("+ Black Ooze")
      assert.equal("Kobold +1", text())
    end)

    it("is refreshed once per change of the list", function()
      local w = load()
      w:Tf("Kobold")
      w:Tf("+ Black Ooze")
      w:RunTimers()
      assert.same({ "targetfinder_list" }, w.api.infoBarRefreshed)
    end)

    it("has a menu to drop mobs and clear the list", function()
      local w = load()
      w:Tf("Kobold")
      w:Tf("+ Black Ooze")
      local menu = w.api.infoBar.targetfinder_list.menu()
      assert.is_true(menu[1].header)
      assert.equal("Stop finding Kobold", menu[2].text)
      menu[2].onClick()
      assert.same({ "Black Ooze" }, w.db.targets)
      for _, entry in ipairs(w.api.infoBar.targetfinder_list.menu()) do
        if entry.text == "Clear the list" then entry.onClick() end
      end
      assert.same({}, w.db.targets)
    end)

    it("opens the page on a click but not a right-click", function()
      local w = load()
      local onClick = w.api.infoBar.targetfinder_list.onClick
      onClick(nil, "RightButton")
      assert.same({}, w.api.opened)
      onClick(nil, "LeftButton")
      assert.same({ "targetfinder_main" }, w.api.opened)
    end)
  end)
end)

describe("without OneForAll", function()
  it("loads without registering anything", function()
    local w = load({ api = false })
    assert.is_false(w.ns.IsHosted())
    assert.same({}, w.printed)
  end)

  it("ignores an OneForAll too old to have the API", function()
    local w = load({ api = { version = 0 } })
    assert.is_false(w.ns.IsHosted())
  end)
end)

describe("when OneForAll refuses the page", function()
  it("says so and keeps a window of its own", function()
    local api = FakeOneForAll()
    api.RegisterPanel = function() return false, "key taken" end
    local w = load({ api = api })
    assert.is_false(w.ns.IsHosted())
    assert.matches("wouldn't take the Target Finder page %(key taken%)", w.printed[1])
  end)
end)
