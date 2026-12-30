--- tests/unit/hotstrings/engine/expander/engine_life/test_gap_reconciliation.lua

--- ==============================================================================
--- MODULE: Reconciliation Off The Event Tap
--- DESCRIPTION:
--- A lost context is reported to the AI later, exactly once: by a timer, or by
--- the watchdog when that timer failed. A refusal is retried, a pause holds it
--- back, and the log tells a focus change from missed keystrokes.
--- ==============================================================================

local helpers = require("tests.helpers")
local World = require("tests.support.hotstrings.keymap_engine_world")
local it = helpers.it

local function lose_track(w) w.pointer("leftMouseDown", { status = "unreadable" }) end

local function change_window(w)
	w.generation = w.generation + 1
	w.ignored = true
	w.down(0, "a")
	w.ignored = false
end

--- How often the AI was told of a gap, either way.
local function told(w) return w.asked("reconcile_observation_gap") + w.asked("reset_quarantined_context") end

--- Runs the started keymap's one-second watchdog once.
local function watch()
	local timers = hs.timer.__timers
	for index = #timers, 1, -1 do
		if timers[index].delay == 1 and timers[index].running then return timers[index].fn() end
	end
	error("no watchdog is running")
end

local function with_started(body)
	World.with(function(w)
		assert(w.keymap.start() == true)
		w.timers = {}
		w.clear()
		body(w)
	end)
end

--- How many zero-delay timers are armed.
local function armed(w)
	local count = 0
	for _, handle in ipairs(w.timers) do
		if handle.delay == 0 then count = count + 1 end
	end
	return count
end

--- Makes the next zero-delay timers fail to arm; answers their callbacks.
local function refuse_timers()
	local Scheduler = require("core.events.timer_scheduler")
	local original, callbacks = Scheduler.after, {}
	Scheduler.after = function(_, fn)
		callbacks[#callbacks + 1] = fn
		return { timer = nil }, false
	end
	return callbacks, function() Scheduler.after = original end
end

helpers.describe("keymap gap report", function()
	it("warns of missed keys even when a window change follows", function()
		with_started(function(w)
			lose_track(w)
			change_window(w)
			w.run_timers()
			helpers.assert_eq(w.logged("warn", "keystrokes were missed"), 1)
			helpers.assert_eq(w.logged("debug", "after a focus transition"), 0)
		end)
	end)

	it("warns of missed keys that follow a window change", function()
		with_started(function(w)
			change_window(w)
			lose_track(w)
			w.run_timers()
			helpers.assert_eq(w.logged("warn", "keystrokes were missed"), 1)
		end)
	end)

	it("tells the AI once, whatever the watchdog does next", function()
		with_started(function(w)
			lose_track(w)
			w.run_timers()
			watch()
			helpers.assert_eq(told(w), 1)
		end)
	end)

	it("logs a refused report and retries it from the watchdog", function()
		for _, refusal in ipairs({ false, "raises" }) do
			with_started(function(w)
				w.answers.reconcile_observation_gap = refusal or function() error("no AI") end
				lose_track(w)
				w.run_timers()
				helpers.assert_eq(w.logged("error", "Typing-context reconciliation failed"), 1)
				w.answers.reconcile_observation_gap = nil
				watch()
				helpers.assert_eq(told(w), 2)
				helpers.assert_eq(w.logged("warn", "keystrokes were missed"), 1)
			end)
		end
	end)

	it("lets the watchdog report when no timer could be armed, and only once", function()
		with_started(function(w)
			local callbacks, restore = refuse_timers()
			lose_track(w)
			restore()
			watch()
			helpers.assert_eq(told(w), 1)
			callbacks[1]()
			helpers.assert_eq(told(w), 1, "a late timer finds nothing left to report")
		end)
	end)

end)

helpers.describe("keymap gap timers", function()
	it("forgets a fired timer so a later failed one is retried", function()
		with_started(function(w)
			lose_track(w)
			local first = w.timers[#w.timers]
			first.fn()
			first.timer = nil
			local _, restore = refuse_timers()
			lose_track(w)
			restore()
			watch()
			helpers.assert_eq(told(w), 2)
		end)
	end)

	it("ignores an earlier timer once a later one is armed", function()
		with_started(function(w)
			local callbacks, restore = refuse_timers()
			lose_track(w)
			restore()
			lose_track(w)
			callbacks[1]()
			helpers.assert_eq(told(w), 0)
			w.run_timers()
			helpers.assert_eq(told(w), 1)
		end)
	end)

	it("arms nothing while paused, even when a click's deferred reset then fails", function()
		with_started(function(w)
			w.answers.reconcile_observation_gap = function() error("no AI") end
			w.pointer("leftMouseDown")
			w.keymap.pause_processing()
			local deferred = w.deferred
			helpers.assert_eq(pcall(deferred[#deferred].fn), false)
			helpers.assert_eq(armed(w), 0)
		end)
	end)
end)

helpers.describe("keymap gap after a stop", function()
	it("never lets a timer the stop could not cancel report a click's later failed reset", function()
		with_started(function(w)
			lose_track(w)
			local survivor = w.timers[#w.timers]
			w.answers.reconcile_observation_gap = function() error("no AI") end
			w.pointer("leftMouseDown")
			local click = w.deferred[#w.deferred]
			w.cancel_refused = true
			helpers.assert_eq(w.keymap.stop(), false)
			helpers.assert_eq(pcall(click.fn), false)
			w.answers.reconcile_observation_gap = nil
			w.clear()
			survivor.fn()
			helpers.assert_eq(told(w), 0)
		end)
	end)
end)

helpers.describe("keymap gap replay", function()
	it("shows nothing of the text typed before keys were lost", function()
		with_started(function(w)
			w.answers.is_runtime_available = false
			w.type("ab")
			w.answers.is_runtime_available = true
			lose_track(w)
			w.clear()
			w.run_timers()
			helpers.assert_eq(w.asked("update_preview"), 0)
		end)
	end)

	it("keeps the preview owed when the AI closed again during it", function()
		with_started(function(w)
			w.epoch = {}
			lose_track(w)
			w.answers.is_runtime_available = false
			w.type("a")
			w.answers.is_runtime_available = true
			w.answers.update_preview = function() w.answers.is_runtime_available = false end
			w.clear()
			w.run_timers()
			w.answers.is_runtime_available, w.answers.update_preview = true, nil
			w.listener(w.epoch)
			helpers.assert_eq(w.asked("update_preview"), 2)
		end)
	end)
end)
