--- tests/support/core/ui_restore_recorder_mut.lua

--- ==============================================================================
--- MODULE: UI Restore Recorder
--- DESCRIPTION:
--- Loads the real UI restore module over recording doubles of its four owners
--- (log, storage, timings, timer scheduler), keeps every call with its exact
--- arguments, and restores all replaced state on exit.
--- ==============================================================================

local helpers = require("tests.helpers")
local M = {}

local MODULE_NAMES = {
	"core.fs.adapters.storage", "core.events.timer_scheduler", "core.logger.engine.logger", "core.timing.engine.timings",
	"menu.engine.ui_restore", "hotstrings.ui.hotstring_editor", "metrics.ui.metrics_typing",
	"metrics.ui.metrics_apps", "metrics.ui.metrics_apps.init",
}

-- Loaders of the windows a restore requires on demand.
local LAZY_WINDOWS = { "metrics.ui.metrics_typing", "metrics.ui.metrics_apps" }

--- Installs the settings store double.
--- @param world table
local function install_storage(world)
	package.loaded["core.fs.adapters.storage"] = {
		set = function(key, value)
			world.storage[#world.storage + 1] = { "set", key, value }
			return true
		end,
		delete = function(key)
			world.storage[#world.storage + 1] = { "delete", key }
			return true
		end,
		delete_exact = function(key)
			world.storage[#world.storage + 1] = { "delete_exact", key }
			return world.delete_result
		end,
		read_exact = function(key)
			world.storage[#world.storage + 1] = { "read_exact", key }
			return world.read[1], world.read[2]
		end,
	}
end

--- Installs the timer scheduler double.
--- @param world table
local function install_scheduler(world)
	--- Schedules through the scenario's own port when it set one.
	local function schedule(list, port)
		return function(seconds, callback)
			local entry = { seconds = seconds, callback = callback }
			list[#list + 1] = entry
			local committed = true
			if world[port] then
				entry.handle, committed = world[port](callback, entry)
			else
				entry.handle = { timer = {} }
			end
			return entry.handle, committed
		end
	end
	package.loaded["core.events.timer_scheduler"] = {
		after = schedule(world.after, "on_after"),
		every = schedule(world.every, "on_every"),
		cancel = function(handle)
			world.cancelled[#world.cancelled + 1] = handle == nil and "no handle" or handle
			if world.on_cancel then
				local result = world.on_cancel(handle)
				if result ~= nil then return result end
			end
			handle.timer = nil
			return true
		end,
	}
end

--- Builds the recording world, before the module under test is loaded.
--- @return table world Controls and recorded calls.
local function new_world()
	local world = {
		log = {}, storage = {}, timings = {}, after = {}, every = {}, cancelled = {},
		read = { true, nil }, delete_result = true,
		editor_open = false, editor_calls = {},
	}

	local function record_log(level)
		return function(module_name, format, ...)
			world.log[#world.log + 1] = level .. " " .. module_name .. ": " .. string.format(format, ...)
		end
	end
	package.loaded["core.logger.engine.logger"] = {
		debug = record_log("debug"), info = record_log("info"), error = record_log("error"),
	}
	package.loaded["core.timing.engine.timings"] = {
		sec = function(section, key)
			world.timings[#world.timings + 1] = { section, key }
			return 1.25
		end,
	}

	install_storage(world)
	install_scheduler(world)

	package.loaded["hotstrings.ui.hotstring_editor"] = {
		is_open = function() return world.editor_open end,
		open = function(origin)
			world.editor_calls[#world.editor_calls + 1] = origin
			world.editor_open = true
		end,
	}

	--- Delivers one native timer tick.
	--- @param entry table Recorded schedule call.
	--- @param retained boolean|nil True when the native timer could not be released.
	function world.fire(entry, retained)
		if not retained then entry.handle.timer = nil end
		entry.callback()
	end

	--- Counts the calls of one storage method.
	--- @param method string
	--- @return integer
	function world.storage_count(method)
		local count = 0
		for _, call in ipairs(world.storage) do
			if call[1] == method then count = count + 1 end
		end
		return count
	end
	return world
end

--- Checks a log line that ends with a Lua traceback.
--- @param line string|nil Recorded line.
--- @param head string Exact start, up to the raised message.
function M.assert_traceback_line(line, head)
	helpers.assert_type(line, "string")
	helpers.assert_eq(line:sub(1, #head), head)
	helpers.assert_contains(line:sub(#head + 1), "stack traceback:")
	helpers.assert_eq(line:sub(-1), ".")
end

--- Runs one scenario over a freshly loaded module.
--- @param scenario function Receives the module and its recording world.
function M.run(scenario)
	local saved_loaders = {}
	for _, name in ipairs(LAZY_WINDOWS) do saved_loaders[name] = package.preload[name] end
	local globals = {}
	for name in pairs(_G) do globals[name] = true end

	local ok, err = pcall(helpers.with_fresh_modules, MODULE_NAMES, function()
		local world = new_world()
		scenario(require("menu.engine.ui_restore"), world)
	end)

	for _, name in ipairs(LAZY_WINDOWS) do package.preload[name] = saved_loaders[name] end
	local leaked = {}
	for name in pairs(_G) do
		if not globals[name] then leaked[#leaked + 1] = name end
	end
	for _, name in ipairs(leaked) do _G[name] = nil end
	if not ok then error(err, 0) end
	table.sort(leaked)
	helpers.assert_eq(leaked, {}, "the module must keep its lifecycle state out of the globals")
end

return M
