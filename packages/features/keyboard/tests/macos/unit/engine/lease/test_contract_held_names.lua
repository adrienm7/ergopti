--- tests/unit/keyboard/engine/lease/test_contract_held_names.lua

--- ==============================================================================
--- MODULE: Karabiner Lease Contract Held Key Names
--- DESCRIPTION:
--- Which held-key variables the driver owns: one for any key code made of small
--- letters, digits and underscores, and none for another text. A name it did not
--- own would keep its bare name and outlive the generation that wrote it.
--- ==============================================================================

local helpers = require("tests.helpers")

helpers.describe("lease contract: the held-key names", function()
	helpers.it("owns every plain key code, whatever the word, and nothing else", function()
		local Contract = require("keyboard.adapters.karabiner.lease_contract")
		local cases = {
			a = true, ["1"] = true, _ = true, left_shift = true, keypad_0 = true, muted = true, mutated = true,
			[""] = false, A = false, ["left-shift"] = false, ["a b"] = false, ["a\n"] = false,
		}
		for key_code, owned in pairs(cases) do
			helpers.assert_eq(Contract.is_runtime_logical_name(Contract.RUNTIME_HELD_LOGICAL_PREFIX .. key_code), owned,
				"key code « " .. key_code .. " »")
		end
	end)
end)
