--- tests/unit/core/lifecycle/test_build_commit.lua

--- ==============================================================================
--- TEST: Build commit and configuration directory in the diagnostics (Linux)
--- DESCRIPTION:
--- An installed package (.deb, .rpm, AppImage, Flatpak, tarball) carries no
--- .git, so every diagnostic surface answered "unknown" for the commit: the
--- healthcheck never sent one at all, the boot snapshot only read .git, and the
--- crash dump had no commit line. Package builds now stamp the commit into the
--- shared tree ({tools.build}/release/write_build_stamp.sh); these tests drive the shared
--- resolver and every Linux consumer of it, and pin the configuration directory
--- the healthcheck reports to the one the daemon reads its config from.
--- ==============================================================================

local helpers = require("tests.helpers")

local describe    = helpers.describe
local it          = helpers.it
local assert_eq   = helpers.assert_eq
local assert_true = helpers.assert_true

local Snapshot = require("diagnostics.engine.snapshot")

local SHA = "f58d15798aaaabbbbccccddddeeeeffff0000111"
local SHORT = "f58d15798"
local OTHER_SHA = "3b924cd46aaaabbbbccccddddeeeeffff0000111"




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

--- Runs body with package.loaded[name] replaced, restoring it afterwards.
--- @param name string
--- @param value any
--- @param body function
local function with_module(name, value, body)
	local previous = package.loaded[name]
	package.loaded[name] = value
	local ok, err = pcall(body)
	package.loaded[name] = previous
	if not ok then error(err, 0) end
end

-- A package tree with a stamp, and a checkout on another commit, so an answer
-- from the wrong source cannot pass.
local PACKAGE_FILES = {
	["/usr/lib/ergopti/_shared/" .. Snapshot.BUILD_STAMP_FILE] = "commit=" .. SHA .. "\n",
	["/usr/lib/.git/HEAD"] = OTHER_SHA .. "\n",
}




-- =====================================
-- =====================================
-- ======= 2/ Shared resolver ==========
-- =====================================
-- =====================================

