-- A fake WoW client, just big enough to run an addon's Core.lua and logic files. Each
-- call to wow.load() gives the addon a fresh global environment, so no state leaks
-- between tests. Frames, textures and OneForAll's window are never loaded here.

local M = {}

local function NewFrame()
  local frame = { events = {}, scripts = {} }
  function frame:RegisterEvent(event) self.events[event] = true end
  function frame:SetScript(name, fn) self.scripts[name] = fn end
  return frame
end

-- opts.addon:   the addon's folder name under addons/.
-- opts.savedVariables: the name of its saved variables global.
-- opts.db:      saved variables to start with.
-- opts.files:   files to load after Core.lua, relative to the addon folder.
-- opts.env:     extra globals (WoW API stand-ins) for the code under test.
function M.load(opts)
  opts = opts or {}
  local addon = assert(opts.addon, "opts.addon")
  local w = { frames = {}, printed = {} }

  local env = setmetatable({}, { __index = _G })
  env._G = env
  env.print = function(msg) table.insert(w.printed, msg) end
  env.CreateFrame = function()
    local frame = NewFrame()
    table.insert(w.frames, frame)
    return frame
  end
  env.SlashCmdList = {}
  if opts.savedVariables then env[opts.savedVariables] = opts.db end
  for name, value in pairs(opts.env or {}) do env[name] = value end

  local ns = {}
  w.env, w.ns = env, ns

  local files = { "Core.lua" }
  for _, file in ipairs(opts.files or {}) do table.insert(files, file) end
  for _, file in ipairs(files) do
    local chunk = assert(loadfile("addons/" .. addon .. "/" .. file))
    setfenv(chunk, env)
    chunk(addon, ns)
  end

  function w:Fire(event, ...)
    for _, frame in ipairs(self.frames) do
      if frame.events[event] and frame.scripts.OnEvent then frame.scripts.OnEvent(frame, event, ...) end
    end
  end

  w:Fire("ADDON_LOADED", addon)
  if opts.savedVariables then w.db = env[opts.savedVariables] end
  return w
end

return M
