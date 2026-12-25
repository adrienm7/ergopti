--- tests/support/core/fs/file_watcher_reload_world.lua

--- ==============================================================================
--- MODULE: File Watcher Reload World
--- DESCRIPTION:
--- Runs the real file watchers over recording native doubles, so a test can place
--- each change and each poll at an exact awake time and read what followed.
--- ==============================================================================

local helpers = require("tests.helpers")
local Fixture = require("tests.support.file_watcher_self_write_fixture")

local M = {}

M.FIELD_RUN = "diagnostics.engine.field_run.field_run"
M.COORDINATOR = "core.lifecycle.engine.shutdown.termination_coordinator"
M.BASE = "/fake/base/"
M.BOOT = 100

local HOT = "/fake/hot"
local EDIT = { M.BASE .. "edited.lua" }

--- Records the native watchers, timers and reload requests.
--- @param world table
local function install_native(world)
	hs.pathwatcher.new = function(path, callback)
		world.watch[path] = callback
		return { start = function(self) return self end, stop = function() end }
	end
	hs.timer.doAfter = function(delay, callback)
		local timer = { delay = delay, fire = callback, stops = 0, stop_result = nil }
		function timer:stop()
			self.stops = self.stops + 1
			return self.stop_result
		end
		world.timers[#world.timers + 1] = timer
		return timer
	end
	hs.reload = function()
		world.trace[#world.trace + 1] = "reload"
		if world.reload then return world.reload() end
		return true
	end
end

--- Records the UI queue, the notification and the Git probe.
--- @param world table
local function install_modules(world)
	local ui_restore = require("menu.engine.ui_restore")
	ui_restore.snapshot = function()
		world.trace[#world.trace + 1] = "snapshot"
		if world.snapshot then world.snapshot() end
	end
	ui_restore.defer_reload = function(deliver)
		world.deliver = deliver
		if world.defer then return world.defer(deliver) end
		return deliver()
	end
	require("core.ui.engine.notifications").notify = function(...)
		world.trace[#world.trace + 1] = table.concat({ ... }, "|")
		if world.notify then world.notify() end
		return true
	end
	require("diagnostics.engine.reports.git_status").operation_in_progress = function(root)
		world.probes[#world.probes + 1] = root
		return world.busy[root] == true
	end
end

--- Starts the real watchers at awake second M.BOOT over recording native doubles.
--- @param body function Receives the world: events, timers, logs and hooks.
--- @param context table|nil Fields added to the start context.
function M.with_world(body, context)
	local world = { logs = {}, timers = {}, trace = {}, probes = {}, watch = {}, busy = {} }
	local logger = helpers.make_logger_stub()
	for _, level in ipairs({ "debug", "info", "warn", "error", "start", "success" }) do
		logger[level] = function(tag, format, ...)
			helpers.assert_eq(tag, "file_watchers")
			world.logs[#world.logs + 1] = { level = level, text = string.format(format, ...) }
		end
	end
	local coordinator, field_run = package.loaded[M.COORDINATOR], package.loaded[M.FIELD_RUN]
	local coordinator_loader = package.preload[M.COORDINATOR]
	package.loaded[M.FIELD_RUN] = nil
	package.loaded[M.COORDINATOR] = { terminal_in_progress = function() return false end }

	local ran, failure = xpcall(Fixture.with_watchers, debug.traceback, function(fixture)
		world.clock = fixture.set_clock
		world.clock(M.BOOT)
		install_native(world)
		install_modules(world)
		local start_context = { hotstrings_dir = HOT, base_dir = M.BASE }
		for key, value in pairs(context or {}) do start_context[key] = value end
		_G.script_watchers = nil
		helpers.assert_eq(require("core.fs.engine.file_watchers").start(start_context), true)
		world.owner = _G.script_watchers[1]
		world.logs = {}
		body(world)
	end, { logger = logger })
	package.loaded[M.COORDINATOR], package.loaded[M.FIELD_RUN] = coordinator, field_run
	package.preload[M.COORDINATOR] = coordinator_loader
	if not ran then error(failure, 0) end
end

--- Delivers changed paths to the project watcher at an awake time.
function M.edit(world, at, paths)
	world.clock(at)
	world.watch[M.BASE](paths or EDIT)
end

--- Fires the newest timer at an awake time.
function M.poll(world, at)
	world.clock(at)
	world.timers[#world.timers].fire()
end

--- Counts the reload requests that reached Hammerspoon.
function M.reloads(world)
	local count = 0
	for _, step in ipairs(world.trace) do if step == "reload" then count = count + 1 end end
	return count
end

--- Returns the levels logged since the last call and clears the record.
function M.levels(world)
	local seen = {}
	for index, entry in ipairs(world.logs) do seen[index] = entry.level end
	world.last_text = world.logs[#world.logs] and world.logs[#world.logs].text
	world.logs = {}
	return table.concat(seen, ",")
end

--- Names distinct project files.
function M.files(count)
	local paths = {}
	for index = 1, count do paths[index] = M.BASE .. "file" .. index .. ".lua" end
	return paths
end

return M
