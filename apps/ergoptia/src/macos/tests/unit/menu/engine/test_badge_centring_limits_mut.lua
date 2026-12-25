--- tests/unit/menu/engine/test_badge_centring_limits_mut.lua

--- ==============================================================================
--- MODULE: Tray Header Pill Centring Limits Values
--- DESCRIPTION:
--- Pins the exact value of every centring limit and the refusal to read an
--- unknown name or to change the table.
--- ==============================================================================

local helpers = require("tests.helpers")
local Limits = require("menu.engine.badge_centring_limits")

helpers.describe("badge centring limits: exact values and closed table", function()

	helpers.it("holds the seven declared values and nothing else", function()
		local seen = {}
		for name, value in pairs(Limits) do seen[name] = value end
		helpers.assert_eq(seen, {
			STORAGE_KEY = "menu_badge_centring_v1",
			MAX_ENTRIES = 24,
			SAME_WIDTH_POINTS = 0.5,
			CENTRED_POINTS = 1,
			MAX_MENU_POINTS = 4000,
			MAX_ATTEMPTS = 3,
			MAX_MISSES = 3,
		})
	end)

	helpers.it("raises on an unknown name, blaming the reading file", function()
		local ok, err = pcall(function() return Limits.NO_SUCH_LIMIT end)
		helpers.assert_eq(ok, false)
		helpers.assert_contains(err, ": unknown badge centring limit NO_SUCH_LIMIT")
		helpers.assert_contains(err, "test_badge_centring_limits_mut.lua")
	end)

	helpers.it("refuses a new entry and keeps it absent", function()
		local ok, err = pcall(function() Limits.EXTRA = 9 end)
		helpers.assert_eq(ok, false)
		helpers.assert_contains(err, ": the badge centring limits are fixed: EXTRA")
		helpers.assert_contains(err, "test_badge_centring_limits_mut.lua")
		helpers.assert_nil(rawget(Limits, "EXTRA"))
	end)
end)
