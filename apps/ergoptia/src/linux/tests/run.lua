--- apps/ergoptia/src/linux/tests/run.lua

--- ==============================================================================
--- MODULE: Test Runner Entry Point (Linux driver)
--- DESCRIPTION:
--- Discovers and executes every Lua test file under tests/unit/ and tests/meta/.
--- Sets package.path so requires resolve against both the driver source root and
--- the shared Lua libraries, then walks the test directories recursively,
--- requiring each test_*.lua file once.
---
--- USAGE:
---     luajit tests/run.lua          # Run from the linux driver root
---     lua    tests/run.lua          # Works with plain Lua 5.4 as well
---     luajit tests/run.lua --module=infra   # One CI shard (tests/support/module_groups.lua)
---     luajit tests/run.lua --files=list.txt # The listed test files (verify-change feature tests)
---
--- The runner exits non-zero when at least one assertion fails so it can be
--- wired into CI without further glue.
--- ==============================================================================

-- Resolve our own directory so the runner works no matter the cwd.
local self_path = debug.getinfo(1, "S").source:gsub("^@", "")
local tests_dir = assert(self_path:match("^(.*)[/\\]run%.lua$"), "the unit runner needs its tests directory")
local driver_root = assert(loadfile(tests_dir .. "/runner_root.lua"))()

-- The common/ Lua libraries live one level above the linux driver root
-- (i.e. in apps/ergoptia/src/common/).
local drivers_root = driver_root:match("^(.*)/[^/]+$") or driver_root
local shared_lua   = drivers_root .. "/common"

-- Build the package search path: driver root first, then shared libs, then tests/.
package.path = table.concat({
	driver_root .. "/?.lua",
	driver_root .. "/?/init.lua",
	shared_lua  .. "/?.lua",
	shared_lua  .. "/?/init.lua",
	driver_root .. "/tests/?.lua",
	driver_root .. "/tests/?/init.lua",
	package.path,
}, ";")
-- A module that a package mounts comes from the package, not from its copy
-- (common/tests/lua/core/runner_module_roots.lua).
require("tests.lua.core.runner_module_roots").install(drivers_root, "linux")

-- Windows test mode: on a Windows checkout the POSIX layer the Linux driver
-- targets is absent (no HOME, no /tmp, rename cannot replace, no
-- /dev/urandom, no sh). tests/win_compat.lua emulates that layer for the
-- test process only; install() is a no-op anywhere else, so Linux CI is
-- untouched. Loaded BEFORE any test module so every shell-out and every
-- fixture path goes through it.
do
	local ok_mode, mode = pcall(require, "tests.win_compat")
	if ok_mode and mode and type(mode.install) == "function" then
		local ok_install, install_error = pcall(mode.install)
		if not ok_install then
			io.stderr:write("tests/run.lua: windows test mode failed: "
				.. tostring(install_error) .. "\n")
		end
	end
end

-- Never let a suite touch the developer's own config.toml, logs or caches: a
-- real HOME is replaced by a scratch directory for this process (see
-- common/tests/lua/core/runner_home.lua). Done before any module resolves a path.
require("tests.lua.core.runner_home").isolate()
-- LuaJIT draws the same numbers in every process, so two suites running side by
-- side would build the same « random » scratch names and share those files.
do
	local entropy = assert(io.open("/dev/urandom", "rb"))
	local a, b, c, d = assert(entropy:read(4)):byte(1, 4)
	entropy:close()
	math.randomseed(((a % 128) * 256 + b) * 65536 + c * 256 + d)
