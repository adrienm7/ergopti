--- tests/unit/settings/paths/test_paths_init_mutation.lua

--- ==============================================================================
--- MODULE: Config Paths, Initialization
--- DESCRIPTION:
--- Pins the defaults before initialization and every answer of initialization:
--- the paths.toml it reads and publishes, each refusal and its log line.
--- ==============================================================================

local helpers = require("tests.helpers")
local Fixture = require("tests.support.settings.paths_mutation_fixture")
local with_paths = Fixture.with_paths
local document = Fixture.document
local success = Fixture.success
local START = Fixture.START
local BASE = Fixture.BASE
local ADJACENT = Fixture.ADJACENT
local MANAGED = Fixture.MANAGED
local APP = Fixture.APP
local SLUG = Fixture.SLUG
local FORMER_SLUG = Fixture.FORMER_SLUG
local DEFAULT_CONFIG = Fixture.DEFAULT_CONFIG
local DEFAULT_LOGS = Fixture.DEFAULT_LOGS





-- ========================================
-- ========================================
-- ======= 1/ Before Initialization =======
-- ========================================
-- ========================================

helpers.describe("config paths before initialization", function()
	helpers.it("resolves the defaults from HOME and reads the bootstrap once", function()
		with_paths(nil, function(f)
			helpers.assert_eq(f.paths.is_initialized(), false)
			helpers.assert_eq(f.paths.get_default_config_dir(), DEFAULT_CONFIG)
			helpers.assert_eq(f.paths.get_default_logs_dir(), DEFAULT_LOGS)
			helpers.assert_eq(f.reads, {}, "a default needs no file")
			helpers.assert_eq(f.paths.get_config_dir(), DEFAULT_CONFIG)
			helpers.assert_eq(f.paths.get_logs_dir(), DEFAULT_LOGS)
			helpers.assert_eq(#f.reads, 1)
			helpers.assert_true(f.reads[1]:sub(1, 1) == "/" and f.reads[1]:find("/macos/paths%.toml$") ~= nil,
				"the bootstrap beside init.lua at the driver root: " .. f.reads[1])
			helpers.assert_eq({ f.lines, f.made }, { {}, {} })
		end)
	end)

	helpers.it("reads the managed bootstrap only when the launcher exported an absolute one", function()
		with_paths({ managed = MANAGED }, function(f)
			f.files[MANAGED] = 'ConfigDirPath = "/data/cfg"\nLogsDirPath = "/data"\n'
			helpers.assert_eq(f.paths.get_logs_dir(), "/data/" .. APP .. "/", "the logs folder alone loads the bootstrap")
			helpers.assert_eq(f.paths.get_config_dir(), "/data/cfg/")
			helpers.assert_eq(f.reads, { MANAGED })
		end)
		for _, managed in ipairs({ "", "relative/paths.toml" }) do
			with_paths({ managed = managed }, function(f)
				f.paths.get_config_dir()
				helpers.assert_eq(#f.reads, 1)
				helpers.assert_true(f.reads[1]:sub(1, 1) == "/", f.reads[1])
			end)
		end
	end)

	helpers.it("falls back to the driver folder without a home", function()
		for _, home in ipairs({ false, "" }) do
			with_paths({ home = home }, function(f)
				helpers.assert_eq(f.paths.init(BASE), true)
				helpers.assert_eq(f.paths.get_default_config_dir(), BASE)
				helpers.assert_eq(f.paths.get_config_dir(), BASE)
				helpers.assert_eq(f.paths.get_default_logs_dir(), "/tmp/" .. APP .. "/")
				helpers.assert_eq(f.files[ADJACENT], document(nil, nil, "~/.config/" .. SLUG .. "/", "/tmp/" .. APP .. "/"))
			end)
		end
	end)
end)





-- =================================
-- =================================
-- ======= 2/ Initialization =======
-- =================================
-- =================================

--- First start, duplicate calls and stored folders.
local function first_start_cases()
	helpers.it("publishes a commented template and the default folder on a first start", function()
		with_paths(nil, function(f)
			helpers.assert_eq(f.paths.init(BASE), true)
			helpers.assert_eq(f.paths.is_initialized(), true)
			helpers.assert_eq(f.files, { [ADJACENT] = document() })
			helpers.assert_eq(f.lines, {
				START, "info paths.toml not found — generating with defaults at '" .. ADJACENT .. "'.", success(DEFAULT_CONFIG),
			})
			helpers.assert_eq(f.followed, { DEFAULT_CONFIG })
			helpers.assert_eq(f.made, {
				"/driver/", "/home/", "/home/me/", "/home/me/.config/", "/home/me/.config/" .. SLUG .. "/",
			})
			helpers.assert_eq(f.paths.set_paths("/data/cfg", nil), true, "the published template is the next precondition")
		end)
	end)

	helpers.it("refuses an unusable base and a second initialization", function()
		with_paths(nil, function(f)
			for _, base in ipairs({ "", 7 }) do
				f.fresh()
				helpers.assert_eq(f.paths.init(base), false)
				helpers.assert_eq(f.lines, { START, "error M.init(): base_dir must be a non-empty string — module non-functional." })
				helpers.assert_eq(f.paths.is_initialized(), false)
			end
			helpers.assert_eq(f.paths.init(BASE), true)
			f.fresh()
			helpers.assert_eq(f.paths.init("/elsewhere/"), false)
			helpers.assert_eq(f.lines, { START, "warn M.init() called more than once — ignoring duplicate call." })
			helpers.assert_eq({ f.made, f.reads }, { {}, {} })
		end)
	end)

	helpers.it("loads stored folders without creating the default one", function()
		with_paths({ managed = MANAGED }, function(f)
			f.files[MANAGED] = 'ConfigDirPath = "/data/cfg/"\nLogsDirPath = "/data/' .. FORMER_SLUG .. '/"\n'
			local stored = f.files[MANAGED]
			helpers.assert_eq(f.paths.init(BASE), true)
			helpers.assert_eq(f.lines, { START, "debug Paths loaded from '" .. MANAGED .. "'.", success("/data/cfg/") })
			helpers.assert_eq(f.made, { "/driver/", "/home/", "/home/me/", "/home/me/support/" }, "the base and the bootstrap folder")
			helpers.assert_eq(f.files, { [MANAGED] = stored })
			helpers.assert_eq(f.reads, { MANAGED })
			helpers.assert_eq(f.paths.get_logs_dir(), "/data/" .. FORMER_SLUG .. "/", "a former application name is kept")
			helpers.assert_eq(f.followed, { "/data/cfg/" })
			helpers.assert_eq(f.paths.set_paths("", nil), true, "the loaded bytes are the next precondition")
		end)
	end)

	helpers.it("treats an empty stored value as the default", function()
		with_paths(nil, function(f)
			f.files[ADJACENT] = 'ConfigDirPath = ""\nLogsDirPath = ""\n'
			helpers.assert_eq(f.paths.init(BASE), true)
			helpers.assert_eq({ f.paths.get_config_dir(), f.paths.get_logs_dir() }, { DEFAULT_CONFIG, DEFAULT_LOGS })
			helpers.assert_eq(f.paths.set_paths(nil, "/data"), true)
			helpers.assert_eq(f.files[ADJACENT], document(nil, "/data/" .. APP .. "/"), "an empty value is written as the template")
		end)
	end)
end

--- Unreadable, malformed and home-relative bootstraps.
local function bootstrap_refusal_cases()
	helpers.it("refuses a malformed bootstrap, publishes nothing and keeps refusing writes", function()
		for source, reason in pairs({
			["not = [toml"] = "invalid paths.toml syntax",
			["ConfigDirPath = 7\n"] = "ConfigDirPath must be a string or empty",
			['ConfigDirPath = "cfg"\n'] = "ConfigDirPath must be an absolute path",
			['ConfigDirPath = "~me/cfg"\n'] = "ConfigDirPath must be an absolute path",
			["LogsDirPath = 7\n"] = "LogsDirPath must be a string or empty",
			['LogsDirPath = "logs"\n'] = "LogsDirPath must be an absolute path",
		}) do
			with_paths(nil, function(f)
				f.files[ADJACENT] = source
				helpers.assert_eq(f.paths.init(BASE), false)
				helpers.assert_eq(f.lines, { START,
					"error paths.toml is unreadable or malformed; default publication refused (" .. reason .. ")." })
				helpers.assert_eq(f.files[ADJACENT], source)
				helpers.assert_eq(f.paths.is_initialized(), false)
				helpers.assert_eq(f.paths.get_config_dir(), DEFAULT_CONFIG)
				helpers.assert_eq({ f.paths.set_paths("/data/cfg", nil) }, { false, "paths.toml is unreadable or malformed" })
			end)
		end
	end)

	helpers.it("reports an unreadable bootstrap but takes a missing folder as absence", function()
		with_paths(nil, function(f)
			f.read_faults = { [ADJACENT] = { "open", "permission denied" } }
			helpers.assert_eq(f.paths.init(BASE), false)
			helpers.assert_eq(f.lines[2], "error Cannot read the path bootstrap '" .. ADJACENT .. "' (open) — permission denied.")
			helpers.assert_contains(f.lines[3], "default publication refused (permission denied)")
			f.fresh()
			f.read_faults = { [ADJACENT] = { "lookup", "a missing path prefix: /driver" } }
			helpers.assert_eq(f.paths.init(BASE), false, "only the adapter's own prefix proves absence")
			f.read_faults = { [ADJACENT] = { "lookup" } }
			helpers.assert_eq(f.paths.init(BASE), false)
			f.fresh()
			f.read_faults = { [ADJACENT] = { "lookup", "missing path prefix: /driver" } }
			helpers.assert_eq(f.paths.init(BASE), true)
			helpers.assert_eq(f.files[ADJACENT], document())
			helpers.assert_contains(f.lines[2], "info paths.toml not found")
		end)
	end)

	helpers.it("expands a stored home-relative folder once and writes it back", function()
		for stored, expanded in pairs({ ["~"] = "/home/me/", ["~/cfg"] = "/home/me/cfg/" }) do
			with_paths({ home = "/home/me//" }, function(f)
				f.files[ADJACENT] = 'ConfigDirPath = "' .. stored .. '"\n'
				helpers.assert_eq(f.paths.init(BASE), true)
				helpers.assert_eq(f.paths.get_config_dir(), expanded)
				helpers.assert_contains(f.files[ADJACENT], 'ConfigDirPath = "' .. expanded .. '"')
				helpers.assert_eq({ f.lines[2], f.lines[3] }, { "info Paths saved to '" .. ADJACENT .. "'.",
					"info Expanded the legacy ~ ConfigDirPath to '" .. expanded .. "'." })
			end)
		end
		with_paths(nil, function(f)
			f.files[ADJACENT] = 'ConfigDirPath = "~/cfg"\n'
			f.on_write = function() return false, "disk full" end
			helpers.assert_eq(f.paths.init(BASE), true, "the expansion still serves this session")
			helpers.assert_eq(f.paths.get_config_dir(), "/home/me/cfg/")
			helpers.assert_eq(f.lines[2], "error Cannot publish paths file '" .. ADJACENT .. "'.")
			helpers.assert_eq(f.lines[3], "warn Legacy ~ ConfigDirPath expanded for this session only; rewriting '"
				.. ADJACENT .. "' failed (disk full).")
		end)
		for _, home in ipairs({ false, "home/me" }) do
			with_paths({ home = home }, function(f)
				f.files[ADJACENT] = 'ConfigDirPath = "~/cfg"\n'
				helpers.assert_eq(f.paths.init(BASE), false)
				helpers.assert_contains(f.lines[2], "(ConfigDirPath starts with ~ but HOME is not an absolute path)")
			end)
		end
	end)
end

--- Concurrent publication and an unavailable default folder.
local function publication_cases()
	helpers.it("adopts the bootstrap another process published first, or says why it cannot", function()
		with_paths(nil, function(f)
			f.on_create = function(path) f.files[path] = 'ConfigDirPath = "/data/cfg/"\n' end
			helpers.assert_eq(f.paths.init(BASE), true)
			helpers.assert_eq(f.paths.get_config_dir(), "/data/cfg/")
			f.on_create = nil
			helpers.assert_eq(f.paths.set_paths("/data/other/", nil), true, "the winner's bytes are the next precondition")
		end)
		with_paths(nil, function(f)
			f.on_create = function(path) f.files[path] = "not = [toml" end
			helpers.assert_eq(f.paths.init(BASE), false)
			helpers.assert_eq(f.lines[3], "error Concurrent paths.toml publication could not be loaded (invalid paths.toml syntax).")
			helpers.assert_eq({ f.paths.set_paths("/data/cfg", nil) }, { false, "paths.toml source snapshot is unavailable" })
			helpers.assert_eq(f.paths.get_config_dir(), DEFAULT_CONFIG)
			helpers.assert_eq(f.files[ADJACENT], "not = [toml", "bytes never read are never replaced")
			f.files[ADJACENT] = 'ConfigDirPath = "/data/repaired/"\n'
			helpers.assert_eq({ f.paths.set_paths("/data/cfg", nil) }, { false, "paths.toml source snapshot is unavailable" })
			helpers.assert_eq(f.paths.get_config_dir(), DEFAULT_CONFIG, "nor adopted without a prior state to compare")
		end)
		with_paths(nil, function(f)
			f.on_create = function() return false, "error", "disk full" end
			helpers.assert_eq(f.paths.init(BASE), false)
			helpers.assert_eq(f.lines[3], "error paths.toml default publication failed (disk full).")
			helpers.assert_eq(f.paths.is_initialized(), false)
		end)
	end)

	helpers.it("refuses to start without the default configuration folder", function()
		with_paths(nil, function(f)
			f.sealed = true
			helpers.assert_eq(f.paths.init(BASE), false)
			helpers.assert_eq(f.lines[#f.lines], "error The default configuration directory is unavailable; initialization refused.")
			helpers.assert_eq({ f.paths.is_initialized(), f.followed }, { false, {} })
		end)
	end)
end

helpers.describe("config paths initialization", function()
	first_start_cases()
	bootstrap_refusal_cases()
	publication_cases()
end)
