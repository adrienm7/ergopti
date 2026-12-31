--- tests/support/platform/boot_entry_world.lua

--- ==============================================================================
--- MODULE: Boot Entry World
--- DESCRIPTION:
--- Runs the real init.lua, the file itself, inside a private environment whose
--- ports are recording fakes: every module it requires, `hs`, `os` and `io`.
--- A test changes one answer (a refusal, a raise, a module that will not load)
--- and reads what the boot then did: the calls, their order, the exit codes and
--- what the user was told.
---
--- FEATURES & RATIONALE:
--- 1. Nothing leaks: the file runs under its own `_ENV`, so no global, search
---    path or searcher of the test process changes.
--- 2. A module absent from the lists below fails the boot by name, so a new
---    dependency of the entry point is never answered for by accident.
--- 3. The transaction, teardown and exit owners are the real ones, loaded in the
---    same environment: order and refusals are theirs, not a fake's.
--- ==============================================================================

local helpers = require("tests.helpers")
local Fakes = require("tests.support.platform.boot_entry_fakes")

local M = {}

--- Marks a field a fake module must not have at all.
M.ABSENT = Fakes.ABSENT

local MARKER = "guarded"

--- Turns a module name into the file package.path resolves it to.
local function module_file(name)
	return assert(package.searchpath(name, package.path), "no file for " .. name)
end

--- Builds the fake of one module: any function answers true and is journaled.
--- @param world table Owner of the journal.
--- @param name string Module name.
--- @param spec table Field values; functions replace the default answer.
--- @return table module
local function fake(world, name, spec)
	local wrapped = {}
	local module = setmetatable({}, {
		__index = function(_, key)
			local value = spec[key]
			if value == Fakes.ABSENT then return nil end
			if value ~= nil and type(value) ~= "function" then return value end
			if wrapped[key] == nil then
				wrapped[key] = function(...)
					world:record(name .. "." .. key, ...)
					if value then return value(...) end
					return true
				end
			end
			return wrapped[key]
		end,
	})
	-- An owner the entry point reads with rawget keeps its functions as fields.
	for _, key in ipairs(spec.RAW or {}) do rawset(module, key, module[key]) end
	return module
end

local World = {}
World.__index = World

