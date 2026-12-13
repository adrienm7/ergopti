--- tests/unit/core/lifecycle/test_driver_version.lua

--- ==============================================================================
--- TEST: Driver version comes from the release build stamp (Linux)
--- DESCRIPTION:
--- updater/engine/version.lua held a fixed "3.0.0" that no build rewrote, while releases
--- are published as 0.0.0-dev.N and N.N.N: the tray, the healthcheck, the boot
--- snapshot and the updater all reported a version that never existed. The
--- release build now stamps `version=` into the shared tree's build stamp and
--- updater/engine/version.lua resolves it; these tests drive the shared parser, the
--- resolver, and the crash dump, which never wrote a version at all because its
--- only caller passes no context.
--- ==============================================================================

local helpers = require("tests.helpers")

local describe    = helpers.describe
local it          = helpers.it
local assert_eq   = helpers.assert_eq
local assert_true = helpers.assert_true

local Snapshot = require("diagnostics.engine.snapshot")

local SHA = "f58d15798aaaabbbbccccddddeeeeffff0000111"
local SHARED = "/usr/lib/ergopti/_shared"
local STAMP = SHARED .. "/" .. Snapshot.BUILD_STAMP_FILE




-- =====================================
-- =====================================
-- ======= 1/ Fixtures =================
-- =====================================
-- =====================================

--- Builds an in-memory reader from a path → content table.
--- @param files table
--- @return table
local function fixture_fs(files)
	return { read = function(path) return files[path] end }
end

