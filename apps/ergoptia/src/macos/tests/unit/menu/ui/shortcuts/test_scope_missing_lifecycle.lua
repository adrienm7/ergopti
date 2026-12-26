--- tests/unit/menu/ui/shortcuts/test_scope_missing_lifecycle.lua

--- ==============================================================================
--- MODULE: Regression — a scope never disables a key it was asked to enable
--- DESCRIPTION:
--- The Shortcuts scope applied each built-in key through
--- `(enabled and bindings.enable or bindings.disable)(id)`: without `enable`,
--- restoring the recommended choices switched those keys off.
--- ==============================================================================

local helpers = require("tests.helpers")
local Fixture = require("tests.support.shortcuts_scope_fixture")

helpers.describe("macOS shortcut scope: a missing lifecycle is refused (missing-method-opposite-action)", function()
	helpers.it("never calls disable for a key to enable when enable is missing", function()
		Fixture.run(function(f)
			local enable, disable = f.bindings.enable, f.bindings.disable
			local disabled = {}
			f.bindings.enable = nil
			f.bindings.disable = function(id)
				disabled[#disabled + 1] = id
				return disable(id)
			end
			local called, committed = pcall(f.owner.apply, "recommended")
			f.bindings.enable, f.bindings.disable = enable, disable
			helpers.assert_true(called, tostring(committed))
			helpers.assert_eq(committed, false, "the scope is refused")
			helpers.assert_eq(disabled, {}, "no key is switched off in place of being switched on")
			helpers.assert_eq(f.bindings.is_enabled("wrap_text_if_selected"), true)
		end)
	end)
end)

return true
