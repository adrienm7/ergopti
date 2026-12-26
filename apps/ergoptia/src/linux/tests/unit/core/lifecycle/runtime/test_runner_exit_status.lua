--- tests/unit/core/lifecycle/runtime/test_runner_exit_status.lua

--- ==============================================================================
--- MODULE: A Test Cannot End The Runner As Green
--- DESCRIPTION:
--- Several driver scripts end their own process. Run inside a test, such a script
--- once ended the test runner with status 0 in the middle of its list: the rest
--- never ran and the suite read as green. A failure status still ends the run.
--- ==============================================================================

local helpers = require("tests.helpers")
local RunnerContract = require("tests.runner_contract")

helpers.describe("test runner: a script that exits inside a test", function()
	helpers.it("is a red of its module when it asks for success, and the next module still runs", function()
		local exit, exits = os.exit, {}
		os.exit = function(...) exits[#exits + 1] = { ... } end
		local statuses, ran = { none = {}, zero = { 0 }, success = { true }, failure = { 3 } }, {}
		local ok, attempted, errors = pcall(RunnerContract.load_modules, { "none", "zero", "success", "failure", "last" }, function(name)
			ran[#ran + 1] = name
			if statuses[name] then os.exit(statuses[name][1]) end
		end)
		local restored = os.exit
		os.exit(7)
		os.exit = exit
		helpers.assert_eq({ ok, attempted, ran }, { true, 5, { "none", "zero", "success", "failure", "last" } })
		local red = {}
		for index, failure in ipairs(errors) do
			red[index] = failure.module
			helpers.assert_contains(failure.error, "success status")
		end
		helpers.assert_eq(red, { "none", "zero", "success" })
		helpers.assert_eq(exits, { { 3 }, { 7 } }, "a failure ends the run as before, and the function is put back")
		helpers.assert_type(restored, "function")
	end)
end)

require("tests.lua.core_lifecycle.runner_success_exit_contract")(helpers)
