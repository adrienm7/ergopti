--- tests/unit/diagnostics/ui/healthcheck/test_build_commit_and_config_dir.lua

--- ==============================================================================
--- MODULE: Build commit and configuration directory in the diagnostics (macOS)
--- DESCRIPTION:
--- Two defects seen in the packaged Ergoptia.app:
--- 1. "Last git commit" read "unknown": the healthcheck ran `git rev-parse` in
---    Contents/Resources, which has no .git. Package builds now stamp the
---    commit into the shared tree and every surface (snapshot, healthcheck,
---    crash report) goes through one resolver: stamp, then checkout, then a
---    logged "unknown".
--- 2. "Config dir" named the app bundle although setup had chosen another
---    folder: the healthcheck printed hs.configdir, the driver's script
---    directory. It now reports config_paths' directory and hs.configdir
---    separately as the app directory.
--- ==============================================================================

local helpers = require("tests.helpers")

local Snapshot = require("diagnostics.engine.snapshot")

local SHA = "f58d15798aaaabbbbccccddddeeeeffff0000111"
local SHORT = "f58d15798"
local APP_SCRIPTS = "/Applications/Ergoptia.app/Contents/Resources/" .. require("core.text._generated.repo_paths").ids["ergoptia.macos"]
local APP_SHARED = "/Applications/Ergoptia.app/Contents/Resources/" .. require("core.text._generated.repo_paths").ids["ergoptia.shared"]
local CHOSEN_DIR = "/Users/alice/Documents/ErgoptiConfig/"

-- The modules these fixtures replace or reload; restored after each case.
local FIXTURE_MODULES = {
	"diagnostics.ui.healthcheck.helpers",
	"settings.engine.paths",
	"diagnostics.engine.reports.snapshot",
	"diagnostics.engine.reports.crash_reporter",
	"core.logger.engine.logger",
	"updater.engine",
}




-- =====================================
-- =====================================
-- ======= 1/ Fixtures =================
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

--- A config_paths double for a user who chose CHOSEN_DIR in setup.
--- @return table
local function chosen_config_paths()
	return {
		is_initialized = function() return true end,
		get_config_dir = function() return CHOSEN_DIR end,
		get = function(key)
			if key == "ConfigTomlPath" then return CHOSEN_DIR .. "hammerspoon/config.toml" end
			return ""
		end,
	}
end

--- A resolver double answering like a packaged build.
--- @return table
local function stamped_snapshot()
	return { resolve_commit = function() return SHORT, Snapshot.COMMIT_SOURCE_BUILD end }
end

--- Loads the healthcheck helpers as the packaged app runs them.
--- @return table H
local function packaged_helpers()
	helpers.load_with_stubs("core.logger.engine.logger", {
		configdir = APP_SCRIPTS,
		execute = function() return "" end,
	})
	package.loaded["settings.engine.paths"] = chosen_config_paths()
	package.loaded["diagnostics.engine.reports.snapshot"] = stamped_snapshot()
	package.loaded["diagnostics.ui.healthcheck.helpers"] = nil
	return require("diagnostics.ui.healthcheck.helpers")
end




-- =====================================
-- =====================================
-- ======= 2/ The resolver =============
-- =====================================
-- =====================================