describe("Build commit: the shared stamp parser and resolver", function()
	it("parses the stamp the build writes into an abbreviated commit", function()
		assert_eq(SHORT, (Snapshot.parse_build_stamp("commit=" .. SHA .. "\n")))
		assert_eq(SHORT, (Snapshot.parse_build_stamp("commit=" .. SHA:upper() .. "\r\n")),
			"case and CRLF from a hand-copied stamp still resolve to the canonical id")
	end)

	it("rejects a stamp whose commit is not a full id, with the reason", function()
		local commit, reason = Snapshot.parse_build_stamp("commit=__BUNDLE_COMMIT__\n")
		assert_eq(nil, commit)
		assert_true(reason ~= nil and reason:find("__BUNDLE_COMMIT__", 1, true) ~= nil, tostring(reason))
		commit, reason = Snapshot.parse_build_stamp("version=3.0.0\n")
		assert_eq(nil, commit)
		assert_true(reason ~= nil and reason:find("no commit entry", 1, true) ~= nil, tostring(reason))
	end)

	it("reports an absent stamp as absent, not as invalid", function()
		local commit, reason = Snapshot.build_commit(fixture_fs({}), "/usr/lib/ergopti/_shared")
		assert_eq(nil, commit)
		assert_eq(nil, reason)
	end)

	it("prefers the build stamp over any git checkout", function()
		local commit, source = Snapshot.resolve_commit(fixture_fs(PACKAGE_FILES),
			"/usr/lib/ergopti/_shared/", "/usr/lib/ergopti")
		assert_eq(SHORT, commit)
		assert_eq(Snapshot.COMMIT_SOURCE_BUILD, source)
	end)

	it("never hides a broken stamp behind a git answer", function()
		local commit, source, detail = Snapshot.resolve_commit(fixture_fs({
			["/usr/lib/ergopti/_shared/" .. Snapshot.BUILD_STAMP_FILE] = "commit=nope\n",
			["/usr/lib/.git/HEAD"] = OTHER_SHA .. "\n",
		}), "/usr/lib/ergopti/_shared", "/usr/lib/ergopti")
		assert_eq(Snapshot.UNKNOWN, commit)
		assert_eq(Snapshot.COMMIT_SOURCE_UNKNOWN, source)
		assert_true(detail ~= nil and detail:find("nope", 1, true) ~= nil, tostring(detail))
	end)

	it("answers a source run from its git checkout", function()
		local commit, source = Snapshot.resolve_commit(fixture_fs({
			["/repo/.git/HEAD"] = OTHER_SHA .. "\n",
		}), "/repo/" .. require("core.text._generated.repo_paths").ids["ergoptia.shared"], "/repo/" .. require("core.text._generated.repo_paths").ids["ergoptia.linux"])
		assert_eq("3b924cd46", commit)
		assert_eq(Snapshot.COMMIT_SOURCE_GIT, source)
	end)

	it("answers an install.sh copy of a checkout from its stamp, as a git commit", function()
		-- The installed copy has no .git: without the stamp install.sh writes,
		-- every start logged « Build commit unknown » (field report 2026-11-25).
		local commit, source, detail = Snapshot.resolve_commit(fixture_fs({
			["/home/u/.local/lib/ergopti/_shared/" .. Snapshot.BUILD_STAMP_FILE] = "commit=" .. SHA .. "\n"
				.. Snapshot.BUILD_STAMP_SOURCE_KEY .. "=" .. Snapshot.BUILD_STAMP_SOURCE_CHECKOUT .. "\n",
		}), "/home/u/.local/lib/ergopti/_shared", "/home/u/.local/lib/ergopti/linux")
		assert_eq(SHORT, commit)
		assert_eq(Snapshot.COMMIT_SOURCE_GIT, source, "the commit is the checkout's, not a release build's")
		assert_eq(nil, detail)
	end)

	it("answers unknown with both places it looked when neither exists", function()
		local commit, source, detail = Snapshot.resolve_commit(fixture_fs({}), "/opt/e/common", "/opt/e/linux")
		assert_eq(Snapshot.UNKNOWN, commit)
		assert_eq(Snapshot.COMMIT_SOURCE_UNKNOWN, source)
		assert_true(detail:find(Snapshot.BUILD_STAMP_FILE, 1, true) ~= nil, detail)
		assert_true(detail:find("/opt/e/linux", 1, true) ~= nil, detail)
	end)

	it("the source tree ships no stamp, so a checkout reports its real HEAD", function()
		local Paths = require("core.fs.engine.paths")
		local stamp = Paths.shared(Snapshot.BUILD_STAMP_FILE)
		local fh = stamp and io.open(stamp, "r")
		if fh then fh:close() end
		assert_eq(nil, fh, "a committed or leftover stamp would make every source run claim that build")
	end)
end)




-- =====================================
-- =====================================
-- ======= 3/ Linux consumers ==========
-- =====================================
-- =====================================

describe("Build commit: the Linux snapshot resolves and logs", function()
	local Collector = helpers.load_module("diagnostics.engine.reports.snapshot")

	it("the snapshot's commit field is the package stamp", function()
		local values = Collector.collect({
			shared_root = "/usr/lib/ergopti/_shared", script_dir = "/usr/lib/ergopti",
		}, fixture_fs(PACKAGE_FILES))
		assert_eq(SHORT, values.commit)
	end)

	it("an unknown commit is logged with its reason, never silently", function()
		local commit, source
		local lines = capture_logs(function()
			commit, source = Collector.resolve_commit({
				env = fixture_fs({}), shared_root = "/opt/e/common", source_dir = "/opt/e/linux",
			})
		end)
		assert_eq(Snapshot.UNKNOWN, commit)
		assert_eq(Snapshot.COMMIT_SOURCE_UNKNOWN, source)
		local logged = false
		for _, line in ipairs(lines) do
			if line:find("[WARNING]", 1, true) and line:find("Build commit unknown", 1, true)
				and line:find(Snapshot.BUILD_STAMP_FILE, 1, true) then
				logged = true
			end
		end
		assert_true(logged, "expected a WARNING naming the missing stamp; got:\n" .. table.concat(lines, "\n"))
	end)

	it("a resolved commit logs no warning", function()
		local lines = capture_logs(function()
			Collector.resolve_commit({
				env = fixture_fs(PACKAGE_FILES), shared_root = "/usr/lib/ergopti/_shared",
				source_dir = "/usr/lib/ergopti",
			})
		end)
		for _, line in ipairs(lines) do
			assert_eq(nil, line:find("Build commit unknown", 1, true), line)
		end
	end)
end)

