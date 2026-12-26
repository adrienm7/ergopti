--- tests/unit/diagnostics/adapters/test_field_probe_ports_callable_query.lua

--- ==============================================================================
--- MODULE: Field Probe Permission Queries (macOS)
--- DESCRIPTION:
--- A privacy query is asked only of a native function; anything else in its
--- place is reported as unknown.
--- ==============================================================================

local helpers = require("tests.helpers")
local World = require("tests.support.diagnostics.field_probe_ports_world")

helpers.describe("field probe permission queries", function()
	helpers.it("answers nothing for a query that is no function", function()
		local asked = 0
		local callable = setmetatable({}, { __call = function() asked = asked + 1; return true end })
		World.with_ports({
			modules = {
				["onboarding.adapters.accessibility_permission"] = {
					is_trusted = function() return true end, bundle_id = function() return "b" end },
				["platform.system.screen_capture"] = { permission_state = function() return "granted" end },
			},
			hs = { eventtap = { isSecureInputEnabled = callable,
				checkKeyboardEventAccess = function() return false end } },
		}, function(ports)
			local facts = ports.permission_facts()
			helpers.assert_nil(facts.secure_input)
			helpers.assert_eq(facts.input_monitoring, false)
		end)
		helpers.assert_eq(asked, 0)
	end)
end)
