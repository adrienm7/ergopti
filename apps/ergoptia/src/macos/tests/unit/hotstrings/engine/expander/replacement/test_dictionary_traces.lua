--- tests/unit/hotstrings/engine/expander/replacement/test_dictionary_traces.lua

--- ==============================================================================
--- MODULE: Dictionary Help Traces
--- DESCRIPTION:
--- A correction or a completion that was typed leaves one debug record, under
--- the wording the log export recognizes and withholds (log_export.toml).
--- ==============================================================================

local helpers = require("tests.helpers")
local Ledger = require("tests.support.hotstrings.worlds.expander_ledger_world")

local eq = helpers.assert_eq

local function records(w, fragment)
	local found = {}
	for _, line in ipairs(w.lines) do
		if line:find(fragment, 1, true) then found[#found + 1] = line end
	end
	return found
end

helpers.describe("dictionary help: what it records", function()
	helpers.it("records the word corrected and its replacement", function()
		Ledger.with(function(w)
			w.state.buffer = "teh "
			eq(w.expander.try_dictionary_correction({ word = "teh", output = "the", erase = 3,
				section = "fixes" }, " ", 1), true)
			eq(records(w, "Dictionary correction"), { "debug Dictionary correction: 'teh' → 'the'." })
		end)
	end)

	helpers.it("records the letters a completion typed", function()
		Ledger.with(function(w)
			w.state.buffer = "eve"
			eq(w.expander.apply_dictionary_completion({ erase = 3, output = "Events" }, "eve"), true)
			eq(records(w, "Dictionary completion"),
				{ "debug Dictionary completion: typed 'Events' (3 deletion(s))." })
		end)
	end)
end)
