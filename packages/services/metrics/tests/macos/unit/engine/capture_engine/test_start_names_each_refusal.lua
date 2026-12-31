--- tests/unit/metrics/engine/capture_engine/test_start_names_each_refusal.lua

--- ==============================================================================
--- MODULE: Engine Start, One Refusal at a Time
--- DESCRIPTION:
--- Without these, metrics that could not start look started, keep a half-taken
--- watcher, or leave a log that does not say which part of the Mac refused.
--- ==============================================================================

local helpers = require("tests.helpers")
local Timings = require("core.timing.engine.timings")
local World = require("tests.support.metrics.engine.engine_ports_world")

local CONTROL = { is_paused = function() return false end }

--- Registers one scenario over an engine that has not started.
local function it(name, scenario)
	helpers.it(name, function() World.run(scenario) end)
end

--- Replaces one function; returns what puts it back.
local function replace(owner, method, value)
	local real = owner[method]
	owner[method] = value
	return function() owner[method] = real end
end

local function refused() return false end

--- Refuses the native timers of one period; `shared` when another owner takes the first one.
local function refuse_timer(w, seconds, shared)
	local real, seen = w.hs.timer.new, 0
	return replace(w.hs.timer, "new", function(delay, callback)
		if delay == seconds then
			seen = seen + 1
			if not shared or seen % 2 == 0 then return nil end
		end
		return real(delay, callback)
	end)
end

--- A sleep watcher port whose watcher is made by the case.
local function sleep_watcher(w, make)
	return replace(w.hs, "caffeinate", { watcher = { new = make } })
end

local PREPARATION = {
	["input-source subscription failed"] = function()
		return replace(package.loaded["layouts.adapters.input_source_broker"], "subscribe", refused) end,
	["log manager refused initialization"] = function(w) return replace(w.log, "init", refused) end,
	["keystats context tracker initialization failed"] = function(w) return replace(w.tracker, "init", refused) end,
	["keystats watcher initialization failed"] = function()
		return replace(package.loaded["metrics.engine.system.watchers"], "init", refused) end,
}

local ACQUISITION = {
	["application lifecycle watcher is unavailable"] = function()
		return replace(package.loaded["core.process.adapters.lifecycle"], "start", refused) end,
	["KC bridge refused startup"] = function()
		return replace(package.loaded["metrics.adapters.kc_bridge"], "start", refused) end,
	["log ingest refused startup"] = function(w) return replace(w.log, "ensure_ingest_running", refused) end,
	["action listener refused startup"] = function()
		return replace(require("platform.input.synthetic_input"), "register_action_listener", refused) end,
	["caffeinate watcher construction failed"] = function(w)
		return sleep_watcher(w, function() return nil end) end,
	["caffeinate watcher refused startup"] = function(w)
		return sleep_watcher(w, function()
			return { start = function() return {} end, stop = function(self) return self end }
		end)
	end,
	["hardware watchers refused startup"] = function()
		return replace(package.loaded["metrics.engine.system.watchers"], "init_hardware_watchers", refused) end,
	["keyboard event tap is unavailable"] = function()
		return replace(package.loaded["platform.input.keyboard_hook"], "isRunning", refused) end,
	["event tap watchdog refused startup"] = function(w)
		return refuse_timer(w, Timings.sec("keystats", "tap_watchdog_interval_ms")) end,
	["idle timer refused startup"] = function(w)
		return refuse_timer(w, Timings.sec("keystats", "idle_check_interval_ms")) end,
	["maintenance timer refused startup"] = function(w)
		return refuse_timer(w, Timings.sec("keystats", "maintenance_interval_ms"),
			Timings.sec("keystats", "maintenance_interval_ms") == Timings.sec("keystats", "tap_watchdog_interval_ms"))
	end,
	["foreground-context bootstrap timer refused startup"] = function(w) return refuse_timer(w, 0) end,
}

--- Starts over one refusal, over a refused rollback too, then again once both are repaired.
local function refuse_then_repair(w, reason, refuse, abort_message, rollback_message, owner, method)
	local repair = refuse(w)
	helpers.assert_eq(w.engine.start(CONTROL), false, reason)
	helpers.assert_eq({ w.engine.is_running(), w.state.is_secure_field }, { false, true }, reason)
	helpers.assert_true(w.logged(abort_message) and w.logged(reason), table.concat(w.lines, "\n"))
	helpers.assert_eq(w.logged("rollback remains incomplete"), false, reason)
	local stop = replace(owner, method, refused)
	helpers.assert_eq(w.engine.start(CONTROL), false)
	helpers.assert_true(w.logged(rollback_message), table.concat(w.lines, "\n"))
	stop()
	repair()
	w.lines = {}
	helpers.assert_eq(w.engine.start(CONTROL), true, reason)
	helpers.assert_eq(w.lines, {}, reason)
	helpers.assert_eq(w.engine.is_running(), true, reason)
end

helpers.describe("engine start: preparation refused", function()
	for reason, refuse in pairs(PREPARATION) do
		it("says " .. reason .. " and starts once it is repaired", function(w)
			refuse_then_repair(w, reason, refuse, "Keystats preparation failed",
				"Keystats preparation rollback remains incomplete.",
				package.loaded["layouts.adapters.input_source_broker"], "unsubscribe")
		end)
	end
end)

helpers.describe("engine start: watchers refused", function()
	for reason, refuse in pairs(ACQUISITION) do
		it("says " .. reason .. " and starts once it is repaired", function(w)
			refuse_then_repair(w, reason, refuse, "Keystats start aborted", "Keystats startup rollback remains incomplete.",
				package.loaded["core.process.adapters.lifecycle"], "stop")
		end)
	end

	it("says a sleep watcher cannot start when it has no start", function(w)
		local repair = sleep_watcher(w, function() return { stop = function(self) return self end } end)
		helpers.assert_eq(w.engine.start(CONTROL), false)
		helpers.assert_true(w.logged("caffeinate watcher refused startup"), table.concat(w.lines, "\n"))
		repair()
		helpers.assert_eq(w.engine.start(CONTROL), true)
	end)

	it("takes a timer that cannot tell its state for one that did not start", function(w)
		local function answers(running, result)
			return function(self) self.running = running; return result == nil and self or result end
		end
		for _, case in ipairs({
			{ "no state", answers(nil) },
			{ "a state that raises", answers(function() error("gone") end) },
			{ "a state that is no answer", answers(function() return "yes" end) },
			{ "a stopped state", answers(function() return false end) },
			{ "no start", nil },
			{ "a start that raises", function(self) self.running = true; error("gone") end },
			{ "a start that refuses", answers(true, false) },
			{ "a start that answers nothing", function(self) self.running = true end },
		}) do
			local real = w.hs.timer.new
			local repair = replace(w.hs.timer, "new", function(delay, callback)
				local timer = real(delay, callback)
				function timer.stop(self) self.running = false; return self end
				if delay == 0 then timer.start = case[2] end
				return timer
			end)
			helpers.assert_eq(w.engine.start(CONTROL), false, case[1])
			repair()
			helpers.assert_eq(w.engine.stop(), true, case[1])
		end
	end)
end)
