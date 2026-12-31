--- common/tests/lua/phone_sums_contract.lua

--- ==============================================================================
--- MODULE: Phone Sums Contract
--- DESCRIPTION:
--- Replays the sums the phone keyboards answer (sum_vectors.json of the shared core)
--- through the rule the Lua drivers type a result with: a sum gives the same result
--- on a phone and on a computer. The Windows suite replays the file through its port.
---
--- FEATURES & RATIONALE:
--- 1. The table names the decimal sign; the computers' rule asks whether it is a comma.
--- ==============================================================================

local M = {}

local RepoRoot = require("core.text.engine.repo_root")
local Json = require("core.text.engine.json")
local TypedSum = require("hotstrings.engine.matcher.answers.typed_sum")

local TABLE = "core/ergopti-core/tests/common/unit/sum_vectors.json"
local COMMA_OF = { [","] = true, ["."] = false }

--- Declares one test per case, and one that the table holds both kinds.
--- @param helpers table The driver's test helpers.
--- @param driver_root string The driver's folder.
function M.run(helpers, driver_root)
	local handle = assert(io.open(driver_root .. "/" .. RepoRoot.id_from_tree("packages", TABLE), "rb"))
	local vectors = assert(Json.decode(handle:read("*a"))).vectors
	handle:close()

	helpers.describe("typed sums: the cases of the phones", function()
		local sums = 0
		local names = TypedSum.names(require("tests.lua.typed_sum_data").read)
		for index, vector in ipairs(vectors) do
			-- A null `expected` decodes to an absent member: no sum.
			if vector.expected ~= nil then sums = sums + 1 end
			helpers.it(string.format("(phone-sum %d) %q, %s", index, vector.text, vector.separator), function()
				local comma = COMMA_OF[vector.separator]
				helpers.assert_eq(type(comma), "boolean", "a decimal sign this contract knows")
				helpers.assert_eq(TypedSum.of(vector.text, comma, names), vector.expected)
			end)
		end
		helpers.it("(phone-sum) the table holds sums and texts that are none", function()
			helpers.assert_true(sums > 0 and sums < #vectors, string.format("%d sums in %d cases", sums, #vectors))
		end)
	end)
end

return M
