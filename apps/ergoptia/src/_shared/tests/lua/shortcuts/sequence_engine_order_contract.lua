--- _shared/tests/lua/shortcuts/sequence_engine_order_contract.lua

--- ==============================================================================
--- MODULE: Shortcut Sequence Hook Order Contract
--- DESCRIPTION:
--- The steps a driver must hook come sorted whatever their number: a list of a
--- few keys and a full keyboard alike.
--- ==============================================================================

local M = {}

local Engine = require("shortcuts.engine.sequences.engine")

local ALPHABET = "abcdefghijklmnopqrstuvwxyz"

--- Registers the contract.
--- @param helpers table The suite's test helpers.
function M.register(helpers)
	helpers.describe("shortcut sequence engine: the hooked steps", function()
		helpers.it("(sequence-engine) they are sorted for any number of first keys", function()
			for count = 4, #ALPHABET do
				local bindings, expected = {}, {}
				for index = 1, count do
					local step = "primary_" .. ALPHABET:sub(index, index)
					bindings[index] = { trigger = "seq-" .. step .. "-s", action = "action_" .. index }
					expected[index] = step
				end
				local engine = Engine.new({ bindings = bindings, double_window_ms = 300, step_wait_ms = 1500, unknown = "pass" })
				local steps = {}
				for index, entry in ipairs(engine:first_steps()) do steps[index] = entry.step end
				helpers.assert_eq(steps, expected, count .. " first keys")
			end
		end)
	end)
end

return M
