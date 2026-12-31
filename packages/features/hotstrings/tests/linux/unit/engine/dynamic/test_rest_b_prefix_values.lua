--- tests/unit/hotstrings/engine/dynamic/test_rest_b_prefix_values.lua

--- ==============================================================================
--- MODULE: Personal Prefix Mappings From Unusual Values (Linux)
--- DESCRIPTION:
--- A value saved in another encoding never gives a mapping with nothing to type,
--- and no text is reserved: whatever a trigger or a value spells, it is mapped.
--- ==============================================================================

local helpers = require("tests.helpers")
local Prefix = require("hotstrings.engine.dynamic.prefix_rules")

--- The `trigger>replacement` rows of a build.
local function rows(info, magic_key)
	local found = {}
	for _, mapping in ipairs(Prefix.build(info, nil, magic_key)) do
		found[#found + 1] = mapping.trigger .. ">" .. mapping.replacement
	end
	return found
end

helpers.describe("personal prefix mappings from unusual values", function()
	helpers.it("registers no empty trigger for a value that is not UTF-8", function()
		local bytes = string.rep("\128", 8)
		local mappings = Prefix.build({ phone_number = bytes, phone_number_clean = bytes,
			social_security_number = bytes, iban = bytes }, nil, "*")
		for _, mapping in ipairs(mappings) do
			helpers.assert_true(mapping.trigger ~= "", "an empty trigger in " .. mapping.section)
		end
	end)

	helpers.it("maps a value and a trigger whatever they spell", function()
		helpers.assert_eq(rows({ iban = "mutated" }, "*"), { "mutate>mutated" })
		helpers.assert_eq(rows({ phone_number = "mu" }, "tated")[1], "mutated>mu")
	end)
end)

return helpers
