--- tests/unit/ai/engine/remote_api/test_remote_without_metrics.lua

--- ==============================================================================
--- MODULE: Remote Predictions Without The Metrics Engine
--- DESCRIPTION:
--- The metrics engine is optional: when it cannot be loaded, an answer still
--- reaches the user and a refusal still reaches the caller.
--- ==============================================================================

local helpers = require("tests.helpers")
local World = require("tests.support.ai.engine.remote_api_world")
local Cases = require("tests.support.ai.engine.remote_api_cases")

local WITHOUT_METRICS = {
	prepare = function()
		package.loaded["metrics.engine"] = nil
		package.preload["metrics.engine"] = function() error("metrics unavailable") end
	end,
}

--- Sends one batch prediction, answers it and returns both callbacks' calls.
local function predict(status, body)
	local succeeded, successes = Cases.recorder()
	local failed, failures = Cases.recorder()
	local preload = package.preload["metrics.engine"]
	local ok, detail = xpcall(function()
		World.with(WITHOUT_METRICS, function(world)
			world.select(Cases.entry("a"))
			world.remote.fetch_batch("typed context", "context", "m", 0.2, 8, 1,
				{ system = "Continue." }, succeeded, failed)
			world.reply(world.last(), status, body)
		end)
	end, debug.traceback)
	package.preload["metrics.engine"] = preload
	if not ok then error(detail, 0) end
	return successes, failures
end

helpers.describe("remote prediction without metrics", function()
	helpers.it("delivers the answer", function()
		local successes, failures = predict(200,
			{ choices = { { message = { content = " and the rest of the sentence" } } } })
		helpers.assert_eq({ #successes, #failures }, { 1, 0 })
	end)

	helpers.it("reports an HTTP refusal", function()
		local successes, failures = predict(500, "")
		helpers.assert_eq({ #successes, #failures }, { 0, 1 })
	end)

	helpers.it("reports an empty completion", function()
		local successes, failures = predict(200, { choices = { { message = { content = "" } } } })
		helpers.assert_eq({ #successes, #failures }, { 0, 1 })
	end)
end)

return true
