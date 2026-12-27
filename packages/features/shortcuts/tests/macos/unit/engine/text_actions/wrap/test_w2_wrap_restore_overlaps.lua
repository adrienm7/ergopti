--- tests/unit/shortcuts/engine/text_actions/wrap/test_w2_wrap_restore_overlaps.lua

--- ==============================================================================
--- MODULE: Wrap Selection Overlapping Restore Retries
--- DESCRIPTION:
--- A dispatcher retry and a settled timer may both be waiting to restore the
--- clipboard: one occasion makes one attempt, and a restore nothing can retry is
--- left to the next pause.
--- ==============================================================================

local helpers = require("tests.helpers")
local World = require("tests.unit.shortcuts.engine.text_actions.wrap.wrap_world")
local Wrap = require("tests.unit.shortcuts.engine.text_actions.wrap.r2b_wrap_helpers")

local WRAPPED = { [World.PLAIN_UTI] = "(word)" }

helpers.describe("wrap restore: overlapping retries", function()
	helpers.it("attempts once when a timer fires under a waiting dispatcher retry", function()
		World.run(nil, function(world)
			helpers.assert_eq(Wrap.wrap(world), true)
			world.fire()
			local half
			world.plan.after = { function(timer) half = timer.handle return half end }
			world.plan.cancel = { "false" }
			world.complete("complete")
			world.settle(half)
			helpers.assert_eq(#world.armed(), 1)
			-- The queued retry finds that timer armed and waits for it
			world.run_deferred()
			world.plan.restore = { "false" }
			local before = world.calls.restore
			world.fire()
			helpers.assert_eq(world.calls.restore, before + 1)
			helpers.assert_eq(world.clipboard, WRAPPED)
			world.fire()
			Wrap.assert_restored(world)
		end)
	end)

	helpers.it("leaves an unrestorable clipboard to the pause when the completion repeats", function()
		World.run(nil, function(world)
			helpers.assert_eq(Wrap.wrap(world), true)
			world.complete("complete")
			world.plan.restore = { "false" }
			world.plan.after = { "nil" }
			world.plan.defer = { function() return true end, "false" }
			world.fire()
			helpers.assert_eq(#world.armed(), 0)
			world.transactions[1].on_complete(world.transactions[1], "complete")
			helpers.assert_eq(#world.armed(), 0)
			helpers.assert_eq(world.clipboard, WRAPPED)
			-- The repeated completion restarted the paste grace
			world.now = world.now + 1
			helpers.assert_eq(world.text.pause_text_actions(), true)
			Wrap.assert_restored(world)
		end)
	end)
end)
