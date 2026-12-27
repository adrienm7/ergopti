--- tests/unit/gestures/engine/actions/test_sticky_toggle.lua

--- ==============================================================================
--- MODULE: Sticky modifiers — admission, toggling and release reasons
--- DESCRIPTION:
--- What a toggle accepts and refuses, which parent owns the arm when none is
--- named, how each release names its reason in the log, and why a late
--- keystroke callback of a replaced arm releases nothing.
--- ==============================================================================

local helpers = require("tests.helpers")
local Fixture = require("tests.unit.gestures.engine.actions.sticky_fixture")

local DELAY = 1.5

helpers.describe("sticky modifiers: what a toggle accepts", function()

	for _, name in ipairs({ "cmd", "ctrl", "alt", "shift", "fn" }) do
		helpers.it("arms " .. name, function()
			local world = Fixture.new()
			helpers.assert_eq(world.sticky.toggle({ name }, DELAY), true)
			helpers.assert_eq(world.armed(), name)
		end)
	end

	for label, modifiers in pairs({ ["no list"] = false, ["a bare string"] = "cmd", ["an empty list"] = {} }) do
		helpers.it("refuses " .. label .. " and says it needs an array", function()
			local world = Fixture.new()
			helpers.assert_eq(world.sticky.toggle(modifiers or nil, DELAY), false)
			helpers.assert_eq(world.injector.arm_calls, 0)
			helpers.assert_eq(world.count("error", "expected a non-empty array of modifier names"), 1)
			helpers.assert_eq(world.logs[1].tag, "gestures.sticky")
		end)
	end

	helpers.it("answers each armed name with true", function()
		local world = Fixture.new()
		world.sticky.toggle({ "cmd" }, DELAY)
		helpers.assert_eq(world.sticky.armed().cmd, true)
		helpers.assert_eq(world.sticky.armed().shift, nil)
	end)

	helpers.it("names the unknown modifier and arms none of the list", function()
		local world = Fixture.new()
		helpers.assert_eq(world.sticky.toggle({ "cmd", "command" }, DELAY), false)
		helpers.assert_eq(world.injector.arm_calls, 0)
		helpers.assert_eq(world.armed(), "-")
		helpers.assert_eq(world.count("error", "'command' is not a modifier a key event carries"), 1)
	end)

	for label, delay in pairs({ text = "1", negative = -0.001, infinite = math.huge, ["not a number"] = 0 / 0 }) do
		helpers.it("refuses a delay that is " .. label .. " and prints it", function()
			local world = Fixture.new()
			helpers.assert_eq(world.sticky.toggle({ "cmd" }, delay), false)
			helpers.assert_eq(world.injector.arm_calls, 0)
			helpers.assert_eq(world.count("error",
				"no usable auto-cancel delay (" .. tostring(delay) .. ")"), 1)
		end)
	end

	helpers.it("accepts any finite delay, however long or short", function()
		for _, delay in ipairs({ 0.001, 1e300 }) do
			local world = Fixture.new()
			helpers.assert_eq(world.sticky.toggle({ "cmd" }, delay), true)
			helpers.assert_eq(world.timers.scheduled[1].delay, delay)
		end
	end)

end)

helpers.describe("sticky modifiers: the parent of a call that names none", function()

	for label, parent in pairs({ absent = false, empty = "", ["not a string"] = 7 }) do
		helpers.it("is the gesture runtime when the parent is " .. label, function()
			local world = Fixture.new()
			local unnamed = parent or nil
			helpers.assert_eq(world.sticky.toggle({ "cmd" }, DELAY, unnamed), true)
			helpers.assert_eq(world.sticky.toggle({ "shift" }, DELAY, "gestures"), true)
			helpers.assert_eq(world.armed(), "cmd,shift")
			helpers.assert_eq(world.sticky.clear(unnamed), true)
			helpers.assert_eq(world.armed(), "-")
		end)

		helpers.it("lets clear() with a parent that is " .. label .. " spare a shortcut arm", function()
			local world = Fixture.new()
			helpers.assert_eq(world.sticky.toggle({ "alt" }, DELAY, "shortcut_bindings"), true)
			helpers.assert_eq(world.sticky.clear(parent or nil), true)
			helpers.assert_eq(world.armed(), "alt")
			helpers.assert_eq(world.sticky.toggle({ "cmd" }, DELAY, parent or nil), false)
			helpers.assert_eq(world.count("debug",
				"refused while sibling parent 'shortcut_bindings' owns the sticky arm"), 1)
		end)
	end

end)

helpers.describe("sticky modifiers: the arm's lifecycle in the log", function()

	helpers.it("opens with the sorted set and the delay", function()
		local world = Fixture.new()
		world.sticky.toggle({ "shift", "cmd" }, DELAY)
		helpers.assert_eq(world.count("trace",
			"Sticky modifiers armed (cmd+shift), auto-cancel in 1.500s."), 1)
	end)

	helpers.it("says there is no auto-cancel for a delay of 0", function()
		local world = Fixture.new()
		world.sticky.toggle({ "ctrl" }, 0)
		helpers.assert_eq(world.count("trace", "Sticky modifiers armed (ctrl), no auto-cancel."), 1)
	end)

	helpers.it("admits the next call after an arm without time limit", function()
		local world = Fixture.new()
		helpers.assert_eq(world.sticky.toggle({ "ctrl" }, 0), true)
		helpers.assert_eq(world.sticky.toggle({ "cmd" }, 0), true)
		helpers.assert_eq(world.armed(), "cmd,ctrl")
	end)

	helpers.it("reports none when the keystroke spends the arm before arm() returns", function()
		local world = Fixture.new()
		world.injector.arm_hooks[1] = function(on_applied) on_applied() end
		helpers.assert_eq(world.sticky.toggle({ "cmd" }, 0), true)
		helpers.assert_eq(world.armed(), "-")
		helpers.assert_eq(world.count("trace", "Sticky modifiers armed (none), no auto-cancel."), 1)
	end)
end)

