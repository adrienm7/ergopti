--- tests/unit/menu/ui/metrics/test_filter_refusals.lua

--- ==============================================================================
--- MODULE: Metrics Privacy Filters, Refused Clicks
--- DESCRIPTION:
--- A privacy filter keeps its tick, and the report names it, when the engine
--- cannot change it; a change that was saved stays when only the menu fails.
--- ==============================================================================

local helpers = require("tests.helpers")
local opened = require("tests.support.metrics.opened_metrics_menu").opened

local FILTERS = {
	filter_private = { "Private filter", "keystats_private_filter_enabled", "set_private_filter_enabled" },
	filter_secure = { "Secure-field filter", "keystats_secure_filter_enabled", "set_secure_field_filter_enabled" },
	filter_sysauth = { "System-auth filter", "keystats_system_auth_filter_enabled",
		"set_system_auth_filter_enabled" },
}

for command, filter in pairs(FILTERS) do
	local label, field, setter = table.unpack(filter)

	helpers.describe("Metrics privacy filter refused: " .. label, function()
		helpers.it("keeps its tick and repaints when the engine cannot change it", function()
			opened({ state = { [field] = true } }, function(world, errors)
				world.engine[setter] = nil
				helpers.assert_eq(world.commands[command](), false)
				helpers.assert_eq({ world.state[field], world.saves, world.updates }, { true, 0, 1 })
				helpers.assert_eq(errors, { label .. " runtime setter is unavailable; state remains unchanged." })
			end)
		end)

		helpers.it("keeps its tick when the engine raises after changing the settings", function()
			opened({ state = { [field] = true } }, function(world, errors)
				local values = {}
				world.engine[setter] = function(value)
					values[#values + 1] = value
					world.state[field] = false
					if value == false then error("modifiers pending") end
				end
				helpers.assert_eq(world.commands[command](), false)
				helpers.assert_eq({ world.state[field], values }, { true, { false, true } })
				helpers.assert_contains(errors[1], label .. " runtime update failed: ")
			end)
		end)

		helpers.it("stays changed when only the repaint fails", function()
			opened({ state = { [field] = true }, ctx = { updateMenu = function() error("menu gone") end } },
				function(world, errors)
					helpers.assert_eq(world.commands[command](), true)
					helpers.assert_eq({ world.state[field], world.saves, #errors }, { false, 1, 1 })
					helpers.assert_contains(errors[1], label .. " menu refresh failed after a committed toggle: ")
				end)
		end)
	end)
end