helpers.describe("build-commit: the macOS resolver", function()
	helpers.it("build-commit: a packaged app answers from its stamp, not a checkout", function()
		helpers.with_stub_scope(FIXTURE_MODULES, function()
			helpers.load_with_stubs("diagnostics.engine.reports.snapshot")
			local Collector = require("diagnostics.engine.reports.snapshot")
			local commit, source = Collector.resolve_commit({
				fs = fixture_fs({
					[APP_SHARED .. "/" .. Snapshot.BUILD_STAMP_FILE] = "commit=" .. SHA .. "\n",
				}),
				shared_root = APP_SHARED,
				source_dir = APP_SCRIPTS,
			})
			helpers.assert_eq(SHORT, commit)
			helpers.assert_eq(Snapshot.COMMIT_SOURCE_BUILD, source)
		end)
	end)

	helpers.it("build-commit: the boot snapshot's commit field is the stamp", function()
		helpers.with_stub_scope(FIXTURE_MODULES, function()
			helpers.load_with_stubs("diagnostics.engine.reports.snapshot")
			local Collector = require("diagnostics.engine.reports.snapshot")
			local values = Collector.collect({
				git_fs = fixture_fs({
					[APP_SHARED .. "/" .. Snapshot.BUILD_STAMP_FILE] = "commit=" .. SHA .. "\n",
				}),
				shared_root = APP_SHARED,
				source_dir = APP_SCRIPTS,
			}, {
				os_version = function() return nil end, runtime_version = function() return nil end,
				arch = function() return nil end, monitor_count = function() return nil end,
				main_screen_scale = function() return nil end, keyboard_layout = function() return nil end,
				elevated = function() return nil end, home = function() return nil end,
			})
			helpers.assert_eq(SHORT, values.commit)
		end)
	end)

	helpers.it("build-commit: an unknown commit is logged with the places it looked", function()
		helpers.with_stub_scope(FIXTURE_MODULES, function()
			local logger = helpers.make_logger_stub()
			local warnings = {}
			logger.warn = function(tag, fmt, ...)
				warnings[#warnings + 1] = tostring(tag) .. ": " .. string.format(fmt, ...)
			end
			helpers.load_with_stubs("core.logger.engine.logger")
			package.loaded["core.logger.engine.logger"] = logger
			package.loaded["diagnostics.engine.reports.snapshot"] = nil
			local Collector = require("diagnostics.engine.reports.snapshot")
			local commit, source = Collector.resolve_commit({
				fs = fixture_fs({}), shared_root = APP_SHARED, source_dir = APP_SCRIPTS,
			})
			helpers.assert_eq(Snapshot.UNKNOWN, commit)
			helpers.assert_eq(Snapshot.COMMIT_SOURCE_UNKNOWN, source)
			helpers.assert_eq(1, #warnings, "exactly one warning explains the unknown commit")
			helpers.assert_true(warnings[1]:find(Snapshot.BUILD_STAMP_FILE, 1, true) ~= nil, warnings[1])
			helpers.assert_true(warnings[1]:find(APP_SCRIPTS, 1, true) ~= nil, warnings[1])
			helpers.assert_eq(nil, warnings[1]:find("^" .. Snapshot.MODULE .. ":"),
				"the snapshot's grep tag stays reserved for the snapshot line")
		end)
	end)
end)




-- =====================================
-- =====================================
-- ======= 3/ Healthcheck ==============
-- =====================================
-- =====================================

helpers.describe("build-commit: the healthcheck of a packaged app", function()
	helpers.it("build-commit: reports the stamped commit and its origin, with no subprocess", function()
		helpers.with_stub_scope(FIXTURE_MODULES, function()
			local executed = {}
			local H = packaged_helpers()
			hs.execute = function(command)
				executed[#executed + 1] = command
				return ""
			end
			helpers.assert_eq(SHORT .. " (" .. Snapshot.COMMIT_SOURCE_BUILD .. ")", H.collect_versions().commit)
			helpers.assert_eq(0, #executed, "no subprocess: the bundle has no .git to ask")
		end)
	end)

	helpers.it("build-commit: the config dir is the chosen folder and the bundle is the app dir", function()
		helpers.with_stub_scope(FIXTURE_MODULES, function()
			local paths = packaged_helpers().collect_paths("diagnostics")
			helpers.assert_eq(CHOSEN_DIR, paths.config_dir,
				"the configuration directory is the one config.toml is read from")
			helpers.assert_eq(APP_SCRIPTS, paths.app_dir,
				"the bundle path is reported, under its own label")
		end)
	end)

	helpers.it("build-commit: an uninitialised config_paths is left unknown, not replaced by the bundle", function()
		helpers.with_stub_scope(FIXTURE_MODULES, function()
			local H = packaged_helpers()
			package.loaded["settings.engine.paths"] = { is_initialized = function() return false end }
			helpers.assert_nil(H.collect_paths("diagnostics").config_dir)
		end)
	end)
end)




-- =====================================
-- =====================================
-- ======= 4/ Crash report =============
-- =====================================
-- =====================================

helpers.describe("build-commit: the crash report of a packaged app", function()
	helpers.it("build-commit: carries the commit and both directories without system probes", function()
		helpers.with_stub_scope(FIXTURE_MODULES, function()
			helpers.load_with_stubs("core.logger.engine.logger", { configdir = APP_SCRIPTS })
			package.loaded["settings.engine.paths"] = chosen_config_paths()
			package.loaded["diagnostics.engine.reports.snapshot"] = stamped_snapshot()
			package.loaded["diagnostics.engine.reports.crash_reporter"] = nil
			local report = require("diagnostics.engine.reports.crash_reporter").report("boom")
			helpers.assert_eq(SHORT, report.git_hash)
			helpers.assert_eq(Snapshot.COMMIT_SOURCE_BUILD, report.commit_source)
			helpers.assert_eq(CHOSEN_DIR, report.config_dir)
			helpers.assert_eq(APP_SCRIPTS, report.script_dir)
		end)
	end)

	helpers.it("build-commit: the version is the launcher's, not Hammerspoon's", function()
		helpers.with_stub_scope(FIXTURE_MODULES, function()
			helpers.load_with_stubs("core.logger.engine.logger", { configdir = APP_SCRIPTS })
			package.loaded["settings.engine.paths"] = chosen_config_paths()
			package.loaded["diagnostics.engine.reports.snapshot"] = stamped_snapshot()
			package.loaded["updater.engine"] = { current_version = function() return "2.4.0" end }
			local saved_info = hs.processInfo
			hs.processInfo = { version = "1.0.3", bundleID = "fr.ergopti.ergoptia.hammerspoon" }
			package.loaded["diagnostics.engine.reports.crash_reporter"] = nil
			local ok, report = pcall(function()
				return require("diagnostics.engine.reports.crash_reporter").report("boom")
			end)
			hs.processInfo = saved_info
			helpers.assert_true(ok, tostring(report))
			helpers.assert_eq("2.4.0", report.version)
		end)
	end)

	helpers.it("build-commit: a resolver failure is reported as unknown, not raised", function()
		helpers.with_stub_scope(FIXTURE_MODULES, function()
			helpers.load_with_stubs("core.logger.engine.logger", { configdir = APP_SCRIPTS })
			package.loaded["settings.engine.paths"] = chosen_config_paths()
			package.loaded["diagnostics.engine.reports.snapshot"] = {
				resolve_commit = function() error("stamp read exploded") end,
			}
			package.loaded["diagnostics.engine.reports.crash_reporter"] = nil
			local report = require("diagnostics.engine.reports.crash_reporter").report("boom")
			helpers.assert_eq("unknown", report.git_hash)
			helpers.assert_eq("unknown", report.commit_source)
		end)
	end)
end)
