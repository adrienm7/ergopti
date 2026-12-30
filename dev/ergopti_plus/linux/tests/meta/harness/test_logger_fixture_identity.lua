--- tests/meta/harness/test_logger_fixture_identity.lua

--- Genuine instrumentation fixtures must not replace another module's logger.
local helpers = require("tests.helpers")
local quote = require("core.text.engine.utils_core").shell_quote

helpers.describe("instrumentation fixture logger ownership", function()
	helpers.it("(logger-fixture-identity) restores aliases and instrumentation after an assertion fails", function()
		local core, shim = package.loaded["core.logger.engine"], package.loaded["core.logger.engine.shim"]
		local instrument = package.loaded["core.logger.engine.perf_counters"]
		local ok, failure = pcall(require("tests.support.core.logger_fixture").with, { "core.logger.engine.perf_counters" }, function()
			package.loaded["core.logger.engine"], package.loaded["core.logger.engine.shim"] = nil, nil
			require("core.logger.engine.shim")
			helpers.load_module("core.logger.engine.perf_counters")
			error("controlled logger fixture failure")
		end)
		helpers.assert_eq(ok, false)
		helpers.assert_contains(failure, "controlled logger fixture failure")
		helpers.assert_true(package.loaded["core.logger.engine"] == core)
		helpers.assert_true(package.loaded["core.logger.engine.shim"] == shim)
		helpers.assert_true(package.loaded["core.logger.engine.perf_counters"] == instrument)
	end)

	for _, scenario in ipairs({
		{ module = "tests.unit.core.logger.test_perf_counters", owned = { "core.logger.engine.perf_counters", "core.fs.engine.paths", "core.text.engine.toml_codec.reader" } },
		{ module = "tests.unit.metrics.engine.perf.test_phase_stats", owned = {
			"metrics.engine.perf.phase_stats", "core.process.adapters.shell_runner", "menu.ui.builder.timed_build", "core.text.engine.toml.reader", "core.logger.engine.boot_profiler",
			"core.logger.engine.perf_counters", "core.text.engine.toml_codec.reader",
		} },
		{ module = "tests.unit.core.lifecycle.test_boot_profiler_summary", owned = { "core.logger.engine.boot_profiler", "metrics.engine.perf.phase_stats" } },
	}) do
		local module_name = scenario.module
		for _, mode in ipairs({ "cold", "warm" }) do
			helpers.it("(logger-fixture-identity) retains captured guard after " .. mode .. " " .. module_name, function()
				local owned = {}
				for _, name in ipairs(scenario.owned) do owned[#owned + 1] = string.format("%q", name) end
				local child = [[
package.path = "./?.lua;./?/init.lua;../_shared/?.lua;../_shared/?/init.lua;" .. package.path
require("tests.lua.core.runner_home").isolate()
require("tests.lua.core_lifecycle.driver_tests").install(require("luv").cwd())
require("core.lifecycle.engine.compat.utf8").install()
if ]] .. string.format("%q", mode) .. [[ == "warm" then require("core.timing.engine.timings") end
local helpers = require("tests.helpers")
helpers.reset_results()
local logger = require("core.logger.engine.shim")
require("ai.ui.menu.config_guard")
local modules = { ]] .. table.concat(owned, ", ") .. [[ }
local previous = {}
for _, name in ipairs(modules) do
    if ]] .. string.format("%q", mode) .. [[ == "warm" then require(name) end
    previous[name] = package.loaded[name]
end
require(]] .. string.format("%q", module_name) .. [[)
for _, name in ipairs(modules) do
    assert(package.loaded[name] == previous[name], "the fixture must restore its owned consumer: " .. name)
end
assert(package.loaded["core.logger.engine"] == logger, "the fixture must restore the original genuine core")
assert(package.loaded["core.logger.engine.shim"] == logger, "the fixture must restore the captured logger identity")
require("tests.unit.menu.llm.test_ai_config_parents")
local result = helpers.get_results()
assert(result.failed == 0, "all actual fixture and retained-click guard assertions must pass")
assert(result.passed > 2, "the actual instrumentation cases and both guard cases must execute")
]]
				local status = os.execute("luajit -e " .. quote(child))
				helpers.assert_true(status == true or status == 0,
					"the actual instrumentation fixture must preserve cached consumer identities")
			end)
		end
	end
end)
