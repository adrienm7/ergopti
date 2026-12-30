--- tests/run.lua

--- ==============================================================================
--- MODULE: Test Runner Entry Point
--- DESCRIPTION:
--- Discovers and executes every Lua test file under tests/unit/ and tests/meta/.
--- Sets `package.path` so requires resolve against both the driver source and
--- the bundled stubs, then walks the test directories recursively, requiring
--- each `test_*.lua` file once.
---
--- USAGE:
---     lua tests/run.lua                  # Run from the hammerspoon driver root
---     lua tests/run.lua --module=meta    # One CI shard (tests/support/module_groups.lua)
---     lua tests/run.lua --files=list.txt # The listed test files (verify-change feature tests)
---
--- The runner exits non-zero when at least one assertion fails so it can be
--- wired into CI without further glue.
--- ==============================================================================

-- Resolve from the existing required native provider before package.path or
-- helper initialization. A POSIX backslash/newline is filename data, not text
-- to normalize or a record boundary returned by a shell command.
local self_path = debug.getinfo(1, "S").source
assert(self_path:sub(1, 1) == "@", "the unit runner needs its native source file")
local native_path, root_error = require("luv").fs_realpath(self_path:sub(2))
assert(type(native_path) == "string" and native_path ~= "", root_error or "the unit runner path could not be resolved")
if package.config:sub(1, 1) == "\\" then native_path = native_path:gsub("\\", "/") end
local driver_root = assert(native_path:match("^(.*)/tests/run%.lua$"), "the unit runner is outside its driver root")

-- The common/ Lua libraries live one level above the HS driver root
-- (i.e. in apps/ergoptia/src/common/). The shims in infra/ need this
-- entry to resolve lib.toml.codec, lib.toml.reader, and lib.toml.writer modules.
local drivers_root  = driver_root:match("^(.*)/[^/]+$") or driver_root
local shared_lua    = drivers_root .. "/common"

-- Search the driver root first (so `require("infra.x")` resolves), then the
-- shared Lua libraries, then tests/ and stubs/. Order matters: hs.lua stub
-- must win over any real hs module that might appear in the path.
package.path = table.concat({
	driver_root .. "/?.lua",
	driver_root .. "/?/init.lua",
	shared_lua  .. "/?.lua",
	shared_lua  .. "/?/init.lua",
	driver_root .. "/tests/?.lua",
	driver_root .. "/tests/?/init.lua",
	driver_root .. "/tests/unit/?.lua",
	driver_root .. "/tests/unit/?/init.lua",
	driver_root .. "/tests/stubs/?.lua",
	package.path,
}, ";")
-- A module that a package mounts comes from the package, not from its copy
-- (common/tests/lua/core/runner_module_roots.lua).
require("tests.lua.core.runner_module_roots").install(drivers_root, "macos")

-- Never let a suite touch the developer's own config.toml, logs or caches: a
-- real HOME is replaced by a scratch directory for this process (see
-- common/tests/lua/core/runner_home.lua). Done before any module resolves a path.
require("tests.lua.core.runner_home").isolate()
-- Production spawns run with poisoned fakes first on PATH: a command that
-- names a program without its absolute path fails the run
-- (common/tests/lua/core/runner_poisoned_path.lua).
require("tests.lua.core.runner_poisoned_path").install(drivers_root)

local helpers = require("tests.helpers")
local shell_quote = require("core.text.engine.utils_core").shell_quote
helpers.initialize_timing()
helpers.warm_timings()
local ModuleIsolation = require("tests.support.module_isolation")
local OnlySelector = require("tests.support.only_selector")
local ModuleGroups = require("tests.support.module_groups")
local Discovery = require("tests.lua.core.runner_discovery")
local RunnerFiles = require("tests.lua.core.runner_files")
local SuccessExit = require("tests.lua.core_lifecycle.runner_success_exit")
local RunnerRedFile = require("tests.lua.core.runner_red_file")

-- --only accepts an exact test module path/name or a historical case-name
-- substring, so one file or behaviour can be re-run from a red message
-- arg is the global Lua args table.
-- --module selects one domain group so CI can shard the suite.
-- --files names a list of test files, the tests of the features a change touches
-- (or ERGOPTI_TEST_FILES, below).
-- --red-file writes which modules are red (runner_red_file.lua).
-- --shuffle runs the modules in the order of a seed (runner_files.lua).
local only_filter = nil
local module_group = nil
local files_list = nil
local red_file = nil
local shuffle_seed = nil
if arg then
	local index = 1
	while index <= #arg do
		local option, value = arg[index]:match("^(%-%-[%w%-]+)=(.*)$")
		local separated = option == nil
		option = option or arg[index]
		if option ~= "--only" and option ~= "--module" and option ~= "--files" and option ~= "--red-file"
			and option ~= "--shuffle" then
			io.stderr:write("tests/run.lua: unknown argument " .. tostring(arg[index]) .. "\n")
			os.exit(2)
		end
		if separated then value = arg[index + 1] end
		if type(value) ~= "string" or value == "" or (separated and value:sub(1, 2) == "--") then
			io.stderr:write("tests/run.lua: " .. option .. " requires a nonempty value\n")
			os.exit(2)
		end
		if option == "--only" then only_filter = value
		elseif option == "--files" then files_list = value
		elseif option == "--red-file" then red_file = value
		elseif option == "--shuffle" then shuffle_seed = value
		else module_group = value end
		index = index + (separated and 2 or 1)
	end
