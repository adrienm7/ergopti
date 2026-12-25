--- tests/support/core/fs/memory_world.lua

--- ==============================================================================
--- MODULE: In-Memory File System World
--- DESCRIPTION:
--- A small POSIX file system behind the native calls the file adapters use:
--- hs.fs, hs.execute, io.open, os.rename, os.remove, os.tmpname. The adapter
--- under test stays the real one; only the operating system is modelled, so a
--- test can state the exact native calls, refuse any one of them, and change the
--- tree between two of them.
---
--- FEATURES & RATIONALE:
--- 1. The world owns /w and relative paths; every other path reaches the host,
---    so the test runner keeps reading its own files.
--- 2. `before[operation]` answers in a call's place, `after[operation]` acts on
---    its result: a refusal or a race is placed at one exact native call.
--- 3. Mutating calls are traced in order. Stage and lock names, which hold a
---    per-instance tag or a digest, are traced as STAGE<n> and LOCK.
--- 4. A leaked handle or native lock fails the scenario that left it.
--- ==============================================================================

local helpers = require("tests.helpers")
local Tree = require("tests.support.core.fs.memory_tree")
local Streams = require("tests.support.core.fs.memory_streams")
local Commands = require("tests.support.core.fs.memory_commands")
local Native = require("tests.support.core.fs.memory_native")

local M = {
	HOME = Tree.HOME, LOCK_DIRECTORY = Tree.LOCK_DIRECTORY, SUPPORT_DIRECTORY = Tree.SUPPORT_DIRECTORY,
	readable = Tree.readable,
}

local OWNED = {
	"core.fs.adapters.file_system", "core.fs.engine.dir", "core.logger.engine.logger",
	"diagnostics.adapters.metadata_command_stats",
}
local LEVELS = { "debug", "trace", "done", "info", "start", "success", "warn", "error" }

local function owned(path)
	return type(path) == "string" and (path:sub(1, 1) ~= "/" or path == "/w" or path:sub(1, 3) == "/w/")
end

--- Runs one native call between its hooks. A hook answers with world.reply(...).
local function add_hooks(world)
	world.before, world.after = {}, {}
	function world.reply(...) return table.pack(...) end
	function world.native(operation, path, call, ...)
		local before = world.before[operation]
		local reply = before and before(path, ...)
		if reply then return table.unpack(reply, 1, reply.n) end
		local result = table.pack(call(path, ...))
		local after = world.after[operation]
		result = after and after(path, result, ...) or result
		return table.unpack(result, 1, result.n)
	end

	--- Runs `change` before the nth lstat of one path, so a scenario can alter the
	--- tree, or answer in the native call's place, between any two proofs. The path
	--- is the traced spelling, so a stage is named without its instance tag.
	function world.at_probe(path, nth, change)
		local seen, previous = 0, world.before.symlinkAttributes
		world.before.symlinkAttributes = function(reached)
			if Tree.readable(reached) == path then
				seen = seen + 1
				local reply = seen == nth and change(world, reached)
				if reply then return reply end
			end
			if previous then return previous(reached) end
		end
	end

	--- Counts the calls to one native operation, before the hook already there.
	function world.count_calls(operation)
		local counter, previous = { calls = 0 }, world.before[operation]
		world.before[operation] = function(...)
			counter.calls = counter.calls + 1
			if previous then return previous(...) end
		end
		return counter
	end
end

