--- tests/unit/metrics/engine/capture_engine/test_stop_retries_each_owner.lua

--- ==============================================================================
--- MODULE: Engine Stop, One Refused Owner at a Time
--- DESCRIPTION:
--- Without these, turning the metrics off answers done while one of its watchers,
--- timers or the last typed row is still held, and the log does not say which one.
--- ==============================================================================

local helpers = require("tests.helpers")
local Timings = require("core.timing.engine.timings")
local World = require("tests.support.metrics.engine.engine_ports_world")

local TRANSACTION = "core.lifecycle.engine.shutdown.teardown_transaction"

--- Registers one scenario over an engine whose stop steps reach the kept log.
local function it(name, scenario)
	helpers.it(name, function()
		helpers.with_stub_scope({ TRANSACTION }, function()
			package.loaded[TRANSACTION] = nil
			World.run(scenario)
		end)
	end)
end

--- Makes one function of a table refuse while `refused.now` is true, and counts its calls.
local function refuse(owner, method, refused)
	local real = owner[method]
	owner[method] = function(...)
		refused.calls = (refused.calls or 0) + 1
		if refused.now then return false end
		return real and real(...)
	end
end

--- The first running timer of one period, or the last one: two owners may share a period.
local function timer_of(w, seconds, last)
	local found
	for _, timer in ipairs(w.hs.timer.__timers) do
		if timer.delay == seconds and timer.running and (last or not found) then found = timer end
	end
	return assert(found, "no running timer of " .. seconds .. " s")
end

--- Step name → what makes it refuse, given the started world.
local OWNERS = {
	["input-source-subscription"] = function()
		return package.loaded["layouts.adapters.input_source_broker"], "unsubscribe" end,
	["action-listener"] = function() return require("platform.input.synthetic_input"), "unregister_action_listener" end,
	["active-app-interval"] = function(w) return w.tracker, "close_active_app" end,
	["trigger-roi-outbox"] = function() return require("metrics.engine.privacy.trigger_roi"), "drain" end,
	["buffer-flush"] = function(w) return w.log, "flush_buffer" end,
	["process-lifecycle"] = function() return package.loaded["core.process.adapters.lifecycle"], "stop" end,
	["keyboard-hook"] = function() return package.loaded["platform.input.keyboard_hook"], "stop" end,
	["foreground-bootstrap"] = function(w)
		w.engine.stop()
		w.engine.start({ is_paused = function() return false end })
		return timer_of(w, 0), "stop"
	end,
	["maintenance-timer"] = function(w)
		return timer_of(w, Timings.sec("keystats", "maintenance_interval_ms"), true), "stop" end,
	["idle-timer"] = function(w) return timer_of(w, Timings.sec("keystats", "idle_check_interval_ms")), "stop" end,
	["tap-watchdog"] = function(w) return timer_of(w, Timings.sec("keystats", "tap_watchdog_interval_ms")), "stop" end,
	["ax-observer"] = function(w)
		w.state.ax_observer = {}
		w.tracker.update_ax_observer = function() w.state.ax_observer = nil return true end
		return w.tracker, "update_ax_observer"
	end,
	["hardware-watchers"] = function() return package.loaded["metrics.engine.system.watchers"], "stop_hardware_watchers" end,
	["log-manager"] = function(w) return w.log, "stop" end,
}

