--- tests/unit/ai/ui/menu/models/mutation_switcher/test_resumable_timer.lua

--- ==============================================================================
--- MODULE: Model Switcher Replay Timer Ownership
--- DESCRIPTION:
--- Pins the acquisition of the replay timer and its settlement: every refusal of
--- the scheduler leaves one owned stage and a restart that can still replay.
--- ==============================================================================

local helpers = require("tests.helpers")
local Fixture = require("tests.support.ai.models_mutation.switcher_fixture")
local Resumable = require("tests.support.ai.models_mutation.switcher_resumable")
local DISPATCH = Resumable.DISPATCH
local ready = Resumable.ready
local dispatch = Resumable.dispatch
local pause = Resumable.pause
local resume = Resumable.resume
local publish_resumed = Resumable.publish_resumed
local deliver = Resumable.deliver
local waiting_replay = Resumable.waiting_replay


local REFUSED = "ERROR Requirement replay timer acquisition was refused; exact cleanup retained."

--- Resumes a parked restart with one scripted acquisition.
--- @param acquire any Outcome of the scheduler.
--- @return table fx
local function acquire_with(acquire)
	local fx = ready()
	dispatch(fx)
	pause(fx)
	fx.script("timer.after", { acquire })
	fx.clear()
	helpers.assert_eq(resume(fx), false)
	return fx
end

--- Asserts that the next resume starts a fresh timer.
local function expect_retry(fx)
	fx.clear()
	helpers.assert_eq(resume(fx), true)
	fx.expect_calls({ "timer.after(0, <function>)" })
	publish_resumed(fx)
	deliver(fx.timers[#fx.timers])
	fx.expect_calls({ DISPATCH })
end





-- ====================================
-- ====================================
-- ======= 1/ Timer Acquisition =======
-- ====================================
-- ====================================

helpers.describe("switcher resumable requirements: timer acquisition", function()
	helpers.it("stops the timer of an uncommitted acquisition", function()
		for _, committed in ipairs({ false, "yes" }) do
			local fx = acquire_with(function(default)
				local handle = default()
				return handle, committed
			end)
			fx.expect_calls({ "timer.after(0, <function>)", "timer.cancel(<timer 1>)" })
			fx.expect_logs({ REFUSED })
			expect_retry(fx)
		end
	end)

	helpers.it("refuses a timer that fired before it was handed over", function()
		local instance
		local fx = acquire_with(function(default)
			local handle = default()
			handle.fire()
			instance = handle
			return handle, true
		end)
		helpers.assert_nil(instance.timer)
		fx.expect_calls({ "timer.after(0, <function>)", "timer.cancel(<timer 1>)" })
		fx.expect_logs({ REFUSED })
		expect_retry(fx)
	end)

	helpers.it("refuses a missing or ended handle", function()
		for _, handle in ipairs({ false, "handle", {} }) do
			local fx = acquire_with(function() return handle, true end)
			fx.expect_calls({ "timer.after(0, <function>)" })
			fx.expect_logs({ REFUSED })
			expect_retry(fx)
		end
	end)

	helpers.it("refuses a scheduler that raises", function()
		local fx = acquire_with(Fixture.THROW)
		fx.expect_logs({
			"ERROR Callback 'Requirement replay timer acquisition' raised: timer.after down",
			REFUSED,
		})
		expect_retry(fx)
	end)
end)

helpers.describe("switcher resumable requirements: refused timers", function()
	helpers.it("ignores a refused timer that fires later", function()
		local fx = acquire_with(function(default) return default(), false end)
		publish_resumed(fx)
		fx.clear()
		fx.timers[1].fire()
		fx.expect_calls({})
	end)

	helpers.it("ignores a refused timer that also refuses to stop", function()
		local fx = ready()
		dispatch(fx)
		pause(fx)
		fx.script("timer.after", { function(default) return default(), false end })
		fx.script("timer.cancel", { false })
		helpers.assert_eq(resume(fx), false)
		publish_resumed(fx)
		fx.clear()
		deliver(fx.timers[1])
		fx.expect_calls({}, "a refused stage may not replay the restart")
		helpers.assert_eq(fx.switcher.scope_idle(), false)
	end)

	helpers.it("refuses without a scheduler", function()
		local fx = ready()
		dispatch(fx)
		pause(fx)
		fx.scheduler.after = nil
		fx.clear()
		helpers.assert_eq(resume(fx), false)
		fx.expect_logs({ "ERROR Requirement replay scheduler is unavailable." })
	end)

	helpers.it("starts no timer when stopping the old one supersedes the restart", function()
		local fx, seen = waiting_replay()
		fx.paused = true
		fx.script("timer.cancel", { function()
			fx.timers[1].timer = nil
			fx.switcher.dispatch_resumable_requirements("next")
			return true
		end })
		fx.clear()
		helpers.assert_eq(fx.owner.resume(), false)
		fx.expect_calls({ "timer.cancel(<timer 1>)" })
		helpers.assert_eq(seen, { "cancel superseded" })
	end)
end)





-- ===================================
-- ===================================
-- ======= 2/ Timer Settlement =======
-- ===================================
-- ===================================

helpers.describe("switcher resumable requirements: timer settlement", function()
	local OBSERVE = "timer.onSettled(<timer 1>, <function>)"

	helpers.it("waits for the native timer to stop before it replays", function()
		local fx = waiting_replay()
		fx.timers[1].fire()
		fx.expect_calls({ OBSERVE })
		fx.timers[1].fire()
		fx.expect_calls({}, "one observer is enough")
		fx.timers[1].observer()
		fx.expect_calls({ OBSERVE }, "a timer still live needs a new observer")
		fx.timers[1].timer = nil
		fx.timers[1].observer()
		fx.expect_calls({ DISPATCH })
	end)

	for _, outcome in ipairs({ false, "yes", Fixture.THROW }) do
		helpers.it("observes again after the observer was refused by "
			.. (outcome == Fixture.THROW and "an exception" or tostring(outcome)), function()
			local fx = waiting_replay()
			fx.script("timer.onSettled", { outcome })
			fx.timers[1].fire()
			fx.expect_logs(outcome == Fixture.THROW and {
				"ERROR Callback 'Requirement replay timer settlement observer' raised: timer.onSettled down",
			} or {})
			fx.timers[1].fire()
			fx.expect_calls({ OBSERVE, OBSERVE })
		end)
	end

	helpers.it("replays when the timer settles while it is observed", function()
		local fx = waiting_replay()
		fx.script("timer.onSettled", { function()
			fx.timers[1].timer = nil
			return false
		end })
		fx.timers[1].fire()
		fx.expect_calls({ OBSERVE })
		fx.timers[1].fire()
		fx.expect_calls({ DISPATCH })
	end)

	helpers.it("reports a scheduler without settlement observers", function()
		local fx = waiting_replay()
		fx.scheduler.onSettled = nil
		fx.timers[1].fire()
		fx.expect_calls({})
		fx.expect_logs({ "ERROR Requirement replay timer settlement observer is unavailable." })
	end)
end)
