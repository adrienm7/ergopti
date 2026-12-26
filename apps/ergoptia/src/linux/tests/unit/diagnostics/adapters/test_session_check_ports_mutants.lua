--- tests/unit/diagnostics/adapters/test_session_check_ports_mutants.lua

--- ==============================================================================
--- MODULE: Session Health Check Ports Command Lookup (Linux)
--- DESCRIPTION:
--- A command is run only after the program it names was found in the trusted
--- folders.
--- ==============================================================================

local helpers = require("tests.helpers")
local Doubles = require("tests.support.diagnostics.module_doubles")

helpers.describe("session check ports command lookup", function()
	helpers.it("asks for the command's own program, trusted folders only", function()
		local asked = {}
		Doubles.with({
			["core.process.adapters.shell_runner"] = {
				has_command = function(name, trusted)
					asked[#asked + 1] = { name, trusted }
					return false
				end,
			},
			["diagnostics.adapters.bus_query"] = { new = function() return {} end },
			["diagnostics.adapters.setup_check_ports"] = { step_deadline_ms = function() return 8000 end },
		}, { "diagnostics.adapters.session_check_ports" }, function()
			local ports = require("diagnostics.adapters.session_check_ports").new("session")
			ports.run({ "libinput", "list-devices" }, function() end)
		end)
		helpers.assert_eq(asked, { { "libinput", true } })
	end)
end)
