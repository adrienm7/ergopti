--- tests/support/core/network/probe_script.lua

--- ==============================================================================
--- MODULE: In-Process Network Probe Script
--- DESCRIPTION:
--- The network probes are scripts the driver or the installer starts as LuaJIT
--- children. This runs one in process, from its installed path, with doubles for
--- the ports a child owns: arguments, environment, stdin, stdout, exit status
--- and the modules it loads.
--- ==============================================================================

local helpers = require("tests.helpers")

local M = {}

local LOADER = "core.lifecycle.engine.literal_module_loader"
local ROOT = helpers.driver_root()

--- The installed path of one probe script.
local function script_path(name) return ROOT .. "/core/network/adapters/" .. name .. ".lua" end

--- Runs one probe script over doubles of its process ports. Its global writes stay
--- in the case; package.path and every replaced module are put back.
--- @param name string Script name.
--- @param config table { arguments, env, modules (false refuses the require), globals, chunkname, stdin }
--- @return table outcome { output, exit, flushed, error, installs, prepends, path, read }
function M.run(name, config)
	local outcome = { output = "", installs = {}, prepends = {} }
	local EXIT = {}
	local resolver = {
		install = function(...) outcome.installs[#outcome.installs + 1] = { n = select("#", ...), ... } end,
		prepend = function(roots) outcome.prepends[#outcome.prepends + 1] = roots end,
	}
	local globals = {
		arg = config.arguments or {},
		io = setmetatable({ stdin = {
			read = function(_, count) outcome.read = count; return config.stdin and config.stdin:sub(1, count) end,
		}, stdout = {
			write = function(_, ...) outcome.output = outcome.output .. table.concat({ ... }) end,
			flush = function() outcome.flushed = outcome.output end,
		} }, { __index = io }),
		os = setmetatable({
			getenv = function(key) return (config.env or {})[key] end,
			exit = function(status) outcome.exit = status; error(EXIT, 0) end,
		}, { __index = os }),
		loadfile = function(path) outcome.loader = path; return function() return resolver end end,
		print = function(text) outcome.output = outcome.output .. text .. "\n" end,
	}
	for key, value in pairs(config.globals or {}) do globals[key] = value end
	local modules = { [LOADER] = resolver }
	for key, value in pairs(config.modules or {}) do modules[key] = value end
	local file = assert(io.open(script_path(name), "rb"))
	local source = file:read("*a")
	file:close()
	local chunk = assert(loadstring(source, config.chunkname or "@" .. script_path(name)))
	setfenv(chunk, setmetatable(globals, { __index = _G }))
	local saved, preloads, path = {}, {}, package.path
	for key, value in pairs(modules) do
		saved[key], preloads[key] = package.loaded[key] or false, package.preload[key] or false
		package.loaded[key] = value or nil
		if value == false then package.preload[key] = function() error("absent in this fixture") end end
	end
	local ok, err = pcall(chunk)
	outcome.path = package.path
	package.path = path
	for key in pairs(modules) do package.loaded[key], package.preload[key] = saved[key] or nil, preloads[key] or nil end
	if not ok and err ~= EXIT then outcome.error = tostring(err) end
	return outcome
end

return M
