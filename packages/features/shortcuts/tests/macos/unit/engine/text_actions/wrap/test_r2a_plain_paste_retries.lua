--- tests/unit/shortcuts/engine/text_actions/wrap/test_r2a_plain_paste_retries.lua

--- ==============================================================================
--- MODULE: Plain Paste Restore Retry Ownership
--- DESCRIPTION:
--- Exactly one restore retry is ever owed: a second failing stage, a late timer
--- settlement, a pause or the lifecycle dispatcher never adds another one.
--- ==============================================================================

local helpers = require("tests.helpers")
local H = require("tests.unit.shortcuts.engine.text_actions.wrap.r2a_helpers")

local World = H.World

--- A paste whose Cmd+V is refused: two stages abort, both restores are refused.
local function abort_twice(world)
	world.plan.paste = { "false" }
	world.plan.restore = { "false", "false" }
	helpers.assert_eq(world.text.paste_as_plain_text(), true)
	world.fire()
end

helpers.describe("plain paste: one retry at a time", function()
	helpers.it("keeps the armed retry timer when a second stage fails", function()
		World.run(nil, function(world)
			abort_twice(world)
			helpers.assert_eq(#world.timers, 2, "the paste timer and a single retry")
			world.fire()
			H.assert_restored(world)
			helpers.assert_eq(#world.timers, 2)
		end)
	end)

	helpers.it("arms no timer beside a retry held by the dispatcher", function()
		World.run(nil, function(world)
			world.plan.after = { true, "nil" }
			abort_twice(world)
			helpers.assert_eq(#world.armed(), 0)
			helpers.assert_eq(world.run_deferred(), 1)
			H.assert_restored(world)
		end)
	end)

	helpers.it("arms one timer when the second stage settles the half-acquired one", function()
		World.run(nil, function(world)
			H.half_timer(world, 1)
			abort_twice(world)
			helpers.assert_eq(#world.armed(), 1)
			H.assert_logged(world, "Plain-text paste clipboard restore retry timer cleanup remains pending")
			world.fire()
			H.assert_restored(world)
		end)
	end)

	helpers.it("owes no retry once the second stage restored the clipboard", function()
		World.run(nil, function(world)
			H.half_timer(world, 1)
			world.plan.paste = { "false" }
			world.plan.restore = { "false" }
			world.text.paste_as_plain_text()
			world.fire()
			helpers.assert_eq(#world.deferred, 0)
			H.assert_restored(world)
		end)
	end)

	helpers.it("arms nothing when a half-acquired timer settles during a pause", function()
		World.run(nil, function(world)
			H.until_restore(world)
			world.plan.restore = { "false" }
			H.half_timer(world, 0)
			world.fire()
			helpers.assert_eq(world.text.pause_text_actions(), true)
			helpers.assert_eq(#world.deferred, 0)
			H.assert_restored(world)
		end)
	end)
end)

helpers.describe("plain paste: the retry held by the dispatcher", function()
	helpers.it("restores under a name of its own, without reporting a failure", function()
		World.run(nil, function(world)
			H.until_restore(world)
			world.plan.restore = { "false" }
			world.plan.after = { "nil" }
			world.fire()
			helpers.assert_eq(world.deferred[1].label, "plain-text paste clipboard restore recovery")
			H.assert_silent(world, "could not be armed")
			world.run_deferred()
			H.assert_restored(world)
			H.assert_silent(world, "deferred restore callback failed")
		end)
	end)

	helpers.it("does nothing while paused, the pause owns the cleanup", function()
		World.run(nil, function(world)
			H.until_restore(world)
			world.plan.restore = { "false", "false" }
			world.plan.after = { "nil" }
			world.fire()
			helpers.assert_eq(world.text.pause_text_actions(), false)
			local attempts = world.calls.restore
			world.run_deferred()
			helpers.assert_eq(world.calls.restore, attempts)
			helpers.assert_eq(world.text.resume_text_actions(), true)
			H.assert_restored(world)
		end)
	end)
end)