--- Lines that name a failed stop step.
local function failed_steps(w)
	local out = {}
	for _, line in ipairs(w.lines) do
		local step = line:match("^Local teardown step '(.-)' failed")
		if step then out[#out + 1] = step end
	end
	return out
end

helpers.describe("engine stop: refused owners", function()
	for name, owner_of in pairs(OWNERS) do
		it("names " .. name .. ", keeps it and releases only it on the next stop", function(w)
			w.start()
			local owner, method = owner_of(w)
			local refused = { now = true }
			refuse(owner, method, refused)
			w.lines = {}
			helpers.assert_eq(w.engine.stop(), false)
			helpers.assert_eq(failed_steps(w), { name })
			helpers.assert_eq(w.engine.is_running(), false, "nothing is recorded meanwhile")
			helpers.assert_true(w.logged("Keystats stopped fail-closed; cleanup remains pending."),
				table.concat(w.lines, "\n"))
			helpers.assert_eq(w.engine.start({}), false, "no start over an owner still held")
			helpers.assert_true(w.logged("Keystats start refused: prior cleanup remains pending."),
				table.concat(w.lines, "\n"))
			refused.now, w.lines = false, {}
			helpers.assert_eq(w.engine.stop(), true)
			helpers.assert_eq(failed_steps(w), {})
			local calls = refused.calls
			helpers.assert_eq(w.engine.stop(), true)
			helpers.assert_eq(refused.calls, calls, "a released owner is not released twice")
		end)
	end

	it("stops the sleep watcher, whatever it answers wrongly", function(w)
		for _, answer in ipairs({ "another", "raises", "missing" }) do
			local broken = true
			w.hs.caffeinate = { watcher = { new = function()
				local watcher = { start = function(self) return self end }
				function watcher.stop(self)
					if not broken then return self end
					if answer == "raises" then error("watcher gone") end
					return {}
				end
				if answer == "missing" then
					local stop = watcher.stop
					watcher.stop = nil
					w.repair = function() watcher.stop = stop end
				end
				return watcher
			end } }
			helpers.assert_eq(w.engine.start({ is_paused = function() return false end }), true)
			w.lines = {}
			helpers.assert_eq(w.engine.stop(), false, answer)
			helpers.assert_eq(failed_steps(w), { "caffeinate-watcher" }, answer)
			broken = false
			if w.repair then w.repair() end
			helpers.assert_eq(w.engine.stop(), true, answer)
		end
	end)

	it("keeps an observer that has no stop, and a log manager that has none", function(w)
		w.start()
		w.state.ax_observer = {}
		local stop = w.log.stop
		w.log.stop = nil
		w.lines = {}
		helpers.assert_eq(w.engine.stop(), false)
		helpers.assert_eq(failed_steps(w), { "ax-observer", "log-manager" })
		w.state.ax_observer, w.log.stop = nil, stop
		helpers.assert_eq(w.engine.stop(), true)
	end)
end)

helpers.describe("engine stop: what it ends", function()
	it("ends the open session once and stores its end", function(w)
		local entries = {}
		w.log.append_log = function(entry) entries[#entries + 1] = entry.type; return true end
		w.start()
		w.key(0, "a")
		helpers.assert_eq(w.engine.stop(), true)
		helpers.assert_eq(entries, { "session_start", "session_end" })
		helpers.assert_eq(w.engine.stop(), true)
		helpers.assert_eq(#entries, 2)
	end)

	it("tells the log manager when the process itself is ending", function(w)
		local answers = {}
		w.log.stop = function(options) answers[#answers + 1] = options and options.process_exit or false; return true end
		w.start()
		w.engine.stop()
		w.start_again = w.engine.start({ is_paused = function() return false end })
		w.engine.shutdown()
		helpers.assert_eq({ w.start_again, answers }, { true, { false, true } })
	end)

	it("stops the physical key drain at exit, metrics on or never started, and once", function(w)
		local bridge = package.loaded["metrics.adapters.kc_bridge"]
		local stops, answer = 0, false
		bridge.stop = function()
			stops = stops + 1
			if answer == nil then error("drain broke") end
			return answer
		end
		helpers.assert_eq(w.engine.shutdown(), false)
		answer = nil
		helpers.assert_eq(w.engine.shutdown(), false)
		helpers.assert_true(w.logged("KC bridge terminal cleanup remains pending: false")
			and w.logged("drain broke"), table.concat(w.lines, "\n"))
		answer = true
		helpers.assert_eq(w.engine.shutdown(), true)
		helpers.assert_eq(w.engine.shutdown(), true)
		helpers.assert_eq(stops, 3)
		w.start()
		helpers.assert_eq(w.engine.shutdown(), true)
		helpers.assert_eq(stops, 4, "a new run drains again")
	end)

	it("forgets the clipboard copy of the run that ended", function(w)
		local resets, clipboard = 0, require("metrics.adapters.clipboard_telemetry")
		local reset = clipboard.reset
		clipboard.reset = function() resets = resets + 1; return reset() end
		w.start()
		w.engine.stop()
		clipboard.reset = reset
		helpers.assert_true(resets >= 1)
	end)
end)
