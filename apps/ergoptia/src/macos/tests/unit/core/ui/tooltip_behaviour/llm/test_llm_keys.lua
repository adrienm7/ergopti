--- tests/unit/core/ui/tooltip_behaviour/llm/test_llm_keys.lua

--- ==============================================================================
--- MODULE: Prediction Tooltip Keys
--- DESCRIPTION:
--- Proves, for Tab, Enter, the arrows and the digits, whether the application
--- still gets the key, which action is queued, and what that action does once the
--- event tap has returned.
---
--- WHY:
--- A key taken without its action disappears from the user's text; one passed on
--- with its action types a character over an accepted prediction. Both sides of
--- every condition are listed so that neither can move unseen.
--- ==============================================================================

local helpers = require("tests.helpers")
local World = require("tests.support.core.ui.tooltip_interaction_world")
local Scenarios = require("tests.support.core.ui.tooltip_prediction_scenarios")

local assert_key = Scenarios.assert_key
local dismissed = Scenarios.dismissed
local accepted = Scenarios.accepted
local moved = Scenarios.moved
local FLAGS = Scenarios.FLAGS
local KEYBOARD = Scenarios.KEYBOARD
local KEYS = World.KEYS
local with_shown = Scenarios.with_count

helpers.describe("prediction tooltip input: Tab", function()
	local TAB_ACCEPT, TAB_MOVE = "LLM tooltip Tab acceptance", "LLM tooltip Shift-Tab navigation"

	helpers.it("accepts the highlighted prediction", function()
		with_shown({ index = 2 }, function(_, world)
			assert_key(world, World.key(KEYS.TAB), accepted(TAB_ACCEPT, 2))
			assert_key(world, World.key(KEYS.TAB, { shift = false }), accepted(TAB_ACCEPT, 2))
		end)
	end)

	helpers.it("with another modifier dismisses and reaches the application", function()
		for _, flags in ipairs({ { cmd = true }, { alt = true }, { ctrl = true }, { shift = true, cmd = true },
			{ shift = true, alt = true }, { shift = true, ctrl = true } }) do
			with_shown({}, function(_, world) assert_key(world, World.key(KEYS.TAB, flags), dismissed("modified Tab")) end)
		end
	end)

	helpers.it("with Shift goes back for the left key or an unknown one, forward for the right one", function()
		for _, case in ipairs({ { "left", 3 }, { nil, 3 }, { "right", 2 } }) do
			with_shown({}, function(owner, world)
				local code = case[1] == "right" and 60 or 56
				if case[1] then world.taps[FLAGS].fn(World.key(code, { shift = true })) end
				assert_key(world, World.key(KEYS.TAB, { shift = true }), moved(TAB_MOVE, case[2]))
				helpers.assert_eq(owner.get_current_index(), case[2])
			end)
		end
	end)

	helpers.it("with Shift over a single prediction is an ordinary key", function()
		with_shown({ count = 1 }, function(_, world)
			assert_key(world, World.key(KEYS.TAB, { shift = true }), dismissed("keystroke"))
		end)
		with_shown({ count = 2 }, function(_, world)
			assert_key(world, World.key(KEYS.TAB, { shift = true }), moved(TAB_MOVE, 2))
		end)
	end)
end)

