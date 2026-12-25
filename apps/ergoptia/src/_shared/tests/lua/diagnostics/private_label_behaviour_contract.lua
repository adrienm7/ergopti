--- _shared/tests/lua/diagnostics/private_label_behaviour_contract.lua

--- ==============================================================================
--- MODULE: Private Label Behaviour
--- DESCRIPTION:
--- The exact placeholder and refusal of the shared name mask.
--- ==============================================================================

return function(helpers)
	local PrivateLabel = require("diagnostics.engine.private_label")

	helpers.describe("private label: behaviour", function()
		helpers.it("answers the literal placeholder", function()
			helpers.assert_eq(PrivateLabel.mask("pack"), "<name>")
		end)

		helpers.it("refuses a non-string, blaming the caller", function()
			for _, bad in ipairs({ false, 1, {} }) do
				local err = tostring(helpers.assert_throws(function() PrivateLabel.mask(bad) end))
				helpers.assert_contains(err, "private_label: the name must be a string")
				helpers.assert_contains(err, "private_label_behaviour_contract.lua:")
			end
		end)
	end)
end
