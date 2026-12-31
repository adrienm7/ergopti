--- tests/unit/menu/ui/about/test_version_row.lua

--- ==============================================================================
--- MODULE: The About Version Row Names The Build And Its Commit (macOS)
--- DESCRIPTION:
--- The first row of the Version / Updates submenu read « ErgoptiPlus local »
--- for every source run and « ErgoptiPlus 0.0.0-dev.144 » for a release: no
--- commit, so nobody could tell which checkout or build a demo was running.
--- It now names the build kind and the commit through the shared formatter:
--- « Version 0.0.0-dev.144 (c3005e0b9) » for a stamped release, « Version
--- locale (c3005e0b9) » for a run from a source checkout, and « commit
--- inconnu » with a logged WARNING when neither the build stamp nor .git says.
---
--- The identity goes through the real resolver on in-memory fixtures of each
--- .git shape (loose ref, packed ref, detached HEAD, linked worktree) and the
--- row through the real builder and renderer with the shipped French wording.
--- ==============================================================================

local helpers = require("tests.helpers")
local Json = require("core.text.engine.json")
local Snapshot = require("diagnostics.engine.snapshot")

local SHA = "c3005e0b9aaaabbbbccccddddeeeeffff0000111"
local SHORT = "c3005e0b9"
local REPO = "/Users/dev/ergopti"
local SOURCE_DIR = REPO .. "/" .. require("core.text._generated.repo_paths").ids["ergoptia.macos"] .. "/updater/engine"
local SHARED = REPO .. "/" .. require("core.text._generated.repo_paths").ids["ergoptia.shared"]
local APP_SHARED = "/Applications/Ergoptia.app/Contents/Resources/" .. require("core.text._generated.repo_paths").ids["ergoptia.shared"]
local APP_SOURCE = "/Applications/Ergoptia.app/Contents/Resources/" .. require("core.text._generated.repo_paths").ids["ergoptia.macos"] .. "/updater/engine"

-- The modules a case replaces or reloads; restored after each case.
local FIXTURE_MODULES = {
	"core.logger.engine.logger",
	"diagnostics.engine.reports.snapshot",
	"updater.engine",
	"updater.ui.menu_about",
}




-- ================================
-- ================================
-- ======= 1/ Fixtures ============
-- ================================
-- ================================

