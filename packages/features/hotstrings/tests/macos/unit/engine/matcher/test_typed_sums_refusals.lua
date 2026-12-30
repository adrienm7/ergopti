--- tests/unit/hotstrings/engine/matcher/test_typed_sums_refusals.lua

--- ==============================================================================
--- MODULE: Typed Sums That Cannot Be Typed (macOS)
--- DESCRIPTION:
--- When the keymap refuses to send the result of a sum, the « = » the user typed
--- goes through and nothing is recorded for Backspace. A setting that is no
--- boolean changes nothing.
--- ==============================================================================

local helpers = require("tests.helpers")
local TypedSums = require("hotstrings.engine.matcher.typed_sums")

helpers.describe("typed sums, refused (macOS)", function()
	helpers.it("lets the key through when the result cannot be sent", function()
		for _, answer in ipairs({ { false }, {} }) do
			local state = { typed_sums_enabled = true, buffer = "12+30=" }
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

	helpers.it("refuses a setting that is no boolean and keeps the one before", function()
		local keymap, state = {}, {}
		TypedSums.install(keymap, state, true)
		helpers.assert_eq(keymap.is_typed_sums_enabled(), true)
		for _, value in ipairs({ "false", 0, {} }) do
			helpers.assert_eq(keymap.set_typed_sums_enabled(value), false)
			helpers.assert_eq(keymap.is_typed_sums_enabled(), true)
		end
		helpers.assert_eq(keymap.set_typed_sums_enabled(nil), false)
		helpers.assert_eq(keymap.set_typed_sums_enabled(false), true)
		helpers.assert_eq(keymap.is_typed_sums_enabled(), false)
	end)
end)
