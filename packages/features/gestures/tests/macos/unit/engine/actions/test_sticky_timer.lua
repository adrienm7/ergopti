--- tests/unit/gestures/engine/actions/test_sticky_timer.lua

--- ==============================================================================
--- MODULE: Sticky modifiers — timer and injector refusals
--- DESCRIPTION:
--- An arm exists only with both an armed injector and a committed auto-cancel
--- timer. Each way either can refuse revokes the arm; a timer that cannot be
--- canceled stays as the debt of its parent until a later call settles it.
--- ==============================================================================

local helpers = require("tests.helpers")
local Fixture = require("tests.unit.gestures.engine.actions.sticky_fixture")

local DELAY = 1.5
local SHORTCUTS = "shortcut_bindings"

--- Asserts that nothing stayed armed and that the next arm is admitted.
local function assert_revoked_then_admitted(world)
	helpers.assert_eq(world.armed(), "-")
	helpers.assert_eq(world.injector.armed_with, nil)
	helpers.assert_eq(world.sticky.toggle({ "shift" }, DELAY, SHORTCUTS), true)
	helpers.assert_eq(world.armed(), "shift")
end

helpers.describe("sticky modifiers: an injector that does not arm", function()

	for _, mode in ipairs({ "false", "nil", "truthy", "throw" }) do
		helpers.it("revokes the arm when arm() answers " .. mode, function()
			local world = Fixture.new()
			world.injector.arm_modes[1] = mode
			helpers.assert_eq(world.sticky.toggle({ "cmd" }, DELAY), false)
			helpers.assert_eq(#world.timers.scheduled, 0)
			helpers.assert_eq(world.count("done",
				"Sticky modifiers released — injector arm rollback (cmd)."), 1)
			assert_revoked_then_admitted(world)
		end)
	end

end)

helpers.describe("sticky modifiers: an auto-cancel timer that does not commit", function()

	for _, mode in ipairs({ "uncommitted", "truthy_commit", "no_handle", "throw" }) do
		helpers.it("revokes the arm when the scheduler answers " .. mode, function()
			local world = Fixture.new()
			world.timers.after_modes[1] = mode
			helpers.assert_eq(world.sticky.toggle({ "cmd" }, DELAY), false)
			helpers.assert_eq(world.count("error",
				"auto-cancel timer did not commit — modifier arm revoked: "), 1)
			helpers.assert_eq(world.count("done",
				"Sticky modifiers released — timer acquisition rollback (cmd)."), 1)
			helpers.assert_eq(world.count("trace", "Sticky modifiers armed"), 0)
			assert_revoked_then_admitted(world)
		end)
	end

	helpers.it("ignores the late keystroke of a rolled-back arm whose disarm was refused", function()
		local world = Fixture.new()
		world.timers.after_modes[1] = "uncommitted"
		world.injector.disarm_modes[1] = "false"
		helpers.assert_eq(world.sticky.toggle({ "cmd" }, DELAY), false)
		helpers.assert_eq(world.armed(), "cmd", "the refused disarm is kept as debt")
		world.injector.callbacks[1]()
		helpers.assert_eq(world.armed(), "cmd", "a revoked arm is not consumed")
		helpers.assert_eq(world.count("debug", "consumed by the next keystroke"), 0)
		helpers.assert_eq(world.sticky.clear(), true)
	end)

	helpers.it("cancels the uncommitted timer exactly once", function()
		local world = Fixture.new()
		world.timers.after_modes[1] = "uncommitted"
		world.sticky.toggle({ "cmd" }, DELAY)
		helpers.assert_eq(#world.timers.cancels, 1)
		helpers.assert_true(world.timers.cancels[1] == world.timers.scheduled[1])
		world.sticky.clear()
		helpers.assert_eq(#world.timers.cancels, 1, "a released timer is not canceled again")
	end)

end)

helpers.describe("sticky modifiers: a rolled-back timer and its debt", function()
	helpers.it("keeps a rolled-back timer that refuses cancellation and retries it", function()
		local world = Fixture.new()
		world.timers.after_modes[1] = "uncommitted"
		world.timers.cancel_modes = { "false", "false", "false" }
		helpers.assert_eq(world.sticky.toggle({ "cmd" }, DELAY), false)
		helpers.assert_eq(world.count("error",
			"Sticky modifier timer cleanup remains pending during timer acquisition rollback timer rollback: false."), 1)
		local refused = #world.timers.cancels
		helpers.assert_eq(world.sticky.clear(), false, "the debt is still refused")
		helpers.assert_true(#world.timers.cancels > refused)
		world.timers.cancel_modes = {}
		helpers.assert_eq(world.sticky.clear(), true)
		helpers.assert_true(world.timers.cancels[#world.timers.cancels] == world.timers.scheduled[1])
		local settled = #world.timers.cancels
		helpers.assert_eq(world.sticky.clear(), true)
		helpers.assert_eq(#world.timers.cancels, settled, "a settled debt is forgotten")
	end)

	for _, parent in ipairs({ "gestures", SHORTCUTS }) do
		helpers.it("keeps for " .. parent .. " the debt of a timer acquired while clear() ran", function()
			local world = Fixture.new()
			world.timers.after_hooks[1] = function() world.sticky.clear(parent) end
			world.timers.cancel_modes = { "false", "false", "false" }
			helpers.assert_eq(world.sticky.toggle({ "cmd" }, DELAY, parent), false)
			world.timers.cancel_modes = {}
			local before = #world.timers.cancels
			helpers.assert_eq(world.sticky.clear(parent), true)
			helpers.assert_eq(#world.timers.cancels, before + 1)
			helpers.assert_true(world.timers.cancels[before + 1] == world.timers.scheduled[1])
		end)
	end

	helpers.it("ignores a timer that fires before it is committed, on a first arm", function()
		local world = Fixture.new()
		world.timers.after_hooks[1] = function(fire) fire() end
		helpers.assert_eq(world.sticky.toggle({ "cmd" }, DELAY), true)
		helpers.assert_eq(world.armed(), "cmd")
		world.timers.scheduled[1].fn()
		helpers.assert_eq(world.armed(), "-", "the committed timer does release")
	end)

	helpers.it("ignores a timer that fires before it is committed, after an earlier arm", function()
		local world = Fixture.new()
		world.sticky.toggle({ "cmd" }, DELAY)
		world.timers.after_hooks[1] = function(fire) fire() end
		helpers.assert_eq(world.sticky.toggle({ "shift" }, DELAY), true)
		helpers.assert_eq(world.armed(), "cmd,shift")
	end)

end)

helpers.describe("sticky modifiers: a live timer that refuses cancellation", function()

	for _, mode in ipairs({ "false", "nil", "truthy", "throw" }) do
		helpers.it("makes clear() answer false when cancel answers " .. mode, function()
			local world = Fixture.new()
			world.sticky.toggle({ "cmd" }, DELAY)
			world.timers.cancel_modes[1] = mode
			helpers.assert_eq(world.sticky.clear(), false)
			helpers.assert_eq(world.count("error",
				"Sticky modifier timer cleanup remains pending during timer replacement: "), 1)
			helpers.assert_eq(#world.timers.cancels, 2, "the refused timer is retried at once")
			helpers.assert_true(world.timers.cancels[2] == world.timers.scheduled[1])
			helpers.assert_eq(world.armed(), "-", "the modifiers are released all the same")
			helpers.assert_eq(world.sticky.clear(), true)
			helpers.assert_eq(#world.timers.cancels, 2)
		end)
	end

	helpers.it("revokes the arm it was to replace and names both steps", function()
		local world = Fixture.new()
		world.sticky.toggle({ "cmd" }, DELAY)
		world.timers.cancel_modes[1] = "false"
		helpers.assert_eq(world.sticky.toggle({ "shift" }, DELAY), false)
		helpers.assert_eq(world.count("done",
			"Sticky modifiers released — timer replacement rollback (cmd)."), 1)
		helpers.assert_eq(world.count("error",
			"current auto-cancel timer could not be retired — modifier arm revoked."), 1)
		helpers.assert_eq(world.injector.arm_calls, 1)
		helpers.assert_eq(world.sticky.toggle({ "shift" }, DELAY), true)
		helpers.assert_eq(world.armed(), "shift")
	end)

	helpers.it("refuses a successor while the retry is refused too", function()
		local world = Fixture.new()
		world.sticky.toggle({ "cmd" }, DELAY)
		world.timers.cancel_modes = { "false", "false", "false" }
		helpers.assert_eq(world.sticky.toggle({ "shift" }, DELAY), false)
		helpers.assert_eq(world.sticky.toggle({ "shift" }, DELAY), false)
		helpers.assert_eq(world.count("error",
			"Sticky modifier timer cleanup remains pending during cleanup retry: false."), 1)
		helpers.assert_eq(world.count("error",
			"prior auto-cancel timer cleanup is still pending — refusing a successor arm."), 1)
		helpers.assert_eq(world.injector.arm_calls, 1)
	end)

end)

helpers.describe("sticky modifiers: a parent settles only its own timer debt", function()

	--- Leaves one refused timer owned by `parent`, with nothing armed.
	local function world_with_debt(parent)
		local world = Fixture.new()
		world.sticky.toggle({ "cmd" }, DELAY, parent)
		world.timers.cancel_modes = { "false", "false" }
		helpers.assert_eq(world.sticky.clear(parent), false)
		return world
	end

	for _, pair in ipairs({ { "gestures", SHORTCUTS }, { SHORTCUTS, "gestures" } }) do
		local owner, sibling = pair[1], pair[2]

		helpers.it("leaves the " .. owner .. " debt to its owner", function()
			local world = world_with_debt(owner)
			helpers.assert_eq(world.sticky.clear(sibling), true)
			helpers.assert_eq(world.sticky.toggle({ "shift" }, 0, sibling), true)
			helpers.assert_eq(#world.timers.cancels, 2)
			world.sticky.clear(sibling)
			helpers.assert_eq(world.sticky.clear(owner), true)
			helpers.assert_eq(#world.timers.cancels, 3)
			helpers.assert_true(world.timers.cancels[3] == world.timers.scheduled[1])
		end)

		helpers.it("lets " .. owner .. " settle its debt while " .. sibling .. " is armed", function()
			local world = world_with_debt(owner)
			world.sticky.toggle({ "shift" }, 0, sibling)
			world.timers.cancel_modes = { "false" }
			helpers.assert_eq(world.sticky.clear(owner), false)
			helpers.assert_eq(world.sticky.clear(owner), true)
			helpers.assert_eq(#world.timers.cancels, 4)
			helpers.assert_eq(world.armed(), "shift")
		end)
	end

end)

helpers.describe("sticky modifiers: a call made while an arm is in flight", function()

	helpers.it("refuses a second toggle and lets the first one finish", function()
		local world = Fixture.new()
		local nested
		world.injector.arm_hooks[1] = function()
			nested = world.sticky.toggle({ "shift" }, DELAY)
		end
		helpers.assert_eq(world.sticky.toggle({ "cmd" }, DELAY), true)
		helpers.assert_eq(nested, false)
		helpers.assert_eq(world.count("error", "another sticky acquisition is still in flight."), 1)
		helpers.assert_eq(world.armed(), "cmd")
		helpers.assert_eq(world.injector.arm_calls, 1)
	end)

	helpers.it("keeps the arm as debt when its disarm fails after a clear() that succeeded", function()
		local world = Fixture.new()
		world.injector.arm_hooks[1] = function() world.sticky.clear(SHORTCUTS) end
		world.injector.disarm_modes = { "ok", "false" }
		helpers.assert_eq(world.sticky.toggle({ "cmd" }, DELAY, SHORTCUTS), false)
		helpers.assert_eq(world.armed(), "cmd")
		helpers.assert_eq(world.sticky.toggle({ "shift" }, DELAY), false, "a sibling may not replace the debt")
		helpers.assert_eq(world.sticky.toggle({ "cmd" }, DELAY, SHORTCUTS), true)
		helpers.assert_eq(world.armed(), "-", "the owner toggles the retained modifier off, not on again")
	end)

	helpers.it("leaves to its parent the timer of an arm consumed while it was scheduled", function()
		local world = Fixture.new()
		world.timers.after_hooks[1] = function() world.injector.callbacks[1]() end
		helpers.assert_eq(world.sticky.toggle({ "cmd" }, DELAY, SHORTCUTS), true)
		helpers.assert_eq(world.armed(), "-")
		world.timers.cancel_modes = { "false", "false" }
		helpers.assert_eq(world.sticky.toggle({ "shift" }, DELAY, SHORTCUTS), false)
		helpers.assert_eq(world.sticky.toggle({ "alt" }, DELAY), true, "the debt is not the gestures'")
	end)

end)
