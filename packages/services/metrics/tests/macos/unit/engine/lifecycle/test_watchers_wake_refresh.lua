--- tests/unit/metrics/engine/lifecycle/test_watchers_wake_refresh.lua

--- ==============================================================================
--- MODULE: Which Application Is In Front After A Wake (macOS)
--- DESCRIPTION:
--- After a wake or an unlock the front application is read again, one moment
--- later. Until it is known the field counts as secure, so that no key is kept
--- for the wrong application; and a refresh that comes too late reads nothing.
--- ==============================================================================

local helpers = require("tests.helpers")
local world = require("tests.support.metrics.engine.watchers_world")

local WAKE, UNLOCK = world.EDGES.systemDidWake, world.EDGES.screensDidUnlock
local TRACKER = "metrics.engine.context_tracker"

--- Runs a scenario on started watchers; `w.cancels` counts the cancellations of each timer.
local function started(body)
	world.run(function(watchers, w, state)
		local scheduler = package.loaded["core.events.timer_scheduler"]
		local cancel = scheduler.cancel
		w.scheduler, w.cancels = scheduler, {}
		scheduler.cancel = function(handle)
			w.cancels[handle] = (w.cancels[handle] or 0) + 1
			return cancel(handle)
		end
		helpers.assert_eq(watchers.init_hardware_watchers(), true)
		body(watchers, w, state)
	end)
end

--- Delivers a timer as the scheduler does: released first, unless told otherwise.
local function fire(handle, kept)
	if not kept then handle.timer = nil end
	handle.callback()
end

helpers.describe("the refresh after a wake", function()
	helpers.it("comes 50 ms later, once, and forgets its timer", function()
		started(function(watchers, w, state)
			local delay
			local after = w.scheduler.after
			w.scheduler.after = function(seconds, callback) delay = seconds return after(seconds, callback) end
			helpers.assert_eq(watchers.caffeinate_cb(WAKE), true)
			helpers.assert_eq(delay, 0.05)
			fire(w.timers[1])
			helpers.assert_eq({ w.captures, state.is_secure_field }, { 1, nil })
			helpers.assert_eq(watchers.stop_hardware_watchers(), true)
			helpers.assert_eq(w.cancels[w.timers[1]], nil)
		end)
	end)

	helpers.it("replaces an earlier one, which then reads nothing even if it still comes", function()
		started(function(watchers, w)
			watchers.caffeinate_cb(WAKE)
			watchers.caffeinate_cb(UNLOCK)
			fire(w.timers[1])
			helpers.assert_eq(w.captures, 0)
			fire(w.timers[2])
			helpers.assert_eq(w.captures, 1)
			watchers.stop_hardware_watchers()
			helpers.assert_eq({ w.cancels[w.timers[1]], w.cancels[w.timers[2]] }, { 1, nil })
		end)
	end)

	helpers.it("cancels each replaced timer once", function()
		started(function(watchers, w)
			watchers.caffeinate_cb(WAKE)
			watchers.caffeinate_cb(WAKE)
			watchers.stop_hardware_watchers()
			helpers.assert_eq({ w.cancels[w.timers[1]], w.cancels[w.timers[2]] }, { 1, 1 })
		end)
	end)

	helpers.it("reads nothing when the application is known, or the metrics rest", function()
		for name, change in pairs({
			known = function(_, _, state) state.active_app_name = "Notes" end,
			disabled = function(_, _, state) state.is_enabled = false end,
			paused = function(_, w) w.paused = true end,
			stopped = function(watchers) watchers.stop_hardware_watchers() end,
		}) do
			started(function(watchers, w, state)
				watchers.caffeinate_cb(WAKE)
				change(watchers, w, state)
				fire(w.timers[1])
				helpers.assert_eq({ w.captures, state.is_secure_field }, { 0, nil }, name)
			end)
		end
	end)

	helpers.it("reads nothing when its timer comes before it was handed over", function()
		started(function(watchers, w)
			w.scheduler.after = function(_, callback) callback() return {}, true end
			watchers.caffeinate_cb(WAKE)
			helpers.assert_eq(w.captures, 0)
		end)
	end)
end)