end
-- ERGOPTI_TEST_FILES names the same list as --files: CI passes the Unit rows
-- the change impact plan scoped this way, so the qualified command stays one
-- reviewed line. An argument wins; an empty value means the whole group.
if files_list == nil then
	local listed = os.getenv("ERGOPTI_TEST_FILES")
	if listed ~= nil and listed ~= "" then files_list = listed end
end

-- Inject the hs stub as a global before any test loads source modules
_G.hs = require("tests.stubs.hs")




-- ===================================
-- ===================================
-- ======= 1/ Test Discovery =========
-- ===================================
-- ===================================

local TEST_DIRS = {
	"tests/meta",
	"tests/unit",
}

--- Collects the complete native inventory before narrowing a focused replay.
--- @param directory string Relative test directory.
--- @return table modules Complete discovered module names.
local function discover_tests(directory)
	local modules, detail = Discovery.collect(driver_root, directory)
	assert(modules, detail)
	return modules
end

-- The tests a module keeps in its own folder, under the same names.
local DriverTests = require("tests.lua.core_lifecycle.driver_tests")
DriverTests.install(driver_root)

--- Reads one discovered test module without executing its top-level code.
--- @param module_name string Dotted module name below the driver root.
--- @return string|nil source UTF-8/Lua source, or nil when unreadable.
local function read_test_module_source(module_name)
	local handle = io.open(DriverTests.path(driver_root, module_name), "rb")
	if not handle then return nil end
	local source = handle:read("*a")
	handle:close()
	return source
end





-- =================================
-- =================================
-- ======= 2/ Test Execution =======
-- =================================
-- =================================

helpers.reset_results()

local discovered_modules = {}
for _, dir in ipairs(TEST_DIRS) do
	local modules = discover_tests(dir)
	assert(#modules > 0, "no test modules discovered in " .. dir)
	for _, mod_name in ipairs(modules) do
		discovered_modules[#discovered_modules + 1] = mod_name
	end
end
for _, mod_name in ipairs(DriverTests.kept_names(driver_root)) do
	discovered_modules[#discovered_modules + 1] = mod_name
end
table.sort(discovered_modules)
if module_group then
	local total = #discovered_modules
	discovered_modules = ModuleGroups.select(discovered_modules, module_group)
	assert(#discovered_modules > 0,
		string.format("no test modules discovered for group %q", module_group))
	print(string.format("Module group %q: %d of %d module(s)", module_group, #discovered_modules, total))
end
if files_list then
	local total = #discovered_modules
	discovered_modules = RunnerFiles.select(discovered_modules, files_list)
	print(string.format("--files: %d of %d module(s)", #discovered_modules, total))
end
if shuffle_seed then
	discovered_modules = RunnerFiles.shuffle(discovered_modules, shuffle_seed)
	print("--shuffle=" .. shuffle_seed)
	-- The keys of a table too: Lua draws their order anew in each process (key_order.lua).
	require("tests.lua.runner.key_order").install(shuffle_seed)
end
local modules_to_load, narrowed, case_filter = OnlySelector.select_modules(
	discovered_modules,
	only_filter,
	read_test_module_source
)
helpers.set_only_filter(case_filter)
if only_filter and only_filter ~= "" then
	if case_filter then
		print(string.format("Filtering to test cases matching: %q", case_filter))
	else
		print(string.format("Selecting exact test module: %q", only_filter))
	end
	print(string.format(
		"Focused discovery: %d of %d module(s)%s",
		#modules_to_load,
		#discovered_modules,
		narrowed and " selected before require" or " loaded by safe fallback"
	))
end

local total_modules = 0
local restore_exit = SuccessExit.refuse()
local drop_test_modules = ModuleIsolation.capture_test_library(driver_root, shared_lua)
for _, mod_name in ipairs(modules_to_load) do
	total_modules = total_modules + 1
	drop_test_modules()
	ModuleIsolation.purge(driver_root, shared_lua)
	print(string.format("\n>>> Loading %s", mod_name))
	local ok, err = helpers.measure_module(mod_name, function() return require(mod_name) end)
	if not ok then
		print(string.format("  ! LOAD FAILURE in %s: %s", mod_name, tostring(err)))
		helpers.get_results().failed = helpers.get_results().failed + 1
		local failures = helpers.get_results().failures
		failures[#failures + 1] = {
			name = mod_name, err = tostring(err), kind = "module", module = mod_name,
		}
	end
end

local r = helpers.get_results()
restore_exit()
OnlySelector.require_match(r, case_filter)
print(string.format(
	"\n========================================\nOVERALL RESULTS:\nTotal modules: %d\nPassed tests:  %d\nFailed tests:  %d\n========================================",
	total_modules, r.passed, r.failed
))

RunnerRedFile.publish(red_file, total_modules, r, helpers.timing_failed())

if r.failed > 0 then
	print("\n--- DETAILED FAILURES ---")
	for i, f in ipairs(r.failures) do
		if f.kind ~= "case" then print("  FAIL " .. f.name .. " — " .. f.err) end
		print(string.format(
				"[%d] %s\n    Error: %s\n    replay: lua tests/run.lua --only %s\n",
				i, f.name, f.err, shell_quote(f.kind == "case" and f.name or f.module or f.name)
			))
	end
	os.exit(1)
end
if helpers.timing_failed() then
	io.stderr:write("tests/run.lua: Lua wall timing diagnostics failed\n")
	os.exit(1)
end
print("\n[OK] All Lua unit tests passed.")
os.exit(0)
