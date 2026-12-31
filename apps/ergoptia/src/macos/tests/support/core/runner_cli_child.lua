--- tests/support/core/runner_cli_child.lua

--- ==============================================================================
--- MODULE: Bounded Runner CLI Child
--- DESCRIPTION:
--- Executes the actual runner in a fresh process with two synthetic modules.
--- Discovery and reporting are ports; argument parsing, selection and process
--- exit remain production code. An invalid CLI can never start the real suite.
--- ==============================================================================

local root = assert(arg[1], "driver root required")
-- The shared Lua libraries sit beside the driver root, as run.lua resolves them.
local shared = (root:match("^(.*)/[^/]+$") or root) .. "/common"
package.path = root .. "/?.lua;" .. root .. "/?/init.lua;" .. shared .. "/?.lua;" .. package.path
local actual_require = require
local selector = actual_require("tests.support.only_selector")
local groups = actual_require("tests.support.module_groups")
local arguments = {}
for index = 2, #arg do arguments[index - 1] = arg[index] end
local result = { passed = 0, failed = 0, failures = {} }
local filter
local reporter = {
	initialize_timing = function() end,
	warm_timings = function() end,
	reset_results = function() end,
	get_results = function() return result end,
	timing_failed = function() return false end,
	set_only_filter = function(value) filter = value end,
	measure_module = function(name, callback)
		print("CLI_EXECUTED " .. name)
		return pcall(callback)
	end,
}
-- Bound discovery at its current public interface; native bootstrap stays real.
local discovery = {
	collect = function(driver_root, directory)
		assert(driver_root == root, "unexpected fixture driver root")
		local modules = {
			["tests/meta"] = { "tests.meta.test_cli_alpha" },
			["tests/unit"] = { "tests.unit.test_cli_beta" },
		}
		local selected = assert(modules[directory], "unexpected fixture discovery directory: " .. tostring(directory))
		print("CLI_DISCOVERY " .. driver_root .. "/" .. directory)
		return selected
	end,
}

local ports = {
	["tests.helpers"] = reporter,
	["core.text.engine.utils_core"] = { shell_quote = function(value) return value end },
	["tests.support.module_isolation"] = {
		purge = function() end, capture_test_library = function() return function() end end },
	["tests.support.only_selector"] = selector,
	["tests.support.module_groups"] = groups,
	["tests.support.command_lines"] = {},
	["tests.stubs.hs"] = {},
	["tests.lua.core.runner_home"] = { isolate = function() end },
	["tests.lua.core.runner_temporary_folder"] = { isolate = function() end },
	["tests.lua.core.runner_poisoned_path"] = { install = function() return true end },
	["luv"] = actual_require("luv"),
	["tests.lua.core.runner_discovery"] = discovery,
	-- No module keeps a test in this fixture.
	["tests.lua.core_lifecycle.driver_tests"] = { install = function() end, kept_names = function() return {} end },
	-- The --files selection is production code, like argument parsing.
	["tests.lua.core.runner_files"] = actual_require("tests.lua.core.runner_files"),
	["tests.lua.core.runner_red_file"] = actual_require("tests.lua.core.runner_red_file"),
	["tests.lua.core_lifecycle.runner_success_exit"] = actual_require("tests.lua.core_lifecycle.runner_success_exit"),
}
local cases = {
	["tests.meta.test_cli_alpha"] = "alpha sentinel",
	["tests.unit.test_cli_beta"] = "beta sentinel",
}
local environment = setmetatable({
	arg = arguments,
	_G = {},
	package = { path = package.path, config = package.config },
	require = function(name)
		if ports[name] then return ports[name] end
		local case = assert(cases[name], "unexpected fixture module: " .. name)
		if not filter or case:find(filter, 1, true) then result.passed = result.passed + 1 end
		return true
	end,
}, { __index = _G })
assert(loadfile(root .. "/tests/run.lua", "t", environment))()
