--- tests/unit/metrics/engine/physical/history/test_lease_session_shutdown.lua

--- Module shutdown of the per-lease session and the one-time preparation of the
--- owner: what the caller is told, and when the stop observer finally hears.
local helpers = require("tests.helpers")
local world = require("tests.support.metrics.engine.history_session_world")

--- Returns a stop observer that records what it heard.
local function observer(adapter)
	local heard = {}
	return function(value)
		heard[#heard + 1] = { value = value, retired = adapter.retired() }
	end, heard
end

helpers.describe("physical history session module shutdown", function()
	helpers.it("tells the observer once when nothing was ever bound", function()
		world.legacy(function(w)
			local callback, heard = observer(w.adapter)
			helpers.assert_eq(w.adapter.stop(callback), true)
			helpers.assert_eq(heard, { { value = true, retired = false } })
			helpers.assert_eq(w.adapter.stop(callback), true)
			helpers.assert_eq(#heard, 1)
			helpers.assert_eq(w.adapter.retired(), true)
			helpers.assert_eq(w.refusals, {})
		end)
	end)

	helpers.it("is not disturbed by a retirement poll made while it is retiring", function()
		world.legacy(function(w)
			world.bound(w)
			w.answers.stop_pending = true
			w.adapter.stop()
			w.capture_settled = true
			local nested
			w.hooks.coordinator_retired = function()
				w.hooks.coordinator_retired = nil
				nested = w.adapter.retired()
			end
			helpers.assert_eq(w.adapter.retired(), true)
			helpers.assert_eq(nested, false)
		end)
	end)

	helpers.it("waits for the native capture to report its own stop", function()
		world.legacy(function(w)
			world.bound(w)
			w.answers.stop_pending = true
			local callback, heard = observer(w.adapter)
			helpers.assert_eq(w.adapter.stop(callback), true)
			helpers.assert_eq(#heard, 0)
			w.native_observer(false)
			helpers.assert_eq(#w.timers, 0, "a refused stop is not a completion")
			w.capture_settled = true
			w.native_observer(true)
			w.native_observer(true)
			helpers.assert_eq(#w.timers, 1, "one continuation for one completion")
			world.fire(w, 0)
			helpers.assert_eq(#heard, 1)
			helpers.assert_eq(w.adapter.retired(), true)
		end)
	end)

	helpers.it("refuses a second, different observer and a non-function one", function()
		world.legacy(function(w)
			world.bound(w)
			w.answers.stop_pending = true
			local first = observer(w.adapter)
			local second, heard = observer(w.adapter)
			helpers.assert_eq(w.adapter.stop(first), true)
			helpers.assert_eq(w.adapter.stop(second), false)
			helpers.assert_eq(#heard, 0)
			helpers.assert_eq(pcall(w.adapter.stop, "later"), false)
			helpers.assert_eq(w.adapter.stop(), true)
		end)
	end)

	helpers.it("reports a source that will not promise a retirement hint", function()
		world.legacy(function(w)
			world.bound(w)
			w.answers.hint_accepted = false
			helpers.assert_eq(w.adapter.stop(function() end), false)
			helpers.assert_eq(w.refusals, { "physical_history_retirement_signal_refused" })
		end)
	end)
end)

helpers.describe("physical history session preparation", function()
	helpers.it("accepts a history budget from one up to the coordinator's maximum", function()
		for _, capacity in ipairs({ 1, 64 }) do
			world.run(function(w)
				helpers.assert_eq(type(w.adapter.init(capacity, w.refused)), "table", tostring(capacity))
			end)
		end
		for _, capacity in ipairs({ 0, -1, 65, 1.5 }) do
			world.run(function(w)
				helpers.assert_eq(pcall(w.adapter.init, capacity, w.refused), false, tostring(capacity))
				helpers.assert_eq(w.ports, nil)
			end)
		end
	end)

	helpers.it("refuses session options other than the plain managed flag", function()
		for index, options in ipairs({ { managed = false }, { managed = true, extra = 1 },
			setmetatable({ managed = true }, {}), "managed" }) do
			world.run(function(w)
				helpers.assert_eq(pcall(w.adapter.init, 32, w.refused, options), false, tostring(index))
			end)
		end
	end)

	helpers.it("stays retryable after a capture owner that was already taken", function()
		world.run(function(w)
			w.answers.init = false
			local session, reason = w.adapter.init(32, w.refused)
			helpers.assert_eq(session, nil)
			helpers.assert_eq(reason, "physical_history_capture_already_initialized")
			w.answers.init = true
			helpers.assert_eq(type(w.adapter.init(32, w.refused)), "table")
		end)
	end)

	helpers.it("locks itself after a native initializer that raised", function()
		world.run(function(w)
			w.answers.init_raises = true
			local session, reason = w.adapter.init(32, w.refused)
			helpers.assert_eq(session, nil)
			helpers.assert_eq(reason, "physical_history_capture_initialization_failed")
			w.answers.init_raises = false
			local second, again = w.adapter.init(32, w.refused)
			helpers.assert_eq(second, nil)
			helpers.assert_eq(again, "physical_history_session_already_initialized")
		end)
	end)

	helpers.it("has nothing to stop before it was prepared", function()
		world.run(function(w)
			helpers.assert_eq(w.adapter.stop(function() end), true)
			helpers.assert_eq(w.adapter.retired(), true)
		end)
	end)
end)
