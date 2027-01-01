--- tests/unit/hotstrings/engine/matcher/test_typed_sums_refusals.lua

--- ==============================================================================
--- MODULE: Typed Sums That Cannot Be Typed (macOS)
--- DESCRIPTION:
--- When the keymap refuses to send the result of a sum, the « = » the user typed
--- goes through and nothing is recorded for Backspace. A setting that is
--- none of the three changes nothing.
--- ==============================================================================

local helpers = require("tests.helpers")
local TypedSums = require("hotstrings.engine.matcher.typed_sums")

helpers.describe("typed sums, refused (macOS)", function()
	helpers.it("lets the key through when the result cannot be sent", function()
		for _, answer in ipairs({ { false }, {} }) do
			local state = { typed_sums = "write", buffer = "12+30=" }
			local asked, remembered = 0, 0
			local consumed = TypedSums.typed(state, {
				replace = function(deletes)
					asked = asked + 1
					helpers.assert_eq(deletes, 0)
					return answer[1]
				end,
				remember_undo = function() remembered = remembered + 1 end,
			}, "=")
			helpers.assert_eq(asked, 1, "the result was offered")
			helpers.assert_eq(consumed, false)
			helpers.assert_eq(remembered, 0)
			helpers.assert_eq(state.buffer, "12+30=", "the buffer is what the user typed")
		end
	end)

	helpers.it("types an offered result only while the text is the one it was shown for", function()
		local replaced = 0
		local ports = { replace = function() replaced = replaced + 1; return false end, remember_undo = error }
		local state = { typed_sums = "offer", buffer = "12+30=" }
		helpers.assert_eq(TypedSums.typed(state, ports, "="), false, "« = » goes through")
		local asked = TypedSums.asked(state, "12+30=")
		helpers.assert_eq({ asked.output, asked.written }, { "42", "42" })
		helpers.assert_eq(TypedSums.asked(state, "12+30= "), nil)
		state.buffer = "12+30=x"
		helpers.assert_eq(TypedSums.take(state, ports, asked), false)
		helpers.assert_eq(replaced, 0)
		state.buffer = "12+30="
		helpers.assert_eq(TypedSums.take(state, ports, asked), false, "the keymap refused to type it")
		helpers.assert_eq({ replaced, state.buffer }, { 1, "12+30=" })
		helpers.assert_eq(TypedSums.asked(state, "12+30="), nil, "a result is taken once")
	end)

	helpers.it("refuses a setting that is none of the three and keeps the one before", function()
		local keymap, state = {}, {}
		TypedSums.install(keymap, state, { typed_sums = "write", quick_units = "off", quick_currencies = "off", quick_times = "off", quick_dates = "off", quick_numbers = "off" })
		helpers.assert_eq(keymap.get_typed_sums(), "write")
		for _, value in ipairs({ "false", true, 0, {} }) do
			helpers.assert_eq(keymap.set_typed_sums(value), false)
			helpers.assert_eq(keymap.get_typed_sums(), "write")
		end
		helpers.assert_eq(keymap.set_typed_sums(nil), false)
		helpers.assert_eq(keymap.set_typed_sums("off"), true)
		helpers.assert_eq(keymap.get_typed_sums(), "off")
	end)
end)
