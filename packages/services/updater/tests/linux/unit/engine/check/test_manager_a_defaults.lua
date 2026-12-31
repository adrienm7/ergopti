--- tests/unit/updater/engine/check/test_manager_a_defaults.lua

--- ==============================================================================
--- MODULE: What The Updater Reads When It Loads (Linux)
--- DESCRIPTION:
--- The shared defaults give the repository and the assets; a file that cannot
--- be used is named, and a system without storage or timers still checks.
--- ==============================================================================

local helpers = require("tests.helpers")

-- The application's file name comes from the products manifest.
local APP_NAME = require("core.text.engine.repo_paths").products["app.file_stem"]

-- A release server is told the running version, not one written by hand.
local AGENT = APP_NAME .. "-Updater-Linux/" .. require("updater.engine.version").VERSION
local Fixture = require("tests.unit.updater.engine.check.manager_a_fixture")
local Json = require("core.text.engine.json")

local UNDECLARED = "updater defaults do not declare update_check.releases_url"
local UNREADABLE = "defaults.json not readable — using hardcoded updater fallback."

local function shared_defaults()
	local path = require("core.fs.engine.paths").shared("updater/data/defaults.json")
	return Json.decode(assert(require("core.fs.adapters.file_system").read(path)))
end

helpers.describe("the updater's shared defaults", function()
	helpers.it("(a-defaults-read) says which file gave the defaults, under its own name", function()
		local h = Fixture.load()
		helpers.assert_true(h.said("debug", "Loaded updater defaults from "))
		helpers.assert_true(h.said("debug", "updater/data/defaults.json."))
		for _, line in ipairs(h.lines) do
			if line.text:find("Loaded updater defaults", 1, true) then
				helpers.assert_eq(line.tag, "updater.engine.manager")
			end
		end
		helpers.assert_true(not h.said("warn", UNREADABLE))
	end)

	helpers.it("(a-defaults-unusable) warns and refuses to load without a release list address", function()
		for label, options in pairs({
			["no path"] = { no_defaults_path = true },
			["no file"] = { defaults = false },
			["not an object"] = { defaults = "42" },
		}) do
			local h = Fixture.load(options)
			helpers.assert_eq(h.error and h.error:sub(-#UNDECLARED), UNDECLARED, label)
			helpers.assert_true(h.said("warn", UNREADABLE), label)
		end
	end)

	helpers.it("(a-defaults-nowhere) reads no file when the defaults have no path", function()
		local h = Fixture.load({ no_defaults_path = true })
		for _, path in ipairs(h.reads) do helpers.assert_true(path ~= "nil", "a path that does not exist was read") end
	end)

	helpers.it("(a-defaults-repository) falls back to this repository when the file names none", function()
		local defaults = shared_defaults()
		defaults.github = nil
		local h = Fixture.load({ defaults = Json.encode(defaults) })
		helpers.assert_nil(h.error)
		helpers.assert_eq({ h.manager.GH_OWNER, h.manager.GH_REPO }, { "adrienm7", "ergopti" })
	end)

	helpers.it("(a-defaults-timing) names an invalid timing without a source position", function()
		local defaults = shared_defaults()
		defaults.timing.reevaluate_sec = 0
		local h = Fixture.load({ defaults = Json.encode(defaults) })
		helpers.assert_eq(h.error, "updater defaults declare an invalid timing: reevaluate_sec must be positive")
	end)

	helpers.it("(a-defaults-assets) names the AppImage checksum beside the AppImage", function()
		local m = Fixture.load().manager
		helpers.assert_eq(m.LINUX_APPIMAGE_CHECKSUM_NAME, shared_defaults().release_assets.linux_appimage .. ".sha256")
	end)

	helpers.it("(a-network-document) points at this repository's network document", function()
		local m = Fixture.load().manager
		local RepositoryUrl = require("updater.engine.repository_url")
		local expected = RepositoryUrl.document_url(m.GH_OWNER, m.GH_REPO,
			require("updater.engine.version").identity(), RepositoryUrl.NETWORK_DOCUMENT)
		helpers.assert_eq(m.network_document_url(), expected)
		helpers.assert_contains(expected, "https://")
	end)
end)

helpers.describe("an updater without a storage or a scheduler", function()
	helpers.it("(a-no-storage) still reads the release list and says the copy is not kept", function()
		local h = Fixture.load({ no_storage = true, no_timer = true })
		local m = h.manager
		local requests, answers = {}, {}
		m._http_client = { get = function(_, _, options, callback)
			local request = { options = options, callback = callback }
			requests[#requests + 1] = request
			return true, {
				is_settled = function() return request.result ~= nil end,
				settled_result = function() return request.result end,
				on_settled = function(_, listener) request.listener = listener; return true end,
				cancel = function() return true end,
			}
		end }
		m._fetch_releases("main", function(body) answers[#answers + 1] = body end)
		requests[1].result = require("tests.support.updater.release_transport").ok('[{"tag_name":"v1.0.1"}]')
		requests[1].listener()
		helpers.assert_eq(answers, { '[{"tag_name":"v1.0.1"}]' })
		helpers.assert_true(h.said("error", "The release-list copies could not be saved; this session keeps them."))
		helpers.assert_nil(m.check_record())
		helpers.assert_true(h.said("error", "The update-check storage cannot perform an exact read."))
		helpers.assert_eq(m.stop_background_checks(), true)
	end)

	helpers.it("(a-user-agent) names itself to GitHub", function()
		local h = Fixture.boot()
		h.check()
		helpers.assert_eq(h.last().headers["User-Agent"], AGENT)
	end)

	helpers.it("(a-checksum-bound) reads at most 4096 bytes of an AppImage checksum", function()
		local h, m = Fixture.boot()
		m._resolve_installation = function() return { kind = "appimage", appimage = "/nowhere/x.AppImage" } end
		local deps
		local Update = require("updater.engine.appimage_update")
		Fixture.with(Update, "new", function(given)
			deps = given
			return { stage = function() return true end, refusal = function() return nil end }
		end, function()
			m.download_release({ tag = "v2.0.0", download_url = "https://x/a", checksum_url = "https://x/a.sha256" })
		end)
		helpers.assert_eq(deps.max_checksum_bytes, 4096)
		helpers.assert_eq(deps.headers["User-Agent"], AGENT)
		helpers.assert_eq(h.manager.get_state(), "downloading")
	end)
end)
