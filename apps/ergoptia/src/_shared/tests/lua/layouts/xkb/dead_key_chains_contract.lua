--- _shared/tests/lua/layouts/xkb/dead_key_chains_contract.lua

--- ==============================================================================
--- MODULE: Dead-Key Chains Contract
--- DESCRIPTION:
--- How long `layouts.engine.composer.dead_key_chains` lets the sequences of a layout
--- grow: without limit when its dead keys end, and two keys (or the shortest way in)
--- as soon as a state a key can reach leads back to itself.
--- ==============================================================================

local M = {}

--- The limit of each state for actions given as { id, { state, next, output }... }.
--- An action whose id starts with "un" has no key.
local function limits(direct, list)
	local Chains = require("layouts.engine.composer.dead_key_chains")
	local ids, actions = {}, {}
	for index, action in ipairs(list) do
		ids[index] = action[1]
		local whens = {}
		for position = 2, #action do
			local when = action[position]
			whens[#whens + 1] = { state = when[1], next = when[2], output = when[3] }
		end
		actions[action[1]] = { list = whens }
	end
	return Chains.longest_sequences(direct, ids, actions,
		function(id) return id:sub(1, 2) ~= "un" end, function(text) return text ~= "" and text ~= "\1" end)
end

--- Registers the contract on a driver's test helpers.
--- @param helpers table The driver's test helpers (describe/it/assert_*).
function M.register(helpers)
	helpers.describe("dead-key chains (shared contract)", function()
		helpers.it("sets no limit while every chain ends", function()
			for name, case in pairs({
				["no chain"] = { { "a" }, { { "x", { "a", nil, "1" }, { "a", "", "" } } } },
				["one line"] = { { "a" }, { { "x", { "a", "b" }, { "b", "c" }, { "c", "d" } } } },
				["two ways to one state"] = { { "a" }, { { "x", { "a", "b" }, { "b", "d" } }, { "y", { "a", "c" }, { "c", "d" } } } },
				["two keys for one link"] = { { "a", "b" }, { { "x", { "a", "b" } }, { "y", { "a", "b" } } } },
				["no dead key"] = { {}, { { "x", { "a", "a" } } } },
			}) do
				helpers.assert_nil(limits(case[1], case[2]), name)
			end
		end)

		helpers.it("ignores a loop no key can follow silently", function()
			for name, case in pairs({
				["states never entered"] = { { "x", { "b", "c" }, { "c", "b" } } },
				["an action without a key"] = { { "un1", { "a", "a" } } },
				["a dead key going back to rest"] = { { "x", { "none", "a" }, { "a", "none" } } },
				["an action that types and stays"] = { { "x", { "a", "a", "1" } } },
			}) do
				helpers.assert_nil(limits({ "a" }, case), name)
			end
		end)

		helpers.it("keeps two keys, or the shortest way in, once a chain loops", function()
			for name, case in pairs({
				["a state entering itself"] = { { "a" }, { { "x", { "a", "a" } } }, { a = 2 } },
				["a control character types nothing"] = { { "a" }, { { "x", { "a", "a", "\1" } } }, { a = 2 } },
				["two states"] = { { "a" }, { { "x", { "a", "b" } }, { "y", { "b", "a" } } }, { a = 2, b = 2 } },
				["a loop at the end of a line"] = { { "a" }, { { "x", { "a", "b" }, { "b", "c" }, { "c", "d" }, { "d", "c" } } },
					{ a = 2, b = 2, c = 3, d = 4 } },
				["a long and a short way in"] = { { "a", "e" }, { { "x", { "a", "b" }, { "b", "c" }, { "c", "c" }, { "e", "c" } } },
					{ a = 2, b = 2, c = 2, e = 2 } },
				["an ending beside the loop"] = { { "a", "z" }, { { "x", { "a", "a" }, { "z", "y" }, { "z", "" }, { "never", "a" } } }, { a = 2, y = 2, z = 2 } },
			}) do
				helpers.assert_eq(limits(case[1], case[2]), case[3], name)
			end
		end)
	end)
end

return M
