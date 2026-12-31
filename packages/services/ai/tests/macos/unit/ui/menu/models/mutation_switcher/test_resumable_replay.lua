--- tests/unit/ai/ui/menu/models/mutation_switcher/test_resumable_replay.lua

--- ==============================================================================
--- MODULE: Model Switcher Resumable Replay
--- DESCRIPTION:
--- Pins how a pending restart is parked at PAUSE and replayed after RESUME, and how
--- the replay timer waits, is canceled, or is retained when it cannot stop.
--- ==============================================================================

local helpers = require("tests.helpers")
local Fixture = require("tests.support.ai.models_mutation.switcher_fixture")
local Resumable = require("tests.support.ai.models_mutation.switcher_resumable")
local DISPATCH = Resumable.DISPATCH
local JOIN = Resumable.JOIN
local ready = Resumable.ready
local dispatch = Resumable.dispatch
local pause = Resumable.pause
local resume = Resumable.resume
local publish_resumed = Resumable.publish_resumed
local deliver = Resumable.deliver
local waiting_replay = Resumable.waiting_replay





-- ===================================
-- ===================================
-- ======= 1/ Pause and Replay =======
-- ===================================
-- ===================================

helpers.describe("switcher resumable requirements: pause and replay", function()
	helpers.it("parks the pending restart and replays it after RESUMED", function()
		local fx = ready()
		local seen = dispatch(fx)
		fx.clear()
		helpers.assert_eq(pause(fx), true)
		fx.expect_calls({ JOIN })
		helpers.assert_eq(fx.probes[1].fail("terminated"), false)
		helpers.assert_eq(seen, {}, "the fenced native answer is not a terminal")
		helpers.assert_eq(fx.switcher.scope_idle(), false)

		helpers.assert_eq(resume(fx), true)
		fx.expect_calls({ "timer.after(0, <function>)" })
		publish_resumed(fx)
		deliver(fx.timers[1])
		fx.expect_calls({ DISPATCH })
		helpers.assert_eq(fx.probes[1].ok(), false)
		helpers.assert_eq(fx.probes[2].ok("done"), true)
		helpers.assert_eq(seen, { "ok done" })
		helpers.assert_eq(fx.switcher.scope_idle(), true)
	end)

	helpers.it("parks a second time after its replay was dispatched", function()
		local fx, seen = waiting_replay()
		deliver(fx.timers[1])
		pause(fx)
		helpers.assert_eq(fx.probes[2].ok(), false)
		helpers.assert_eq(resume(fx), true)
		publish_resumed(fx)
		deliver(fx.timers[2])
		helpers.assert_eq(fx.probes[3].ok(), true)
		helpers.assert_eq(seen, { "ok" })
	end)

	helpers.it("keeps the parked restart when a stale answer arrives before the join", function()
		local fx = ready()
		local seen = dispatch(fx)
		fx.script("pause_requirements", { function()
			helpers.assert_eq(fx.probes[1].ok(), false)
			return true
		end })
		pause(fx)
		helpers.assert_eq(seen, {})
		helpers.assert_eq(resume(fx), true)
		helpers.assert_eq(#fx.timers, 1)
	end)

	helpers.it("parks a restart asked while PAUSED is published", function()
		local fx = ready()
		fx.paused = true
		local seen, accepted = dispatch(fx)
		helpers.assert_eq(accepted, true)
		fx.expect_calls({}, "a paused driver must not start a probe")
		helpers.assert_eq(resume(fx), true)
		publish_resumed(fx)
		deliver(fx.timers[1])
		fx.expect_calls({ "timer.after(0, <function>)", DISPATCH })
		helpers.assert_eq(fx.probes[1].ok(), true)
		helpers.assert_eq(seen, { "ok" })
	end)
end)

helpers.describe("switcher resumable requirements: resume conditions", function()
	helpers.it("resumes at once when nothing was pending", function()
		local fx = ready()
		pause(fx)
		helpers.assert_eq(resume(fx), true)
		publish_resumed(fx)
		dispatch(fx)
		fx.clear()
		helpers.assert_eq(fx.owner.resume(), true)
		fx.expect_calls({}, "a dispatched restart that was never fenced has nothing to replay")
	end)

	local RETAINED = "ERROR Requirement replay retained until an exact PAUSED-to-RESUMED transaction."
	helpers.it("keeps its debt while PAUSED was never published", function()
		local fx = ready()
		dispatch(fx)
		fx.owner.pause()
		fx.clear()
		helpers.assert_eq(fx.owner.resume(), false)
		fx.expect_calls({})
		fx.expect_logs({ RETAINED })
		fx.script("is_paused", { Fixture.THROW })
		helpers.assert_eq(fx.owner.resume(), false)
		fx.expect_logs({
			"ERROR Callback 'Model-switch published pause state' raised: is_paused down",
			RETAINED,
		})
		helpers.assert_eq(fx.switcher.scope_idle(), false)
	end)

	for _, field in ipairs({ "llm_backend", "llm_model" }) do
		helpers.it("cancels at RESUME when " .. field .. " changed while paused", function()
			local fx = ready()
			local seen = dispatch(fx)
			pause(fx)
			fx.state[field] = "other"
			fx.clear()
			helpers.assert_eq(resume(fx), true)
			fx.expect_calls({})
			helpers.assert_eq(seen, { "cancel identity_changed" })
			helpers.assert_eq(fx.switcher.scope_idle(), true)
		end)

		helpers.it("cancels at the replay when " .. field .. " changed after RESUME", function()
			local fx, seen = waiting_replay()
			fx.state[field] = "other"
			deliver(fx.timers[1])
			fx.expect_calls({})
			helpers.assert_eq(seen, { "cancel identity_changed" })
			helpers.assert_eq(fx.switcher.scope_idle(), true)
		end)
	end
end)





-- ===============================
-- ===============================
-- ======= 2/ Replay Timer =======
-- ===============================
-- ===============================

helpers.describe("switcher resumable requirements: replay timer", function()
	helpers.it("waits again while the resume is not published", function()
		local fx, seen = waiting_replay()
		fx.paused = true
		deliver(fx.timers[1])
		fx.expect_calls({ "timer.after(0, <function>)" })
		fx.paused, fx.running = false, false
		deliver(fx.timers[2])
		fx.expect_calls({ "timer.after(0, <function>)" })
		fx.script("runtime_gate", { Fixture.THROW })
		deliver(fx.timers[3])
		fx.expect_logs({ "ERROR Callback 'Requirement replay runtime gate' raised: runtime_gate down" })
		fx.running = true
		fx.clear()
		deliver(fx.timers[4])
		fx.expect_calls({ DISPATCH })
		helpers.assert_eq(seen, {})
	end)

	helpers.it("does nothing for another pause epoch or an unreadable pause state", function()
		local fx, seen = waiting_replay()
		fx.epoch = fx.epoch + 1
		deliver(fx.timers[1])
		fx.expect_calls({})
		helpers.assert_eq(seen, {})

		fx = waiting_replay()
		fx.script("is_paused", { Fixture.NIL })
		deliver(fx.timers[1])
		fx.expect_calls({})
	end)

	helpers.it("cancels the waiting timer at the next pause", function()
		local fx, seen = waiting_replay()
		helpers.assert_eq(pause(fx), true)
		fx.expect_calls({ "timer.cancel(<timer 1>)", JOIN })
		publish_resumed(fx)
		fx.timers[1].fire()
		fx.expect_calls({}, "a canceled timer already queued must not replay")
		helpers.assert_eq(seen, {})
	end)

	helpers.it("replaces the waiting timer when RESUME runs twice", function()
		local fx = waiting_replay()
		fx.paused = true
		helpers.assert_eq(fx.owner.resume(), true)
		fx.expect_calls({ "timer.cancel(<timer 1>)", "timer.after(0, <function>)" })
	end)

	helpers.it("needs no cancellation once the timer is gone", function()
		local fx = waiting_replay()
		fx.timers[1].timer = nil
		helpers.assert_eq(pause(fx), true)
		fx.expect_calls({ JOIN })
		publish_resumed(fx)
		fx.timers[1].fire()
		fx.expect_calls({})
	end)
end)

helpers.describe("switcher resumable requirements: timer cancellation", function()
	for _, outcome in ipairs({ false, Fixture.NIL, "yes", true, Fixture.THROW }) do
		local label = outcome == Fixture.NIL and "nil" or outcome == Fixture.THROW and "an exception"
			or tostring(outcome)
		helpers.it("retains a timer whose cancellation answers " .. label .. " while it still runs", function()
			local fx = waiting_replay()
			fx.script("timer.cancel", { outcome, outcome })
			helpers.assert_eq(pause(fx), false)
			fx.expect_logs(outcome == Fixture.THROW
				and { "ERROR Callback 'Requirement replay timer cancellation' raised: timer.cancel down" } or {})
			fx.expect_calls({ "timer.cancel(<timer 1>)", JOIN }, "the other owners still settle")
			helpers.assert_eq(resume(fx), false, "a second timer may not start beside the retained one")
			fx.expect_calls({ "timer.cancel(<timer 1>)" })
			helpers.assert_eq(resume(fx), true)
			fx.expect_calls({ "timer.cancel(<timer 1>)", "timer.after(0, <function>)" })
		end)
	end

	helpers.it("reports a refused cancellation even when the timer ended", function()
		local fx = waiting_replay()
		fx.script("timer.cancel", { function()
			fx.timers[1].timer = nil
			return false
		end })
		helpers.assert_eq(pause(fx), false)
		fx.clear()
		helpers.assert_eq(pause(fx), true)
		fx.expect_calls({ JOIN }, "an ended timer is released")
	end)

	helpers.it("retains the timer when the scheduler cannot cancel", function()
		local fx = waiting_replay()
		local cancel = fx.scheduler.cancel
		fx.scheduler.cancel = nil
		helpers.assert_eq(pause(fx), false)
		fx.expect_logs({ "ERROR Requirement replay timer cannot be canceled; exact stage retained." })
		fx.expect_calls({ JOIN })
		fx.scheduler.cancel = cancel
		helpers.assert_eq(pause(fx), true)
		fx.expect_calls({ "timer.cancel(<timer 1>)", JOIN })
	end)

	helpers.it("does not supersede a restart whose timer is still live", function()
		local fx, seen = waiting_replay()
		fx.script("timer.cancel", { false })
		local second, accepted = dispatch(fx)
		helpers.assert_eq(accepted, false)
		helpers.assert_eq(seen, {})
		helpers.assert_eq(second, {})
		fx.expect_calls({ "timer.cancel(<timer 1>)" })
		dispatch(fx)
		helpers.assert_eq(seen, { "cancel superseded" })
	end)

	helpers.it("does not switch the model beside a restart whose timer is still live", function()
		local fx, seen = waiting_replay()
		local model = fx.state.llm_model
		fx.script("timer.cancel", { false })
		helpers.assert_eq(fx.switcher.switch_model("new"), false)
		fx.expect_calls({ "profile_gate(<recovery capability>)", "timer.cancel(<timer 1>)" })
		helpers.assert_eq(fx.state.llm_model, model)
		helpers.assert_eq(seen, {}, "the waiting restart keeps its replay")
	end)
end)
