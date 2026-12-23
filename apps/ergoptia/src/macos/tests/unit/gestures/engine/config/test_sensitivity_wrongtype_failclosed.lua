--- tests/unit/gestures/engine/config/test_sensitivity_wrongtype_failclosed.lua

--- ==============================================================================
--- MODULE: Regression — gesture sensitivity fails closed on a wrong-typed value
--- DESCRIPTION:
--- Audit finding F-H9. set_sensitivity stored whatever value arrived (a one-liner
--- with no coercion) and get_sensitivity fell back only on nil. A persisted
--- config.toml / plist value can arrive as a string (hand edit, AHK migration,
--- half-written plist). The engine then runs math.floor(abs(sd) / sensitivity)
--- inside the gesture eventtap — `10 / "fast"` raises and is swallowed to the HS
--- Console (the gesture silently dies) — and the menu runs string.format("%.1f",
--- sens), which raises and blanks the whole gestures submenu under the builder
--- pcall. Fix: coerce to a positive number, failing closed to the slot's manifest
--- default (25 mm horizontal and diagonal, 20 vertical since 2026-12-03).
--- ==============================================================================

local helpers = require("tests.helpers")

local Gestures = helpers.load_with_stubs("gestures.engine")
local Manifest = require("menu.engine.manifest_reader")
-- The slot these cases use, and its shipped step.
local DEFAULT_STEP = Manifest.default_for("gestures.sensitivities.swipe_2_left")

helpers.describe("gesture sensitivity fails closed to the slot's default on a wrong type", function()
	helpers.it("a non-numeric string is replaced by the numeric default", function()
		Gestures.set_sensitivity("swipe_2_left", "fast")
		local v = Gestures.get_sensitivity("swipe_2_left")
		helpers.assert_eq(type(v), "number")
		helpers.assert_eq(v, DEFAULT_STEP)
	end)

	helpers.it("the stored value is always safe for the engine arithmetic and the menu format", function()
		Gestures.set_sensitivity("swipe_2_left", "fast")
		local s = Gestures.get_sensitivity("swipe_2_left")
		-- Both crashed on the raw string before the fix.
		-- Both crashed on the raw string before the fix, so what the fix guarantees
		-- is the TYPE — and asserting that directly is stronger than asserting two
		-- operations happened not to raise on it.
		helpers.assert_eq(type(s), "number",
			"a wrong-typed sensitivity must fail closed to a number: the engine divides by\n\t\t\tit and the menu formats it with %.1f")
		helpers.assert_true(s > 0, "and to a usable one — a zero would divide by zero downstream")
	end)

	helpers.it("a zero or negative sensitivity also fails closed (no divide-by-zero)", function()
		Gestures.set_sensitivity("swipe_2_left", 0)
		helpers.assert_eq(Gestures.get_sensitivity("swipe_2_left"), DEFAULT_STEP)
		Gestures.set_sensitivity("swipe_2_left", -2)
		helpers.assert_eq(Gestures.get_sensitivity("swipe_2_left"), DEFAULT_STEP)
	end)

	helpers.it("rejects non-finite and extreme values before the gesture tap uses them", function()
		local geometry = require("gestures.engine.geometry")
		for _, value in ipairs({ 0 / 0, math.huge, -math.huge, 1e-300, 1e300, 0.99, 60.01 }) do
			helpers.assert_eq(Gestures.set_sensitivity("swipe_2_left", value), true)
			local sensitivity = Gestures.get_sensitivity("swipe_2_left")
			helpers.assert_eq(sensitivity, DEFAULT_STEP)
			helpers.assert_true(geometry.incrementalSteps(45, sensitivity) <= 45,
				"a normal swipe must not request an unbounded action loop")
		end
		for _, value in ipairs({ 1, 1.25, 60 }) do
			Gestures.set_sensitivity("swipe_2_left", value)
			helpers.assert_eq(Gestures.get_sensitivity("swipe_2_left"), value)
		end
	end)

	helpers.it("restores the slot-specific default for an invalid sensitivity", function()
		-- Each direction family has its own default, so the fallback must be the
		-- slot's own and not one shared value.
		local expected = { swipe_3_up = 20, swipe_3_down = 20, swipe_3_left = 25, swipe_3_right_up = 25 }
		for slot, step in pairs(expected) do
			helpers.assert_eq(Manifest.default_for("gestures.sensitivities." .. slot), step, slot)
			helpers.assert_eq(Gestures.set_sensitivity(slot, 1e-300), true)
			helpers.assert_eq(Gestures.get_sensitivity(slot), step, slot)
		end
	end)

	helpers.it("a tap has no step: it is refused, and reads as none", function()
		helpers.assert_eq(Gestures.get_sensitivity("tap_2"), nil)
		helpers.assert_eq(Gestures.set_sensitivity("tap_2", 5), false)
		helpers.assert_eq(Gestures.get_sensitivity("tap_2"), nil)
	end)

	helpers.it("a genuine positive number is stored verbatim", function()
		helpers.assert_eq(Gestures.set_sensitivity("swipe_2_left", 5), true)
		helpers.assert_eq(Gestures.get_sensitivity("swipe_2_left"), 5)
		-- A numeric-looking string is accepted (coerced), since the menu writes numbers.
		helpers.assert_eq(Gestures.set_sensitivity("swipe_2_left", "2.5"), true)
		helpers.assert_eq(Gestures.get_sensitivity("swipe_2_left"), 2.5)
	end)

	helpers.it("mode and sensitivity setters expose exact commitment", function()
		helpers.assert_eq(Gestures.set_mode("swipe_2_left", "incremental"), true)
		helpers.assert_eq(Gestures.get_mode("swipe_2_left"), "incremental")
		helpers.assert_eq(Gestures.set_mode("", "x1"), false)
		helpers.assert_eq(Gestures.set_mode("swipe_2_left", "unknown"), false)
		helpers.assert_eq(Gestures.set_sensitivity("", 3.5), false)
	end)
end)
