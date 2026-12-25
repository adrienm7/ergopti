--- tests/unit/apps/test_cloner_chmod_reason.lua

--- ==============================================================================
--- MODULE: App Cloner Launcher Permission Refusal
--- DESCRIPTION:
--- The launcher was written but could not be made executable: the error dialog
--- names that step, never the absent error of the write that succeeded.
--- ==============================================================================

local helpers = require("tests.helpers")
local Core = require("apps.cloner_core")
local Fixture = require("tests.unit.apps.clone_plan")
local with_plan, exists = Fixture.with_plan, Fixture.exists

helpers.describe("App Cloner launcher permission (cloner-chmod-reason)", function()
	helpers.it("names the refused permission and removes the clone", function()
		with_plan(function(plan, root)
			local execute, results = os.execute, nil
			os.execute = function(command)
				if command:find("chmod", 1, true) then return 256 end
				return execute(command)
			end
			local ok, err = pcall(function() results = { Core.write(plan) } end)
			os.execute = execute
			if not ok then error(err, 0) end
			helpers.assert_eq(results, { false,
				"cannot write the launcher: " .. plan.launcher_path .. " could not be made executable" })
			helpers.assert_eq(exists(root), false)
		end)
	end)
end)
