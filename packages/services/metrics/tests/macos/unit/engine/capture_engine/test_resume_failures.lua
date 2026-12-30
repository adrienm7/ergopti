--- tests/unit/metrics/engine/capture_engine/test_resume_failures.lua

--- ==============================================================================
--- MODULE: Failures While the Context Is Read Again
--- DESCRIPTION:
--- Without these, a resume or a dead event tap that could not read what is in
--- front keeps recording under the former application, with nothing in the log.
--- ==============================================================================

local helpers = require("tests.helpers")
local World = require("tests.support.metrics.engine.engine_ports_world")

local CONTROL = { is_paused = function() return false end }

--- Registers one scenario over an engine that has not started.
local function it(name, scenario)
	helpers.it(name, function() World.run(scenario) end)
end

helpers.describe("engine resume: what it refuses", function()
	it("records nothing and says why when the context cannot be read", function(w)
		w.start()
		w.tracker.resync_context = function()
			w.state.foreground_refresh_pending = false
			error("no front application", 0)
		end
		helpers.assert_eq(w.engine.resync_context(), false)
		helpers.assert_eq(w.engine.may_persist(), false)
		helpers.assert_true(w.logged("resync_context() failed: no front application."), table.concat(w.lines, "\n"))
	end)

	it("records nothing for a context that answers anything but yes", function(w)
		w.start()
		for _, answer in ipairs({ false, "yes" }) do
			w.tracker.resync_context = function()
				w.state.foreground_refresh_pending = false
				return answer
			end
			helpers.assert_eq(w.engine.resync_context(), false)
			helpers.assert_eq(w.engine.may_persist(), false)
		end
	end)

	it("hands over the failure met before the context is read, as it is", function(w)
		w.start()
		w.state.trigger_roi = {}
		require("metrics.engine.privacy.trigger_roi").discard = function() error("statistics broke", 0) end
		local ok, failure = pcall(w.engine.resync_context)
		helpers.assert_eq({ ok, failure }, { false, "statistics broke" })
		helpers.assert_eq(w.engine.may_persist(), false)
		w.state.trigger_roi = nil
	end)

	it("names a budget of receipts that is no whole number", function(w)
		local token, reason = w.engine.bind_physical_lifecycle_observer({}, 8.0, function() return true end)
		helpers.assert_eq({ token, reason }, { nil, "Invalid native lifecycle receipt budget" })
	end)
end)

helpers.describe("engine: first context of a run", function()
	--- The timer that reads the first context.
	local function first_context(w)
		for _, timer in ipairs(w.hs.timer.__timers) do
			if timer.delay == 0 and timer.running then return timer end
		end
		error("no first-context timer is running")
	end

	it("says its timer could not be released, and still reads the context", function(w)
		w.engine.start(CONTROL)
		local timer = first_context(w)
		timer.stop = function() return false end
		timer.fn()
		helpers.assert_eq({ w.lines, w.captures },
			{ { "Foreground-context bootstrap cleanup remains pending." }, 1 })
	end)

	it("releases its timer once and says nothing", function(w)
		w.engine.start(CONTROL)
		local timer, stops = first_context(w), 0
		function timer.stop(self) stops = stops + 1; self.running = false; return self end
		timer.fn()
		helpers.assert_eq({ w.lines, w.captures, stops }, { {}, 1, 1 })
		helpers.assert_eq(w.engine.stop(), true)
		helpers.assert_eq(stops, 1)
	end)

	it("names the reading that failed", function(w)
		w.engine.start(CONTROL)
		package.loaded["core.logger.engine.logger"].pcall = nil
		first_context(w).fn()
		helpers.assert_true(w.logged("Foreground-context bootstrap callback raised"), table.concat(w.lines, "\n"))
	end)

	it("trusts nothing while the tap cannot be restarted", function(w)
		w.start()
		helpers.assert_eq(w.state.is_secure_field, false)
		package.loaded["platform.input.keyboard_hook"].start = function() return false end
		w.tap_down = true
		w.tick()
		helpers.assert_eq(w.state.is_secure_field, true)
	end)
end)
