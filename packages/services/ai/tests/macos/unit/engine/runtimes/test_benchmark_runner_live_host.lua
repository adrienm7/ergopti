--- tests/unit/ai/engine/runtimes/test_benchmark_runner_live_host.lua

--- ==============================================================================
--- MODULE: Benchmark Runner on its own Host (macOS)
--- DESCRIPTION:
--- Without an injected host the runner uses the operating system adapter, and
--- a broken install names the shared data file that cannot be read.
--- ==============================================================================

local helpers = require("tests.helpers")
local LogFixture = require("tests.support.ai.agt_log_fixture")

local HOST = "ai.adapters.runtime_host"
local RUNNER = "ai.engine.runtimes.benchmark_runner"
local LOGGER = "core.logger.engine.logger"

helpers.describe("benchmark runner without an injected host", function()
	helpers.it("reads the shared data through the system adapter and names a broken file", function()
		helpers.with_fresh_modules({ HOST, RUNNER, LOGGER }, function()
			local logger, lines = LogFixture.new()
			package.loaded[LOGGER] = logger
			local asked = {}
			package.loaded[HOST] = {
				shared_path = function(relative) return relative end,
				read_file = function(path) asked[#asked + 1] = path; return "broken" end,
			}
			local Runner = require(RUNNER)
			local ok, err = pcall(Runner.load_data)
			helpers.assert_eq(ok, false)
			helpers.assert_eq(#asked, 1)
			helpers.assert_contains(tostring(err), "benchmark: " .. asked[1] .. " is missing or malformed")
			helpers.assert_eq(#lines, 0)
		end)
	end)
end)
