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

--- The installed path of one probe script, or of the script of another core folder.
local function script_path(name)
	if name:sub(1, 1) == "/" then return ROOT .. name .. ".lua" end
	return ROOT .. "/core/" .. (name:find("/", 1, true) and name or "network/adapters/" .. name) .. ".lua"
end

--- Doubles the modules a script loads, and returns the restorer.
--- @param modules table name -> double, or false for a refused require
--- @return function restore
local function install(modules)
	local names, preloads = {}, {}
	for name in pairs(modules) do names[#names + 1], preloads[name] = name, package.preload[name] or false end
	local restore, path = helpers.keep_loaded(names), package.path
	for name, value in pairs(modules) do
		package.loaded[name] = value or nil
		if value == false then package.preload[name] = function() error("absent in this fixture") end end
	end
	return function()
		restore()
		for name, preload in pairs(preloads) do package.preload[name] = preload or nil end
		package.path = path
	end
end

--- Reads one probe script as the interpreter would.
--- @param name string Script name.
--- @param chunkname string|nil Another path the script believes it runs from.
--- @return function chunk
local function read(name, chunkname)
	local file = assert(io.open(script_path(name), "rb"))
	local source = file:read("*a")
	file:close()
	return assert(loadstring(source, chunkname or "@" .. script_path(name)))
end

--- Runs one probe script over doubles of its process ports. Its global writes stay
--- in the case; package.path and every replaced module are put back.
--- @param name string Script name, below core/ when it holds a slash, below the driver when it starts with one.
--- @param config table { arguments, env, modules (false refuses the require), globals, chunkname, stdin }
--- @return table outcome { output, errors, exit, flushed, error, result (what the script returns), installs, prepends, path, read }
function M.run(name, config)
	local outcome = { output = "", errors = "", installs = {}, prepends = {} }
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
		}, stderr = {
			write = function(_, ...) outcome.errors = outcome.errors .. table.concat({ ... }) end,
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
	local chunk = setfenv(read(name, config.chunkname), setmetatable(globals, { __index = _G }))
	local restore = install(modules)
	local ok, err = pcall(chunk)
	outcome.path = package.path
	restore()
	if ok then outcome.result = err end
	if not ok and err ~= EXIT then outcome.error = tostring(err) end
	return outcome
end

return M
