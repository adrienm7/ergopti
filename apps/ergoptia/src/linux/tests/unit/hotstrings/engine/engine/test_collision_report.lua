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

local Collisions = require("hotstrings.engine.matcher.collisions")

--- Reads the shared corpus.
--- @return table corpus
local function load_corpus()
	local path = helpers.driver_root() .. "/../_shared/tests/corpus/hotstrings/collision_report_vectors.json"
	local file = assert(io.open(path, "rb"))
	local raw = file:read("*a")
	file:close()
	return assert(require("core.text.engine.json").decode(raw), "collision_report_vectors.json must be valid JSON")
end

local CORPUS = load_corpus()

helpers.describe("shared engine: the shared collision_report_vectors.json corpus", function()
	helpers.it("the corpus holds vectors (hotstring-collision-report)", function()
		helpers.assert_true(#CORPUS.vectors >= 10, "collision_report_vectors.json must hold its vectors")
	end)

	for _, vector in ipairs(CORPUS.vectors) do
		helpers.it(vector.id .. " (hotstring-collision-report)", function()
			local line, report = Collisions.report(vector.records)
			local expected = vector.expected
			helpers.assert_eq(line or "", expected.line, vector.description)
			helpers.assert_eq(#report.overrides, #(expected.overrides or {}), "override count")
			for i, o in ipairs(expected.overrides or {}) do
				local got = report.overrides[i]
				helpers.assert_eq(got.trigger, o.trigger)
				helpers.assert_eq(got.winner, o.winner)
				helpers.assert_eq(table.concat(got.losers, "|"), table.concat(o.losers, "|"))
				helpers.assert_eq(got.reason, o.reason)
			end
			helpers.assert_eq(#report.masks, #(expected.masks or {}), "mask count")
			for i, m in ipairs(expected.masks or {}) do
				local got = report.masks[i]
				helpers.assert_eq(got.trigger, m.trigger)
				helpers.assert_eq(got.label, m.label)
				helpers.assert_eq(got.hidden, m.hidden)
				helpers.assert_eq(got.hidden_label, m.hidden_label)
			end
		end)
	end
end)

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
