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

--- A native timer acquired but not committed, handed back to the caller.
local function half_timer(holder)
	return function(timer)
		holder.handle = timer.handle
		return timer.handle
	end
end

--- A completed paste whose restore is queued on the dispatcher behind a timer
--- the scheduler could neither commit nor stop.
local function queued_behind_half_timer(world)
	local half = {}
	helpers.assert_eq(Wrap.wrap(world), true)
	world.fire()
	world.plan.after = { half_timer(half) }
	world.plan.cancel = { "false" }
	world.complete("complete")
	return half.handle
end

helpers.describe("wrap restore: overlapping retries", function()
	helpers.it("attempts once when a timer fires under a waiting dispatcher retry", function()
		World.run(nil, function(world)
			world.settle(queued_behind_half_timer(world))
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

	helpers.it("tries again at once when the waiting restore cannot be rearmed", function()
		World.run(nil, function(world)
			world.settle(queued_behind_half_timer(world))
			world.run_deferred()
			world.plan.restore = { "false" }
			world.plan.after = { "nil" }
			local before = world.calls.restore
			world.fire()
			helpers.assert_eq(world.calls.restore, before + 2)
			Wrap.assert_restored(world)
		end)
	end)

	helpers.it("keeps tracking the armed timer when an outer refused one is stopped", function()
		World.run(nil, function(world)
			local first = queued_behind_half_timer(world)
			world.plan.after = { function(timer)
				world.run_deferred()
				return timer.handle
			end }
			world.settle(first)
			helpers.assert_eq(#world.armed(), 1)
			world.run_deferred()
			helpers.assert_eq(#world.armed(), 1)
		end)
	end)

	helpers.it("starts no attempt from inside the timer it is still arming", function()
		World.run(nil, function(world)
			world.plan.after = { half_timer({}), half_timer({}) }
			world.plan.cancel = { "false" }
			world.plan.restore = { "false", "false" }
			helpers.assert_eq(Wrap.wrap(world), false)
			helpers.assert_eq(world.calls.restore, 2)
			helpers.assert_eq(world.clipboard, WRAPPED)
			world.run_deferred()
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