helpers.describe("sticky modifiers: how an arm's lifecycle closes", function()
	helpers.it("closes with the reason and the set when a keystroke consumes it", function()
		local world = Fixture.new()
		world.sticky.toggle({ "cmd" }, DELAY)
		world.injector.callbacks[1]()
		helpers.assert_eq(world.count("debug", "Sticky modifiers consumed by the next keystroke."), 1)
		helpers.assert_eq(world.count("done", "Sticky modifiers released — consumed (cmd)."), 1)
		helpers.assert_eq(#world.timers.cancels, 1, "the auto-cancel of a spent arm is retired")
	end)

	helpers.it("closes with the reason when the delay runs out", function()
		local world = Fixture.new()
		world.sticky.toggle({ "cmd" }, DELAY)
		world.timers.scheduled[1].fn()
		helpers.assert_eq(world.armed(), "-")
		helpers.assert_eq(world.count("done",
			"Sticky modifiers released — auto-cancelled after inactivity (cmd)."), 1)
	end)

	helpers.it("closes with the reason when cleared, and only once", function()
		local world = Fixture.new()
		world.sticky.toggle({ "cmd" }, DELAY)
		helpers.assert_eq(world.sticky.clear(), true)
		helpers.assert_eq(world.sticky.clear(), true)
		helpers.assert_eq(world.count("done", "Sticky modifiers released — cleared (cmd)."), 1)
		helpers.assert_eq(world.count("done", "Sticky modifiers released"), 1,
			"nothing armed closes no lifecycle")
		helpers.assert_eq(#world.timers.cancels, 1)
	end)

	helpers.it("toggles the same set off, disarms and admits the next arm", function()
		local world = Fixture.new()
		world.sticky.toggle({ "alt" }, DELAY)
		helpers.assert_eq(world.sticky.toggle({ "alt" }, DELAY), true)
		helpers.assert_eq(world.count("debug", "Sticky modifiers toggled back off."), 1)
		helpers.assert_eq(world.injector.armed_with, nil)
		helpers.assert_eq(world.injector.arm_calls, 1, "an empty set is never handed to the injector")
		helpers.assert_eq(#world.timers.scheduled, 1)
		helpers.assert_eq(world.sticky.toggle({ "shift" }, DELAY), true)
		helpers.assert_eq(world.armed(), "shift")
	end)

	helpers.it("keeps the parent when the disarm of a toggle off is refused", function()
		local world = Fixture.new()
		world.sticky.toggle({ "alt" }, DELAY)
		world.injector.disarm_modes[1] = "false"
		helpers.assert_eq(world.sticky.toggle({ "alt" }, DELAY), false)
		helpers.assert_eq(world.count("error",
			"Sticky modifier injector cleanup remains pending during toggled off: false."), 1)
		helpers.assert_eq(world.sticky.toggle({ "cmd" }, DELAY, "shortcut_bindings"), false)
		helpers.assert_eq(world.sticky.clear(), true)
		helpers.assert_eq(world.sticky.toggle({ "cmd" }, DELAY, "shortcut_bindings"), true)
	end)

end)

helpers.describe("sticky modifiers: a disarm that did not settle", function()

	for _, mode in ipairs({ "truthy", "throw" }) do
		helpers.it("keeps the arm when disarm answers " .. mode, function()
			local world = Fixture.new()
			world.sticky.toggle({ "cmd" }, DELAY)
			world.injector.disarm_modes[1] = mode
			helpers.assert_eq(world.sticky.clear(), false)
			helpers.assert_eq(world.armed(), "cmd")
			helpers.assert_eq(world.count("error",
				"Sticky modifier injector cleanup remains pending during cleared: "), 1)
			helpers.assert_eq(world.count("done", "Sticky modifiers released"), 0)
		end)
	end

end)

helpers.describe("sticky modifiers: a late keystroke callback", function()

	helpers.it("of a replaced arm releases nothing", function()
		local world = Fixture.new()
		world.sticky.toggle({ "shift" }, DELAY)
		world.sticky.toggle({ "cmd" }, DELAY)
		world.injector.callbacks[1]()
		helpers.assert_eq(world.armed(), "cmd,shift")
		helpers.assert_eq(world.count("debug", "consumed by the next keystroke"), 0)
		world.injector.callbacks[2]()
		helpers.assert_eq(world.armed(), "-")
	end)

	helpers.it("of a cleared arm touches nothing", function()
		local world = Fixture.new()
		world.sticky.toggle({ "shift" }, 0)
		world.sticky.clear()
		local disarms = world.injector.disarm_calls
		world.injector.callbacks[1]()
		helpers.assert_eq(world.injector.disarm_calls, disarms)
		helpers.assert_eq(world.count("debug", "consumed by the next keystroke"), 0)
	end)

	helpers.it("of a cleared arm does not spend the next one", function()
		local world = Fixture.new()
		world.sticky.toggle({ "shift" }, 0)
		world.sticky.clear()
		world.sticky.toggle({ "cmd" }, 0)
		world.injector.callbacks[1]()
		helpers.assert_eq(world.armed(), "cmd")
	end)

end)
