local wow = require("spec.helpers.wow")

local function load(opts)
  opts = opts or {}
  local env = opts.env or {}
  env.InCombatLockdown = env.InCombatLockdown or function() return false end
  env.IsLoggedIn = function() return false end
  env.GetMacroIndexByName = function() return 0 end
  env.C_ChatInfo = { RegisterAddonMessagePrefix = function() end }
  local w = wow.load({
    addon = "OneForAll_TargetFinder",
    savedVariables = "OneForAllTargetFinderDB",
    files = { "Finder.lua" },
    env = env,
    db = opts.db,
  })
  function w:Tf(input) self.env.SlashCmdList.ONEFORALLTARGETFINDER(input) end
  return w
end

describe("saved variables", function()
  it("fill in defaults", function()
    local w = load()
    assert.is_true(w.db.enabled)
    assert.same({}, w.db.targets)
    assert.equal(1, w.db.marker)
    assert.is_true(w.ns.feature.active)
  end)

  it("keep existing settings", function()
    local w = load({ db = { marker = 8, targets = { "Kobold" } } })
    assert.equal(8, w.db.marker)
    assert.same({ "Kobold" }, w.db.targets)
  end)

  it("ignore other addons loading", function()
    local w = load()
    w.db.marker = 3
    w:Fire("ADDON_LOADED", "SomethingElse")
    assert.equal(3, w.db.marker)
  end)
end)

describe("moving over from CrazyJackUtils", function()
  local old = { modules = { finder = { targets = { "Black Ooze" }, marker = 8, history = { "Black Ooze" },
    allowDead = true, enabled = false } } }

  it("copies the find list and settings into a fresh install", function()
    local w = load({ env = { CrazyJackUtilsDB = old } })
    assert.same({ "Black Ooze" }, w.db.targets)
    assert.equal(8, w.db.marker)
    assert.is_true(w.db.allowDead)
    assert.is_true(w.db.migrated)
    -- Being off in CrazyJackUtils says nothing about this addon.
    assert.is_true(w.db.enabled)
    assert.matches("brought over", w.printed[1], 1, true)
  end)

  it("happens only once", function()
    local w = load({ db = { migrated = false, targets = { "Kobold" } }, env = { CrazyJackUtilsDB = old } })
    assert.same({ "Kobold" }, w.db.targets)
  end)

  it("warns while CrazyJackUtils' Target Finder is on too", function()
    local w = load({ db = { migrated = true }, env = { CrazyJackUtilsDB = { modules = { finder = {} } } } })
    assert.matches("/fu finder off", w.printed[1], 1, true)
  end)

  it("doesn't warn once CrazyJackUtils' Target Finder is off", function()
    local w = load({ db = { migrated = true },
      env = { CrazyJackUtilsDB = { modules = { finder = { enabled = false } } } } })
    assert.same({}, w.printed)
  end)

  it("does nothing without CrazyJackUtils", function()
    local w = load()
    assert.is_false(w.db.migrated)
    assert.same({}, w.printed)
  end)
end)

describe("/tf", function()
  it("off and on toggle Target Finder", function()
    local w = load()
    w:Tf("off")
    assert.is_false(w.db.enabled)
    assert.is_false(w.ns.feature.active)
    w:Tf("Kobold")
    assert.same({}, w.db.targets)
    w:Tf("on")
    assert.is_true(w.ns.feature.active)
  end)

  it("debug toggles debug output", function()
    local w = load()
    w:Tf("debug")
    assert.is_true(w.db.debug)
    assert.matches("debug on", w.printed[#w.printed], 1, true)
  end)
end)

describe("errors", function()
  it("are caught, counted and reported once", function()
    local w = load()
    local function boom() error("bad value") end
    assert.is_nil(w.ns.Safe("thing", boom))
    w.ns.Safe("thing", boom)
    assert.equal(1, #w.ns.errors)
    assert.equal(2, w.ns.errors[1].count)
    assert.equal(1, #w.printed)
  end)

  it("are listed by /tf errors", function()
    local w = load()
    w:Tf("errors")
    assert.matches("no errors", w.printed[1], 1, true)
    w.ns.Safe("thing", error, "bad")
    w:Tf("errors")
    assert.matches("1x thing: bad", w.printed[#w.printed], 1, true)
  end)

  it("let results through when nothing goes wrong", function()
    local w = load()
    assert.same({ 1, 2 }, { w.ns.Safe("sum", function(a, b) return a, b end, 1, 2) })
  end)
end)
