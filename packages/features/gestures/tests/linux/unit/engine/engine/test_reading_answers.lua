--- tests/unit/gestures/engine/engine/test_reading_answers.lua

--- ==============================================================================
--- MODULE: The Slot Named for a Swipe That Nothing Answers
--- DESCRIPTION:
--- A diagonal or horizontal swipe with no slot of its own borrows its straight
--- or axis slot only when that one holds an action; otherwise the log names the
--- slot the fingers really drew. Counts outside the catalogue are read as the
--- catalogue counts them.
--- ==============================================================================

local helpers = require("tests.helpers")

local dir = debug.getinfo(1, "S").source:match("^@(.*)[/\\][^/\\]+$")
local World = dofile(dir .. "/../running_world.lua")

--- Runs a case over an enabled manager with nothing bound.
local function enabled(body)
	World.run({}, function(world)
		helpers.assert_true(world.M.disable_all_actions())
		world.M._test_begin_reading({ feed = function() end })
		helpers.assert_true(world.M.enable())
		body(world)
	end)
end

--- Empties a recorded list in place: the ports hold the table itself.
local function forget(list)
	for index = #list, 1, -1 do list[index] = nil end
end

--- Dispatches one swipe and answers whether it ran.
local function swipe(world, fingers, direction, dominant)
	forget(world.lines)
	forget(world.pressed)
	return world.M.dispatch_gesture({ fingers = fingers, direction = direction, dominant = dominant, tap = false })
end

helpers.describe("dispatch: nothing to borrow", function()
	helpers.it("names the diagonal when its dominant slot is empty too", function()
		enabled(function(world)
			helpers.assert_eq(swipe(world, 3, "right_up", "up"), false)
			helpers.assert_eq(World.count(world, "debug", "No action bound to swipe_3_right_up."), 1)
			helpers.assert_eq(World.count(world, "debug", "dominant direction"), 0)
		end)
	end)

	helpers.it("names the direction when the axis slot is empty too", function()
		enabled(function(world)
			helpers.assert_eq(swipe(world, 3, "left"), false)
			helpers.assert_eq(World.count(world, "debug", "No action bound to swipe_3_left."), 1)
			helpers.assert_eq(World.count(world, "debug", "axis slot"), 0)
		end)
	end)

	helpers.it("never redirects a straight swipe to another direction", function()
		enabled(function(world)
			helpers.assert_true(world.M.set_action("swipe_3_up", "ctrl_a"))
			helpers.assert_eq(swipe(world, 3, "left", "up"), false)
			helpers.assert_eq(#world.pressed, 0)
		end)
	end)
end)

helpers.describe("dispatch: the borrowed slot is named", function()
	helpers.it("says which straight slot answers a diagonal", function()
		enabled(function(world)
			helpers.assert_true(world.M.set_action("swipe_3_up", "ctrl_a"))
			helpers.assert_true(swipe(world, 3, "right_up", "up"))
			helpers.assert_eq(World.count(world, "debug",
				"swipe_3_right_up is unbound: its dominant direction swipe_3_up answers."), 1)
		end)
	end)

	helpers.it("says when the axis slot answers", function()
		enabled(function(world)
			helpers.assert_true(world.M.set_action("swipe_3_horiz", "ctrl_a"))
			helpers.assert_true(swipe(world, 3, "right"))
			helpers.assert_eq(World.count(world, "debug",
				"swipe_3_right is unbound: the horizontal axis slot swipe_3_horiz answers."), 1)
		end)
	end)
end)

helpers.describe("dispatch: finger counts", function()
	helpers.it("reads a sixth finger as the fifth, its dominant direction included", function()
		enabled(function(world)
			helpers.assert_true(world.M.set_action("swipe_5_up", "ctrl_a"))
			helpers.assert_true(swipe(world, 6, "up"), "straight")
			helpers.assert_true(swipe(world, 6, "right_up", "up"), "diagonal")
			helpers.assert_eq(#world.pressed, 1)
		end)
	end)

	helpers.it("names the slot of a one-finger tap, and none for no finger", function()
		enabled(function(world)
			forget(world.lines)
			helpers.assert_eq(world.M.dispatch_gesture({ fingers = 1, tap = true }), false)
			helpers.assert_eq(World.count(world, "debug", "No action bound to tap_1."), 1)
			helpers.assert_eq(World.count(world, "debug", "Gesture with no slot"), 0)
			forget(world.lines)
			helpers.assert_eq(world.M.dispatch_gesture({ fingers = 0, tap = true }), false)
			helpers.assert_eq(World.count(world, "debug", "Gesture with no slot: fingers=0"), 1)
		end)
	end)
end)
