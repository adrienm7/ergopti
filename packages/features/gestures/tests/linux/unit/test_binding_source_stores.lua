--- tests/unit/gestures/test_binding_source_stores.lua

--- ==============================================================================
--- MODULE: Stored Binding Read-Back
--- DESCRIPTION:
--- Checks that a binding counts as stored only when the configuration holds the
--- same action, and the same parameter, in the section the binding lives in: the
--- gesture section, a shortcut section or a chord's combo.
--- ==============================================================================

local helpers = require("tests.helpers")
local Source = require("gestures.engine.binding_source")

local CONFIG = {
	gestures = { tap_3 = "open_url" },
	shortcuts = { keyboard = { primary_j = "enter" } },
	mod_combos = { config = { pair_a = { combo = "tab_next" }, broken = "tab_next" } },
	gesture_parameters = { tap_3__open_url = "https://example.org" },
}

--- @param section string|nil
--- @param id string
--- @return table slot
local function slot(section, id) return { section = section, id = id } end

helpers.describe("stored binding", function()
	local cases = {
		{ "a gesture", slot("gestures", "tap_3"), "open_url" },
		{ "a keyboard shortcut", slot("keyboard", "primary_j"), "enter" },
		{ "a key combination chord", slot("key_combination_chords", "pair_a"), "tab_next" },
	}
	for _, case in ipairs(cases) do
		helpers.it("finds " .. case[1] .. " only with the action it holds", function()
			helpers.assert_eq(Source.stores(CONFIG, case[2], case[3]), true)
			helpers.assert_eq(Source.stores(CONFIG, case[2], "vol_up"), false)
		end)
	end

	helpers.it("finds nothing in an absent or malformed section", function()
		for _, config in ipairs({ {}, { gestures = "enter", shortcuts = "enter", mod_combos = "enter" },
			{ shortcuts = { keyboard = "enter" }, mod_combos = { config = "enter" } } }) do
			helpers.assert_eq(Source.stores(config, slot("gestures", "tap_3"), "enter"), false)
			helpers.assert_eq(Source.stores(config, slot("keyboard", "primary_j"), "enter"), false)
			helpers.assert_eq(Source.stores(config, slot("key_combination_chords", "pair_a"), "enter"), false)
		end
		helpers.assert_eq(Source.stores(CONFIG, slot("key_combination_chords", "broken"), "tab_next"), false)
	end)

	helpers.it("takes a workflow step, which stores nothing, as it is", function()
		helpers.assert_eq(Source.stores({}, slot(nil, "step"), "enter"), true)
	end)

	helpers.it("compares a parameterized action's stored parameter", function()
		local tap = slot("gestures", "tap_3")
		local function parameter(section, value) return { section = section, key = "tap_3__open_url", value = value } end
		helpers.assert_eq(Source.stores(CONFIG, tap, "open_url", parameter("gesture_parameters", "https://example.org")), true)
		helpers.assert_eq(Source.stores(CONFIG, tap, "open_url", parameter("gesture_parameters", "https://other.example")), false)
		helpers.assert_eq(Source.stores(CONFIG, tap, "open_url", parameter("action_parameters", "https://example.org")), false)
	end)
end)