end
-- Production spawns run with poisoned fakes first on PATH: a command that
-- names a program without its absolute path fails the run
-- (common/tests/lua/core/runner_poisoned_path.lua).
require("tests.lua.core.runner_poisoned_path").install(drivers_root)
-- Real SQLite children get time to finish on a busy host, here and in every Lua
-- process a test starts (tests/support/core/native_patience.lua). Before the
-- first load of the timings reader.
require("tests.support.core.native_patience").export(driver_root .. "/tests/support/core/native_patience.lua")
-- Nor the developer's keyring: the API key store gets an in-memory secret
-- service on every load (tests/support/secret_service_fake.lua).
require("tests.support.secret_service_fake").isolate()
-- A reloaded tray root reloads its section modules with it
-- (tests/support/menu/part_reload.lua).
require("tests.support.menu.part_reload").install()
-- A replaced upvalue is read even by a function compiled before
-- (tests/support/core/upvalue_writes.lua).
require("tests.support.core.upvalue_writes").install()
-- A case that asks what is still held must not find what only compiled code names
-- (tests/support/core/full_collection.lua).
require("tests.support.core.full_collection").install()

-- Install the pure-Lua UTF-8 compatibility shim BEFORE any test module is
-- loaded. LuaJIT 2.x does not bundle Lua 5.3's built-in utf8 library, and
-- several shared modules (metrics/engine/utils.lua, toml_codec, terminators) use
-- utf8.len / utf8.offset / utf8.codes as globals. Without this early install,
-- require("metrics.engine.utils") crashes with "attempt to index global 'utf8' (a
-- nil value)" and every dependent test (pop_utf8, compat.utf8, device_finder)
-- fails before the daemon_smoke test even reaches its compat.utf8 check.
local ok_utf8, compat_utf8 = pcall(require, "core.lifecycle.engine.compat.utf8")
if ok_utf8 and compat_utf8 and compat_utf8.install then compat_utf8.install() end

local helpers = require("tests.helpers")
-- Shipped TOML is read through the native descriptor admission, which looks luv
-- up when it opens a file. Load the timings registry while the genuine backend
-- is installed: fixtures swap package.loaded.luv for a double while requiring
-- the HTTP engine, and a first registry read inside that window read nothing.
require("core.timing.engine.timings")
local shell_quote = require("core.text.engine.utils_core").shell_quote
helpers.initialize_timing()
local RunnerContract = require("tests.runner_contract")
local TEST_MANIFEST = require("tests.test_manifest")
local ModuleGroups = require("tests.support.module_groups")
local RunnerFiles = require("tests.lua.core.runner_files")
local RunnerRedFile = require("tests.lua.core.runner_red_file")

-- --only <substr> / --only=<substr>: run only test cases whose name contains the
-- substring, so a single behaviour can be re-run in isolation.
-- --module <group> / --module=<group>: run one domain group of the manifest, so
-- CI can shard the suite. The groups partition the manifest exactly.
-- --files=<list>: run the listed test files (paths relative to the driver root),
-- the tests of the features a change touches (or ERGOPTI_TEST_FILES, below).
-- --red-file=<path>: write which modules are red (runner_red_file.lua).
-- --shuffle=<seed>: run the modules in the order of a seed (runner_files.lua).
local only_filter = nil
local module_group = nil
local files_list = nil
local red_file = nil
local shuffle_seed = nil
if arg then
	for i = 1, #arg do
		if type(arg[i]) == "string" and arg[i]:match("^%-%-files=") then
			files_list = arg[i]:gsub("^%-%-files=", "")
			if files_list == "" then
				io.stderr:write("tests/run.lua: --files requires a list file\n")
				os.exit(2)
			end
		elseif type(arg[i]) == "string" and arg[i]:match("^%-%-red%-file=.") then
			red_file = arg[i]:gsub("^%-%-red%-file=", "")
		elseif type(arg[i]) == "string" and arg[i]:match("^%-%-shuffle=") then
			shuffle_seed = arg[i]:gsub("^%-%-shuffle=", "")
		elseif arg[i] == "--module" or (type(arg[i]) == "string" and arg[i]:match("^%-%-module=")) then
			if arg[i] == "--module" then
				module_group = arg[i + 1]
			else
				module_group = arg[i]:gsub("^%-%-module=", "")
			end
			if type(module_group) ~= "string" or module_group == "" then
				io.stderr:write("tests/run.lua: --module requires a group name\n")
				os.exit(2)
			end
		elseif arg[i] == "--only" then
			if type(arg[i + 1]) ~= "string" or arg[i + 1] == "" then
				io.stderr:write("tests/run.lua: --only requires a nonempty substring\n")
				os.exit(2)
			end
			only_filter = arg[i + 1]
		elseif type(arg[i]) == "string" and arg[i]:match("^%-%-only=") then
			only_filter = arg[i]:gsub("^%-%-only=", "")
			if only_filter == "" then
				io.stderr:write("tests/run.lua: --only requires a nonempty substring\n")
				os.exit(2)
			end
		end
	end
