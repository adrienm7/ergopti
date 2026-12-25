--- _shared/tests.lua.core_lifecycle.runner_success_exit_contract.lua

--- ==============================================================================
--- MODULE: The Contract of a Runner's Guarded Exit
--- DESCRIPTION:
--- Registers, on one driver's suite, that its runner refuses a success exit made
--- by a test and lets a failure through.
--- ==============================================================================

local SuccessExit = require("tests.lua.core_lifecycle.runner_success_exit")

--- @param helpers table The driver's test helpers.
return function(helpers)
	helpers.describe("test runner: a script that exits inside a test", function()
		helpers.it("(runner-success-exit) cannot end this very run as green", function()
			helpers.assert_eq(SuccessExit.refusing(), true, "the runner guards its modules")
			for _, status in ipairs({ 0, true }) do
				local ok, failure = pcall(os.exit, status)
				helpers.assert_eq(ok, false)
				helpers.assert_true(tostring(failure):find("success status", 1, true) ~= nil, tostring(failure))
			end
			helpers.assert_eq((pcall(os.exit)), false, "no status is a success")
		end)

		helpers.it("(runner-success-exit) still ends the run when it asks for a failure, and is put back", function()
			local exit, exits = os.exit, {}
			local function native(...) exits[#exits + 1] = { ... } end
			os.exit = native
			local restore = SuccessExit.refuse()
			local passed = pcall(os.exit, 3)
			restore()
			local restored = os.exit
			os.exit = exit
			helpers.assert_eq({ passed, exits, rawequal(restored, native), SuccessExit.refusing() }, { true, { { 3 } }, true, true })
		end)
	end)
end
