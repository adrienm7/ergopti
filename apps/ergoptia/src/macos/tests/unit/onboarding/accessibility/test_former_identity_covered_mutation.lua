--- tests/unit/onboarding/accessibility/test_former_identity_covered_mutation.lua

--- ==============================================================================
--- MODULE: Former Identity Notice, Component Coverage Port
--- DESCRIPTION:
--- The production `covered` port answers what the runtime owner ports know
--- about an earlier keyboard component: that answer decides whether the
--- component's own message stands in for the permission notice.
--- ==============================================================================

local helpers = require("tests.helpers")

local MODULES = { "onboarding.engine.former_identity_notice", "core.i18n.engine.i18n",
	"diagnostics.adapters.runtime_owner_ports" }

helpers.describe("former identity notices: production coverage port", function()
	helpers.it("answers whether an earlier component is on disk", function()
		helpers.with_fresh_modules(MODULES, function()
			local present = true
			package.loaded["core.i18n.engine.i18n"] = { get = function(key) return key end }
			package.loaded["diagnostics.adapters.runtime_owner_ports"] = {
				earlier_component_present = function() return present end,
			}
			local deps = require("onboarding.engine.former_identity_notice").production_deps()
			helpers.assert_eq(deps.covered(), true)
			present = false
			helpers.assert_eq(deps.covered(), false)
		end)
	end)
end)
