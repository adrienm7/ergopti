--- tests/unit/core/lifecycle/test_diagnostic_snapshot.lua

--- ==============================================================================
--- TEST: Diagnostic snapshot (Linux)
--- DESCRIPTION:
--- The boot snapshot is a cross-driver contract: one INFO line, the same field
--- names in the same order on Windows, macOS and Linux, so a user log from any
--- driver answers the same first questions (which build, which OS, which
--- layout, how long the boot took). These tests replay the shared vectors
--- through the shared Lua formatter, drive the real Linux collector against
--- fixture files, and check the daemon source still emits it after "ready".
--- ==============================================================================

local helpers = require("tests.helpers")

local describe    = helpers.describe
local it          = helpers.it
local assert_eq   = helpers.assert_eq
local assert_true = helpers.assert_true

local json     = require("core.text.engine.json")
local Paths    = require("core.fs.engine.paths")
local Snapshot = require("diagnostics.engine.snapshot")
local APP_FOLDER = require("core.fs._generated.app_dirs").linux.folder_name




-- =====================================
-- =====================================
-- ======= 1/ Shared contract ==========
-- =====================================
-- =====================================

--- Reads the shared snapshot contract.
--- @return table
local function read_contract()
	local path = Paths.shared("core/logger/data/diagnostic_snapshot.json")
	assert_true(path ~= nil, "the shared tree must be reachable")
	local fh = assert(io.open(path, "r"))
	local raw = fh:read("*a")
	fh:close()
	return assert(json.decode(raw))
end