end
-- ERGOPTI_TEST_FILES names the same list as --files: CI passes the Unit rows
-- the change impact plan scoped this way, so the qualified command stays one
-- reviewed line. An argument wins; an empty value means the whole group.
if files_list == nil then
	local listed = os.getenv("ERGOPTI_TEST_FILES")
	if listed ~= nil and listed ~= "" then files_list = listed end
end
if only_filter and only_filter ~= "" then
	helpers.set_only_filter(only_filter)
	print(string.format("Filtering to test cases matching: %q", only_filter))
end


-- ===================================
-- ===================================
-- ======= 1/ Test Discovery =========
-- ===================================
-- ===================================

local TEST_DIRS = {
	"tests/meta",
	"tests/unit",
}

--- Recursively collects test files through the canonical native directory owner.
--- Discovery preserves native filename bytes independently of optional lfs.
--- @param dir string Directory relative to the driver root.
--- @return table|nil List of dotted module names ready for require.
--- @return string|nil Discovery error.
local function discover_tests(dir)
	local results = {}
	local Directory = require("core.fs.engine.native_directory")
	local ok, failure = pcall(Directory.walk, driver_root .. "/" .. dir, nil, function(path, kind)
		if kind ~= "file" or not path:match("/test_[^/]+%.lua$") then return end
		local relative = path:sub(#driver_root + 2):gsub("%.lua$", "")
		results[#results + 1] = relative:gsub("/", ".")
	end, function(path, message, code)
		error(string.format("cannot discover %s (%s %s)", path, tostring(message), tostring(code)), 0)
	end)
	if not ok then return nil, tostring(failure) end
	return results, nil
end





-- =================================
-- =================================
-- ======= 2/ Test Execution =======
-- =================================
-- =================================

helpers.reset_results()

local discovered_modules = {}
for _, dir in ipairs(TEST_DIRS) do
	local modules, discovery_error = discover_tests(dir)
	if not modules then
		io.stderr:write(string.format("tests/run.lua: discovery failed for %s: %s\n",
			dir, tostring(discovery_error)))
		os.exit(1)
	end
	for _, module_name in ipairs(modules) do discovered_modules[#discovered_modules + 1] = module_name end
end

-- The tests a module keeps in its own folder, under the same names.
local DriverTests = require("tests.lua.core_lifecycle.driver_tests")
DriverTests.install(driver_root)
for _, module_name in ipairs(DriverTests.kept_names(driver_root)) do
	discovered_modules[#discovered_modules + 1] = module_name
end

table.sort(discovered_modules)
local manifest_ok, manifest_error = RunnerContract.audit_manifest(
	discovered_modules,
	TEST_MANIFEST
)
if not manifest_ok then
	io.stderr:write("tests/run.lua: " .. tostring(manifest_error) .. "\n")
	os.exit(1)
end

-- The whole tree is audited against the whole manifest above, so a shard can
-- never hide an undiscovered or unlisted file; only then is the run narrowed.
local modules_to_run = TEST_MANIFEST
if module_group then
	local ok_group, selected = pcall(ModuleGroups.select, TEST_MANIFEST, module_group)
	if not ok_group then
		io.stderr:write("tests/run.lua: " .. tostring(selected) .. "\n")
		os.exit(2)
	end
	modules_to_run = selected
	print(string.format("Module group %q: %d of %d module(s)", module_group, #modules_to_run, #TEST_MANIFEST))
end
if files_list then
	local ok_files, selected = pcall(RunnerFiles.select, modules_to_run, files_list)
	if not ok_files then
		io.stderr:write("tests/run.lua: " .. tostring(selected) .. "\n")
		os.exit(2)
	end
	print(string.format("--files: %d of %d module(s)", #selected, #modules_to_run))
	modules_to_run = selected
end
if shuffle_seed then
	local ok_shuffle, shuffled = pcall(RunnerFiles.shuffle, modules_to_run, shuffle_seed)
	if not ok_shuffle then
		io.stderr:write("tests/run.lua: " .. tostring(shuffled) .. "\n")
		os.exit(2)
	end
	print("--shuffle=" .. shuffle_seed)
	-- The keys of a table too: Lua draws their order anew in each process (key_order.lua).
	require("tests.lua.runner.key_order").install(shuffle_seed)
	modules_to_run = shuffled
end

require("tests.support.core.luv_owners").bind()
-- What is loaded here is what every test file finds, in any order.
local restore_modules = require("tests.lua.core_lifecycle.module_isolation").capture(driver_root, shared_lua)
local total_modules, load_errors = RunnerContract.load_modules(modules_to_run, function(mod_name)
	restore_modules()
	print(string.format("\n>>> Loading %s", mod_name))
	local ok, load_error = helpers.measure_module(mod_name, function() require(mod_name) end)
	if not ok then error(load_error, 0) end
end)
for _, failure in ipairs(load_errors) do
	print(string.format("  ! load error in %s: %s", failure.module, failure.error))
	helpers.get_results().failed = helpers.get_results().failed + 1
	local failures = helpers.get_results().failures
	failures[#failures + 1] = {
		name = failure.module, err = failure.error, kind = "module", module = failure.module,
	}
end

local r = helpers.get_results()
local execution_ok, execution_error = RunnerContract.audit_execution(
	total_modules,
	r.passed,
	r.failed,
	only_filter
)
print(string.format(
	"\n========================================\nOVERALL RESULTS:\nTotal modules: %d\nPassed tests:  %d\nFailed tests:  %d\n========================================",
	total_modules, r.passed, r.failed
))

if not execution_ok then
	io.stderr:write("tests/run.lua: " .. tostring(execution_error) .. "\n")
	os.exit(1)
end

-- No test reached a real notify-send: the sentinel shadows it on PATH
-- (tests/support/notify_send_guard.lua, pinned by its meta test). A notice that
-- reaches the sentinel means a fixture bypassed the notifier seams
-- (tests/support/notice_recorder.lua): the run fails and names each case.
local notices_escaped = require("tests.support.notify_send_guard").report(function(line)
	io.stderr:write("tests/run.lua: " .. line)
end)
-- No test reached a real dialog either: the guard makes the host record the
-- request and exit without a window (tests/support/dialog_host_guard.lua). A
-- dialog that reached it means a fixture left the dialog host unstubbed.
local dialogs_escaped = require("tests.support.dialog_host_guard").report(function(line)
	io.stderr:write("tests/run.lua: " .. line)
end)

RunnerRedFile.publish(red_file, total_modules, r,
	notices_escaped or dialogs_escaped or helpers.timing_failed())

if r.failed > 0 then
	for _, f in ipairs(r.failures) do
		local replay = "luajit tests/run.lua"
		if module_group then replay = replay .. " --module=" .. module_group end
		if f.kind == "case" then replay = replay .. " --only " .. shell_quote(f.name) end
		if f.kind ~= "case" then print("  FAIL " .. f.name .. " — " .. f.err) end
		print(string.format("  - %s : %s\n    replay: %s", f.name, f.err, replay))
	end
	os.exit(1)
end
if notices_escaped or dialogs_escaped then os.exit(1) end
if helpers.timing_failed() then
	io.stderr:write("tests/run.lua: Lua wall timing diagnostics failed\n")
	os.exit(1)
end
os.exit(0)
