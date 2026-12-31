--- apps/ergoptia/src/linux/tests/helpers.lua

--- ==============================================================================
--- MODULE: Test Helpers (Linux driver)
--- DESCRIPTION:
--- Shared utilities for the Linux driver test suite — path resolution,
--- lightweight assertions, and a minimal describe/it layer usable under plain
--- LuaJIT with the native luv wall-clock provider.
---
--- FEATURES & RATIONALE:
--- 1. Timed runner: works under LuaJIT 2.x with native luv.hrtime;
---    the describe/it API mirrors the Hammerspoon helpers so test files are
---    easy to port between drivers.
--- 2. Per-test isolation: load_module() wipes the package cache before
---    requiring so module-level state resets between test cases.
--- 3. Discoverable assertions: assert_eq and friends produce diff-style error
---    messages with pretty-printed values; table contents are shown inline,
---    not as opaque `table: 0x...` pointers.
--- 4. Each assertion captures the test's own file:line so a CI failure log
---    points straight at the failing line without grep.
--- ==============================================================================

local M = {}

-- A test file run on its own, without tests/run.lua, still loads these helpers
-- first: isolating here keeps its logs and config away from the account's own
-- home. Idempotent, the runner already isolated.
require("tests.lua.core.runner_home").isolate()
-- Production code names programs through the trusted resolver. Here a double
-- answers path() with /usr/bin/<name> wherever the host has that file, or has
-- no such program, so command texts are the same on every glibc distribution;
-- a host that keeps the program elsewhere (Alpine's /bin/mktemp, NixOS) gets
-- its own trusted answer, since a fixture's command actually runs it. has()
-- asks the host's own trusted lookup; M.with_available_programs declares
-- which programs a fixture has.
-- Its init accepts the daemon entry's own call, which the boot tests run
-- in-process. The real lookup is covered by
-- tests/unit/core/process/test_system_commands.lua.
local system_commands_double = package.preload["core.process.engine.system_commands"]
	and package.preload["core.process.engine.system_commands"]()
-- A private reload of these helpers keeps the double already installed: a
-- second table would read as a double the reloading module left behind.
system_commands_double = system_commands_double or (function()
	-- Which names a fixture reports present; nil means the host's own answer.
	local available = nil
	-- Name -> the test-owned program the host answer gives instead: the
	-- notify-send sentinel, which lives outside the trusted folders, so no host
	-- lookup could ever find it while a host notify-send would be the real one.
	local substitutes = {}
	-- A real resolver over the host's file system, for has(): a fixture that
	-- runs sqlite3 or python3 needs to know whether the host has it, as the
	-- daemon would, and for path() where the host has no /usr/bin/<name>.
	-- Built once, with its own copies of the native functions, so a fixture
	-- that replaces luv's file calls cannot answer or refuse for the host.
	local host_stat = nil
	local host = assert(loadfile(debug.getinfo(1, "S").source:gsub("^@", ""):match("^(.*)/tests/helpers%.lua$")
		.. "/core/process/engine/system_commands.lua"))()
	do
		local luv = require("luv")
		local fs_realpath, fs_stat = luv.fs_realpath, luv.fs_stat
		local deps = host.production_deps()
		deps.realpath = function(path) return (fs_realpath(path)) end
		deps.stat = function(path)
			local stat = fs_stat(path)
			if type(stat) ~= "table" then return nil end
			return { type = stat.type, uid = stat.uid, mode = stat.mode }
		end
		host_stat = deps.stat
		host.init(deps)
	end
	local function host_has(name) return host.has(name) end
	-- name -> the text path() answers, fixed at its first request.
	local answers = {}
	local function answer(name)
		if answers[name] == nil then
			local usr_bin = "/usr/bin/" .. name
			local stat = host_stat(usr_bin)
			local executable = type(stat) == "table" and stat.type == "file" and stat.mode % 2 == 1
			answers[name] = (not executable and name:match("^[%w][%w._+%-]*$") and host.resolve(name)) or usr_bin
		end
		return answers[name]
	end
	local ABSENT_DIR = "/nonexistent"
	-- has() needs a fixture's explicit true; path() and resolve() refuse only
	-- its explicit false, so the commands a fixture never mentions keep their
	-- /usr/bin texts.
	local function present(name)
		if available == nil then return substitutes[name] ~= nil or host_has(name) end
		return available(name, "has") == true
	end
	local function declared_absent(name) return available ~= nil and available(name, "path") == false end
	return {
		init = function(deps)
			if type(deps) ~= "table" then error("system_commands.init: deps must be a table", 2) end
		end,
		production_deps = function() return {} end,
		resolve = function(name)
			if type(name) ~= "string" or not name:match("^[%w][%w._+%-]*$") then
				error("system_commands.resolve: invalid program name " .. tostring(name), 2)
			end
			if declared_absent(name) then return nil, "absent in this fixture" end
			return substitutes[name] or answer(name)
		end,
		has = function(name) return present(name) end,
		path = function(name)
			if declared_absent(name) then error("system_commands: no trusted " .. tostring(name) .. ": absent in this fixture", 2) end
			return substitutes[name] or answer(name)
		end,
		-- The shipped rule over this double's answers: a program a fixture declares
		-- absent is named in the folder that never exists.
		ABSENT_DIR = ABSENT_DIR,
		fill = function(text)
			local command = text:gsub("@{([%w][%w._+%-]*)}", function(name)
				if declared_absent(name) then return ABSENT_DIR .. "/" .. name end
				return substitutes[name] or answer(name)
			end)
			if command:find("@{", 1, true) then error("system_commands.fill: malformed program marker in " .. text, 2) end
			return command
		end,
		_reset = function() end,
		--- Test seam: the host's own path of a program, whatever a fixture declares.
		--- @param name string Program name.
		--- @return string path
		_host_path = function(name) return answer(name) end,
		--- Test seam: whether a fixture's availability is still set.
		--- @return boolean
		_availability_set = function() return available ~= nil end,
		--- Test seam: which names are present; nil restores the host's answer.
		--- @param predicate function|nil (name, question) -> true (present), false (absent) or nil
		---   (unstated); question is "has" for a probe, "path" for a command being built.
		_set_available = function(predicate) available = predicate end,
		--- Test seam: answers a program with a test-owned file wherever the host
		--- answer would apply, so a guard sentinel is what a case runs.
		--- @param name string Program name.
		--- @param path string Absolute path of the substitute.
		_substitute = function(name, path)
			if type(name) ~= "string" or type(path) ~= "string" or path:sub(1, 1) ~= "/" then
				error("system_commands double: a substitute needs a name and an absolute path", 2)
			end
			substitutes[name] = path
		end,
	}
end)()
-- Loaded and preloaded: the runner purges driver modules between test files,
-- and a purged name must come back as this double, never the uninitialised
-- module.
package.loaded["core.process.engine.system_commands"] = system_commands_double
package.preload["core.process.engine.system_commands"] = function() return system_commands_double end
-- The fixtures read the French catalogue whatever the session language says
-- (tests/support/core/session_language.lua); helpers load once per test process.
require("tests.support.core.session_language").install()
-- No fixture may show a real desktop notification: each case resolves the
-- notifier to a recorder (tests/support/notice_recorder.lua), and a notice that
-- still reaches notify-send hits a sentinel that fails the run
-- (tests/support/notify_send_guard.lua).
local NotifySendGuard = require("tests.support.notify_send_guard")
if NotifySendGuard.install() then
	-- The resolver never reads PATH, so the sentinel first on PATH is only what
	-- children run once the resolver itself answers notify-send with it.
	system_commands_double._substitute("notify-send", NotifySendGuard.dir() .. "/notify-send")
end
-- No fixture may open a real dialog either: a dialog host started from a test
-- records its case and exits without a window, which fails the run
-- (tests/support/dialog_host_guard.lua).
local DialogHostGuard = require("tests.support.dialog_host_guard")
DialogHostGuard.install()
local NoticeRecorder = require("tests.support.notice_recorder")
NoticeRecorder.install()

-- Value formatting and stack-trace helpers shared with macOS (single source of truth).
local fmt = require("tests.lua.format")
local _timing = nil
local _current_module = nil
M.inspect = fmt.inspect
M.deep_equal = fmt.deep_equal

-- fail_msg closure: skip this helpers file when resolving test file:line.
local _fail_msg = fmt.fail_msg_for("helpers%.lua$")


-- ===================================
-- ===================================
-- ======= 1/ Path Resolution ========
-- ===================================
-- ===================================

--- Source text in which each generated config-key reference reads as the quoted string it
--- stands for, for tests that scan driver source for the literal a call passes. A name the
--- generated tables do not hold is left as written, so the scan still refuses it.
--- @param text string Lua source text.
--- @return string expanded
function M.expand_config_keys(text)
	local keys = require("settings._generated.keys")
	local function resolve(whole, root_table, name)
		local found, tbl = pcall(function() return keys[root_table] end)
		if not found then return whole end
		local ok, value = pcall(function() return tbl[name] end)
		return ok and type(value) == "string" and string.format("%q", value) or whole
	end
	text = text:gsub('require%("settings._generated.keys"%)%.(%u+)%.([%u%d_]+)', function(root_table, name)
		return resolve('require("settings._generated.keys").' .. root_table .. "." .. name, root_table, name)
	end)
	return (text:gsub("ConfigKeys%.(%u+)%.([%u%d_]+)", function(root_table, name)
		return resolve("ConfigKeys." .. root_table .. "." .. name, root_table, name)
	end))
end

--- Returns the absolute path of the Linux driver root (no trailing slash).
--- @return string Absolute path.
function M.driver_root()
	local src = debug.getinfo(1, "S").source
	if src:sub(1, 1) == "@" then src = src:sub(2) end
	-- src is .../tests/helpers.lua — go one dir up.
	local tests_dir = src:match("^(.*)[/\\\\]helpers%.lua$") or "."
	return (tests_dir:match("^(.*)[/\\\\]tests$") or tests_dir):gsub("\\\\", "/")
end

-- Top-level folders of the driver's production Lua, read once per process.
local _production_heads = nil

--- True when `name` is a module of this driver's production code: its first
--- segment is a top-level folder holding the driver's Lua (tests/ excluded),
--- and it does not resolve to a shared module. The folders come from the tree,
--- never from a list of their names, so a package.loaded sweep through this
--- predicate keeps covering a module that moves to another folder; a stub a
--- test placed under such a name is covered too.
--- @param name any A package.loaded key.
--- @return boolean
function M.is_driver_module(name)
	if type(name) ~= "string" then return false end
	if not _production_heads then
		local root = (M.driver_root():gsub("[/\\]$", ""))
		local paths, detail = require("tests.lua.core.runner_discovery").files(root, function(file)
			return file:match("%.lua$") ~= nil
		end, { tests = true })
		assert(paths, detail)
		local heads = {}
		for _, path in ipairs(paths) do
			local head = path:sub(#root + 2):match("^([^/\\]+)[/\\]")
			if head then heads[head] = true end
		end
		-- An empty inventory is no evidence: a sweep over it would clear nothing.
		assert(next(heads), "no production folder under " .. root)
		_production_heads = heads
	end
	local head = name:match("^([%w_]+)%.")
	if not head or not _production_heads[head] then return false end
	local file = package.searchpath(name, package.path)
	return not (file and file:gsub("\\", "/"):find("/common/", 1, true))
end

-- Production sources, read once per process: the tree is never mutated by a test.
local _production_sources = nil

--- Loads (once) every production Lua file under the driver root, tests/ excluded.
--- @return table bodies
local function production_sources()
	if _production_sources then return _production_sources end
	local paths, detail = require("tests.lua.core.runner_discovery").files(M.driver_root(), function(name)
		return name:match("%.lua$") ~= nil
	end, { tests = true })
	assert(paths, detail)
	local bodies = {}
	for _, path in ipairs(paths) do
		local handle = assert(io.open(path, "rb"))
		bodies[#bodies + 1] = assert(handle:read("*a"))
		assert(handle:close())
	end
	-- An empty inventory is no evidence: left uncached, the caller's floor refuses it.
	if #bodies > 0 then _production_sources = bodies end
	return bodies
end

--- The ONE production file containing `symbol` (the Linux twin of the macOS
--- helper of the same name). A source invariant names a declaration unique to
--- its file, never the file's path, so the module can move or split without
--- turning the invariant into a path error.
--- @param symbol string A string unique to the file being asked for.
--- @return string|nil body, string|nil err Body, or nil plus why.
function M.read_driver_unit(symbol)
	if type(symbol) ~= "string" or symbol == "" then
		return nil, "read_driver_unit() needs a symbol to look for"
	end
	local matches = {}
	for _, body in ipairs(production_sources()) do
		if body:find(symbol, 1, true) then matches[#matches + 1] = body end
	end
	if #matches == 0 then return nil, string.format("no production file contains %q", symbol) end
	if #matches > 1 then
		return nil, string.format("%d production files contain %q; name a symbol unique to one file",
			#matches, symbol)
	end
	return matches[1]
end

--- The source of a production module, resolved from its module name through
--- package.searchpath exactly as require would find it, so a test listing
--- several modules names them as the code does, never by a driver path.
--- @param module_name string Dotted module name, e.g. "core.network.adapters.http_client".
--- @return string|nil body, string|nil err Body, or nil plus why.
function M.read_module_source(module_name)
	local path, missing = package.searchpath(module_name, package.path)
	if not path then return nil, missing end
	local handle, open_error = io.open(path, "rb")
	if not handle then return nil, open_error end
	local body = handle:read("*a")
	handle:close()
	return body
end

--- Finds a driver module's file by its module name, as require would.
--- @param name string Module name.
--- @return string|nil path nil when the driver holds no such module.
function M.driver_module_path(name)
	local root = M.driver_root()
	return package.searchpath(name, root .. "/?.lua;" .. root .. "/?/init.lua")
end

--- Returns the tray root's source followed by every section module it binds.
--- menu/ui/builder/builder.lua binds each section builder from its own
--- ui/menu/menu_<section>.lua; a test that looks for a builder's code by text
--- finds it in whichever of these files now holds it.
--- @return string The root's text, then each module it or a part binds, in binding order.
function M.read_menu_source()
	local root = M.driver_root()
	local search = root .. "/?.lua;" .. root .. "/?/init.lua"
	local function read(path)
		local handle = assert(io.open(path, "rb"))
		local text = assert(handle:read("*a"))
		assert(handle:close())
		return text
	end
	-- A part may bind another part (the dialogs), which the root no longer names.
	-- The sections live in their features' folders: each is found by its module
	-- name; a menu module outside the driver (a shared one) is not a section.
	local texts, seen, index = { read(assert(package.searchpath("menu.ui.builder.builder", search))) }, {}, 1
	while texts[index] do
		for name in texts[index]:gmatch('require%("([%w_%.]*menu[%w_%.]*)"%)') do
			local path = not seen[name] and package.searchpath(name, search)
			seen[name] = true
			if path then texts[#texts + 1] = read(path) end
		end
		index = index + 1
	end
	return table.concat(texts, "\n")
end


-- =====================================
-- =====================================
-- ======= 2/ Module Loader ============
-- =====================================
-- =====================================

--- Loads a module after wiping the package cache so state resets between tests.
--- @param module_name string Dotted Lua module name to require.
--- @return any The module's return value.
function M.load_module(module_name)
	local previous = package.loaded[module_name]
	package.loaded[module_name] = nil
	local ok, result = pcall(require, module_name)
	if not ok then
		-- LuaJIT leaves an error sentinel after a failed require. Restore the
		-- original entry so later tests can still load this module normally.
		package.loaded[module_name] = previous
		error(result, 0)
	end
	return result
end

--- Loads a fresh instance of a module by name and leaves the package cache as
--- it found it, as dofile on its path would, so a test can run private copies
--- without naming the file a move would break.
--- @param module_name string Dotted Lua module name to load.
--- @return any The module's return value.
function M.fresh_module(module_name)
	local cached = package.loaded[module_name]
	package.loaded[module_name] = nil
	local ok, result = pcall(require, module_name)
	package.loaded[module_name] = cached
	if not ok then error(result, 0) end
	return result
end

--- Loads a fresh module with one dependency explicitly present or unavailable.
--- Restores the dependency cache and preload even when the module raises.
--- @param module_name string Module whose captured dependency is under test.
--- @param dependency_name string Dependency to isolate while loading.
--- @param dependency any Dependency value, or false to refuse its require.
--- @return any The module's return value.
function M.load_module_with_dependency(module_name, dependency_name, dependency)
	local loaded = package.loaded[dependency_name]
	local preload = package.preload[dependency_name]
	package.loaded[dependency_name] = nil
	package.preload[dependency_name] = function()
		if dependency == false then error("fixture dependency unavailable: " .. dependency_name) end
		return dependency
	end
	local ok, result = pcall(M.load_module, module_name)
	package.loaded[dependency_name] = loaded
	package.preload[dependency_name] = preload
	if not ok then error(result, 0) end
	return result
end


-- ==================================
-- ==================================
-- ======= 3/ Assertions ============
-- ==================================
-- ==================================

--- Convenience aliases to the shared format module (single source of truth).
--- deep_equal is used by assert_eq and is also available to test files.
local deep_equal = fmt.deep_equal

-- The seven assertions come from common/tests/lua/assertions.lua. Both drivers
-- carried their own copy: six of the seven bodies were byte-identical once
-- whitespace was normalised, and the seventh differed by a single COMMENT line.
-- Two copies of an assertion library is two places for a fix to land in one of,
-- and every other test's credibility rests on these.
--
-- fail_msg is injected because it is the one genuinely per-driver part: it skips
-- the stack frames belonging to THIS file so a failure reports the caller's line.
local _assertions = require("tests.lua.assertions").build("helpers%.lua$", fmt)
M.assert_eq        = _assertions.assert_eq
M.assert_true      = _assertions.assert_true
M.assert_nil       = _assertions.assert_nil
M.assert_not_nil   = _assertions.assert_not_nil
M.assert_type      = _assertions.assert_type
M.assert_contains  = _assertions.assert_contains
M.assert_throws    = _assertions.assert_throws

--- Extracts a supervised native script without mistaking caller data for code.
--- Native doubles inspect this command line, while data keeps a separate fd.
--- @param command string Captured native command.
--- @return string Actual script, or the unchanged command when there is no script.
function M.openssl_script_command(command)
	local header = command:match("^([^\n]*)") or ""
	if not header:match("^bash %-o pipefail") then return command end
	local token = header:match("<<'([%w_]+)'")
	if not token then return command end
	return command:match("\n(.-)\n" .. token .. "\n") or command
end

--- Replies with the terminal OpenSSL receipt requested by a composed command.
--- Recording native doubles use the same wire shape as the actual shell;
--- unrelated commands retain their original stdout without an invented frame.
--- @param command string Composed native command.
--- @param output string Simulated stdout bytes.
--- @param status number|string|boolean|nil Zero by default; false omits the receipt.
--- @return string Native stdout including the requested terminal frame.
function M.openssl_stdout_receipt(command, output, status)
	local prefix = command:match("ERGOPTI_OPENSSL_EXIT_STATUS_[%w_]+=")
	if prefix and status ~= false then return output .. "\n" .. prefix .. tostring(status or 0) .. "\n" end
	return output
end

--- The staging path the native TOML writer and the store use for a destination:
--- named after this process (CFD-1, core/lifecycle/engine/stage_owner.lua).
--- @param path string Destination path.
--- @return string stage
function M.stage_path(path)
	return require("core.lifecycle.engine.stage_owner").stage_path(path)
end

--- Hands one admitted regular source to stdio on its own path name.
--- Production reads TOML through a pinned /proc/self/fd alias, which a test's
--- io.open double keyed on the path never sees. Native classification still
--- runs first, so a FIFO or a missing file keeps its real receipt; only the
--- stream of an admitted regular file is reopened by name for the double.
--- A virtual path and its staging exist only inside the double, so both skip
--- native admission while keeping the double's own write/close/remove receipts.
--- Physical staging image checks belong to the native file integration tests.
--- @param path string Exact source path the test's io.open double recognises.
--- @param virtual boolean|nil True when no file exists on disk at that path.
--- @return function restore Reinstates the native admission.
function M.route_source_through_stdio(path, virtual)
	local Reader = require("core.fs.engine.regular_file_reader")
	local native = Reader.open
	local Writer, native_write
	if virtual then
		Writer = require("core.fs.engine.regular_file_writer"); native_write = Writer.open
		Writer.open = function(candidate, mode)
			if candidate ~= M.stage_path(path) or mode ~= "wx" then return native_write(candidate, mode) end
			local stream, detail, errno = io.open(candidate, "w")
			return stream, detail, errno, function() return os.remove(candidate) end, function() return true end
		end
	end
	Reader.open = function(candidate)
		if virtual and candidate == path then return io.open(candidate, "r") end
		local stream, detail, errno = native(candidate)
		if candidate ~= path or not stream then return stream, detail, errno end
		assert(stream:close(), "admitted source stream must close before stdio reopens it")
		return io.open(candidate, "r")
	end
	return function()
		Reader.open = native
		if Writer then Writer.open = native_write end
	end
end












-- ===================================
-- ===================================
-- ======= 4/ Mini Test Runner =======
-- ===================================
-- ===================================

local _suite_results = { passed = 0, failed = 0, failures = {} }
-- When set (via --only), M.it runs only tests whose name contains this substring.
local _only_filter = nil
-- Optional setup function run before each test in the current describe block.
local _before_each_fn = nil

--- Declares a test suite (analogous to busted's describe).
--- @param name string Suite name printed in the output.
--- @param fn   function Suite body that calls it().
function M.describe(name, fn)
	print(string.format("\n=== %s ===", name))
	local prev_before_each = _before_each_fn
	_before_each_fn = nil
	local ok, err = pcall(fn)
	_before_each_fn = prev_before_each
	if not ok then
		print(string.format("  ! suite error: %s", tostring(err)))
		_suite_results.failed = _suite_results.failed + 1
		_suite_results.failures[#_suite_results.failures + 1] = {
			name = name, err = tostring(err), kind = "suite", module = _current_module,
		}
	end
end

--- Registers a function to run before each subsequent it() in the current
--- describe block. Reset when the describe exits.
--- @param fn function Setup function.
function M.before_each(fn)
	_before_each_fn = fn
end

--- Declares a single test case (analogous to busted's it).
--- @param name string Test name printed in the output.
--- @param fn   function Test body.
function M.it(name, fn)
	-- --only <substr>: run only tests whose name contains the filter (plain
	-- substring) so one behaviour can be re-run in isolation.
	if _only_filter and not string.find(name, _only_filter, 1, true) then return end
	local ok, err
	NotifySendGuard.enter_case(tostring(_current_module) .. " :: " .. name)
	DialogHostGuard.enter_case(tostring(_current_module) .. " :: " .. name)
	NoticeRecorder.begin_case(M.is_fixture_double)
	if _timing then
		ok, err = _timing.case(name, fn, _before_each_fn, _only_filter, _current_module)
	else
		ok, err = pcall(function()
			if _before_each_fn then _before_each_fn() end
			fn()
		end)
	end
	NoticeRecorder.end_case()
	NotifySendGuard.enter_case(tostring(_current_module) .. " (outside a test case)")
	DialogHostGuard.enter_case(tostring(_current_module) .. " (outside a test case)")
	if ok then
		_suite_results.passed = _suite_results.passed + 1
		print("  ok   " .. name)
	else
		_suite_results.failed = _suite_results.failed + 1
		_suite_results.failures[#_suite_results.failures + 1] = { name = name, err = tostring(err), kind = "case", module = _current_module }
		print("  FAIL " .. name .. " — " .. tostring(err))
	end
end

--- Builds a minimal logger stub suitable for injection via package.loaded.
--- All log methods are no-ops so modules can log without crashing in headless tests.
--- @return table Logger stub.
function M.make_logger_stub()
	local noop = function() end
	return {
		debug   = noop, trace   = noop, done    = noop,
		info    = noop, start   = noop, success = noop,
		warn    = noop, error   = noop,
		set_level = noop, set_sink = noop,
		ring_buffer_snapshot = function() return {} end,
	}
end

--- What the current case sent through the recording notifier
--- (tests/support/notice_recorder.lua), in order.
--- @return table notices { { title, message, urgency, args }, ... }
function M.recorded_notices() return NoticeRecorder.notices() end

--- Returns the global test result tally.
--- @return table { passed, failed, failures }
function M.get_results() return _suite_results end

--- Resets the cumulative result counters.
function M.reset_results()
	_suite_results.passed   = 0
	_suite_results.failed   = 0
	_suite_results.failures = {}
end

--- Restricts M.it execution to tests whose name contains `substr` (the --only filter).
--- @param substr string|nil Substring to match; nil clears the filter (run all).
function M.set_only_filter(substr) _only_filter = substr end


--- Initializes the unit runner clock before test modules can replace stubs.
--- Support imports by E2E do not acquire a clock or claim unit timing coverage.
function M.initialize_timing()
	assert(_timing == nil, "Lua unit timing is already initialized")
	_timing = require("tests.lua.core.runner_timing").capture("linux")
end

--- Whether a package.loaded value is a test double: a table holding a function
--- defined under tests/ or the shared test library. A real module reloaded by a
--- test is not one, since its functions come from the product tree.
--- @param value any Loaded value.
--- @param roots string[] Path prefixes of test code, with a trailing slash.
--- @return boolean
local function is_test_double(value, roots)
	if type(value) ~= "table" then return false end
	for _, field in pairs(value) do
		if type(field) == "function" then
			local source = debug.getinfo(field, "S").source:gsub("^@", ""):gsub("\\", "/")
			for _, root in ipairs(roots) do
				if source:sub(1, #root) == root then return true end
			end
		end
	end
	return false
end

--- Whether a package.loaded value is a double defined by the test suite.
--- @param value any Loaded value.
--- @return boolean
function M.is_fixture_double(value)
	local driver = M.driver_root()
	return is_test_double(value, { driver .. "/tests/", (driver:match("^(.*)/[^/]+$") or driver) .. "/common/tests/lua/" })
end

--- Puts back every product module left replaced by a test double since a
--- snapshot. Without this, one fixture that failed before its restore left
--- doubles installed for every later module: the document fixture's timings
--- double, which refuses all keys but one, failed about 1200 Linux tests that
--- never touched it.
--- @param before table Shallow copy of package.loaded taken earlier.
--- @return string[] leaked Sorted names that held a double, now restored.
function M.restore_leaked_doubles(before)
	local driver = M.driver_root()
	local roots = { driver .. "/tests/", (driver:match("^(.*)/[^/]+$") or driver) .. "/common/tests/lua/" }
	local leaked = {}
	for key, value in pairs(package.loaded) do
		if type(key) == "string" and not key:match("^tests?%.") and value ~= before[key]
			and is_test_double(value, roots) then
			leaked[#leaked + 1] = key
		end
	end
	table.sort(leaked)
	for _, key in ipairs(leaked) do package.loaded[key] = before[key] end
	return leaked
end

--- Restores the doubles a test module left behind and records one failure each.
--- @param name string Test module identity.
--- @param before table Shallow copy of package.loaded before the module ran.
local function fail_leaked_doubles(name, before)
	for _, key in ipairs(M.restore_leaked_doubles(before)) do
		local err = "left a test double in package.loaded['" .. key .. "']; restore it before the module ends"
		_suite_results.failed = _suite_results.failed + 1
		_suite_results.failures[#_suite_results.failures + 1] = {
			name = name, err = err, kind = "module", module = name,
		}
		print("  FAIL " .. name .. " — " .. err)
	end
end

-- The tray root and the manifest facade it captured when it loaded.
local TRAY_ROOT, TRAY_FACADE = "menu.ui.builder.builder", "menu.engine.manifest_menu"

--- Forgets a tray root left cached under a manifest facade that was replaced
--- since. The root builds nothing for a facade other than its own
--- (menu/ui/builder/builder.lua, separator_facade_current), so every later
--- module that required it read an empty tray: test_matches_manifest did this,
--- and the shortcuts tests failed whenever no other file reloaded the root in
--- between, as under `--only menu`. The new facade stays, since the modules
--- loaded meanwhile captured it; the next require binds a fresh root to it.
--- @param before table Shallow copy of package.loaded taken earlier.
--- @return boolean forgotten Whether the root had been left stale.
function M.forget_stale_tray_root(before)
	local root = package.loaded[TRAY_ROOT]
	if root == nil or root ~= before[TRAY_ROOT] or package.loaded[TRAY_FACADE] == before[TRAY_FACADE] then return false end
	package.loaded[TRAY_ROOT] = nil
	return true
end

--- Forgets a tray root a test module left stale and records one failure for it.
--- @param name string Test module identity.
--- @param before table Shallow copy of package.loaded before the module ran.
local function fail_stale_tray_root(name, before)
	if not M.forget_stale_tray_root(before) then return end
	local err = "replaced package.loaded['" .. TRAY_FACADE .. "'] under a cached '" .. TRAY_ROOT
		.. "'; forget the root before the module ends so the next require binds the new facade"
	_suite_results.failed = _suite_results.failed + 1
	_suite_results.failures[#_suite_results.failures + 1] = { name = name, err = err, kind = "module", module = name }
	print("  FAIL " .. name .. " — " .. err)
end

--- Records the current package.loaded entries a test module replaces, for the
--- module to put back at its end (the runner fails a module that leaves a double).
--- @param names string[] Module names the test module or its fixtures replace.
--- @return function restore Puts every recorded entry back.
function M.keep_loaded(names)
	local saved = {}
	for _, name in ipairs(names) do saved[name] = { value = package.loaded[name] } end
	return function()
		for name, entry in pairs(saved) do package.loaded[name] = entry.value end
	end
end

--- Measures one module load while retaining its current case ownership.
--- @param name string Exact test module identity.
--- @param callback function Original require operation.
--- @return boolean ok Original protected-call verdict.
--- @return any result Original protected-call result or error.
function M.measure_module(name, callback)
	assert(_timing ~= nil, "Lua unit timing is not initialized")
	local before = {}
	for key, value in pairs(package.loaded) do before[key] = value end
	local previous = _current_module
	_current_module = name
	NotifySendGuard.enter_case(name .. " (outside a test case)")
	DialogHostGuard.enter_case(name .. " (outside a test case)")
	local ok, result = _timing.measure("module", name, callback, name)
	_current_module = previous
	fail_leaked_doubles(name, before)
	-- A fixture that failed before clearing the resolver's availability would
	-- answer every later module's probes with its own tools.
	if system_commands_double._availability_set() then
		system_commands_double._set_available(nil)
		local err = "left the trusted resolver's program availability set; clear it before the module ends"
		_suite_results.failed = _suite_results.failed + 1
		_suite_results.failures[#_suite_results.failures + 1] = { name = name, err = err, kind = "module", module = name }
		print("  FAIL " .. name .. " — " .. err)
	end
	fail_stale_tray_root(name, before)
	return ok, result
end

--- Reports timing admission failure without changing assertion counters.
--- @return boolean failed True if clock or output diagnostics were incomplete.
function M.timing_failed() return _timing ~= nil and _timing.has_errors() end

--- The modules of a feature family a test forgets or stubs as one set: the
--- names that once shared one prefix (modules.keymap, modules.llm). The
--- structure plan moves them into several feature folders over several steps,
--- so no prefix pattern follows them; each member is listed by its module name,
--- which every step respells. A name under the family's original prefix (a
--- module not moved yet, or a stub's made-up name) belongs to it too.
local MODULE_FAMILIES = {
	["modules.llm"] = {
		"ai.engine.agent.connectors",
		"ai.engine.agent.learning",
		"ai.engine.settings.agent_settings",
		"ai.engine.settings.api_entries",
		"ai.engine.settings.api_key_migration",
		"ai.engine.api.api_ollama",
		"ai.engine.api.api_remote",
		"ai.engine.settings.api_token_store",
		"ai.engine.api.backend_brands",
		"ai.engine.api.context",
		"ai.engine.settings.display_settings",
		"ai.engine.settings.enable_admission",
		"ai.engine.settings.error_log",
		"ai.engine.local_servers.inference",
		"ai.engine.ollama.local_model_offer",
		"ai.engine.ollama.local_model_probe",
		"ai.engine.local_servers.catalogue",
		"ai.engine.local_servers.ports",
		"ai.engine.local_servers.local_servers",
		"ai.engine.ollama.managed_ollama_environment",
		"ai.engine.ollama.managed_ollama_proxy",
		"ai.engine.local_servers.model_delete",
		"ai.engine.local_servers.model_download",
		"ai.engine.local_servers.model_inventory",
		"ai.engine.local_servers.model_profile",
		"ai.engine.settings.navigation_settings",
		"ai.engine.ollama.install_admission",
		"ai.engine.ollama.install_files",
		"ai.engine.ollama.install_resolver",
		"ai.engine.ollama.install_state",
		"ai.engine.ollama.installed_runtime",
		"ai.engine.local_servers.owned_timer",
		"ai.engine.prediction.engine",
		"ai.engine.settings.profile_settings",
		"ai.engine.settings.profiles",
		"ai.engine.local_servers.runtime_composition",
		"ai.engine.local_servers.runtime_factory",
		"ai.engine.local_servers.runtime_source",
		"ai.engine.settings.settings",
		"ai.engine.prediction.translation",
		"ai.engine.settings.trigger_settings",
		"ai.engine.prediction.vision_request",
		"ai.engine.local_servers.warmup",
	},
	["infra.llm_"] = {
		"ai.engine.bridge",
		"ai.engine.preferences",
		"ai.engine.scope",
	},
	["modules.hotstrings"] = {
		"hotstrings.engine.device_finder",
		"hotstrings.engine.engine",
		"hotstrings.engine.expansion_delay",
		"hotstrings.engine.catalogue.config",
		"hotstrings.engine.injector",
		"hotstrings.engine.input_reader",
		"hotstrings.engine.loader",
		"hotstrings.engine.magic_key",
		"shortcuts.engine.star_key_source",
		"hotstrings.engine.output_tokens",
		"hotstrings.engine.output_transaction",
		"hotstrings.engine.preview_settings",
		"hotstrings.engine.repeat_key",
		"hotstrings.engine.selected_output",
		"hotstrings.engine.matcher.terminator_settings",
		"hotstrings.engine.word_reset",
	},
	["modules.keystats"] = {
		"modules.keystats",
		"metrics.engine.aggregate_walker",
		"metrics.engine.apps.category_file",
		"metrics.engine.calendar",
		"metrics.engine.focus_guard",
		"metrics.engine.keystats",
		"metrics.engine.ledger_import",
		"metrics.engine.ledger_rebuild",
		"metrics.engine.collector",
		"metrics.engine.ledger",
		"metrics.engine.pointer_metrics",
		"metrics.engine.privacy.roi_policy",
		"metrics.engine.journal.device_ledger",
		"metrics.engine.journal.sqlite_child",
		"metrics.engine.journal.sqlite_command",
		"metrics.engine.reader.sqlite_reader",
		"metrics.engine.journal.sqlite_writer",
		"metrics.engine.studio_snapshot",
		"metrics.engine.system.network_metrics",
		"metrics.engine.system.metrics",
		"metrics.engine.system.proc_load",
		"metrics.engine.system.topology_metrics",
		"metrics.engine.tap_click_sources",
		"metrics.engine.privacy.text_cipher",
		"metrics.engine.privacy.text_migration",
		"metrics.engine.privacy.vault_pass",
	},
	["modules.shortcuts"] = {
		"shortcuts.engine.accented_shortcuts",
		"shortcuts.engine.action_handlers",
		"shortcuts.engine.ai_actions",
		"shortcuts.engine.caps_word_auto_off",
		"shortcuts.engine.chatgpt",
		"shortcuts.engine.key_combinations",
		"shortcuts.engine.keyboard_shortcuts",
		"shortcuts.engine.manager",
		"shortcuts.engine.open_selection",
		"shortcuts.engine.script_actions",
		"shortcuts.engine.script_chords",
		"shortcuts.engine.star_key_source",
		"shortcuts.engine.tap_keys",
		"shortcuts.engine.workflows",
		"shortcuts.engine.wrap_on_type",
		"shortcuts.engine.wrap_symbol_settings",
	},
}
local _family_members = {}
for family, members in pairs(MODULE_FAMILIES) do
	local set = {}
	for _, name in ipairs(members) do set[name] = true end
	_family_members[family] = set
end

--- Whether a module name belongs to a feature family of MODULE_FAMILIES.
--- @param name any A package.loaded key.
--- @param family string The family's original prefix, as MODULE_FAMILIES keys it.
--- @param members_only boolean|nil true excludes the family's own root module name.
--- @return boolean
function M.in_module_family(name, family, members_only)
	local members = assert(_family_members[family], "unknown module family " .. tostring(family))
	if type(name) ~= "string" then return false end
	if name == family then return not members_only end
	if members[name] then return true end
	-- A prefix that ends a name segment (infra.llm_) continues it; any other is a parent.
	local stem = family:sub(-1) == "_" and family or family .. "."
	return name:sub(1, #stem) == stem
end


--- The path this host has a program at: what a fixture runs by itself, and what
--- a test expects production's resolver to have named. Alpine keeps mkdir, rm,
--- sleep and the other core tools in /bin, where /usr/bin/<name> does not exist.
--- @param name string Program name, such as "mkdir".
--- @return string path Absolute path.
function M.program(name)
	return system_commands_double._host_path(name)
end

--- Runs fn while the trusted resolver's double reports only some programs
--- present, the way a host without those tools answers path() and has().
--- @param available table|function name -> true (present) or false (absent), or a predicate
---   answering the same; an unstated name is absent for has() and keeps its path().
--- @param fn function
--- @return any ... Every value fn returned.
function M.with_available_programs(available, fn)
	local predicate = type(available) == "function" and available
		or function(name) return available[name] end
	system_commands_double._set_available(predicate)
	-- LuaJIT has neither table.pack nor table.unpack.
	local results = (function(...) return { n = select("#", ...), ... } end)(pcall(fn))
	system_commands_double._set_available(nil)
	if not results[1] then error(results[2], 0) end
	return (table.unpack or unpack)(results, 2, results.n)
end

return M
