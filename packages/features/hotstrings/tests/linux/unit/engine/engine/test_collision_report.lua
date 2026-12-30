--- tests/unit/hotstrings/engine/engine/test_collision_report.lua

--- ==============================================================================
--- MODULE: Hotstring collision report — Unit Tests (shared module, Linux)
--- DESCRIPTION:
--- Replays the shared collision_report_vectors.json corpus through the shared
--- collision module the catalogue loader logs once per load, then checks the
--- loader's adapter over the matcher's mapping tables. The same corpus runs on
--- macOS (test_collision_report.lua) and Windows (test_collision_report.ahk).
--- ==============================================================================

local helpers = require("tests.helpers")

require("tests.lua.collision_report_contract")(helpers)

local Collisions = require("hotstrings.engine.matcher.collisions")

helpers.describe("shared engine: collision records from the loaded mappings", function()
	helpers.it("names the section, keeps load order and leaves private entries out (hotstring-collision-report)", function()
		local records = Collisions.records_from_mappings({
			{ trigger = "ordi★", replacement = "ordinateur", auto_expand = true, priority = 10,
				group = "french_magickey", section = "abbreviations_everyday" },
			{ trigger = "0612", replacement = "0612345678", auto_expand = true, priority = 10,
				group = "dynamichotstrings", section = "phoneprefixes", is_private = true },
			{ trigger = "ordi★", replacement = "💻", auto_expand = true, priority = 10,
				is_case_sensitive = true, is_case_sensitive_strict = true,
				group = "french_magickey", section = "text_expansion_emojis" },
		})
		helpers.assert_eq(#records, 2, "a private entry never reaches the report")
		helpers.assert_eq(records[2].label, "french_magickey.text_expansion_emojis")
		helpers.assert_true(records[2].exact)
		helpers.assert_eq(Collisions.format(Collisions.detect(records)),
			"Hotstring collisions: 1 overridden, 0 masked; 'ordi★' french_magickey.abbreviations_everyday"
				.. " wins over french_magickey.text_expansion_emojis (order).")
	end)
end)
