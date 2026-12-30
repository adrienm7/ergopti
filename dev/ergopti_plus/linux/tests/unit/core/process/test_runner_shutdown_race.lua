--- tests/unit/core/process/test_runner_shutdown_race.lua

--- ==============================================================================
--- MODULE: Process Runner Stopped While It Starts
--- DESCRIPTION:
--- A shutdown that begins while a run is being started refuses that run silently;
--- a clock that cannot be refreshed is still a reported failure.
--- ==============================================================================

local helpers = require("tests.helpers")

--- Runs one program over a clock refresh the test controls.
--- @param refresh function Receives the runner while the run is being started.
--- @return table outcome { dispatched, results, errors }
local function run_with_refresh(refresh)
	local names = { "luv", "core.process.adapters.runner", "core.process.adapters.owned_process" }
	local saved = {}
	for _, name in ipairs(names) do saved[name] = package.loaded[name] end
	local Logger = require("core.logger.engine.shim")
	local saved_error = Logger.error
	local outcome, runner = { results = {}, errors = {} }, nil
	local ran, err = pcall(function()
		package.loaded["luv"] = { update_time = function() refresh(runner) end }
		package.loaded["core.process.adapters.owned_process"] = {
			start = function() error("no child may start") end,
		}
		package.loaded["core.process.adapters.runner"] = nil
		runner = require("core.process.adapters.runner")
		Logger.error = function(_, message, ...) outcome.errors[#outcome.errors + 1] = string.format(message, ...) end
		outcome.dispatched = runner.run("python3", {}, {}, function(result)
			outcome.results[#outcome.results + 1] = result
		end)
		outcome.settled = runner.is_settled()
	end)
	Logger.error = saved_error
	for _, name in ipairs(names) do package.loaded[name] = saved[name] end
	if not ran then error(err, 0) end
	return outcome
end

helpers.describe("process runner: a run refused while it starts", function()
	helpers.it("logs no error when the driver is stopping (lua-success-errors)", function()
		local outcome = run_with_refresh(function(runner) runner.shutdown() end)
		helpers.assert_eq(outcome.dispatched, false)
		helpers.assert_eq(outcome.errors, {})
		helpers.assert_eq(outcome.results, {})
		helpers.assert_eq(outcome.settled, true)
	end)

	helpers.it("reports a clock that cannot be refreshed (lua-success-errors)", function()
		local outcome = run_with_refresh(function() error("clock refused") end)
		helpers.assert_eq(outcome.dispatched, false)
		helpers.assert_eq(#outcome.errors, 1)
		helpers.assert_eq(#outcome.results, 1)
		helpers.assert_eq(outcome.results[1].error, "process supervision could not start")
	end)
end)