--- Appends one call to the journal.
function World:record(what, ...)
	self.journal[#self.journal + 1] = { what = what, args = table.pack(...) }
end

--- Every recorded call of one name, in order.
--- @param what string "module.function".
--- @return table[] calls
function World:calls(what)
	local found = {}
	for _, entry in ipairs(self.journal) do
		if entry.what == what then found[#found + 1] = entry.args end
	end
	return found
end

--- Whether a call happened.
function World:called(what)
	return #self:calls(what) > 0
end

--- Position of the first call of one name in the journal, nil when it never ran.
function World:position(what)
	for index, entry in ipairs(self.journal) do
		if entry.what == what then return index end
	end
	return nil
end

--- The names among `names` that were called, in the order of their first call.
function World:order(names)
	local wanted, seen, found = {}, {}, {}
	for _, name in ipairs(names) do wanted[name] = true end
	for _, entry in ipairs(self.journal) do
		if wanted[entry.what] and not seen[entry.what] then
			seen[entry.what] = true
			found[#found + 1] = entry.what
		end
	end
	return found
end

--- Log lines of one level containing a fragment.
--- @param level string "error", "warn", "info", ...
--- @param fragment string Plain substring.
--- @return string|nil line The first match.
function World:logged(level, fragment)
	for _, line in ipairs(self.logs) do
		if line.level == level and line.text:find(fragment, 1, true) then return line.text end
	end
	return nil
end

--- Runs every armed one-shot timer whose delay matches (all when nil).
function World:run_timers()
	local pending = self.timers
	self.timers = {}
	for _, timer in ipairs(pending) do
		if not timer.cancelled then timer.fn() end
	end
end

--- Builds the private environment the entry point runs in.
local function environment(world, options)
	local loaded = world.loaded
	local specs = Fakes.specs(world, options)
	local env = {}
	for _, name in ipairs({ "assert", "error", "ipairs", "next", "pairs", "pcall", "rawequal",
		"rawget", "rawset", "select", "setmetatable", "getmetatable", "tonumber", "tostring", "type",
		"xpcall", "string", "table", "math", "coroutine", "debug" }) do
		env[name] = _G[name]
	end
	env._G = env
	env.print = function(...) world:record("print", ...) end
	env.os = Fakes.os_port(world, options)
	env.io = Fakes.io_port(world)
	env.hs = Fakes.hs_port(world, options)

	local function load_real(name)
		local chunk = assert(loadfile(module_file(name), "t", env))
		return chunk(name)
	end

	env.require = function(name)
		if loaded[name] ~= nil then return loaded[name] end
		world:record("require", name)
		if options.refuse and options.refuse[name] then
			error("module '" .. name .. "' refused to load", 2)
		end
		local value
		if options.answers and options.answers[name] ~= nil then
			value = options.answers[name]
		elseif Fakes.REAL[name] and not (options.modules and options.modules[name]) then
			value = load_real(name)
		else
			local spec = specs[name]
			if spec == nil then error("boot world: unlisted dependency '" .. name .. "'", 2) end
			value = fake(world, name, spec)
		end
		loaded[name] = value
		return value
	end

	env.package = {
		path = options.package_path or "",
		loaded = loaded,
		searchers = not options.no_searchers and { function() return nil end } or nil,
		loadlib = function(path, symbol)
			world:record("package.loadlib", path, symbol)
			return nil
		end,
	}
	env.loadfile = function(path)
		world:record("loadfile", path)
		if path:match("boot_guard%.lua$") then
			return function() return fake(world, "boot_guard", specs.boot_guard) end
		end
		return function() return path end
	end
	return env
end

--- Boots the real init.lua with the given answers.
--- @param options table|nil
---   modules table Per-module field overrides, merged over the defaults.
---   refuse  table Module names whose require raises.
---   answers table Module name to what its require returns, whatever its type.
---   env     table Extra or removed (false) environment variables.
---   files   table Path to file text, and `dirs` path to entry names.
---   hs      table Fields replacing the `hs` stub's.
---   preload table Modules already in package.loaded, by name.
---   preload_raw table Values put in package.loaded as they are.
---   launcher_listens boolean False when no launcher receives a fatal report.
---   unguarded boolean Start as Hammerspoon does, without the guard marker.
---   chunk_name string Name the entry point is loaded under, instead of its path.
---   package_path string Initial package.path.
---   no_searchers boolean A host without package.searchers.
--- @return table world
function M.boot(options)
	options = options or {}
	local world = setmetatable({
		journal = {}, logs = {}, timers = {}, exits = {}, loaded = {},
		notifications = {}, dialogs = {},
	}, World)
	local env = environment(world, options)
	world.env = env
	-- Modules some earlier owner had already loaded when the entry point looks.
	world.preload_calls = {}
	for name, fields in pairs(options.preload or {}) do
		local module = {}
		for key, value in pairs(fields) do
			module[key] = type(value) ~= "function" and value or function(...)
				local what = name .. "." .. key
				world.preload_calls[what] = (world.preload_calls[what] or 0) + 1
				world:record(what, ...)
				return value(...)
			end
		end
		world.loaded[name] = module
	end
	for name, value in pairs(options.preload_raw or {}) do world.loaded[name] = value end
	local path = helpers.driver_root() .. "init.lua"
	world.entry = path
	local chunk
	if options.chunk_name then
		local file = assert(io.open(path, "r"))
		local text = file:read("a")
		file:close()
		chunk = assert(load(text, options.chunk_name, "t", env))
	else
		chunk = assert(loadfile(path, "t", env))
	end
	world.ok, world.err = xpcall(chunk, debug.traceback, (not options.unguarded) and MARKER or nil)
	return world
end

--- A boot that must not raise.
function M.booted(options)
	local world = M.boot(options)
	helpers.assert_true(world.ok, tostring(world.err))
	return world
end

return M