helpers.describe("prediction tooltip input: Enter", function()
	local ENTERS = { World.key(KEYS.RETURN), World.key(KEYS.ENTER), World.key(4, {}, "\r"), World.key(4, {}, "\n") }

	helpers.it("is a newline before any navigation", function()
		for _, enter in ipairs(ENTERS) do
			with_shown({}, function(_, world) assert_key(world, enter, dismissed("newline")) end)
		end
	end)

	helpers.it("accepts when it validates, or once the user navigated", function()
		for _, enter in ipairs(ENTERS) do
			with_shown({ index = 2, enter_validates = true }, function(_, world)
				assert_key(world, enter, accepted("LLM tooltip validating Enter", 2))
			end)
			with_shown({}, function(owner, world)
				owner.navigate(1)
				world.take()
				assert_key(world, enter, accepted("LLM tooltip Enter acceptance", 2))
			end)
		end
		with_shown({ enter_validates = 1 }, function(_, world) assert_key(world, ENTERS[1], dismissed("newline")) end)
	end)

	helpers.it("with a modifier dismisses, even once the user navigated", function()
		for _, modifier in ipairs({ "cmd", "alt", "ctrl", "shift" }) do
			with_shown({ enter_validates = true }, function(owner, world)
				owner.navigate(1)
				world.take()
				assert_key(world, World.key(KEYS.RETURN, { [modifier] = true }), dismissed("modified submit"))
			end)
		end
	end)

	helpers.it("reads the characters without modifiers first, then with them", function()
		for _, case in ipairs({
			{ read = { [true] = "\r", [false] = "x" }, reason = "newline", asked = { true } },
			{ read = { [false] = "\n" }, reason = "newline", asked = { true, false } },
			{ read = {}, reason = "keystroke", asked = { true, false } },
			{ read = { [true] = "x", [false] = "\r" }, reason = "keystroke", asked = { true } },
		}) do
			with_shown({}, function(_, world)
				local asked = {}
				local event = World.key(4)
				event.getCharacters = function(_, clean) asked[#asked + 1] = clean; return case.read[clean] end
				assert_key(world, event, dismissed(case.reason))
				helpers.assert_eq(asked, case.asked)
			end)
		end
	end)
end)

local MOVE = "LLM tooltip arrow navigation"

helpers.describe("prediction tooltip input: the arrows", function()
	helpers.it("move one row and wrap at both ends", function()
		for _, case in ipairs({ { KEYS.LEFT_ARROW, 1, 3 }, { KEYS.UP_ARROW, 2, 1 }, { KEYS.RIGHT_ARROW, 3, 1 }, { KEYS.DOWN_ARROW, 2, 3 } }) do
			with_shown({ index = case[2] }, function(owner, world)
				assert_key(world, World.key(case[1]), moved(MOVE, case[3]))
				helpers.assert_eq(owner.get_current_index(), case[3])
				helpers.assert_eq(world.drawn_state.navigation_started, true)
			end)
		end
	end)

	helpers.it("move the row at once and draw only the last one", function()
		with_shown({}, function(owner, world)
			for expected = 2, 3 do
				helpers.assert_eq(world.taps[KEYBOARD].fn(World.key(KEYS.DOWN_ARROW)), true)
				helpers.assert_eq(owner.get_current_index(), expected)
			end
			world.drain()
			helpers.assert_eq(world.take(), { "render", { "navigate", 3 } })
		end)
	end)

	helpers.it("are ordinary keys over a single prediction, and so are their neighbours", function()
		with_shown({ count = 1 }, function(_, world) assert_key(world, World.key(KEYS.UP_ARROW), dismissed("keystroke")) end)
		with_shown({ count = 2 }, function(_, world) assert_key(world, World.key(KEYS.UP_ARROW), moved(MOVE, 2)) end)
		for _, keycode in ipairs({ KEYS.LEFT_ARROW - 1, KEYS.UP_ARROW + 1 }) do
			with_shown({}, function(_, world) assert_key(world, World.key(keycode), dismissed("keystroke")) end)
		end
	end)

	helpers.it("need exactly the configured modifiers", function()
		local ALL = { "cmd", "alt", "shift", "ctrl" }
		for _, modifier in ipairs(ALL) do
			for _, spelling in ipairs({ modifier, modifier:upper() }) do
				for _, mods in ipairs({ { spelling }, { { spelling } } }) do
					with_shown({ nav_mods = mods }, function(_, world)
						assert_key(world, World.key(KEYS.DOWN_ARROW, { [modifier] = true }), moved(MOVE, 2))
						assert_key(world, World.key(KEYS.DOWN_ARROW), dismissed("keystroke"))
					end)
				end
			end
			for _, other in ipairs(ALL) do
				if other ~= modifier then
					with_shown({ nav_mods = { modifier } }, function(_, world)
						assert_key(world, World.key(KEYS.DOWN_ARROW, { [modifier] = true, [other] = true }), dismissed("keystroke"))
					end)
				end
			end
			with_shown({ nav_mods = {} }, function(_, world)
				assert_key(world, World.key(KEYS.DOWN_ARROW, { [modifier] = true }), dismissed("keystroke"))
			end)
		end
		with_shown({ nav_mods = { "cmd", { "alt" }, 3, { 4 } } }, function(_, world)
			assert_key(world, World.key(KEYS.DOWN_ARROW, { cmd = true, alt = true }), moved(MOVE, 2))
		end)
	end)

	helpers.it("never move a tooltip whose navigation is off", function()
		for _, mods in ipairs({ { "none" }, { "None" }, { { "none" } } }) do
			with_shown({ nav_mods = mods }, function(_, world)
				assert_key(world, World.key(KEYS.DOWN_ARROW), dismissed("keystroke"))
			end)
		end
		with_shown({ nav_mods = { "none", "cmd" } }, function(_, world)
			assert_key(world, World.key(KEYS.DOWN_ARROW, { cmd = true }), moved(MOVE, 2))
		end)
	end)
end)

helpers.describe("prediction tooltip input: the arrows (2)", function()
	helpers.it("reach the application, with the row unmoved, when their action cannot be queued", function()
		with_shown({ index = 2 }, function(owner, world)
			world.refuse_deferral = true
			assert_key(world, World.key(KEYS.DOWN_ARROW), { consumed = false })
			helpers.assert_eq({ owner.get_current_index(), world.drawn_state.navigation_started }, { 2, false })
			world.refuse_deferral = nil
			assert_key(world, World.key(KEYS.RETURN), dismissed("newline"))
		end)
	end)

	helpers.it("keep an earlier queued move when a later one is refused", function()
		with_shown({}, function(owner, world)
			world.taps[KEYBOARD].fn(World.key(KEYS.DOWN_ARROW))
			world.refuse_deferral = true
			helpers.assert_eq(world.taps[KEYBOARD].fn(World.key(KEYS.DOWN_ARROW)), false)
			world.refuse_deferral = nil
			helpers.assert_eq({ owner.get_current_index(), world.drawn_state.navigation_started }, { 2, true })
			world.drain()
			helpers.assert_eq(world.take(), { "render", { "navigate", 2 } })
		end)
	end)
end)

helpers.describe("prediction tooltip input: the digits", function()
	local ACCEPT = "LLM tooltip numbered acceptance"
	local DIGITS = { 18, 19, 20, 21, 23, 22, 26, 28, 25, 29 }

	helpers.it("accept the prediction of their number, with Alt by default", function()
		for index, keycode in ipairs(DIGITS) do
			with_shown({ count = 10 }, function(_, world)
				assert_key(world, World.key(keycode, { alt = true }), accepted(ACCEPT, index))
			end)
		end
	end)

	helpers.it("need exactly the configured chord", function()
		for _, case in ipairs({
			{ "cmd+shift", { cmd = true, shift = true }, true }, { " Cmd + SHIFT ", { cmd = true, shift = true }, true },
			{ "cmd+shift", { cmd = true }, false }, { "cmd", { cmd = true, alt = true }, false },
			{ "ctrl", { ctrl = true }, true }, { "", {}, true }, { "\226\128\139", {}, true }, { "\226\128\139", { alt = true }, false },
			{ "none", {}, false }, { 3, {}, false }, { "+", {}, true }, { "none+none", {}, true },
		}) do
			with_shown({ shortcut = case[1] }, function(_, world)
				assert_key(world, World.key(19, case[2]), case[3] and accepted(ACCEPT, 2) or dismissed("keystroke"))
			end)
		end
	end)

	helpers.it("pass through, keeping the tooltip, past the last prediction", function()
		with_shown({ count = 2 }, function(owner, world)
			assert_key(world, World.key(20, { alt = true }), { consumed = false })
			helpers.assert_eq(owner.is_visible(), true)
			assert_key(world, World.key(19, { alt = true }), accepted(ACCEPT, 2))
		end)
	end)

	helpers.it("reach the application when their action cannot be queued", function()
		for _, event in ipairs({ World.key(18, { alt = true }), World.key(KEYS.TAB), World.key(KEYS.RETURN) }) do
			with_shown({ enter_validates = true }, function(owner, world)
				world.refuse_deferral = true
				assert_key(world, event, { consumed = false })
				owner.navigate(1)
				world.take()
				assert_key(world, event, { consumed = false })
				helpers.assert_eq(owner.is_visible(), true)
			end)
		end
	end)
end)

return true
