--- tests/unit/keyboard/engine/config/test_key_binding.lua

--- ==============================================================================
--- MODULE: Key Binding
--- DESCRIPTION:
--- One tap-hold key's binding as its one owner edits it
--- (keyboard/engine/runtime/key_binding.lua): its delay and its tap dance
--- through a changed tap or hold, and whether it dances at all.
--- ==============================================================================

local helpers = require("tests.helpers")
local Binding = require("keyboard.engine.runtime.key_binding")
local fields = require("keyboard.engine.runtime.defaults").tap_dance_fields

helpers.describe("the binding of a tap-hold key", function()
	helpers.it("a changed tap or hold keeps the key's own delay and the user's tap dance", function()
		local slot = fields.taps[fields.max_count]
		local before = { tap = "copy", hold = "shift", timeout_ms = 300, [slot] = "paste" }
		helpers.assert_eq(Binding.with("left_shift", before, "tap", "cut"),
			{ tap = "cut", hold = "shift", timeout_ms = 300, [slot] = "paste" })
		helpers.assert_eq(Binding.with("left_shift", before, "hold", "cmd"),
			{ tap = "copy", hold = "cmd", timeout_ms = 300, [slot] = "paste" })
		helpers.assert_eq(Binding.with("left_shift", before, slot, "none"),
			{ tap = "copy", hold = "shift", timeout_ms = 300 })
		helpers.assert_eq(before[slot], "paste", "the binding in force is not edited in place")
	end)

	helpers.it("a shipped tap dance goes with the shipped tap and hold", function()
		local shipped = Binding.recommended("left_shift")
		helpers.assert_eq(shipped[fields.taps[2]], "cut")
		helpers.assert_eq(Binding.with("left_shift", shipped, "tap", shipped.tap), shipped, "the same tap changes nothing")
		helpers.assert_eq(Binding.with("left_shift", shipped, "hold", "cmd"), { tap = "copy", hold = "cmd" })
		helpers.assert_eq(Binding.with("left_shift", shipped, "timeout_ms", 300)[fields.taps[2]], "cut")
	end)

	helpers.it("a key that dances is told apart from its single tap (tap-dance-query)", function()
		for _, field in ipairs(fields.all) do
			helpers.assert_eq(Binding.has_dance({ tap = "none", hold = "none", [field] = "copy" }), true, field)
			helpers.assert_eq(Binding.has_dance({ tap = "none", hold = "none", [field] = "none" }), false, field)
		end
		helpers.assert_eq(Binding.has_dance({ tap = "copy", hold = "shift", timeout_ms = 300 }), false)
		helpers.assert_eq(Binding.has_dance(nil), false)
	end)
end)