helpers.describe("a refresh that cannot tell the application", function()
	--- Asserts that the field is taken for secure and that the log names the cause.
	local function assert_secure(w, state, line)
		helpers.assert_eq(state.is_secure_field, true, line)
		helpers.assert_true(w.logged("error: " .. line), line .. " in:\n" .. table.concat(w.lines, "\n"))
	end

	helpers.it("names the timer that would not stop, whichever event armed it", function()
		for event, label in pairs({ [WAKE] = "Wake", [UNLOCK] = "Unlock" }) do
			started(function(watchers, w, state)
				watchers.caffeinate_cb(event)
				fire(w.timers[1], true)
				helpers.assert_eq(w.captures, 0)
				assert_secure(w, state, label .. " context refresh blocked by timer cleanup debt.")
			end)
		end
	end)

	helpers.it("arms no second timer while the first cannot be canceled", function()
		for _, case in ipairs({
			{ function() return "busy" end, "exact timer retained: busy." },
			{ function() error("scheduler broke", 0) end, "exact timer retained: scheduler broke" },
		}) do
			started(function(watchers, w, state)
				watchers.caffeinate_cb(WAKE)
				w.scheduler.cancel = case[1]
				watchers.caffeinate_cb(WAKE)
				helpers.assert_eq(#w.timers, 1)
				assert_secure(w, state, "Wake context refresh blocked by prior timer cleanup debt.")
				helpers.assert_true(w.logged(case[2]), table.concat(w.lines, "\n"))
			end)
		end
	end)

	helpers.it("names a context tracker that cannot be asked", function()
		for _, tracker in ipairs({ "missing", "text", "empty" }) do
			started(function(watchers, w, state)
				watchers.caffeinate_cb(WAKE)
				package.loaded[TRACKER] = tracker == "text" and "no table" or tracker == "empty" and {} or nil
				package.preload[TRACKER] = tracker == "missing" and function() error("cannot load") end or nil
				local ok, failure = pcall(fire, w.timers[1])
				package.preload[TRACKER] = nil
				helpers.assert_eq({ ok, failure }, { true }, tracker)
				assert_secure(w, state, "Wake context refresh could not load the context tracker.")
			end)
		end
	end)

	helpers.it("gives the answer or the error of the reading", function()
		for expected, capture in pairs({
			["refused."] = function() return "refused" end,
			["accessibility broke"] = function() error("accessibility broke", 0) end,
		}) do
			started(function(watchers, w, state)
				watchers.caffeinate_cb(WAKE)
				package.loaded[TRACKER].capture_frontmost_app = capture
				fire(w.timers[1])
				assert_secure(w, state, "Wake context refresh failed: " .. expected)
			end)
		end
	end)

	helpers.it("gives the cause of a timer that was not armed, and keeps none", function()
		for expected, after in pairs({
			["scheduler broke"] = function() error("scheduler broke", 0) end,
			["later."] = function() return {}, "later" end,
			["true."] = function() return nil, true end,
		}) do
			started(function(watchers, w, state)
				local handle
				w.scheduler.after = function() local a, b = after() handle = a return a, b end
				watchers.caffeinate_cb(WAKE)
				assert_secure(w, state, "Wake context refresh timer was not committed: " .. expected)
				helpers.assert_eq(next(w.cancels), handle)
				watchers.stop_hardware_watchers()
				if handle then helpers.assert_eq(w.cancels[handle], 1) end
			end)
		end
	end)
end)

helpers.describe("a sleep, wake or lock event", function()
	helpers.it("that means nothing here records nothing", function()
		started(function(watchers, w)
			helpers.assert_eq(watchers.caffeinate_cb(99), true)
			helpers.assert_eq({ #w.events, #w.timers }, { 0, 0 })
		end)
	end)

	helpers.it("is answered as handled while disabled, and by a wake under a lock", function()
		started(function(watchers, _, state)
			watchers.caffeinate_cb(world.EDGES.screensDidLock)
			helpers.assert_eq(watchers.caffeinate_cb(WAKE), true)
			state.is_enabled = false
			helpers.assert_eq(watchers.caffeinate_cb(WAKE), true)
		end)
	end)

	helpers.it("that cannot be recorded makes the field secure and says why", function()
		started(function(watchers, w, state)
			package.loaded["metrics.engine.journal.log_manager"].log_system_event = function() error("journal broke", 0) end
			helpers.assert_eq(watchers.caffeinate_cb(WAKE), false)
			helpers.assert_eq(state.is_secure_field, true)
			helpers.assert_true(w.logged("error: Caffeinate watcher callback failed: journal broke"))
		end)
	end)
end)
