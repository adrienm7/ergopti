--- tests/unit/keyboard/tap_hold/engine/test_engine_input_owner.lua

--- ==============================================================================
--- MODULE: Who Armed The One-Shot Shift (Linux)
--- DESCRIPTION:
--- An arm made by an input owner is that owner's to clear; one made by a key's
--- tap is the user's, and only a key or its delay ends it.
--- ==============================================================================

local helpers = require("tests.helpers")
local Bench = require("tests.unit.keyboard.tap_hold.engine.engine_bench")
local send = Bench.send

local UP, DOWN = Bench.UP, Bench.DOWN
local RCTRL, CTRL, CAPS, ONE, A = 97, 29, 58, 2, 30

helpers.describe("the owner of a one-shot Shift (engine-input-owner)", function()
	helpers.it("keeps a Shift a tap armed when an input owner clears its own", function()
		local e = Bench.engine({ right_ctrl = { tap_action = "one_shot_shift", hold_modifier = "win", time_activation_seconds = 0.2 } })
		send(e, RCTRL, DOWN, 1000)
		send(e, RCTRL, UP, 1100)
		helpers.assert_eq({ e:clear_input_arm(), e:input_arm_state() }, { true })
		helpers.assert_eq(send(e, A, DOWN, 1200), "42v 30v")
	end)

	helpers.it("shifts nothing for an arm its owner replaced while it was asked", function()
		local e = Bench.engine()
		local asked = 0
		local function yes() return true end
		e:arm_one_shot(1000, function()
			asked = asked + 1
			if asked == 2 then e:arm_one_shot(1050, yes) end
			return true
		end)
		helpers.assert_eq(send(e, A, DOWN, 1100), "pass")
	end)

	helpers.it("lets an arm go with a key that has no capital, so the next one can be made", function()
		local e = Bench.engine({}, { key_text = function() return "1" end })
		local function yes() return true end
		e:arm_one_shot(1000, yes)
		helpers.assert_eq({ send(e, ONE, DOWN, 1100), e:input_arm_state(), e.one_shot_until }, { "pass" })
		helpers.assert_eq(e:arm_one_shot(1200, yes), true)
	end)

	helpers.it("waits over a modifier and Caps Lock even where the layout gives them a text", function()
		local e = Bench.engine({}, { key_text = function() return "a" end })
		e:arm_one_shot(1000, function() return true end)
		for _, code in ipairs({ CTRL, CAPS }) do
			helpers.assert_eq({ send(e, code, DOWN, 1100), e:input_arm_state() }, { "pass", "armed" }, tostring(code))
		end
		helpers.assert_eq(send(e, A, DOWN, 1200), "42v 30v")
	end)

	helpers.it("takes a function as a sticky modifier's owner, not something that can be called", function()
		local e = Bench.engine()
		local callable = setmetatable({}, { __call = function() return true end })
		helpers.assert_eq({ e:arm_sticky(1000, { CTRL }, callable), e:sticky_armed() }, { false })
	end)
end)
