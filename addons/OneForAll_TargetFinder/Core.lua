local ADDON, ns = ...

-- OneForAll - Target Finder is one feature, so there is no module registry: Finder.lua
-- fills in ns.feature (its defaults, events and callbacks) and this file runs it.

ns.TITLE = "Target Finder"

local db
local frame = CreateFrame("Frame")

local function Print(fmt, ...)
  print("|cff33ccffTarget Finder|r: " .. fmt:format(...))
end
ns.Print = Print

function ns.Debug(fmt, ...)
  if db and db.debug then Print("|cff888888" .. fmt .. "|r", ...) end
end

-- In instances and in combat the game hands addons "secret" values in place of some unit
-- names, numbers and flags. Comparing one, or doing arithmetic on it, is an error.
-- Returns `value`, or nil if it's secret.
function ns.Plain(value)
  if issecretvalue and issecretvalue(value) then return nil end
  return value
end

-- Errors caught by ns.Safe this session: ns.errors[i] = { text = ..., count = ... }.
ns.errors = {}
local errorsByText = {}
local MAX_ERRORS = 20

local function Caught(what, ok, ...)
  if ok then return ... end
  local text = what .. ": " .. tostring((...))
  local entry = errorsByText[text]
  if entry then
    entry.count = entry.count + 1
  elseif #ns.errors < MAX_ERRORS then
    entry = { text = text, count = 1 }
    errorsByText[text] = entry
    table.insert(ns.errors, entry)
    if #ns.errors == 1 then Print("something went wrong and was skipped - /tf errors shows what") end
  end
end

-- Calls fn(...) and returns what it returns. If it fails, the error is noted for
-- /tf errors and nothing is returned, so one bad value can't flood the game with errors.
-- `what` says what was being done, for the report.
function ns.Safe(what, fn, ...)
  return Caught(what, pcall(fn, ...))
end

-- Copies missing settings from `defaults` into `target`, descending into tables.
local function FillDefaults(target, defaults)
  for k, v in pairs(defaults) do
    if type(v) == "table" then
      if type(target[k]) ~= "table" then target[k] = {} end
      FillDefaults(target[k], v)
    elseif target[k] == nil then
      target[k] = v
    end
  end
end

-- The feature Finder.lua describes. Fields it sets:
--   defaults    settings, filled into the saved variables
--   events      { EVENT_NAME = function(feature, ...) }, called only while enabled
--   OnInit      called once when saved variables are ready (feature.db is set)
--   OnEnable    called when it turns on, including at login
--   OnDisable   called when it turns off
local feature = { active = false, events = {} }
ns.feature = feature

-- Turns the feature on or off to match the settings.
function ns.Refresh()
  local want = db.enabled and true or false
  if want == feature.active then return end
  feature.active = want
  ns.Debug(want and "enabled" or "disabled")
  local callback = want and feature.OnEnable or feature.OnDisable
  if callback then callback(feature) end
  if ns.SettingsChanged then ns.SettingsChanged() end
end

function ns.SetEnabled(enabled)
  db.enabled = enabled
  ns.Refresh()
  Print(enabled and "on" or "off")
end

-- CrazyJackUtils had Target Finder first. A player moving over keeps their list,
-- history and settings: copied once, into a fresh install, if CrazyJackUtils is loaded.
local MIGRATED = { "targets", "seen", "allowDead", "unmarkTagged", "marker", "showButton", "keepButton",
  "tooltip", "targetButton", "targetMenu", "expanded", "minimapPins", "history", "acceptShares", "buttonPoint" }

function ns.Migrate(saved)
  if saved.migrated ~= nil then return end
  saved.migrated = false
  local old = type(CrazyJackUtilsDB) == "table" and type(CrazyJackUtilsDB.modules) == "table"
    and CrazyJackUtilsDB.modules.finder
  if type(old) ~= "table" then return end
  for _, key in ipairs(MIGRATED) do
    if old[key] ~= nil then saved[key] = old[key] end
  end
  saved.migrated = true
  Print("brought over your find list and settings from CrazyJackUtils")
end

-- Both addons answer /tf. With CrazyJackUtils' Target Finder still on, say which to turn off.
function ns.WarnTwin()
  local old = type(CrazyJackUtilsDB) == "table" and type(CrazyJackUtilsDB.modules) == "table"
    and CrazyJackUtilsDB.modules.finder
  if type(old) == "table" and old.enabled ~= false and CrazyJackUtilsDB.enabled ~= false then
    Print("CrazyJackUtils' Target Finder is on too, and both answer /tf - turn it off with /fu finder off")
  end
end

---------------------------------------------------------------------------
-- Setup
---------------------------------------------------------------------------

frame:RegisterEvent("ADDON_LOADED")

frame:SetScript("OnEvent", function(_, event, ...)
  if not db then
    if event ~= "ADDON_LOADED" or ... ~= ADDON then return end
    OneForAllTargetFinderDB = OneForAllTargetFinderDB or {}
    db = OneForAllTargetFinderDB
    ns.Migrate(db)
    ns.WarnTwin()
    FillDefaults(db, feature.defaults or {})
    if db.enabled == nil then db.enabled = true end
    ns.db, feature.db = db, db
    for name in pairs(feature.events) do frame:RegisterEvent(name) end
    if feature.OnInit then feature:OnInit() end
    if ns.InitHost then ns.InitHost() end
    ns.Refresh()
    return
  end
  local handler = feature.active and feature.events[event]
  if handler then ns.Safe(event, handler, feature, ...) end
end)
