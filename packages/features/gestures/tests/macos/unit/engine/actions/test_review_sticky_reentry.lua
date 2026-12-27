--- tests/unit/gestures/engine/actions/test_review_sticky_reentry.lua

--- ==============================================================================
--- MODULE: Sticky modifiers — calls made while an arm rolls back
--- DESCRIPTION:
--- A native cancel() may deliver a keystroke or a successor gesture while the
--- rollback of an arm is still running. The rollback then settles only what its
--- own arm acquired, and any non-empty parent name owns its timer debt.
--- ==============================================================================

local helpers = require("tests.helpers")
local Fixture = require("tests.unit.gestures.engine.actions.sticky_fixture")

local DELAY = 1.5
local SHORTCUTS = "shortcut_bindings"

--- Runs `inside` right after the next native cancel.
local function after_next_cancel(inside)
	local scheduler = package.loaded["core.events.timer_scheduler"]
	local cancel = scheduler.cancel
	scheduler.cancel = function(handle)
		scheduler.cancel = cancel
		local result = cancel(handle)
		inside()
		return result
	end
end

helpers.describe("sticky modifiers: a call made while an arm rolls back", function()

	helpers.it("refuses a successor while the uncommitted timer still refuses cancellation", function()
		local world = Fixture.new()
		local nested
		world.timers.after_modes[1] = "uncommitted"
		after_next_cancel(function()
			world.timers.cancel_modes[1] = "false"
			nested = world.sticky.toggle({ "shift" }, DELAY)
		end)
		helpers.assert_eq(world.sticky.toggle({ "cmd" }, DELAY), false)
		helpers.assert_eq(nested, false)
	end)

	helpers.it("leaves alone a sibling armed after a clear() revoked the arm", function()
		local world = Fixture.new()
		world.timers.after_hooks[1] = function() world.sticky.clear() end
		after_next_cancel(function()
			helpers.assert_eq(world.sticky.toggle({ "shift" }, DELAY, SHORTCUTS), true)
		end)
		helpers.assert_eq(world.sticky.toggle({ "cmd" }, DELAY), false)
		helpers.assert_eq(#world.timers.cancels, 1, "the revoked timer was never published")
		helpers.assert_eq(world.armed(), "shift")
		world.timers.scheduled[2].fn()
		helpers.assert_eq(world.armed(), "-", "the sibling keeps its auto-cancel timer")
	end)

	helpers.it("ignores a keystroke delivered while the refused timer is canceled", function()
		local world = Fixture.new()
		world.timers.after_modes[1] = "uncommitted"
		after_next_cancel(function() world.injector.callbacks[1]() end)
		helpers.assert_eq(world.sticky.toggle({ "cmd" }, DELAY), false)
		helpers.assert_eq(world.count("debug", "consumed by the next keystroke"), 0)
	end)

end)

helpers.describe("sticky modifiers: what the timer port and a parent name promise", function()

	helpers.it("auto-cancels through a committed handle that exposes no field", function()
		local world = Fixture.new()
		local scheduler = package.loaded["core.events.timer_scheduler"]
		local after = scheduler.after
		scheduler.after = function(delay, fn)
			local handle, committed = after(delay, fn)
			handle.timer = nil
			return handle, committed
		end
		helpers.assert_eq(world.sticky.toggle({ "cmd" }, DELAY), true)
		world.timers.scheduled[1].fn()
		helpers.assert_eq(world.armed(), "-")
	end)

	for _, parent in ipairs({ SHORTCUTS, "mutated" }) do
		helpers.it("retries the debt of the parent named " .. parent, function()
			local world = Fixture.new()
			world.sticky.toggle({ "cmd" }, DELAY, parent)
			world.timers.cancel_modes = { "false", "false" }
			helpers.assert_eq(world.sticky.clear(parent), false)
			helpers.assert_eq(#world.timers.cancels, 2)
			helpers.assert_eq(world.sticky.clear(parent), true)
			helpers.assert_eq(#world.timers.cancels, 3)
			helpers.assert_true(world.timers.cancels[3] == world.timers.scheduled[1])
		end)
	end

end)
