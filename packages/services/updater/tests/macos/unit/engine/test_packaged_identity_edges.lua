--- tests/unit/updater/engine/test_packaged_identity_edges.lua

--- ==============================================================================
--- MODULE: Packaged Updater Identity Edges (macOS)
--- DESCRIPTION:
--- The identity facade over refused shared defaults, a source or developer run,
--- a launcher without a version, releases with and without a macOS archive, the
--- system version and the build identity the About menu names.
--- ==============================================================================

local helpers = require("tests.helpers")

-- The application's file name comes from the products manifest.
local APP_NAME = require("core.text._generated.repo_paths").products["app.file_stem"]
local Log = require("tests.unit.updater.engine.updater_log_fixture")

local BUNDLE = require("core.text._generated.identifiers").bundle_ids.hammerspoon
local DEFAULTS = "updater/data/defaults.json"

--- Loads a fresh facade.
--- @param world table { bundle, info, version, defaults, path, developer, commit, system }.
--- @param case function fn(Updater, lines, world).
local function with_identity(world, case)
	Log.with_recorded_log({ "updater.engine", "core.fs.adapters.file_system",
		"core.lifecycle.engine.dev_source", "diagnostics.engine.reports.snapshot",
		"updater.adapters.host_system" }, function(lines)
		local RealFiles = require("core.fs.adapters.file_system")
		package.loaded["core.fs.adapters.file_system"] = setmetatable({ read = function(path)
			if world.defaults ~= nil and tostring(path):sub(-#DEFAULTS) == DEFAULTS then
				return world.defaults or nil
			end
			return RealFiles.read(path)
		end }, { __index = RealFiles })
		package.loaded["core.lifecycle.engine.dev_source"] = { is_active = function() return world.developer == true end }
		package.loaded["diagnostics.engine.reports.snapshot"] = { resolve_commit = function(opts)
			world.commit_calls = (world.commit_calls or 0) + 1
			world.commit_opts = opts
			return world.commit(opts)
		end }
		package.loaded["updater.adapters.host_system"] = { version = function() return world.system end }
		local real_getenv = os.getenv
		os.getenv = function(name)
			if name == "ERGOPTI_LAUNCHER_VERSION" then return world.version end
			return real_getenv(name)
		end
		-- The loader's path stub resolves shared files through this helper.
		local real_shared = helpers.shared
		helpers.shared = function(rel)
			if rel == DEFAULTS and world.path ~= nil then return world.path or nil end
			return real_shared(rel)
		end
		local ok, err = xpcall(function()
			local info = world.info
			if info == nil then info = { bundleID = world.bundle or BUNDLE } end
			local Updater = helpers.load_with_stubs("updater.engine", { processInfo = info })
			case(Updater, lines, world)
		end, debug.traceback)
		os.getenv, helpers.shared = real_getenv, real_shared
		if not ok then error(err, 0) end
	end)
end

local UNAVAILABLE = "Updater repository defaults unavailable; using the packaged identity."

helpers.describe("updater identity: the shared repository defaults", function()
	helpers.it("reads the owner and repository the shared defaults name", function()
		with_identity({ defaults = '{"github":{"owner":"acme","repo":"tool"}}' }, function(Updater, lines)
			helpers.assert_eq(Updater.GH_OWNER, "acme")
			helpers.assert_eq(Updater.GH_REPO, "tool")
			helpers.assert_eq(Updater.releases_page_url(), "https://github.com/acme/tool/releases")
			helpers.assert_eq(Log.texts(lines, "warn"), {})
		end)
	end)

	for label, world in pairs({
		no_path = { path = false }, empty_path = { path = "" }, unreadable = { defaults = false },
		not_json = { defaults = "{" }, not_an_object = { defaults = "7" }, no_github = { defaults = "{}" },
		github_not_object = { defaults = '{"github":"x"}' },
		no_owner = { defaults = '{"github":{"repo":"tool"}}' },
		empty_owner = { defaults = '{"github":{"owner":"","repo":"tool"}}' },
		owner_number = { defaults = '{"github":{"owner":7,"repo":"tool"}}' },
		no_repo = { defaults = '{"github":{"owner":"acme"}}' },
		empty_repo = { defaults = '{"github":{"owner":"acme","repo":""}}' },
		repo_number = { defaults = '{"github":{"owner":"acme","repo":7}}' },
	}) do
		helpers.it("keeps the packaged identity and says so (" .. label .. ")", function()
			with_identity(world, function(Updater, lines)
				helpers.assert_eq(Updater.GH_OWNER, "adrienm7")
				helpers.assert_eq(Updater.GH_REPO, "ergopti")
				helpers.assert_eq(Log.texts(lines, "warn"), { UNAVAILABLE })
				helpers.assert_eq(lines[1].tag, "updater")
			end)
		end)
	end
end)

helpers.describe("updater identity: the running build", function()
	for _, case in ipairs({
		{ label = "a developer clone", world = { developer = true, version = "1.2.3" }, source = true },
		{ label = "no process information", world = { info = false, version = "1.2.3" }, source = true },
		{ label = "a bare Hammerspoon", world = { bundle = "org.hammerspoon.Hammerspoon", version = "1.2.3" },
			source = true },
		{ label = "no bundle id", world = { info = {}, version = "1.2.3" }, source = true },
		{ label = "no launcher version", world = {}, source = false },
		{ label = "an empty launcher version", world = { version = "" }, source = false },
	}) do
		helpers.it("reads " .. case.label .. " as a local build", function()
			with_identity(case.world, function(Updater)
				helpers.assert_eq(Updater.is_local_source(), case.source)
				helpers.assert_eq(Updater.current_version(), "local")
			end)
		end)
	end

	helpers.it("follows the unreleased channel from source and the tag's channel when packaged", function()
		for _, case in ipairs({ { world = { developer = true, version = "1.2.3" }, channel = "dev" },
			{ world = { version = "1.2.3" }, channel = "main" },
			{ world = { version = "not-a-version" }, channel = "dev" } }) do
			with_identity(case.world, function(Updater)
				local registry = Updater.channels()
				helpers.assert_eq(registry.unreleased_build_channel, "dev")
				helpers.assert_eq(Updater.installed_channel(), case.channel, case.world.version)
			end)
		end
	end)

	helpers.it("answers the host version and the minimum system refusal from it", function()
		local MinimumSystem = require("updater.engine.minimum_system")
		local notes = "Fix.\nMinimum system: macOS 13.0"
		with_identity({ system = "12.3.1" }, function(Updater)
			helpers.assert_eq(Updater.system_version(), "12.3.1")
			local refusal = Updater.system_refusal(notes)
			helpers.assert_eq(refusal, MinimumSystem.refusal(notes, MinimumSystem.MACOS, "12.3.1"))
			helpers.assert_true(refusal ~= nil, "a release for a newer macOS is refused")
		end)
		with_identity({ system = "14.0.0" }, function(Updater)
			helpers.assert_nil(Updater.system_refusal(notes))
		end)
	end)
end)

helpers.describe("updater identity: a release's macOS archive", function()
	local function release(name)
		return '{"tag_name":"v1.0.0","assets":[{"name":"' .. name
			.. '","browser_download_url":"https://github.com/adrienm7/ergopti/releases/download/v1.0.0/'
			.. name .. '"}]}'
	end

	helpers.it("accepts each declared archive and nothing else", function()
		with_identity({}, function(Updater)
			local policy = require("core.fs.adapters.json_codec").decode(
				require("core.fs.adapters.file_system").read(helpers.shared("updater/data/defaults.json")))
			local identity = require("updater.engine.release_assets").resolve(policy)
			helpers.assert_true(#identity.archives >= 2)
			for _, archive in ipairs(identity.archives) do
				helpers.assert_eq(Updater.release_carries_platform(release(archive.name)), true, archive.name)
			end
			helpers.assert_eq(Updater.release_carries_platform(release("ergopti.exe")), false)
			helpers.assert_eq(Updater.release_carries_platform(nil), false)
			helpers.assert_eq(Updater.release_carries_platform(7), false)
		end)
	end)

	helpers.it("resolves the archive policy once for every release it judges", function()
		with_identity({}, function(Updater)
			local Archives = require("updater.engine.release_assets")
			local resolve, calls = Archives.resolve, 0
			Archives.resolve = function(...)
				calls = calls + 1
				return resolve(...)
			end
			local ok, err = pcall(function()
				Updater.release_carries_platform(release(APP_NAME .. ".app.zip"))
				Updater.release_carries_platform(release(APP_NAME .. ".app.zip"))
			end)
			Archives.resolve = resolve
			helpers.assert_true(ok, tostring(err))
			helpers.assert_eq(calls, 1)
		end)
	end)

	helpers.it("raises when the shared archive policy is refused", function()
		with_identity({ defaults = '{"github":{"owner":"a","repo":"b"}}' }, function(Updater)
			local ok, err = pcall(Updater.release_carries_platform, release(APP_NAME .. ".app.zip"))
			helpers.assert_eq(ok, false)
			helpers.assert_true(err:match("^the shared release archive policy refused: .") ~= nil, err)
		end)
	end)
end)

helpers.describe("updater identity: the build the About menu names", function()
	local Snapshot = require("diagnostics.engine.snapshot")

	for _, case in ipairs({
		{ world = { version = "1.2.3+9" }, commit = "abc123", source = "git",
			identity = { kind = "release", version = "1.2.3", commit = "abc123" },
			line = "Build identity: release build 1.2.3, commit abc123 (commit read from: git)." },
		{ world = { developer = true, version = "1.2.3" }, commit = "abc123", source = "git",
			identity = { kind = "local", version = "", commit = "abc123" },
			line = "Build identity: local build from source, commit abc123 (commit read from: git)." },
		{ world = {}, commit = "abc123", source = "git",
			identity = { kind = "local", version = "", commit = "abc123" },
			line = "Build identity: local build from source, commit abc123 (commit read from: git)." },
		{ world = { version = "1.2.3" }, commit = "guess", source = Snapshot.COMMIT_SOURCE_UNKNOWN,
			identity = { kind = "release", version = "1.2.3", commit = "" },
			line = "Build identity: release build 1.2.3, commit " .. Snapshot.UNKNOWN
				.. " (commit read from: " .. Snapshot.COMMIT_SOURCE_UNKNOWN .. ")." },
	}) do
		helpers.it("resolves " .. case.identity.kind .. " with a commit from " .. case.source, function()
			case.world.commit = function() return case.commit, case.source end
			with_identity(case.world, function(Updater, lines, world)
				local options = { marker = true }
				helpers.assert_eq(Updater.resolve_build_identity(options), case.identity)
				helpers.assert_true(world.commit_opts == options, "the test options reach the resolver")
				helpers.assert_eq(Log.texts(lines, "info"), { case.line })
			end)
		end)
	end

	helpers.it("logs a raising resolver and draws the identity without a commit", function()
		with_identity({ version = "1.2.3", commit = function() error("no stamp", 0) end }, function(Updater, lines)
			helpers.assert_eq(Updater.resolve_build_identity(), { kind = "release", version = "1.2.3", commit = "" })
			helpers.assert_eq(Log.texts(lines, "error"), { "Build commit resolution raised: no stamp." })
		end)
	end)

	helpers.it("resolves once per state and names the network document of that build", function()
		local RepositoryUrl = require("updater.engine.repository_url")
		with_identity({ version = "1.2.3", commit = function() return "abc123", "git" end },
			function(Updater, _, world)
				local first = Updater.build_identity()
				helpers.assert_true(Updater.build_identity() == first)
				helpers.assert_eq(world.commit_calls, 1)
				helpers.assert_eq(first.commit, "abc123")
				helpers.assert_eq(Updater.network_document_url(), RepositoryUrl.document_url(Updater.GH_OWNER,
					Updater.GH_REPO, first, RepositoryUrl.NETWORK_DOCUMENT))
			end)
	end)
end)
