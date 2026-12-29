--- tests/unit/keyboard/engine/guardian_recovery/test_approval_steps_reentry.lua

--- ==============================================================================
--- MODULE: Approval Steps That Act On The Engine
--- DESCRIPTION:
--- The first answer that needs an approval shows the Login Items steps. Showing
--- them may quit, resume the script or see the lease fail again: the wait that
--- showed them must not poll beside what they started.
--- ==============================================================================

local helpers = require("tests.helpers")
local fixture = require("tests.support.guardian_recovery_fixture")
local TOKENS = fixture.TOKENS

--- Lets one approval answer reach an engine whose steps act.
--- @param phase string Lease phase at the start.
--- @param ask function Asks the guardian; receives (remap, calls).
--- @param steps function Runs while the steps are shown; receives (remap, calls).
--- @param check function Receives (calls).
local function with_acting_steps(phase, ask, steps, check)
	fixture.with_remap({
		initial_phase = phase, guardian_status = "ready", guardian_probe_deferred = true,
	}, function(remap, calls)
		local shown = 0
		remap.set_approval_presenter(function()
			shown = shown + 1
			steps(remap, calls)
			return true
		end)
		ask(remap, calls)
		helpers.assert_eq(calls.guardian_probe_count, 1)
		calls.deliver_guardian_probe("requires_approval")
		helpers.assert_eq(shown, 1)
		check(calls)
	end)
end

helpers.describe("the approval steps", function()
	helpers.it("leave no poll behind when they quit", function()
		with_acting_steps("idle", function(remap) remap.regenerate() end,
			function(remap) helpers.assert_eq(remap.shutdown("quit"), true) end,
			function(calls) helpers.assert_eq(#calls.recovery_timers, 0) end)
	end)

	helpers.it("leave one question open when they resume the script", function()
		with_acting_steps("idle", function(remap) remap.regenerate() end,
			function(remap) remap.resume() end,
			function(calls)
				helpers.assert_eq(calls.guardian_probe_count, 2)
				helpers.assert_eq(#calls.recovery_timers, 0, "the open question polls by itself")
			end)
	end)

	helpers.it("leave no poll beside a layout change", function()
		with_acting_steps("active", function(_, calls) calls.publish_failed(TOKENS[1]) end,
			function(_, calls) calls.input_source_callback("layout-b") end,
			function(calls) helpers.assert_eq(#calls.recovery_timers, 0, "the settled layout asks again") end)
	end)

	helpers.it("leave one question open when the lease is lost again", function()
		with_acting_steps("active", function(_, calls) calls.publish_failed(TOKENS[1]) end,
			function(_, calls) calls.publish_phase("failed", TOKENS[2]) end,
			function(calls)
				helpers.assert_eq(calls.guardian_probe_count, 2)
				helpers.assert_eq(#calls.recovery_timers, 0, "the open question polls by itself")
			end)
	end)
end)
