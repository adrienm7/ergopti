--- tests/unit/core/text/toml/test_openstep_plist_surrogates.lua

--- ==============================================================================
--- MODULE: OpenStep Property List Surrogate Pairs
--- DESCRIPTION:
--- Every token that may stand between the two halves of a UTF-16 pair must end
--- the parse. The octal escape was the one that did not: "\Ud83d\101\Ude00" read
--- as the letter followed by the whole emoji, a text the file does not hold.
--- ==============================================================================

local helpers = require("tests.helpers")
local Plist = require("core.fs.engine.openstep_plist")

helpers.describe("openstep plist: surrogate pairs", function()
	helpers.it("joins two adjacent halves", function()
		helpers.assert_eq(Plist.decode([["\Ud83d\Ude00"]]), "\240\159\152\128")
		helpers.assert_eq(Plist.decode([["\101\Ud83d\Ude00\102"]]), "A\240\159\152\128B")
	end)

	for _, between in ipairs({ [[\101]], [[\0]], [[\n]], [[\U0041]], "x" }) do
		helpers.it("refuses a pair split by " .. between, function()
			local value, err = Plist.decode([["\Ud83d]] .. between .. [[\Ude00"]])
			helpers.assert_nil(value)
			helpers.assert_contains(err, "unpaired surrogate")
		end)
	end
end)

return true
