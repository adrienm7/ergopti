--- tests/support/menu/menu_watchers_world_mut.lua

--- ==============================================================================
--- MODULE: Menu Watchers World
--- DESCRIPTION:
--- The watcher module over fake native objects, for both watcher suites.
--- ==============================================================================

local helpers = require("tests.helpers")

local Recorder = require("tests.support.menu.builder_recorder_mut")

local MODULE = "menu.ui.builder.watchers"

local FIELD_RUN = "diagnostics.engine.field_run.field_run"

local COORDINATOR = "core.lifecycle.engine.shutdown.termination_coordinator"

local LOG = "menu_watchers: "

local BASE = "/base/"

--- The native objects the watchers build, answering as the fixture says.
--- @param f table The fixture.
--- @param recorder table
--- @return table hs
local function native_double(f, recorder)
	--- A native watcher whose start and stop answer as the fixture says.
	local function native_watcher(label)
		local watcher = {}
		function watcher.start(self)
			recorder.note("start " .. label)
			if f.native.start == "raises" then error("no permission", 0) end
			if f.native.start == "exact" then return self end
			return f.native.start or nil
		end
		function watcher.stop(self)
			helpers.assert_true(rawequal(self, watcher))
			recorder.note("stop " .. label)
			if f.native.stop == "raises" then error("busy", 0) end
			if f.native.stop == "refused" then return false end
		end
		return watcher
	end
	--- The answer of a native constructor.
	local function construct(label)
		if f.construct_raises then error("no API", 0) end
		if f.candidate ~= nil then return f.candidate or nil end
		f.watcher = native_watcher(label)
		return f.watcher
	end

	local hs_double = {
		pathwatcher = { new = function(path, callback)
			f.path, f.changed = path, callback
			return construct("pathwatcher")
		end },
		distributednotifications = { new = function(callback, name)
			f.notified, f.notification = callback, name
			return construct("theme")
		end },
		timer = { doAfter = function(seconds, callback)
			if f.timer_raises then error("no run loop", 0) end
			if f.timer_answer ~= nil then return f.timer_answer or nil end
			local timer = { seconds = seconds, fire = callback }
			f.timers[#f.timers + 1] = timer
			local index = #f.timers
			function timer.stop(self)
				helpers.assert_true(rawequal(self, timer))
				recorder.note("stop timer " .. index)
				if f.timer_stop == "raises" then error("stuck", 0) end
				if f.timer_stop == "refused" then return false end
			end
			return timer
		end },
	}
	return hs_double
end

--- Runs a body over fresh watchers and their native doubles.
--- @param body function Receives (watchers, fixture).
local function with_watchers(body)
	local recorder = Recorder.new("menu_watchers")
	local f = { take = recorder.take, note = recorder.note, clock = 1000, timers = {}, busy = false,
		suppressed_until = 0, accept = true, native = { start = "exact", stop = "ok" }, runs = false }
	recorder.logger.start = function(_, message, ...) recorder.note("start " .. message:format(...)) end
	recorder.logger.success = function(_, message, ...) recorder.note("success " .. message:format(...)) end

	Recorder.with_hs(native_double(f, recorder), function()
		Recorder.with_modules({ MODULE, "core.lifecycle.engine.reload.gate", "core.timing.engine.timings" }, {
			["core.logger.engine.logger"] = recorder.logger,
			["diagnostics.engine.reports.git_status"] = { operation_in_progress = function(dir)
				helpers.assert_eq(dir, BASE)
				if type(f.busy) == "table" then return table.remove(f.busy, 1) end
				return f.busy
			end },
			["core.events.timer_scheduler"] = { awake_time = function() return f.clock end },
			[FIELD_RUN] = { holds_reload = function()
				if type(f.runs) == "table" then return table.remove(f.runs, 1) end
				return f.runs
			end },
			[COORDINATOR] = { terminal_in_progress = function() return f.terminating end },
		}, function()
			helpers.provide_timings()
			local watchers = require(MODULE)
			--- Starts the source watcher.
			function f.start(ignored, self_written)
				f.owner = watchers.start_config_watcher(BASE, function()
					recorder.note("reload")
					if f.on_request then f.on_request() end
					if f.accept == "raises" then error("fence refused", 0) end
					return f.accept
				end, function() return f.suppressed_until end, {
					defer_reload = function(callback)
						recorder.note("defer")
						f.deferred = callback
						if f.defer == "raises" then error("no owner", 0) end
						if f.defer == "refused" then return false end
						if f.defer == "held" then return true end
						f.deferred_answer = callback()
						return f.deferred_answer
					end,
				}, ignored, self_written)
				return f.owner
			end
			--- Fires the newest timer.
			function f.poll() f.timers[#f.timers].fire() end
			body(watchers, f)
		end)
	end)
end

local FIRST_CHANGE = "debug " .. LOG .. "File change detected (1 distinct in burst) — settle armed."

--- Starts a watcher and settles one changed file, its transcript cleared.
local function settled_change(f)
	f.start()
	f.changed({ "/base/a.lua" })
	f.clock = f.clock + 1
	f.take()
end

local REFUSED = "warn " .. LOG .. "Menu reload request was refused (%s); the source-file burst stays pending and is retried."

local RETAINED = "debug " .. LOG .. "Menu reload request remains refused; retaining the source-file burst."

return {
	MODULE = MODULE,
	FIELD_RUN = FIELD_RUN,
	COORDINATOR = COORDINATOR,
	LOG = LOG,
	BASE = BASE,
	with_watchers = with_watchers,
	FIRST_CHANGE = FIRST_CHANGE,
	settled_change = settled_change,
	REFUSED = REFUSED,
	RETAINED = RETAINED,
}
