--- tests/unit/shortcuts/engine/keep_awake/test_s3_layer_wheel_deleted_mid_turn.lua

--- ==============================================================================
--- MODULE: Layer Wheel Deleted During A Turn (macOS)
--- DESCRIPTION:
--- The layer's wheel binding can be deleted while its tap is already handling a
--- turn: the admission guard runs inside the callback. That turn scrolls as
--- usual and runs none of the layer's strokes.
--- ==============================================================================

local helpers = require("tests.helpers")
local Desk = require("tests.unit.shortcuts.engine.keep_awake.system_desk")

helpers.describe("layer wheel deleted during a turn", function()
	helpers.it("lets the turn through, whether the tap stops or refuses to", function()
		for _, refused in ipairs({ false, true }) do
			Desk.with({ tap_plans = { { stop_false = refused } } }, function(desk)
				local owner, deleted
				owner = desk.system.bind_layer_wheel(function()
					deleted = owner.delete()
					return true
				end, function()
					return { code = "WheelUp", strokes = { { system = "SOUND_UP" } } }
				end)
				desk.listeners["shortcuts.layer_wheel"]("entered")
				local event = desk:event({ type = desk.types.scrollWheel, properties = { axis1 = 1 } })
				helpers.assert_eq(desk.taps[1].callback(event), false)
				helpers.assert_eq(deleted, not refused)
				helpers.assert_eq(#desk.queue, 0)
				helpers.assert_eq(desk.system_keys, {})
			end)
		end
	end)
end)
