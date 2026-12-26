--- tests/unit/gestures/engine/actions/aux_owner/test_timer_stop.lua

--- ==============================================================================
--- MODULE: Stopping an Owned Timer
--- DESCRIPTION:
--- A timer rolled back never runs its action. One that refuses to stop is
--- reported, kept as pending and asked again, so that no later action starts
--- beside a timer nobody controls.
--- ==============================================================================

local helpers = require("tests.helpers")
local Fixture = require("tests.support.gestures.aux_owner_fixture")
local it = Fixture.it

--- Starts one timer that counts its runs.
--- @param world table
--- @param label string
--- @return table token
--- @return table runs
--- @return table timer
local function started(world, label)
	local runs = {}
	local ok, token = world.owner.after(1, label, function() runs[#runs + 1] = true end)
	helpers.assert_eq(ok, true)
	return token, runs, world.timers[#world.timers]
end

helpers.describe("a rolled back timer never runs", function()
	it("stops the native timer and holds nothing", function(world)
		local token, runs, timer = started(world, "rolled back")
		helpers.assert_eq(world.owner.rollback_after(token), true)
		helpers.assert_eq(timer.timer, nil)
		helpers.assert_eq(timer.cancels, 1)
		helpers.assert_eq(world.owner.has_pending(), false)
		helpers.assert_eq(world.owner.rollback_after(token), true, "rolling back twice is settled too")
		helpers.assert_eq(timer.cancels, 1)
		timer.callback()
		helpers.assert_eq(#runs, 0)
		helpers.assert_eq(world.owner.commit_after(token), false)
		helpers.assert_eq(world.errors, {})
	end)

	it("leaves the other timers of the parent alone", function(world)
		local token = started(world, "first")
		local _, runs, second = started(world, "second")
		helpers.assert_eq(world.owner.rollback_after(token), true)
		world.fire(second)
		helpers.assert_eq(#runs, 1)
	end)

	it("answers false for what is no timer", function(world)
		for _, token in ipairs({ false, "timer", 7, {}, { kind = "shell" }, { released = true } }) do
			helpers.assert_eq(world.owner.rollback_after(token), false)
		end
		helpers.assert_eq(world.owner.rollback_after(nil), false)
	end)

	it("is not settled while its own action runs", function(world)
		local inside = {}
		local token
		_, token = world.owner.after(1, "rolls itself back", function()
			inside.rolled = world.owner.rollback_after(token)
			inside.pending = world.owner.has_pending()
			inside.next = world.owner.after(1, "nested", function() end)
		end)
		world.fire(world.timers[1])
		helpers.assert_eq(inside, { rolled = false, pending = true, next = false })
		helpers.assert_eq(world.owner.has_pending(), false)
		helpers.assert_eq(world.owner.after(1, "after it", function() end), true)
	end)
end)

helpers.describe("a timer that will not stop is reported and retried", function()
	for _, case in ipairs({ { mode = false, detail = "false" }, { mode = "raise", detail = "the double raised" } }) do
		it("keeps it when the stop answers " .. tostring(case.mode), function(world)
			local token, runs, timer = started(world, "stuck line")
			timer.cancel_mode = case.mode
			helpers.assert_eq(world.owner.rollback_after(token), false)
			helpers.assert_true(world.reported(Fixture.LOG_TAG, "stuck line", "cleanup remains pending", case.detail))
			helpers.assert_eq(world.owner.has_pending(), true)
			helpers.assert_eq(world.owner.after(1, "next", function() end), false, "its debt fences the parent")
			helpers.assert_eq(world.owner.after(1, "other", function() end, "shortcut_bindings"), true)
			helpers.assert_eq(world.owner.commit_after(token), false, "a rolled back timer is not confirmed")
			helpers.assert_eq(timer.cancels, 2, "confirming asks again, starting a sibling does not")
			timer.cancel_mode = nil
			helpers.assert_eq(world.owner.rollback_after(token), true)
			helpers.assert_eq(world.owner.has_pending(), false)
			timer.callback()
			helpers.assert_eq(#runs, 0)
		end)
	end

	it("settles by itself when the native timer goes away later", function(world)
		local token, runs, timer = started(world, "late stop")
		timer.cancel_mode = false
		helpers.assert_eq(world.owner.rollback_after(token), false)
		world.stop(timer)
		helpers.assert_eq(world.owner.has_pending(), false)
		helpers.assert_eq(#runs, 0)
		helpers.assert_eq(world.owner.after(1, "next", function() end), true)
	end)

	it("never runs an action already due once it is rolled back", function(world)
		local token, runs, timer = started(world, "due then rolled back")
		timer.cancel_mode = false
		world.fire(timer)
		helpers.assert_eq(world.owner.rollback_after(token), false)
		timer.cancel_mode = nil
		world.fire(timer)
		helpers.assert_eq(#runs, 0)
		helpers.assert_eq(world.owner.has_pending(), false)
	end)
end)

helpers.describe("a timer that cannot be observed is reported and still stopped", function()
	for _, case in ipairs({ { mode = false, detail = "false" }, { mode = "raise", detail = "the double raised" } }) do
		it("reports an observer that answers " .. tostring(case.mode), function(world)
			world.queue_timer({ observe_mode = case.mode })
			local token = started(world, "unseen")
			helpers.assert_true(world.reported(Fixture.LOG_TAG, "unseen", "observer refused", case.detail))
			helpers.assert_eq(world.owner.rollback_after(token), true)
			helpers.assert_eq(world.owner.has_pending(), false)
		end)

		it("asks to observe again when the stop is refused, after " .. tostring(case.mode), function(world)
			world.queue_timer({ observe_mode = case.mode, cancel_mode = false })
			local token, _, timer = started(world, "seen later")
			timer.observe_mode = nil
			helpers.assert_eq(world.owner.rollback_after(token), false)
			helpers.assert_eq(#timer.observers, 1)
			helpers.assert_eq(world.owner.rollback_after(token), false)
			helpers.assert_eq(#timer.observers, 1, "one observer is enough")
			world.stop(timer)
			helpers.assert_eq(world.owner.has_pending(), false)
		end)
	end

	it("observes a timer once however often it is asked to stop", function(world)
		local token, _, timer = started(world, "observed")
		timer.cancel_mode = false
		helpers.assert_eq(#timer.observers, 1)
		world.owner.rollback_after(token)
		world.owner.rollback_after(token)
		helpers.assert_eq(#timer.observers, 1)
	end)
end)
