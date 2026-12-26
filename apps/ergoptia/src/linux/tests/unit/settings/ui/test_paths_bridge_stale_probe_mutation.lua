--- tests/unit/settings/ui/test_paths_bridge_stale_probe_mutation.lua

--- ==============================================================================
--- MODULE: Paths Editor Replaced Page Probe
--- DESCRIPTION:
--- A page probe replaced while the folder picker is open is no longer asked
--- whether the page lives.
--- ==============================================================================

local helpers = require("tests.helpers")
local Fixture = require("tests.unit.settings.ui.paths_bridge_fixture")

helpers.describe("paths editor replaced page probe", function()
	helpers.it("stops consulting a probe the manager replaced", function()
		Fixture.with_bridge(function(bridge, env)
			local state, _, _, context = Fixture.owned()
			local manager, asked = state.webview_manager, 0
			manager.page_current = function() asked = asked + 1; return true end
			local before_replacement
			env.on_pick = function()
				before_replacement = asked
				manager.page_current = function() return true end
				return "/picked"
			end
			local result = Fixture.send(bridge, state, { action = "browse", current = "/a" }, context)
			helpers.assert_eq(result, { picked = false })
			helpers.assert_eq(asked, before_replacement)
		end)
	end)
end)