describe("Diagnostic snapshot: shared contract", function()
	local contract = read_contract()

	it("the Lua formatter declares exactly the shared field list, in order", function()
		assert_eq(#contract.fields, #Snapshot.FIELDS, "field count")
		for index, name in ipairs(contract.fields) do
			assert_eq(name, Snapshot.FIELDS[index], "field " .. index)
		end
		assert_eq(contract.module, Snapshot.MODULE, "log tag")
		assert_eq(contract.unknown, Snapshot.UNKNOWN, "unknown token")
	end)

	it("every shared vector renders byte for byte", function()
		assert_true(#contract.vectors >= 3, "the vectors must load — zero would make this vacuous")
		for _, vector in ipairs(contract.vectors) do
			assert_eq(vector.expected, Snapshot.format(vector.values), "vector " .. vector.id)
		end
	end)

	it("renders a path under the home directory relative to ~", function()
		assert_eq("~/.config/" .. APP_FOLDER, Snapshot.redact_home("/home/alice/.config/" .. APP_FOLDER, "/home/alice"))
		assert_eq("/home/alicex/cfg", Snapshot.redact_home("/home/alicex/cfg", "/home/alice"),
			"a sibling account sharing a prefix is not the home directory")
	end)
end)




-- =====================================
-- =====================================
-- ======= 2/ Commit lookup ============
-- =====================================
-- =====================================

--- Builds an in-memory filesystem from a path → content table.
--- @param files table
--- @return table
local function fixture_fs(files)
	return {
		read = function(path) return files[path] end,
		exists = function(path) return files[path] ~= nil end,
	}
end

describe("Diagnostic snapshot: commit lookup", function()
	local sha = "3b924cd46aaaabbbbccccddddeeeeffff0000111"

	it("reads a detached HEAD", function()
		local fs = fixture_fs({ ["/repo/.git/HEAD"] = sha .. "\n" })
		assert_eq("3b924cd46", Snapshot.git_commit(fs, "/repo/" .. require("core.text._generated.repo_paths").ids["ergoptia.linux"]))
	end)

	it("follows a branch ref in a linked worktree to the common directory", function()
		local fs = fixture_fs({
			["/wt/.git"] = "gitdir: /repo/.git/worktrees/wt\n",
			["/repo/.git/worktrees/wt/HEAD"] = "ref: refs/heads/feature\n",
			["/repo/.git/worktrees/wt/commondir"] = "../..\n",
			["/repo/.git/worktrees/wt/../../refs/heads/feature"] = sha .. "\n",
		})
		assert_eq("3b924cd46", Snapshot.git_commit(fs, "/wt/static"))
	end)

	it("falls back to packed-refs", function()
		local fs = fixture_fs({
			["/repo/.git/HEAD"] = "ref: refs/heads/dev\n",
			["/repo/.git/packed-refs"] = "# pack-refs with: peeled\n" .. sha .. " refs/heads/dev\n",
		})
		assert_eq("3b924cd46", Snapshot.git_commit(fs, "/repo"))
	end)

	it("answers nil outside a repository", function()
		assert_eq(nil, Snapshot.git_commit(fixture_fs({}), "/opt/ergopti"))
	end)
end)




-- =======================================
-- =======================================
-- ======= 3/ Linux collector ============
-- =======================================
-- =======================================

describe("linux-diagnostic-read-admission", function()
	local Collector = require("diagnostics.engine.reports.snapshot")
	local FileSystem = require("core.fs.adapters.file_system")
	local sha = "123456789" .. string.rep("0", 31)
	local root = "/native-diagnostic-fixture"
	for _, case in ipairs({ "stamp", "git", "pid", "facts" }) do
		it("linux-diagnostic-read-admission: uses native ports for " .. case, function()
			local original_read, original_exists = FileSystem.read, FileSystem.exists
			local reads, probes = {}, {}
			FileSystem.read = function(path)
				reads[#reads + 1] = path
				if case == "stamp" and path == root .. "/shared/build_stamp.txt" then return "commit=" .. sha .. "\n" end
				if case == "git" and path == root .. "/source/.git/HEAD" then return sha .. "\n" end
				if case == "pid" and path == "/proc/self/stat" then return "6543 (luajit) S 1\n" end
				if case == "facts" and path == "/etc/os-release" then return 'NAME="Native fixture"\n' end
				return nil
			end
			FileSystem.exists = function(path)
				probes[#probes + 1] = path
				return case == "git" and path == root .. "/source/.git/HEAD"
			end
			local ok, value, source = pcall(function()
				if case == "pid" then return Collector.pid() end
				if case == "facts" then return Collector.system_facts().os_name end
				return Collector.resolve_commit({ shared_root = root .. "/shared", source_dir = root .. "/source" })
			end)
			FileSystem.read, FileSystem.exists = original_read, original_exists
			assert_true(ok, tostring(value))
			assert_true(#reads > 0, "the native adapter must own every diagnostic read")
			if case == "pid" then
				assert_eq("6543", value)
				assert_eq("/proc/self/stat", reads[1])
			elseif case == "facts" then
				assert_eq("Native fixture", value)
				assert_eq("/etc/os-release", reads[1])
			else
				assert_eq(sha:sub(1, 9), value)
				assert_eq(case == "stamp" and "build" or "git", source)
				assert_eq(root .. "/shared/build_stamp.txt", reads[1])
				if case == "git" then
					assert_eq(root .. "/source/.git/HEAD", probes[1])
					assert_eq(root .. "/source/.git/HEAD", reads[2])
				end
			end
		end)
	end
end)

describe("Diagnostic snapshot: Linux collector", function()
	local Collector = require("diagnostics.engine.reports.snapshot")
	it("linux-system-locale-precedence: respects LC_MESSAGES between LC_ALL and LANG", function()
		local original = os.getenv
		local env = { LC_ALL = "", LC_MESSAGES = "fr_FR.UTF-8", LANG = "en_US.UTF-8" }
		os.getenv = function(key) if env[key] ~= nil then return env[key] end return original(key) end
		local ok, facts = pcall(function()
			local read = { read = function() return nil end }
			local messages = Collector.system_facts(read).locale
			env.LC_ALL = "de_DE.UTF-8"
			local all = Collector.system_facts(read).locale
			env.LC_ALL, env.LC_MESSAGES = "", ""
			return { messages = messages, all = all, lang = Collector.system_facts(read).locale }
		end)
		os.getenv = original
		assert_true(ok)
		assert_eq(facts.messages, "fr_FR.UTF-8")
		assert_eq(facts.all, "de_DE.UTF-8")
		assert_eq(facts.lang, "en_US.UTF-8")
	end)
	it("linux-os-release-duplicates: uses the last assignment", function()
		local facts = Collector.system_facts({ read = function(path)
			if path == "/etc/os-release" then return 'NAME="Old"\nNAME="Current"\nVERSION_ID=1\nVERSION_ID=2\n' end
		end })
		assert_eq(facts.os_name, "Current")
		assert_eq(facts.os_version_id, "2")
	end)
	it("linux-os-release-quotes: decodes supported single and double quoted values", function()
		local facts = Collector.system_facts({ read = function(path)
			if path == "/etc/os-release" then
				return [=[NAME='Example Linux'
PRETTY_NAME="Example \"Workstation\""
VERSION_ID='42'
]=]
			end
		end })
		assert_eq(facts.os_name, 'Example "Workstation"')
		assert_eq(facts.os_short_name, "Example Linux")
		assert_eq(facts.os_version_id, "42")
	end)
	local files = {
		["/etc/os-release"] = 'NAME="Ubuntu"\nVERSION_ID="24.04"\n',
		["/proc/sys/kernel/osrelease"] = "6.8.0-45-generic\n",
		["/proc/sys/kernel/arch"] = "x86_64\n",
		["/proc/self/status"] = "Name:\tluajit\nUid:\t1000\t1000\t1000\t1000\n",
		["/proc/self/stat"] = "4242 (luajit) S 1\n",
	}
	local env = fixture_fs(files)

	it("fills every probe it owns from the system files", function()
		local values = Collector.collect({
			boot_ms = 812.4, locale = "fr", keyboard_layout = "azerty",
			log_level = "DEBUG", features_enabled = 3, features_total = 5,
			script_dir = "/nowhere",
		}, env)
		assert_eq("linux", values.driver)
		assert_eq("Ubuntu", values.os)
		assert_eq("24.04 kernel 6.8.0-45-generic", values.os_version)
		assert_eq("false", values.elevated, "uid 1000 is not elevated")
		assert_eq("3/5", values.features_enabled)
		assert_eq("812", values.boot_ms)
		-- The logs folder always ends in the application folder (default or override).
		assert_true(type(values.logs_dir) == "string" and values.logs_dir:find(require("core.fs._generated.app_dirs").linux.folder_name, 1, true) ~= nil,
			"logs_dir must name the resolved logs folder: " .. tostring(values.logs_dir))
		assert_eq("4242", Collector.pid(env))
	end)

	it("emits one INFO line carrying every shared field", function()
		local contract = read_contract()
		local lines = {}
		local Logger = require("core.logger.engine.shim")
		local previous_level = Logger.get_level()
		Logger.set_level(10)
		Logger.ring_buffer_clear()
		Logger.set_sink(function(line) lines[#lines + 1] = line end)
		local ok, err = pcall(Collector.emit, { boot_ms = 5, script_dir = "/nowhere" }, env)
		Logger.set_sink(nil)
		Logger.set_level(previous_level)
		assert_true(ok, tostring(err))
		local snapshot_lines = {}
		for _, line in ipairs(lines) do
			if line:find("[" .. contract.module .. "]", 1, true) then
				snapshot_lines[#snapshot_lines + 1] = line
			end
		end
		assert_eq(1, #snapshot_lines, "exactly one snapshot line")
		assert_true(snapshot_lines[1]:find("[INFO]", 1, true) ~= nil, "at INFO")
		for _, name in ipairs(contract.fields) do
			assert_true(snapshot_lines[1]:find(" " .. name .. "=", 1, true)
				or snapshot_lines[1]:find("(" .. name .. "=", 1, true),
				"field '" .. name .. "' missing from: " .. snapshot_lines[1])
		end
	end)
end)




-- =========================================
-- =========================================
-- ======= 4/ The daemon emits it ==========
-- =========================================
-- =========================================

describe("Diagnostic snapshot: the daemon boot emits it after ready", function()
	local fh = assert(io.open(helpers.driver_root() .. "/ergopti_hotstrings.lua", "r"))
	local src = fh:read("*a")
	fh:close()

	it("logs the snapshot once the daemon reports ready", function()
		local ready = src:find('Logger.success(LOG, "Daemon ready', 1, true)
		local complete = src:find("BootProfiler.complete()", 1, true)
		local emit = src:find("\temit_diagnostic_snapshot(boot_ms, opts,", 1, true)
		assert_true(ready ~= nil and complete ~= nil and emit ~= nil,
			"the ready line, the boot total and the snapshot call must all exist")
		assert_true(ready < complete and complete < emit,
			"the snapshot follows ready and carries the frozen boot total")
	end)

	it("closes every boot stage it opens", function()
		local opened = 0
		for name in src:gmatch('BootProfiler%.stage%("([^"]+)"%)') do
			opened = opened + 1
			assert_true(src:find('BootProfiler.stage_done("' .. name .. '"', 1, true) ~= nil,
				"stage '" .. name .. "' has no stage_done: a boot that dies there would be unnamed")
		end
		assert_true(opened >= 5, "the boot must be split into stages, found " .. opened)
	end)
end)


--- Captures only snapshot log output while preserving the real collector.
--- @param body function Receives the collector and emitted formatted lines.
local function with_prepared_snapshot(body)
	local Collector, Logger = require("diagnostics.engine.reports.snapshot"), require("core.logger.engine.shim")
	local original, lines = Logger.info, {}
	Logger.info = function(tag, _, message)
		if tag == Snapshot.MODULE then lines[#lines + 1] = message end
	end
	local ok, why = pcall(body, Collector, lines)
	Logger.info = original
	if not ok then error(why, 0) end
end

describe("snapshot preparation before capture (snapshot-prepared-ready)", function()
	it("snapshot-prepared-ready emits cached discovery with frozen boot time and whitelisted metadata", function()
		with_prepared_snapshot(function(Collector, lines)
			local frozen, reads, clock = false, 0, 100
			local previous_profiler = package.loaded["core.logger.engine.boot_profiler"]
			local Profiler = helpers.load_module_with_dependency("core.logger.engine.boot_profiler", "core.logger.engine.monotonic", {
				now_ms = function() return clock end,
			})
			package.loaded["core.logger.engine.boot_profiler"] = previous_profiler
			-- A boot of 63 ms of loading before the 137 ms the clock measures.
			Profiler._use_process_age(function() return 63 end)
			Profiler.begin()
			local env = { read = function(path)
				assert_true(not frozen, "ready emission must not perform another discovery read")
				reads = reads + 1
				if path == "/etc/os-release" then return 'NAME="Prepared Linux"\nVERSION_ID="42"\n' end
			end, exists = function()
				assert_true(not frozen, "ready emission must not probe filesystem metadata")
				return false
			end }
			local prepared = Collector.prepare({ script_dir = "/prepared/source" }, env)
			assert_true(type(prepared) == "function" and reads > 0)
			assert_eq(#lines, 0, "preparation must not announce an unready driver")
			frozen, clock = true, 237.4
			local completed_boot = Profiler.complete()
			assert_eq(completed_boot, Profiler.boot_ms(), "the real profiler must freeze the emitted boot total")
			local message = prepared({ boot_ms = completed_boot, locale = "fr", keyboard_layout = "azerty",
				log_level = "DEBUG", features_enabled = 3, features_total = 5,
				driver = "forged driver", os = "forged OS", config_dir = "untrusted path" })
			assert_eq(#lines, 1); assert_eq(message, lines[1])
			assert_true(message:find("boot_ms=200", 1, true) ~= nil, "the snapshot carries spawn to ready, the load phase included")
			assert_true(message:find("features_enabled=3/5", 1, true) ~= nil)
			assert_true(message:find("os=" .. Snapshot.render_value("Prepared Linux"), 1, true) ~= nil)
			assert_true(not message:find("forged", 1, true) and not message:find("untrusted path", 1, true))
			local republished, refusal = pcall(prepared, {})
			assert_eq(republished, false, "one preparation cannot publish twice after logger reentry")
			assert_true(tostring(refusal):find("already emitted", 1, true) ~= nil,
				"the second publication is refused as already emitted, not by an unrelated error")
			assert_eq(#lines, 1)
		end)
	end)

	it("snapshot-prepared-ready a refused discovery produces no fabricated snapshot", function()
		with_prepared_snapshot(function(Collector, lines)
			assert_true(type(Collector.prepare) == "function", "the real preparation API must be present")
			local okay = pcall(Collector.prepare, {}, { read = function() error("controlled discovery read failure", 0) end,
				exists = function() return false end })
			assert_eq(okay, false); assert_eq(#lines, 0)
		end)
	end)

	local function position(state, name)
		for index, event in ipairs(state.events) do if event == name then return index end end
	end
	it("snapshot-prepared-ready actual Main prepares ungrabbed then emits only after genuine ready and frozen total", function()
		local state = require("tests.support.main_startup_fixture").run({ boot_ms = 137 })
		assert_true(state.ok, tostring(state.error))
		assert_eq(state.snapshot_prepared_under_grab, false)
		local prepare, grab, ready, complete, emit = position(state, "diagnostics.prepare"), position(state, "hook.start"),
			position(state, "daemon.ready"), position(state, "boot.complete"), position(state, "diagnostics")
		assert_true(prepare and grab and ready and complete and emit, "every actual startup boundary must execute")
		assert_true(prepare < grab and grab < ready and ready < complete and complete < emit)
		assert_eq(state.snapshot_boot_ms, 137, "the pre-capture elapsed time is not the completed boot total")
	end)

	for _, fault in ipairs({ "hook_refused", "layout_refused" }) do
		it("snapshot-prepared-ready actual Main " .. fault .. " never announces ready or emits prepared facts", function()
			local state = require("tests.support.main_startup_fixture").run({ [fault] = true })
			assert_eq(state.ok, false); assert_eq(position(state, "daemon.ready"), nil)
			assert_eq(position(state, "diagnostics"), nil)
			assert_eq(state.grabbed, false); assert_eq(state.closes, 1)
		end)
	end
	it("snapshot-prepared-ready stopping during discovery prevents later capture and emission", function()
		local state = require("tests.support.main_startup_fixture").run({ on_boundary = function(boundary, _, env)
			if boundary == "diagnostics.prepare" then env.shutdown.request("TERM during snapshot discovery") end
		end })
		assert_eq(state.ok, true); assert_eq(position(state, "hook.start"), nil)
		assert_eq(position(state, "daemon.ready"), nil); assert_eq(position(state, "diagnostics"), nil)
		assert_eq(state.grabbed, false); assert_eq(state.closes, 1)
	end)
	for _, boundary in ipairs({ "daemon.ready", "boot.complete" }) do
		it("snapshot-prepared-ready an acknowledged stop during " .. boundary .. " suppresses the cached emission", function()
			local state = require("tests.support.main_startup_fixture").run({ on_boundary = function(stage, _, env)
				if stage == boundary then env.shutdown.request("TERM during readiness logging") end
			end })
			assert_true(state.ok, tostring(state.error)); assert_true(position(state, "hook.start") ~= nil)
			assert_eq(position(state, "diagnostics"), nil)
			assert_eq(state.grabbed, false); assert_eq(state.closes, 1)
			assert_eq(state.application_loops, 0)
		end)
	end

	it("snapshot-prepared-ready optional discovery failure leaves real input ready without a false snapshot", function()
		local state = require("tests.support.main_startup_fixture").run({ snapshot_prepare_throws = true })
		assert_true(state.ok, tostring(state.error)); assert_true(position(state, "daemon.ready") ~= nil)
		assert_eq(position(state, "diagnostics"), nil); assert_eq(state.snapshot_errors, 1)
		assert_true(state.pumps > 0)
	end)
end)
