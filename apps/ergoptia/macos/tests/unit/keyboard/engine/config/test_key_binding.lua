--- tests/unit/keyboard/engine/config/test_key_binding.lua

--- ==============================================================================
--- MODULE: The Binding Of One Tap-Hold Key (macOS)
--- DESCRIPTION:
--- The one owner of a key's binding (keyboard/engine/runtime/key_binding.lua):
--- what a changed tap, hold, delay or tap-dance slot keeps of the rest, and
--- whether the key's taps are its own.
--- ==============================================================================

local helpers = require("tests.helpers")

helpers.describe("Key binding: what a change keeps", function()
	helpers.it("a changed tap or hold keeps the key's own delay and the user's tap dance", function()
		local Binding = require("keyboard.engine.runtime.key_binding")
		local fields = require("keyboard.engine.runtime.defaults").tap_dance_fields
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
		local Binding = require("keyboard.engine.runtime.key_binding")
		local fields = require("keyboard.engine.runtime.defaults").tap_dance_fields
		local shipped = Binding.recommended("left_shift")
		helpers.assert_eq(shipped[fields.taps[2]], "cut")
		helpers.assert_eq(Binding.with("left_shift", shipped, "tap", shipped.tap), shipped, "the same tap changes nothing")
		helpers.assert_eq(Binding.with("left_shift", shipped, "hold", "cmd"), { tap = "copy", hold = "cmd" })
		helpers.assert_eq(Binding.with("left_shift", shipped, "timeout_ms", 300)[fields.taps[2]], "cut")
	end)
end)

helpers.describe("Key binding: whose tap it is", function()
	helpers.it("(claims-tap) a tap or a dance slot claims the taps, a hold alone does not", function()
		local Binding = require("keyboard.engine.runtime.key_binding")
		local slot = Binding.action_fields()[3]
		helpers.assert_true(Binding.is_dance_field(slot), "the third action field is a dance slot")
		helpers.assert_true(Binding.claims_tap({ tap = "copy", hold = "shift" }))
		helpers.assert_true(Binding.claims_tap({ tap = "none", hold = "shift", [slot] = "cut" }),
			"a dance with no single tap still counts the taps")
		helpers.assert_true(not Binding.claims_tap({ tap = "none", hold = "shift" }))
		helpers.assert_true(not Binding.claims_tap(nil))
	end)
end)
