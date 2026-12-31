--- common/tests/lua/diagnostics/adapter_errors_behaviour_contract.lua

--- ==============================================================================
--- MODULE: Adapter Errors Behaviour
--- DESCRIPTION:
--- The guard of the generated taxonomy beyond the shared contract: the refusal
--- names the constant and points at the caller, and the guard cannot be peeled
--- off through its metatable.
--- ==============================================================================

return function(helpers)
	local Errors = require("diagnostics._generated.adapter_errors")

	helpers.describe("adapter errors: behaviour", function()
		helpers.it("names the unknown constant and blames the line that read it", function()
			local err = tostring(helpers.assert_throws(function() return Errors.NO_SUCH_ID end))
			helpers.assert_contains(err, "adapter_errors has no constant NO_SUCH_ID")
			helpers.assert_contains(err, "adapter_errors_behaviour_contract.lua:")
		end)

		helpers.it("blames the line that wrote", function()
			local err = tostring(helpers.assert_throws(function() Errors.NEW_ID = "x" end))
			helpers.assert_contains(err, "adapter_errors is read-only")
			helpers.assert_contains(err, "adapter_errors_behaviour_contract.lua:")
		end)

		helpers.it("hides its metatable and holds no raw entry", function()
			helpers.assert_eq(getmetatable(Errors), false)
			helpers.assert_eq(next(Errors), nil)
		end)
	end)
end
