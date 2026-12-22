--- _shared/tests/lua/metrics/hotstring_usage_contract.lua

--- ==============================================================================
--- MODULE: Hotstring Usage Contract
--- DESCRIPTION:
--- Replays _shared/tests/corpus/metrics/hotstring_usage_vectors.json on the
--- shared family rule and usage counter, for both Lua drivers; the Windows twins
--- replay the same file.
--- ==============================================================================

local M = {}

--- Opens a trigger as a vault opens its envelopes.
local function open(stored)
	if stored:find("^broken:") then return "" end
	return (stored:gsub("^sealed:", ""))
end

--- Registers the contract with a driver's test helpers.
--- @param helpers table Test helpers of the driver suite.
--- @param env table { vectors = decoded hotstring_usage_vectors.json }
function M.register(helpers, env)
	local Family = require("metrics.engine.privacy.hotstring_family")
	local Usage = require("metrics.engine.view.hotstring_usage")

	helpers.describe("hotstring usage", function()
		helpers.it("names the family of every group of the corpus", function()
			for _, vector in ipairs(env.vectors.families) do
				helpers.assert_eq(Family.of(vector.group), vector.family, vector.group)
			end
			helpers.assert_eq(Family.of(nil), Family.UNCLASSIFIED, "a group that was not recorded")
		end)

		helpers.it("reads a stored family as itself", function()
			for _, vector in ipairs(env.vectors.families) do
				helpers.assert_eq(Family.of(vector.family), vector.family, vector.family)
			end
		end)

		for _, vector in ipairs(env.vectors.usage) do
			helpers.it("counts: " .. vector.name, function()
				local counter = Usage.new(open)
				for _, row in ipairs(vector.rows) do counter.add(row.trigger, row.group, row.saved) end
				local usage = counter.result()
				helpers.assert_eq(usage.unreadable, vector.expected.unreadable)
				helpers.assert_eq(#usage.rows, #vector.expected.rows)
				for index, expected in ipairs(vector.expected.rows) do
					for _, field in ipairs({ "trigger", "family", "uses", "saved_chars" }) do
						helpers.assert_eq(usage.rows[index][field], expected[field], field)
					end
				end
			end)
		end
	end)
end

return M
