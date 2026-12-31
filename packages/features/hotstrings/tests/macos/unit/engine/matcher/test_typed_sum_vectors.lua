--- tests/unit/hotstrings/engine/matcher/test_typed_sum_vectors.lua

--- ==============================================================================
--- MODULE: Typed Sum Vectors (macOS)
--- DESCRIPTION:
--- Replays every case of the shared corpus (typed_sum.cases.json) through the
--- shared rule the macOS keymap calls (hotstrings/engine/matcher/answers/typed_sum.lua): the
--- result and what a computer types after « = ». The AutoHotkey port, the Linux
--- daemon and the phone keyboards replay the same file.
--- ==============================================================================

local helpers = require("tests.helpers")
local json = require("core.text.engine.json")
local Rule = require("hotstrings.engine.matcher.answers.typed_sum")

local handle = assert(io.open(helpers.shared("tests/corpus/hotstrings/typed_sum.cases.json"), "rb"))
local corpus = json.decode(handle:read("*a"))
handle:close()

local SumData = require("tests.lua.typed_sum_data")
local names = Rule.names(SumData.read)

helpers.describe("typed sums: the shared cases (macOS)", function()
	helpers.it("the corpus holds cases, and a default for the decimal comma", function()
		helpers.assert_eq(type(corpus.defaults.decimal_comma), "boolean")
		helpers.assert_true(#corpus.vectors > 0, "the corpus has no case")
	end)

	SumData.run_random(helpers)

	for index, vector in ipairs(corpus.vectors) do
		local decimal_comma = vector.decimal_comma
		if decimal_comma == nil then decimal_comma = corpus.defaults.decimal_comma end
		-- A null `expected` or `written` decodes to an absent member: no sum.
		helpers.it(string.format("(typed-sum %d) %q", index, vector.typed), function()
			helpers.assert_eq(Rule.of(vector.typed, decimal_comma, names), vector.expected, "the result")
			helpers.assert_eq(Rule.written(vector.typed, decimal_comma, names), vector.written, "what is typed after « = »")
		end)
	end
end)

require("tests.lua.phone_sums_contract").run(helpers, helpers.driver_root())
