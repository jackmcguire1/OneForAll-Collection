local wow = require("spec.helpers.wow")

-- Loads Target Finder with a fake macro list, action bars and key bindings.
local function load(opts)
  opts = opts or {}
  local game = {
    macros = opts.macros or {}, -- [index] = name
    actions = opts.actions or {}, -- [slot] = { kind, id }
    bindings = opts.bindings or {}, -- [binding] = key
  }
  local w = wow.load({
    addon = "OneForAll_TargetFinder",
    savedVariables = "OneForAllTargetFinderDB",
    files = { "Finder.lua" },
    db = opts.db,
    env = {
      InCombatLockdown = function() return false end,
      IsLoggedIn = function() return false end,
      C_ChatInfo = { RegisterAddonMessagePrefix = function() end },
      GetMacroIndexByName = function(name)
        for index, macro in pairs(game.macros) do
          if macro == name then return index end
        end
        return 0
      end,
      GetActionInfo = function(slot)
        local action = game.actions[slot]
        if action then return action[1], action[2] end
      end,
      GetBindingKey = function(binding) return game.bindings[binding] end,
      NpcDB = opts.questie and { GetAllIds = function() return {} end, name = function() end } or nil,
    },
  })
  w.game = game
  w.finder = w.ns.finder
  return w
end

local TARGET = "CLICK OneForAllTargetFinderButton:LeftButton"
local HOVER = "ONEFORALLTARGETFINDER_FIND_HOVER"

describe("the setup status", function()
  it("says the macro isn't made yet", function()
    assert.equal("none", load().finder:SetupStatus().macro)
  end)

  it("says the macro is made but not on a bar", function()
    local w = load({ macros = { [3] = "OFAFind" }, actions = { [1] = { "spell", 3 } } })
    assert.equal("made", w.finder:SetupStatus().macro)
  end)

  it("says the macro is on a bar", function()
    local w = load({ macros = { [3] = "OFAFind" }, actions = { [72] = { "macro", 3 } } })
    assert.equal("bar", w.finder:SetupStatus().macro)
  end)

  it("doesn't take another macro on a bar for ours", function()
    local w = load({ macros = { [2] = "Other", [3] = "OFAFind" }, actions = { [1] = { "macro", 2 } } })
    assert.equal("made", w.finder:SetupStatus().macro)
  end)

  it("can't say where the game has no action bars to read", function()
    local w = load()
    w.env.GetActionInfo = nil
    assert.is_nil(w.finder:SetupStatus().macro)
  end)

  it("reports the keys bound to targeting and to finding under the cursor", function()
    local w = load({ bindings = { [TARGET] = "F", [HOVER] = "SHIFT-F" } })
    local status = w.finder:SetupStatus()
    assert.equal("F", status.targetKey)
    assert.equal("SHIFT-F", status.hoverKey)
  end)

  it("reports no keys when none are bound", function()
    local status = load().finder:SetupStatus()
    assert.is_nil(status.targetKey)
    assert.is_nil(status.hoverKey)
  end)

  it("says whether the target button is on", function()
    assert.is_true(load().finder:SetupStatus().button)
    assert.is_false(load({ db = { showButton = false } }).finder:SetupStatus().button)
  end)

  it("says whether QuestieDB is installed", function()
    assert.is_true(load({ questie = true }).finder:SetupStatus().database)
    assert.is_false(load().finder:SetupStatus().database)
  end)
end)
