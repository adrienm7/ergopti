--- _shared/tests/lua/platform/keycodes_evdev_abs_behaviour_contract.lua

--- ==============================================================================
--- MODULE: evdev Absolute Axis Registry Behaviour
--- DESCRIPTION:
--- Pins the kernel ABI values (input-event-codes.h: ABS_MAX 63, ABS_MT_SLOT 47,
--- ABS_MT_TOOL_Y 61) and each predicate just below, at and above its bounds.
--- ==============================================================================

return function(helpers)
	local Abs = require("platform.input.keycodes.evdev_abs")

	--- Checks one predicate over a list of { value, expected } rows.
	--- @param name string Predicate name.
	--- @param rows table The rows.
	local function check(name, rows)
		for _, row in ipairs(rows) do
			helpers.assert_eq(Abs[name](row[1]), row[2], name .. "(" .. tostring(row[1]) .. ")")
		end
	end

	helpers.describe("evdev absolute axes", function()
		helpers.it("carry the kernel codes", function()
			helpers.assert_eq({ Abs.LAST_CODE, Abs.MT_SLOT, Abs.MT_LAST, Abs.MT_SLOT_BOUND }, { 63, 47, 61, 64 })
		end)

		helpers.it("an axis is an integer from ABS_X to ABS_MAX", function()
			check("is_axis", { { -1, false }, { 0, true }, { 1, true }, { 62, true }, { 63, true }, { 64, false },
				{ 0.5, false }, { "3", false }, { false, false } })
			helpers.assert_eq(Abs.is_axis(nil), false)
		end)

		helpers.it("a slot axis follows ABS_MT_SLOT, which selects the slot", function()
			check("is_slot_axis", { { 46, false }, { 47, false }, { 48, true }, { 60, true }, { 61, true }, { 62, false },
				{ 48.5, false }, { "50", false } })
			helpers.assert_eq(Abs.is_slot_axis(nil), false)
		end)

		helpers.it("a slot count goes from one slot to the bound", function()
			check("is_slot_count", { { 0, false }, { 1, true }, { 2, true }, { 63, true }, { 64, true }, { 65, false },
				{ 1.5, false }, { "2", false } })
			helpers.assert_eq(Abs.is_slot_count(nil), false)
		end)
	end)
end
