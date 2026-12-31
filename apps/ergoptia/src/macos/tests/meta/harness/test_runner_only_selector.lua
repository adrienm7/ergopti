--- tests/meta/harness/test_runner_only_selector.lua

--- ==============================================================================
--- MODULE: Hammerspoon Focused-Test Runner Regression Tests
--- DESCRIPTION:
--- Verifies that the `--only` replay path resolves exact test modules or selects
--- candidate files before Lua requires them, while unknown and dynamic targets
--- fall back to complete discovery so filtering can never hide a real test.
--- ==============================================================================

local helpers = require("tests.helpers")
local OnlySelector = require("tests.support.only_selector")





-- ======================================
-- ======================================
-- ======= 1/ Selection Behaviour =======
-- ======================================
-- ======================================

local MODULES = {
	"tests.unit.test_target",
	"tests.unit.test_dynamic",
	"tests.unit.test_unrelated",
}

local SOURCES = {
	["tests.unit.test_target"] = [[
		helpers.it("focused target case", function() return "target" end)
	]],
	["tests.unit.test_dynamic"] = [[
		for _, suffix in ipairs(vectors) do
			helpers.it("dynamic " .. suffix, function() return suffix end)
		end
	]],
	["tests.unit.test_unrelated"] = [[
		-- focused target case is documentation, not a registered test.
		local fixture = 'helpers.it("focused target case", function() return "doc" end)'
		if os.getenv("SENTINEL") then error("unrelated module loaded") end
		helpers.it("unrelated case", function() return "unrelated" end)
	]],
}

local function load_source(module_name)
	return SOURCES[module_name]
end

--- Replays the production runner in a child process and captures its verdict.
--- @param target string Exact module/path target passed to --only.
--- @return boolean success Whether the child exited successfully.
--- @return string output Combined child stdout/stderr.
local function run_focused_runner(target)
	local root = helpers.driver_root()
	local windows = package.config:sub(1, 1) == "\\"
	local function quote(value)
		value = tostring(value)
		if windows then return '"' .. value:gsub('"', '""') .. '"' end
		return "'" .. value:gsub("'", "'\\''") .. "'"
	end
	local command
	local lua_bin = os.getenv("LUA") or "lua"
	if windows then
		command = "cd /d " .. quote(root:gsub("/", "\\"))
			.. " && " .. lua_bin .. " tests\\run.lua --only " .. quote(target) .. " 2>&1"
	else
		command = "cd " .. quote(root)
			.. " && " .. lua_bin .. " tests/run.lua --only " .. quote(target) .. " 2>&1"
	end
	local pipe = assert(io.popen(command, "r"), "focused runner subprocess must start")
	local output = pipe:read("*a")
	local closed, _, status = pipe:close()
	return closed == true or status == 0, output
end

