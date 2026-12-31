--- common/tests/lua/typed_sum_data.lua

--- ==============================================================================
--- MODULE: Typed Sum Data (tests)
--- DESCRIPTION:
--- Reads the shipped data of the typed sums rule, and declares the test that replays
--- the drawn sums, for the suites of macOS and Linux.
--- ==============================================================================

local M = {}

local Json = require("core.text.engine.json")
local Paths = require("core.fs.engine.paths")
local TypedSum = require("hotstrings.engine.matcher.answers.typed_sum")

--- Reads one shared JSON file.
--- @param path string Below common/.
--- @return table document
function M.read(path)
	local handle = assert(io.open(Paths.shared(path), "rb"))
	local text = handle:read("*a")
	handle:close()
	return assert(Json.decode(text))
end

--- Declares the test of the drawn sums: each result is an exact calculator's.
--- @param helpers table The driver's test helpers.
function M.run_random(helpers)
	helpers.it("random sums give what an exact calculator gives", function()
		local vectors = M.read("tests/corpus/hotstrings/_generated/typed_sum_random.cases.json").vectors
		helpers.assert_true(#vectors > 0, "the file holds sums")
		for _, vector in ipairs(vectors) do
			helpers.assert_eq(TypedSum.of(vector.typed, vector.decimal_comma, TypedSum.names(M.read)), vector.expected, vector.typed)
		end
	end)
end

return M
