--- tests/unit/hotstrings/engine/expander/test_typed_sum_vectors.lua

--- ==============================================================================
--- MODULE: Typed Sum Vectors (Linux)
--- DESCRIPTION:
--- Replays every shared case of typed_sum.cases.json through the shared rule the
--- daemon calls (hotstrings/engine/matcher/answers/typed_sum.lua) under the Linux runtime, LuaJIT
--- in CI: the macOS expander, the AutoHotkey port and the phone keyboards replay
--- the same file.
--- ==============================================================================

local helpers = require("tests.helpers")
local Json = require("core.text.engine.json")
local Paths = require("core.fs.engine.paths")
local TypedSum = require("hotstrings.engine.matcher.answers.typed_sum")

--- The shared corpus, decoded.
local function corpus()
	local handle = assert(io.open(Paths.shared("tests/corpus/hotstrings/typed_sum.cases.json"), "rb"))
	local text = handle:read("*a")
	handle:close()
	return Json.decode(text)
end

local CORPUS = corpus()
local SumData = require("tests.lua.typed_sum_data")
local NAMES = TypedSum.names(SumData.read)

helpers.describe("typed sums: the shared cases (linux)", function()
	helpers.it("holds cases with and without a result", function()
		local with, without = 0, 0
		for _, vector in ipairs(CORPUS.vectors) do
			-- A null member decodes as absent: no sum.
			if vector.expected == nil then without = without + 1 else with = with + 1 end
		end
		helpers.assert_true(with > 0 and without > 0, string.format("%d with, %d without", with, without))
	end)

	SumData.run_random(helpers)

	for index, vector in ipairs(CORPUS.vectors) do
		helpers.it(string.format("case %d: %q", index, vector.typed), function()
			local decimal_comma = vector.decimal_comma
			if decimal_comma == nil then decimal_comma = CORPUS.defaults.decimal_comma end
			local expected = vector.expected
			helpers.assert_eq(TypedSum.of(vector.typed, decimal_comma, NAMES), expected, "the result")
			local written = expected ~= nil and vector.written or nil
			helpers.assert_eq(TypedSum.written(vector.typed, decimal_comma, NAMES), written, "what is written after « = »")
		end)
	end
end)

require("tests.lua.phone_sums_contract").run(helpers, helpers.driver_root())