--- Runs body with every log line captured at DEBUG.
--- @param body function
--- @return table lines
local function capture_logs(body)
	local Logger = require("core.logger.engine.shim")
	local lines = {}
	local previous_level = Logger.get_level()
	Logger.set_level(10)
	Logger.set_sink(function(line) lines[#lines + 1] = tostring(line) end)
	local ok, err = pcall(body)
	Logger.set_sink(nil)
	Logger.set_level(previous_level)
	if not ok then error(err, 0) end
	return lines
end




-- =====================================
-- =====================================
-- ======= 2/ Shared parser ============
-- =====================================
-- =====================================

describe("Driver version: the shared stamp parser", function()
	it("reads the release version a release build stamps", function()
		assert_eq("0.0.0-dev.42", (Snapshot.parse_build_version("commit=" .. SHA .. "\nversion=0.0.0-dev.42\n")))
		assert_eq("1.4.2", (Snapshot.parse_build_version("version=1.4.2\r\ncommit=" .. SHA .. "\r\n")))
	end)

	it("never returns semver build metadata", function()
		assert_eq("0.0.0-dev.42", (Snapshot.parse_build_version("version=0.0.0-dev.42+817\n")))
		assert_eq("2.0.0", (Snapshot.parse_build_version("version=2.0.0+build.7\n")))
	end)

	it("rejects a placeholder or a malformed version with the reason", function()
		local version, reason = Snapshot.parse_build_version("version=__VERSION__\n")
		assert_eq(nil, version)
		assert_true(reason ~= nil and reason:find("__VERSION__", 1, true) ~= nil, tostring(reason))
		version, reason = Snapshot.parse_build_version("version=1.2\n")
		assert_eq(nil, version)
		assert_true(reason ~= nil, "a two-part version is not a release version")
	end)

	it("reports a stamp without a version entry as missing, not as invalid", function()
		local version, reason = Snapshot.parse_build_version("commit=" .. SHA .. "\n")
		assert_eq(nil, version)
		assert_eq(nil, reason)
	end)
end)




-- =====================================
-- =====================================
-- ======= 3/ Linux resolver ===========
-- =====================================
-- =====================================

describe("linux-version-read-admission", function()
	local Version = require("updater.engine.version")
	local FileSystem = require("core.fs.adapters.file_system")
	for _, case in ipairs({
		{ "regular release bytes", "version=1.2.3\n", "1.2.3", "build" },
		{ "refused native source", false, "local", "local" },
		{ "empty regular bytes", "", "unknown", "unknown" },
		{ "malformed regular bytes", "version=broken\n", "unknown", "unknown" },
	}) do
		it("linux-version-read-admission: uses the admitted native read port for " .. case[1], function()
			local original, calls, observed = FileSystem.read, 0, nil
			FileSystem.read = function(path)
				calls, observed = calls + 1, path
				if case[2] ~= false then return case[2] end
				return nil
			end
			local ok, version, source = pcall(Version.resolve, { shared_root = SHARED })
			FileSystem.read = original
			assert_true(ok, tostring(version))
			assert_eq(1, calls, "the native adapter must own version-stamp admission")
			assert_eq(STAMP, observed)
			assert_eq(case[3], version)
			assert_eq(case[4], source)
		end)
	end
end)

describe("Driver version: updater/engine/version.lua resolves the stamp", function()
	local Version = require("updater.engine.version")

	it("a release package reports the stamped version", function()
		local version, source = Version.resolve({
			shared_root = SHARED,
			fs = fixture_fs({ [STAMP] = "commit=" .. SHA .. "\nversion=0.0.0-dev.7\n" }),
		})
		assert_eq("0.0.0-dev.7", version)
		assert_eq(Version.SOURCE_BUILD, source)
	end)

	it("a source run with no stamp reports local, the token the updater understands", function()
		local version, source = Version.resolve({ shared_root = SHARED, fs = fixture_fs({}) })
		assert_eq(Version.LOCAL, version)
		assert_eq(Version.SOURCE_LOCAL, source)
		assert_eq("local", require("updater.engine.version_core").normalize_tag(version),
			"the updater's source-run branch compares against this exact token")
	end)

	it("a package stamped without a version reports unknown and logs why", function()
		local version, source
		local lines = capture_logs(function()
			version, source = Version.resolve({
				shared_root = SHARED, fs = fixture_fs({ [STAMP] = "commit=" .. SHA .. "\n" }),
			})
		end)
		assert_eq(Version.UNKNOWN, version)
		assert_eq(Version.SOURCE_UNKNOWN, source)
		local logged = false
		for _, line in ipairs(lines) do
			if line:find("[WARNING]", 1, true) and line:find("Driver version unknown", 1, true) then
				logged = true
			end
		end
		assert_true(logged, "expected a WARNING; got:\n" .. table.concat(lines, "\n"))
	end)

	it("an install.sh copy of a checkout reports local without a warning", function()
		local version, source
		local lines = capture_logs(function()
			version, source = Version.resolve({ shared_root = SHARED, fs = fixture_fs({
				[STAMP] = "commit=" .. SHA .. "\n" .. Snapshot.BUILD_STAMP_SOURCE_KEY .. "="
					.. Snapshot.BUILD_STAMP_SOURCE_CHECKOUT .. "\n" }) })
		end)
		assert_eq(Version.LOCAL, version, "a checkout copy is no release and claims none")
		assert_eq(Version.SOURCE_LOCAL, source)
		for _, line in ipairs(lines) do
			assert_true(line:find("Driver version unknown", 1, true) == nil, line)
		end
	end)

	it("the checkout resolves to local, never to a fixed release literal", function()
		assert_eq(Version.LOCAL, Version.VERSION,
			"the source tree ships no stamp, so a fixed version literal would be the only way to differ")
		assert_eq(Version.SOURCE_LOCAL, Version.SOURCE)
	end)

	it("a fresh load takes M.VERSION from the stamp, never from a typed literal", function()
		-- Loads the module itself over a stamped shared root: a version typed in
		-- the source (the old "3.0.0") would ignore the stamp and fail here.
		local Paths = require("core.fs.engine.paths")
		local FileSystem = require("core.fs.adapters.file_system")
		local restore = helpers.keep_loaded({ "updater.engine.version" })
		local original_root, original_read = Paths.shared_root, FileSystem.read
		Paths.shared_root = function() return SHARED end
		FileSystem.read = function(path)
			if path == STAMP then return "commit=" .. SHA .. "\nversion=0.0.0-dev.913\n" end
			return nil
		end
		local ok, loaded = pcall(helpers.load_module, "updater.engine.version")
		Paths.shared_root, FileSystem.read = original_root, original_read
		restore()
		assert_true(ok, tostring(loaded))
		assert_eq("0.0.0-dev.913", loaded.VERSION)
		assert_eq(loaded.SOURCE_BUILD, loaded.SOURCE)
	end)
end)




-- =====================================
-- =====================================
-- ======= 4/ Crash dump ===============
-- =====================================
-- =====================================

describe("Driver version: the crash dump names the version and the app dir", function()
	it("writes both lines although the daemon passes no context", function()
		require("tests.support.modules.diagnostics.crash_admission").with_output(function(redact, parts)
			local Paths = require("core.fs.engine.paths")
			local Version = require("updater.engine.version")
			local Reporter = helpers.load_module("diagnostics.engine.reports.crash_reporter")
			local ok, err = pcall(Reporter.dump, "ergopti_hotstrings", "boom")
			if not ok then error(err, 0) end
			assert_true(err == true, "metadata dump must acknowledge its retained redacted output")
			local body = table.concat(parts)
			local report = require("core.text.engine.json").decode(body)
			assert_true(report ~= nil, "the dump is the shared JSON report: " .. body)
			assert_true(report.version == Version.VERSION, body)
			assert_true(report.script_dir == redact(Paths.driver_root()), body)
		end)
	end)
end)
