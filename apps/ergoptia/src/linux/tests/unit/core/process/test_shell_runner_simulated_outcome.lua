--- tests/unit/core/process/test_shell_runner_simulated_outcome.lua

--- ==============================================================================
--- MODULE: Simulated Command Outcome
--- DESCRIPTION:
--- A stand-in that answers with a boolean gives the outcome of a real command: an
--- error sentence comes with a failure only.
--- ==============================================================================

local helpers = require("tests.helpers")
local ShellRunner = require("core.process.adapters.shell_runner")

--- Runs one checked command over a stand-in with a fixed answer.
--- @param answer boolean
--- @return table outcome { ok, output, message }
local function checked(answer)
	ShellRunner._set_runner(function() return answer end)
	local ran, ok, output, message = pcall(ShellRunner.exec_checked, "true")
	ShellRunner._reset_runner()
	if not ran then error(ok, 0) end
	return { ok = ok, output = output, message = message }
end

helpers.describe("shell runner: a simulated boolean outcome", function()
	helpers.it("carries no error with a success (lua-success-errors)", function()
		helpers.assert_eq(checked(true), { ok = true, output = "" })
	end)

	helpers.it("carries an error with a failure (lua-success-errors)", function()
		helpers.assert_eq(checked(false), { ok = false, output = "", message = "simulated command failure" })
	end)
end)