--- Asserts that an exact module target bypasses case-name filtering.
--- @param target string User-provided `--only` target.
local function assert_exact_module_target(target)
	local selected, narrowed, case_filter = OnlySelector.select_modules(
		MODULES,
		target,
		load_source
	)
	helpers.assert_eq(narrowed, true)
	helpers.assert_eq(#selected, 1)
	helpers.assert_eq(selected[1], "tests.unit.test_target")
	helpers.assert_nil(case_filter,
		"an exact module target must run every registered case in that module")
end

helpers.describe("Hammerspoon --only selects modules before require", function()
	helpers.it("maps an exact POSIX test path to one module", function()
		assert_exact_module_target("tests/unit/test_target.lua")
	end)

	helpers.it("maps an exact Windows test path to one module", function()
		assert_exact_module_target([[tests\unit\test_target.lua]])
	end)

	helpers.it("maps an absolute test path to one module", function()
		assert_exact_module_target(
			"/checkout/apps/ergoptia/src/macos/tests/unit/test_target.lua"
		)
	end)

	helpers.it("maps an exact dotted test module to one module", function()
		assert_exact_module_target("tests.unit.test_target")
	end)

	helpers.it("excludes an unrelated module with load-time side effects", function()
		local selected, narrowed, case_filter = OnlySelector.select_modules(
			MODULES,
			"focused target case",
			load_source
		)
		helpers.assert_eq(narrowed, true)
		helpers.assert_eq(#selected, 2)
		helpers.assert_eq(selected[1], "tests.unit.test_target")
		helpers.assert_eq(selected[2], "tests.unit.test_dynamic")
		helpers.assert_eq(case_filter, "focused target case",
			"a historical case-name filter must remain active after module selection")
	end)

	helpers.it("retains modules whose test names are assembled at load time", function()
		local selected, narrowed, case_filter = OnlySelector.select_modules(
			MODULES,
			"dynamic generated-value",
			load_source
		)
		helpers.assert_eq(narrowed, false,
			"a runtime-generated target needs complete discovery")
		helpers.assert_eq(#selected, #MODULES)
		helpers.assert_eq(case_filter, "dynamic generated-value")
	end)

	helpers.it("falls back to all modules when no source contains the requested case", function()
		local static_modules = { MODULES[1], MODULES[3] }
		local selected, narrowed, case_filter = OnlySelector.select_modules(
			static_modules,
			"runtime-generated-case-42",
			load_source
		)
		helpers.assert_eq(narrowed, false)
		helpers.assert_eq(#selected, #static_modules)
		helpers.assert_eq(selected[1], static_modules[1])
		helpers.assert_eq(selected[2], static_modules[2])
		helpers.assert_eq(case_filter, "runtime-generated-case-42")
	end)

	helpers.it("fails closed for an unknown path-shaped target", function()
		local target = "tests/unit/test_missing.lua"
		local selected, narrowed, case_filter = OnlySelector.select_modules(
			MODULES,
			target,
			load_source
		)
		helpers.assert_eq(narrowed, false)
		helpers.assert_eq(#selected, #MODULES)
		helpers.assert_eq(case_filter, target,
			"an unknown path must remain a case filter so require_match reports it")
		local results = { passed = 0, failed = 0, failures = {} }
		helpers.assert_eq(OnlySelector.require_match(results, target), false)
		helpers.assert_eq(results.failed, 1)
		helpers.assert_eq(results.failures[1].name, "--only " .. target)
	end)

	helpers.it("keeps complete discovery when no --only filter is present", function()
		local selected, narrowed, case_filter = OnlySelector.select_modules(
			MODULES,
			nil,
			load_source
		)
		helpers.assert_eq(narrowed, false)
		helpers.assert_eq(#selected, #MODULES)
		helpers.assert_nil(case_filter)
	end)

	helpers.it("the production runner invokes selection before requiring modules", function()
		local path = helpers.driver_root() .. "tests/run.lua"
		local handle = assert(io.open(path, "rb"))
		local source = handle:read("*a")
		handle:close()
		local select_index = source:find("OnlySelector.select_modules", 1, true)
		local require_index = source:find("helpers.measure_module(mod_name,", 1, true)
		helpers.assert_true(select_index ~= nil, "runner must invoke the focused module selector")
		helpers.assert_true(require_index ~= nil, "runner must retain protected module loading")
		helpers.assert_true(select_index < require_index,
			"module selection must happen before any discovered test module is required")
		local set_filter_index = source:find("helpers.set_only_filter(case_filter)", 1, true)
		helpers.assert_true(set_filter_index ~= nil and select_index < set_filter_index
			and set_filter_index < require_index,
			"the runner must apply the selector's case filter after classifying --only")
		local match_guard_index = source:find("OnlySelector.require_match", 1, true)
		local classified_filter_guard = source:find(
			"OnlySelector.require_match(r, case_filter)",
			1,
			true
		)
		local summary_index = source:find("OVERALL RESULTS", 1, true)
		helpers.assert_true(match_guard_index ~= nil and classified_filter_guard ~= nil
			and summary_index ~= nil
			and match_guard_index < summary_index,
			"only a classified case-name filter may guard zero-test replays")
	end)

	helpers.it("retains isolated measurement and the actual module load failure in the runner loop", function()
		local function compile(text, name, environment)
			if type(loadstring) == "function" then
				local chunk = assert(loadstring(text, name))
				return setfenv(chunk, environment)
			end
			return assert(load(text, name, "t", environment))
		end
		local root = helpers.driver_root()
		local handle = assert(io.open(root .. "tests/run.lua", "rb"))
		local source = handle:read("*a")
		assert(handle:close())
		local first = assert(source:find("for _, mod_name in ipairs(modules_to_load) do\n", 1, true))
		local last = assert(source:find("\nlocal r = helpers.get_results()", first, true))
		local helper_path = root .. "tests/helpers/init.lua"
		local helper_file = assert(io.open(helper_path, "rb"))
		local helper_source = helper_file:read("*a")
		assert(helper_file:close())
		local Timing = require("tests.lua.core.runner_timing")
		local rows, ticks, printed, captures = {}, 0, 0, 0
		-- A separate real helper instance keeps the deliberately failed module out
		-- of the outer test reporter. Only the fixture clock and sink are recorded.
		local helper_environment = setmetatable({
			require = function(name)
				if name ~= "tests.lua.core.runner_timing" then return require(name) end
				return { capture = function(driver)
					helpers.assert_eq(driver, "macos")
					captures = captures + 1
					return Timing.new(driver, function()
						ticks = ticks + 1000000
						return ticks
					end, function(row) rows[#rows + 1] = row end)
				end }
			end,
			print = function() printed = printed + 1 end,
		}, { __index = _G })
		local isolated = compile(helper_source, "@" .. helper_path, helper_environment)()
		helpers.assert_true(not rawequal(isolated, helpers))
		isolated.initialize_timing()
		local sentinel, calls, result = {}, {}, { failed = 0, failures = {} }
		local measured_error
		local environment = {
			modules_to_load = { "tests.unit.recorded_load_failure" },
			total_modules = 0,
			driver_root = "recording-driver",
			shared_lua = "recording-shared",
			ipairs = ipairs,
			pcall = pcall,
			string = string,
			tostring = tostring,
			print = function() end,
			drop_test_modules = function() calls[#calls + 1] = "drop" end,
			ModuleIsolation = { purge = function() calls[#calls + 1] = "purge" end },
			RunnerFiles = { begin = function(name)
				helpers.assert_eq(name, "tests.unit.recorded_load_failure")
				calls[#calls + 1] = "begin"
			end },
			require = function(name)
				helpers.assert_eq(name, "tests.unit.recorded_load_failure")
				calls[#calls + 1] = "require"
				error(sentinel, 0)
			end,
			helpers = {
				get_results = function() return result end,
				measure_module = function(name, callback)
					calls[#calls + 1] = "measure"
					local ok, err = isolated.measure_module(name, callback)
					measured_error = err
					return ok, err
				end,
			},
		}
		compile(source:sub(first, last - 1), "@actual-runner-module-loop", environment)()
		helpers.assert_eq(environment.total_modules, 1)
		helpers.assert_eq(result.failed, 1)
		helpers.assert_eq(#result.failures, 1)
		helpers.assert_eq(result.failures[1].kind, "module")
		helpers.assert_eq(result.failures[1].module, "tests.unit.recorded_load_failure")
		helpers.assert_eq(result.failures[1].err, tostring(sentinel))
		helpers.assert_true(rawequal(measured_error, sentinel), "the actual protected helper must retain error identity")
		helpers.assert_eq(calls, { "drop", "purge", "begin", "measure", "require" })
		helpers.assert_eq(captures, 1)
		helpers.assert_eq(printed, 0, "the isolated helper must not emit a failed outer timing row")
		helpers.assert_eq(#rows, 1)
		helpers.assert_eq(rows[1].kind, "module")
		helpers.assert_eq(rows[1].module, "tests.unit.recorded_load_failure")
		helpers.assert_eq(rows[1].status, "fail")
		helpers.assert_eq(rows[1].elapsed_ms, 1)
		helpers.assert_true(not isolated.timing_failed())
	end)

	helpers.it("accepts an exact source-only module with zero registered cases", function()
		local success, output = run_focused_runner(
			"tests/unit/settings/test_overrides_comment_strip.lua"
		)
		helpers.assert_true(success, output)
		helpers.assert_true(output:find("Focused discovery: 1 of", 1, true) ~= nil,
			"the child runner must load only the exact source-only module")
		helpers.assert_true(output:find("[PASS] test_config_overrides_comment_strip", 1, true) ~= nil,
			"the source-only module's load-time contract must execute")
		helpers.assert_true(output:find("[OK] All Lua unit tests passed.", 1, true) ~= nil)
		helpers.assert_true(output:find("no test case matched", 1, true) == nil,
			"an exact module is not a case-name typo")
	end)

	helpers.it("turns a zero-test focused replay into a failure", function()
		local results = { passed = 0, failed = 0, failures = {} }
		helpers.assert_eq(OnlySelector.require_match(results, "missing behavior"), false)
		helpers.assert_eq(results.failed, 1)
		helpers.assert_eq(#results.failures, 1)
		helpers.assert_true(results.failures[1].err:find("no test case matched", 1, true) ~= nil)
	end)

	helpers.it("leaves unfiltered and genuinely executed results unchanged", function()
		local unfiltered = { passed = 0, failed = 0, failures = {} }
		helpers.assert_eq(OnlySelector.require_match(unfiltered, nil), true)
		helpers.assert_eq(unfiltered.failed, 0)
		local focused = { passed = 1, failed = 0, failures = {} }
		helpers.assert_eq(OnlySelector.require_match(focused, "real case"), true)
		helpers.assert_eq(focused.failed, 0)
	end)

	helpers.it("preserves a source-only module load failure", function()
		local failed_load = {
			passed = 0,
			failed = 1,
			failures = {{name = "source-only load", err = "fixture throw"}},
		}
		helpers.assert_eq(OnlySelector.require_match(failed_load, nil), true)
		helpers.assert_eq(failed_load.failed, 1,
			"exact-module handling must not erase a real load failure")
		helpers.assert_eq(#failed_load.failures, 1)
	end)
end)

require("tests.lua.core.runner_timing_contract").run(helpers)

require("tests.lua.core.runner_home_contract").run(helpers)

require("tests.lua.core.scratch_path_contract").run(helpers)

require("tests.lua.core.runner_replay_contract").run(helpers, "macos")