describe("Build commit: the healthcheck reports the commit and the real config dir", function()
	it("sends the resolved commit, its source, the config dir and the script dir", function()
		local ConfigPaths = require("settings.engine.paths")
		local Paths = require("core.fs.engine.paths")
		local handler = helpers.load_module("diagnostics.ui.healthcheck.bridge")
		local result
		with_module("diagnostics.engine.reports.snapshot", {
			resolve_commit = function() return SHORT, Snapshot.COMMIT_SOURCE_BUILD end,
			system_facts = function() return {} end,
		}, function()
			result = handler.build_snapshot({}, false)
		end)
		assert_true(type(result) == "table" and type(result.sections) == "table", "the snapshot carries its sections")
		assert_eq(SHORT .. " (" .. Snapshot.COMMIT_SOURCE_BUILD .. ")", result.sections.versions.commit,
			"the page's commit row names the commit and where it came from, never unknown")
		local paths = result.sections.paths
		assert_eq(ConfigPaths.get_config_dir(), paths.config_dir,
			"the config dir is the one config_paths resolves, not the install tree")
		assert_eq(Paths.driver_root(), paths.app_dir)
		assert_true(paths.config_dir ~= paths.app_dir, "the config dir and the app dir are different places")
	end)
end)

describe("Build commit: the crash dump names the build and the config dir", function()
	it("writes the resolved commit and the configuration directory", function()
		require("tests.support.diagnostics.crash_admission").with_output(function(redact, parts)
			local ConfigPaths = require("settings.engine.paths")
			local Reporter = helpers.load_module("diagnostics.engine.reports.crash_reporter")
			with_module("diagnostics.engine.reports.snapshot", {
				resolve_commit = function() return SHORT, Snapshot.COMMIT_SOURCE_BUILD end,
			}, function()
				local ok, err = pcall(Reporter.dump, "engine", "boom")
				if not ok then error(err, 0) end
				assert_true(err == true, "metadata dump must acknowledge its retained redacted output")
			end)
			local body = table.concat(parts)
			local report = require("core.text.engine.json").decode(body)
			assert_true(report ~= nil, "the dump is the shared JSON report: " .. body)
			assert_true(report.git_hash == SHORT and report.commit_source == "build", body)
			assert_true(report.config_dir == redact(ConfigPaths.get_config_dir()), body)
		end)
	end)

	it("a resolver failure is written as its reason and the dump survives", function()
		require("tests.support.diagnostics.crash_admission").with_output(function(redact, parts)
			local Reporter = helpers.load_module("diagnostics.engine.reports.crash_reporter")
			with_module("diagnostics.engine.reports.snapshot", {
				resolve_commit = function() error("stamp read exploded") end,
			}, function()
				local ok, err = pcall(Reporter.dump, "engine", "boom")
				if not ok then error(err, 0) end
				assert_true(err == true, "metadata dump must acknowledge its retained redacted output")
			end)
			local body = table.concat(parts)
			local report = require("core.text.engine.json").decode(body)
			assert_true(report ~= nil, "the dump is the shared JSON report: " .. body)
			assert_true(report.git_hash:find("unknown (resolution failed:", 1, true) == 1, body)
			assert_true(report.git_hash:find("stamp read exploded", 1, true) ~= nil, body)
			assert_true(report.error_msg == "boom", "the dump itself is still written")
		end)
	end)
end)
