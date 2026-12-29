--- tests/unit/ai/ui/menu/models/mutation_switcher/test_nested_replay.lua

--- ==============================================================================
--- MODULE: Model Switcher Nested Replays
--- DESCRIPTION:
--- Pins a resumable restart whose pause, replay or cancellation runs inside one of
--- its own boundaries: each native check answers only for the dispatch that
--- started it, and a superseded restart never starts again.
--- ==============================================================================

local helpers = require("tests.helpers")
local Fixture = require("tests.support.ai.models_mutation.switcher_fixture")
local Resumable = require("tests.support.ai.models_mutation.switcher_resumable")

local dispatch = Resumable.dispatch
local deliver = Resumable.deliver

--- Pauses, resumes and delivers the replay, all inside the calling boundary.
--- @param fx table Fixture instance.
local function replay_inside(fx)
	Resumable.pause(fx)
	helpers.assert_eq(Resumable.resume(fx), true)
	Resumable.publish_resumed(fx)
	deliver(fx.timers[#fx.timers])
end

--- Builds a restart that was replayed, then parked, while its pause state was read.
--- @return table fx
--- @return table seen Terminals of the restart.
local function parked_after_nested_replay()
	local fx = Resumable.ready()
	fx.script("is_paused", { function()
		replay_inside(fx)
		return true
	end })
	local seen, accepted = dispatch(fx)
	helpers.assert_eq(accepted, true)
	helpers.assert_eq(#fx.probes, 1)
	return fx, seen
end





-- ===================================
-- ===================================
-- ======= 1/ Outdated Answers =======
-- ===================================
-- ===================================

helpers.describe("switcher nested replay: outdated answers", function()
	helpers.it("lets no earlier check settle a restart that parked while its pause state was read", function()
		local fx, seen = parked_after_nested_replay()
		helpers.assert_eq(fx.probes[1].ok(), false)
		helpers.assert_eq(seen, {})
		helpers.assert_eq(fx.switcher.scope_idle(), false, "the restart still waits for RESUME")
	end)

	helpers.it("lets no earlier check cancel the replay of that restart", function()
		local fx, seen = parked_after_nested_replay()
		fx.paused = true
		helpers.assert_eq(Resumable.resume(fx), true)
		Resumable.publish_resumed(fx)
		deliver(fx.timers[#fx.timers])
		helpers.assert_eq(#fx.probes, 2)
		helpers.assert_eq(fx.probes[1].ok(), false)
		helpers.assert_eq(seen, {})
		helpers.assert_eq(fx.probes[2].ok(), true)
		helpers.assert_eq(seen, { "ok" })
	end)

	helpers.it("lets no check of a nested replay cancel the dispatch that followed it", function()
		local fx = Resumable.ready()
		fx.script("runtime_gate", { Fixture.OK, function()
			replay_inside(fx)
			return true
		end })
		local seen = dispatch(fx)
		helpers.assert_eq(#fx.probes, 2)
		helpers.assert_eq(fx.probes[1].ok(), false)
		helpers.assert_eq(seen, {})
		helpers.assert_eq(fx.probes[2].ok(), true)
		helpers.assert_eq(seen, { "ok" })
	end)
end)





-- ================================
-- ================================
-- ======= 2/ Replay Timers =======
-- ================================
-- ================================

helpers.describe("switcher nested replay: timers", function()
	helpers.it("does not start a superseded restart when its timer settles in the cancellation", function()
		local fx, seen = Resumable.waiting_replay()
		-- The native timer refused to stop when it fired, so its settlement is observed.
		fx.timers[1].fire()
		fx.script("timer.cancel", { function()
			fx.timers[1].timer = nil
			fx.timers[1].observer()
			return true
		end })
		helpers.assert_eq(fx.switcher.disable_model(), true)
		helpers.assert_eq(seen, { "cancel model_disabled" })
		helpers.assert_eq(#fx.probes, 1, "the superseded restart checks nothing again")
	end)

	helpers.it("arms no second timer for a restart replayed while the runtime gate was read", function()
		local fx, seen = Resumable.waiting_replay()
		fx.script("runtime_gate", { function()
			replay_inside(fx)
			return false
		end })
		-- The nested pause finds no stage: the first timer is already consumed.
		deliver(fx.timers[1])
		helpers.assert_eq(#fx.probes, 2)
		helpers.assert_eq(#fx.timers, 2)
		helpers.assert_eq(fx.probes[2].ok(), true)
		helpers.assert_eq(seen, { "ok" })
		helpers.assert_eq(fx.switcher.scope_idle(), true, "nothing stays owned after the answer")
	end)
end)