--- Collapses "dir/.." segments, as the filesystem does for a relative
--- `commondir` pointer.
--- @param path string
--- @return string
local function normalise(path)
	local parts = {}
	for part in path:gmatch("[^/]+") do
		if part == ".." then parts[#parts] = nil elseif part ~= "." then parts[#parts + 1] = part end
	end
	return "/" .. table.concat(parts, "/")
end

--- Builds an in-memory filesystem from a path → content table.
--- @param files table
--- @return table
local function fixture_fs(files)
	return {
		read = function(path) return files[normalise(path)] end,
		exists = function(path) return files[normalise(path)] ~= nil end,
	}
end

-- One checkout per .git shape, each resolving to SHA.
local CHECKOUTS = {
	loose_ref = {
		[REPO .. "/.git/HEAD"] = "ref: refs/heads/dev\n",
		[REPO .. "/.git/refs/heads/dev"] = SHA .. "\n",
	},
	packed_ref = {
		[REPO .. "/.git/HEAD"] = "ref: refs/heads/dev\n",
		[REPO .. "/.git/packed-refs"] = "# pack-refs with: peeled fully-peeled sorted\n"
			.. "3b924cd46aaaabbbbccccddddeeeeffff0000111 refs/heads/main\n"
			.. SHA .. " refs/heads/dev\n",
	},
	detached_head = {
		[REPO .. "/.git/HEAD"] = SHA .. "\n",
	},
	worktree_file = {
		[REPO .. "/.git"] = "gitdir: /Users/dev/main/.git/worktrees/ergopti\n",
		["/Users/dev/main/.git/worktrees/ergopti/HEAD"] = "ref: refs/heads/wip/about-menu\n",
		["/Users/dev/main/.git/worktrees/ergopti/commondir"] = "../..\n",
		["/Users/dev/main/.git/refs/heads/wip/about-menu"] = SHA .. "\n",
	},
}

--- The shipped French catalogue, so the row is checked against real wording.
--- @return table
local function french()
	local handle = assert(io.open(helpers.shared("core/i18n/data/locales/fr.json"), "rb"))
	local decoded = Json.decode(handle:read("*a"))
	handle:close()
	return decoded
end

--- Loads the updater facade under a logger that records every warning and error.
--- @param is_local boolean What the process reports about its bundle.
--- @param version string What the launcher injected.
--- @return table Updater, table warnings, table errors
local function load_updater(is_local, version)
	local logger = helpers.make_logger_stub()
	local warnings, errors, infos = {}, {}, {}
	logger.info = function(tag, fmt, ...)
		infos[#infos + 1] = tostring(tag) .. ": " .. string.format(fmt, ...)
	end
	logger.warn = function(tag, fmt, ...)
		warnings[#warnings + 1] = tostring(tag) .. ": " .. string.format(fmt, ...)
	end
	logger.error = function(tag, fmt, ...)
		errors[#errors + 1] = tostring(tag) .. ": " .. string.format(fmt, ...)
	end
	helpers.load_with_stubs("core.logger.engine.logger")
	package.loaded["core.logger.engine.logger"] = logger
	package.loaded["diagnostics.engine.reports.snapshot"] = nil
	package.loaded["updater.engine"] = nil
	local Updater = require("updater.engine")
	Updater.is_local_source = function() return is_local end
	Updater.current_version = function() return version end
	return Updater, warnings, errors, infos
end

--- The first row of the About submenu for an identity, in French.
--- @param Updater table The facade whose identity the menu reads.
--- @return string title
--- @return table row The rendered row.
--- @param checks table|nil The automatic-check owner of the menu context.
--- @return string title, table row, table rows The version row, then every row.
local function version_row(Updater, checks)
	package.loaded["updater.ui.menu_about"] = nil
	local About = helpers.load_with_stubs("updater.ui.menu_about")
	local catalogue = french()
	require("core.i18n.engine.i18n").get = function(key) return catalogue[key] or key end
	local owner = { get = function() return "dev" end, set = function() end }
	local rows = About.build({ channel_owner = owner, update_checks = checks }, {
		start_at_login = function() error("Building About must not change startup.") end,
		uninstall = function() error("Building About must not uninstall the application.") end,
	}).submenu
	return rows[1].title, rows[1], rows
end




-- ================================
-- ================================
-- ======= 2/ Cases ===============
-- ================================
-- ================================

helpers.describe("menu_about: the version row names the build and its commit", function()
	helpers.it("a packaged release shows its version and its stamped commit", function()
		helpers.with_stub_scope(FIXTURE_MODULES, function()
			local Updater, warnings, _, infos = load_updater(false, "0.0.0-dev.144")
			local identity = Updater.resolve_build_identity({
				fs = fixture_fs({ [APP_SHARED .. "/" .. Snapshot.BUILD_STAMP_FILE] = "commit=" .. SHA .. "\n" }),
				shared_root = APP_SHARED, source_dir = APP_SOURCE,
			})
			helpers.assert_eq(identity, { kind = "release", version = "0.0.0-dev.144", commit = SHORT })
			-- Field report 2026-12-18: « (source build) » read as a developer build on a CI release.
			local logged = table.concat(infos, "\n")
			helpers.assert_contains(logged, "(commit read from: build)")
			helpers.assert_true(logged:find("source build", 1, true) == nil, logged)
			Updater.build_identity = function() return identity end
			helpers.assert_eq(version_row(Updater), "Version 0.0.0-dev.144 (" .. SHORT .. ")")
			helpers.assert_eq(#warnings, 0, "a stamped commit logs no warning")
		end)
	end)

	for shape, files in pairs(CHECKOUTS) do
		helpers.it("a source checkout says it is local and names its commit (" .. shape .. ")", function()
			helpers.with_stub_scope(FIXTURE_MODULES, function()
				local Updater, warnings = load_updater(true, "local")
				local identity = Updater.resolve_build_identity({
					fs = fixture_fs(files), shared_root = SHARED, source_dir = SOURCE_DIR,
				})
				helpers.assert_eq(identity, { kind = "local", version = "", commit = SHORT })
				Updater.build_identity = function() return identity end
				helpers.assert_eq(version_row(Updater), "Version locale (" .. SHORT .. ")")
				helpers.assert_eq(#warnings, 0, "a resolved commit logs no warning")
			end)
		end)
	end

	helpers.it("missing git data reads as an unknown commit, logged with its reason", function()
		helpers.with_stub_scope(FIXTURE_MODULES, function()
			local Updater, warnings = load_updater(true, "local")
			local identity = Updater.resolve_build_identity({
				fs = fixture_fs({}), shared_root = SHARED, source_dir = SOURCE_DIR,
			})
			helpers.assert_eq(identity, { kind = "local", version = "", commit = "" })
			Updater.build_identity = function() return identity end
			helpers.assert_eq(version_row(Updater), "Version locale (commit inconnu)")
			helpers.assert_eq(#warnings, 1, "exactly one warning explains the unknown commit")
			helpers.assert_true(warnings[1]:find("Build commit unknown", 1, true) ~= nil, warnings[1])
			helpers.assert_true(warnings[1]:find(SOURCE_DIR, 1, true) ~= nil, warnings[1])
		end)
	end)

	helpers.it("a resolver that raises is logged as an ERROR and reads as an unknown commit", function()
		helpers.with_stub_scope(FIXTURE_MODULES, function()
			local Updater, _, errors = load_updater(false, "1.2.3")
			package.loaded["diagnostics.engine.reports.snapshot"] = {
				resolve_commit = function() error("stamp read exploded", 0) end,
			}
			local identity = Updater.resolve_build_identity()
			helpers.assert_eq(identity, { kind = "release", version = "1.2.3", commit = "" })
			Updater.build_identity = function() return identity end
			helpers.assert_eq(version_row(Updater), "Version 1.2.3 (commit inconnu)")
			local raised = {}
			for _, line in ipairs(errors) do
				if line:find("stamp read exploded", 1, true) then raised[#raised + 1] = line end
			end
			helpers.assert_eq(#raised, 1, "the raise is logged once as an error: " .. table.concat(errors, " | "))
		end)
	end)

	-- Circut-inspired: the version names a build, and a click opens its notes.
	helpers.it("the version row opens the release notes instead of being greyed", function()
		helpers.with_stub_scope(FIXTURE_MODULES, function()
			local Updater = load_updater(false, "1.2.3")
			Updater.build_identity = function() return { kind = "release", version = "1.2.3", commit = SHORT } end
			local _, row = version_row(Updater)
			helpers.assert_true(row.disabled ~= true, "the version row is not greyed")
			helpers.assert_eq(type(row.fn), "function", "a click on the version row does something")
		end)
	end)

	helpers.it("(last-check-row) names the found release and says when the last automatic check ran", function()
		helpers.with_stub_scope(FIXTURE_MODULES, function()
			local Updater = load_updater(false, "1.2.3")
			Updater.build_identity = function() return { kind = "release", version = "1.2.3", commit = SHORT } end
			local at = os.time({ year = 2026, month = 12, day = 22, hour = 9, min = 5, sec = 0 })
			local record = { last_check_at = at, last_success_at = at }
			local found = { tag = "v1.2.4", channel = "dev" }
			local checks = {
				latest = function() return found end, check_record = function() return record end,
				interval = function() return 3600 end, interval_code = function() return "1h" end,
			}
			local function last_check(rows)
				for _, row in ipairs(rows) do
					if type(row.title) == "string" and row.title:find("Dernière vérification automatique", 1, true) then return row end
				end
			end
			local title, _, rows = version_row(Updater, checks)
			helpers.assert_eq(title, "Version 1.2.3 (" .. SHORT .. ") — v1.2.4 disponible")
			local row = last_check(rows)
			helpers.assert_eq(row.title, "Dernière vérification automatique : 22/12/2026 à 09:05")
			helpers.assert_true(row.disabled == true and row.fn == nil, "it informs and runs nothing")
			record, found = { last_check_at = at, failures = 1 }, nil
			title, _, rows = version_row(Updater, checks)
			helpers.assert_eq(title, "Version 1.2.3 (" .. SHORT .. ")")
			helpers.assert_eq(last_check(rows).title, "Dernière vérification automatique : 22/12/2026 à 09:05 (échec)")
			_, _, rows = version_row(Updater, nil)
			helpers.assert_eq(last_check(rows).title, "Dernière vérification automatique : aucune pour l’instant")
		end)
	end)

	helpers.it("the identity is resolved once, then served to every rebuild", function()
		helpers.with_stub_scope(FIXTURE_MODULES, function()
			local Updater = load_updater(true, "local")
			local calls = 0
			package.loaded["diagnostics.engine.reports.snapshot"] = {
				resolve_commit = function()
					calls = calls + 1
					return SHORT, Snapshot.COMMIT_SOURCE_GIT
				end,
			}
			local first = Updater.build_identity()
			helpers.assert_eq(version_row(Updater), "Version locale (" .. SHORT .. ")")
			helpers.assert_true(Updater.build_identity() == first, "the same identity is served again")
			helpers.assert_eq(calls, 1, "the commit is read once per Lua state")
		end)
	end)
end)