--- Adds the trace of the mutating calls and the log of the adapter.
local function add_observations(world)
	local trace = {}
	world.log = {}
	function world.record(...)
		local words = table.pack(...)
		for index = 1, words.n do words[index] = Tree.readable(tostring(words[index])) end
		trace[#trace + 1] = table.concat(words, " ")
	end

	--- The trace so far, one call per line, then forgotten.
	function world.take_trace()
		local text = table.concat(trace, "\n")
		trace = {}
		return text
	end

	--- Severities logged so far, in order.
	function world.levels()
		local levels = {}
		for index, entry in ipairs(world.log) do levels[index] = entry.level end
		return table.concat(levels, ",")
	end

	function world.logger()
		local logger = helpers.make_logger_stub()
		for _, level in ipairs(LEVELS) do
			logger[level] = function(scope, template, ...)
				world.log[#world.log + 1] = { level = level, scope = scope, text = string.format(template, ...) }
			end
		end
		return logger
	end
end

--- Builds the world, its native doubles and the observations a test reads.
local function build()
	local world = Tree.new()
	world.readable, world.MISSING = Tree.readable, Tree.MISSING
	add_hooks(world)
	add_observations(world)
	local streams = Streams.add(world)
	Commands.add(world)
	Native.add(world, streams)

	--- Fails when a stream or a native lock outlives its scenario.
	function world.assert_nothing_held()
		for _, path in pairs(streams.open) do error("a handle stayed open on " .. Tree.readable(path), 0) end
		assert(next(streams.locked) == nil, "a native lock stayed held")
	end
	return world
end

--- Routes the process-wide functions to the world for the paths it owns.
local function install(world, saved)
	io.open = function(path, ...) return (owned(path) and world.io_open or saved.open)(path, ...) end
	os.remove = function(path) return (owned(path) and world.os_remove or saved.remove)(path) end
	os.rename = function(source, destination)
		return (owned(source) and world.os_rename or saved.rename)(source, destination)
	end
	os.tmpname = function() error("a scenario that needs a temporary name provides os.tmpname") end
	os.getenv = function(name)
		if name ~= "HOME" then return saved.getenv(name) end
		if world.home == nil then return M.HOME end
		return world.home or nil
	end
end

--- Runs one scenario with a fresh adapter over a fresh world, then restores
--- every native function, global and module it replaced, whatever happened.
--- @param scenario function Receives the world and the real FileSystem adapter.
--- @param options table|nil `modules` to reload with it, `hs` fields to add,
---   `held` true when the scenario ends with a deliberately retained lock.
function M.with(scenario, options)
	options = options or {}
	local modules = { table.unpack(OWNED) }
	for _, name in ipairs(options.modules or {}) do modules[#modules + 1] = name end
	local saved = { open = io.open, remove = os.remove, rename = os.rename, tmpname = os.tmpname, getenv = os.getenv }
	local world = build()
	local outcome = table.pack(xpcall(function()
		helpers.with_stub_scope(modules, function()
			package.loaded["core.logger.engine.logger"] = world.logger()
			local overrides = { fs = world.fs, execute = world.execute }
			for name, value in pairs(options.hs or {}) do overrides[name] = value end
			local adapter = helpers.load_with_stubs("core.fs.adapters.file_system", overrides)
			world.hs = _G.hs
			install(world, saved)
			scenario(world, adapter)
			if not options.held then world.assert_nothing_held() end
		end)
	end, debug.traceback))
	io.open, os.remove, os.rename, os.tmpname, os.getenv =
		saved.open, saved.remove, saved.rename, saved.tmpname, saved.getenv
	if not outcome[1] then error(outcome[2], 0) end
end

--- Requires the adapter again, after a scenario replaced one of its ports.
--- @return table adapter
function M.reload()
	package.loaded["core.fs.adapters.file_system"] = nil
	return require("core.fs.adapters.file_system")
end

--- Asserts a call's complete result, its trailing nils and their count included.
--- @param actual table table.pack() of the call.
--- @param ... any Expected values.
function M.assert_returns(actual, ...)
	helpers.assert_eq(actual, table.pack(...))
end

--- A hook that answers these values in the native call's place.
function M.refuse(...)
	local reply = table.pack(...)
	return function() return reply end
end

--- A hook that raises this exact message.
function M.raise(message)
	return function() error(message, 0) end
end

--- Refuses both receipts of a lock release, every other stream untouched.
function M.hold_lock(world)
	world.before.unlock = M.refuse(nil, "unlock refused")
	world.before.close = function(path)
		if Tree.readable(path) == "LOCK" then return world.reply(nil, "close refused") end
	end
end

-- What the first refused release answers, then each retry: the refused close
-- consumed the stream, so only the unlock can still settle the lock.
M.NOT_RELEASED = "unlock failed (unlock refused); close failed (close refused)"
M.STILL_HELD = "unlock failed (unlock refused); close failed (attempt to use a closed file)"

return M
