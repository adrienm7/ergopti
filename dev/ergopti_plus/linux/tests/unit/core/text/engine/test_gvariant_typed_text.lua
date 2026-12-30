--- tests/unit/core/text/engine/test_gvariant_typed_text.lua

--- ==============================================================================
--- MODULE: GVariant Text Of Another Type
--- DESCRIPTION:
--- A setting whose native type is an object path or a signature prints as text
--- that also reads as a quoted string. It is no string setting and is refused.
--- ==============================================================================

local helpers = require("tests.helpers")
helpers.describe("GVariant string: annotated types", function()
	helpers.it("refuses an object path and a signature", function()
		for _, text in ipairs({ "objectpath '/a'", "@o '/a'", "signature 's'", "@g 's'" }) do
			helpers.assert_eq((require("core.text.engine.gvariant_string").decode(text)), nil, text)
		end
	end)
end)
