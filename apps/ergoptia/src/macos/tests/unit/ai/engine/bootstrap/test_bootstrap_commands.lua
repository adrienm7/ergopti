--- tests/unit/ai/engine/bootstrap/test_bootstrap_commands.lua

--- ==============================================================================
--- MODULE: Bootstrap Commands and Locations
--- DESCRIPTION:
--- The boot cleanup is one shell script handed to the system shell, and the
--- App Cloner's Python is looked up where its installer publishes it.
--- ==============================================================================

local helpers = require("tests.helpers")
local Fixture = require("tests.support.ai.bootstrap_unit_fixture")

helpers.describe("bootstrap commands", function()
	helpers.it("run the boot cleanup script through the system shell", function()
		local asked
		Fixture.with_module("ai.engine.bootstrap.boot_cleanup", {
			["ai.engine.api.mlx"] = { DEFAULT_PORT = 3460 },
			["core.process.adapters.shell_runner"] = { spawn = function(executable, arguments)
				asked = { executable = executable, arguments = arguments }
				return { start = function() return true end }
			end },
		}, function(cleanup)
			helpers.assert_eq(cleanup.run_selective_cleanup(function() end), true)
		end)
		helpers.assert_eq(asked.executable, "/bin/sh")
		helpers.assert_eq({ #asked.arguments, asked.arguments[1] }, { 2, "-c" })
		helpers.assert_contains(asked.arguments[2], "3460")
	end)

	helpers.it("look the App Cloner's Python up where its installer publishes it", function()
		local link = require("ai.engine.bootstrap.managed_pyobjc").LINK
		local installer = assert(io.open(helpers.driver_root() .. "ai/engine/ensure-managed-pyobjc.sh", "r"))
		local script = installer:read("*a")
		installer:close()
		local root = assert(script:match('\nROOT="%$HOME/([^"]+)"'))
		helpers.assert_eq(link, "~/" .. root .. "/app-cloner/python3")
		helpers.assert_contains(script, "app-cloner")
	end)
end)
