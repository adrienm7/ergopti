--- tests/unit/settings/paths/test_paths_write_mutation.lua

--- ==============================================================================
--- MODULE: Config Paths, Writing
--- DESCRIPTION:
--- Pins what a change of folders writes, refuses, rolls back and adopts.
--- ==============================================================================

local helpers = require("tests.helpers")
local Fixture = require("tests.support.settings.paths_mutation_fixture")
local with_paths = Fixture.with_paths
local document = Fixture.document
local BASE = Fixture.BASE
local ADJACENT = Fixture.ADJACENT
local MANAGED = Fixture.MANAGED
local APP = Fixture.APP
local SLUG = Fixture.SLUG
local DEFAULT_CONFIG = Fixture.DEFAULT_CONFIG
local DEFAULT_LOGS = Fixture.DEFAULT_LOGS





-- ==========================
-- ==========================
-- ======= 1/ Writing =======
-- ==========================
-- ==========================

--- Runs one case over an initialized default resolver.
local function with_defaults(body)
	with_paths(nil, function(f)
		assert(f.paths.init(BASE))
		f.fresh()
		body(f)
	end)
end

--- Storing, clearing and refusing folders.
local function override_cases()
	helpers.it("stores both folders in one file, checks the moved one and names the reload", function()
		with_defaults(function(f)
			helpers.assert_eq({ f.paths.set_paths("/data/cfg", "/data") }, { true })
			helpers.assert_eq(f.files[ADJACENT], document("/data/cfg/", "/data/" .. APP .. "/"))
			helpers.assert_eq({ f.paths.get_config_dir(), f.paths.get_logs_dir() }, { "/data/cfg/", "/data/" .. APP .. "/" })
			helpers.assert_eq({ f.located, f.followed }, { { "/data/cfg/" }, { "/data/cfg/" } })
			helpers.assert_eq(f.made, { "/data/", "/data/" .. APP .. "/", "/data/cfg/" }, "the logs folder is proved first")
			helpers.assert_eq(f.lines, { "info Paths saved to '" .. ADJACENT .. "'.",
				"info Logs folder set to '/data/" .. APP .. "/'; it takes effect at the next reload." })

			f.fresh()
			helpers.assert_eq({ f.paths.set_paths(nil, "/data/ergopti") }, { true })
			helpers.assert_eq(f.files[ADJACENT], document("/data/cfg/", "/data/ergopti/"), "nil keeps the other value")
			helpers.assert_eq(f.located, {})
			f.fresh()
			helpers.assert_eq({ f.paths.set_paths("/data/cfg/", nil) }, { false }, "the same folder is no move")
			helpers.assert_eq({ f.located, f.lines }, { {}, { "info Paths saved to '" .. ADJACENT .. "'." } })
			helpers.assert_eq({ f.paths.set_paths("/data/next/", nil) }, { true })
			helpers.assert_eq(f.files[ADJACENT], document("/data/next/", "/data/ergopti/"))
		end)
	end)

	helpers.it("clears an override that is empty or the default", function()
		with_defaults(function(f)
			for _, values in ipairs({ { "", "" }, { DEFAULT_CONFIG, DEFAULT_LOGS }, { "/home/me/.config/" .. SLUG, "/home/me/Library/Logs" } }) do
				f.paths.set_paths("/data/cfg", "/data")
				f.fresh()
				helpers.assert_eq({ f.paths.set_paths(values[1], values[2]) }, { true })
				helpers.assert_eq(f.files[ADJACENT], document())
				helpers.assert_eq(f.made, {}, "a default is created when it is used")
			end
			f.paths.set_config_dir("/data/cfg")
			helpers.assert_eq(f.paths.set_config_dir(nil), true)
			helpers.assert_eq(f.paths.get_config_dir(), DEFAULT_CONFIG)
			helpers.assert_eq(f.paths.set_config_dir("/data/cfg"), true)
		end)
	end)

	helpers.it("clears an override equal to the homeless default", function()
		with_paths({ home = false }, function(f)
			assert(f.paths.init(BASE))
			helpers.assert_eq(f.paths.set_paths("", "/tmp"), false)
			helpers.assert_contains(f.files[ADJACENT], "# LogsDirPath = ")
			f.paths.set_paths("/data/cfg", nil)
			helpers.assert_eq(f.paths.get_config_dir(), "/data/cfg/")
		end)
	end)

	helpers.it("refuses an unusable folder before any change", function()
		with_defaults(function(f)
			local before = f.files[ADJACENT]
			for _, case in ipairs({
				{ 7, nil, "ConfigDirPath must be a string or empty" }, { "/a\0b", nil, "ConfigDirPath must not contain NUL" },
				{ "\0/a", nil, "ConfigDirPath must not contain NUL" },
				{ "a/b", nil, "ConfigDirPath must be an absolute path" }, { "~/cfg", nil, "ConfigDirPath must be an absolute path" },
				{ nil, 7, "LogsDirPath must be a string or empty" }, { nil, "/a\0b", "LogsDirPath must not contain NUL" },
				{ nil, "a/b", "LogsDirPath must be an absolute path" },
			}) do
				helpers.assert_eq({ f.paths.set_paths(case[1], case[2]) }, { false, case[3] })
			end
			f.sealed = true
			helpers.assert_eq({ f.paths.set_paths("/data/cfg", "/data") }, { false, "could not create logs directory '/data/" .. APP .. "/'" })
			helpers.assert_eq({ f.paths.set_paths("/data/cfg", nil) }, { false, "could not create config directory '/data/cfg/'" })
			helpers.assert_eq(f.files[ADJACENT], before)
			helpers.assert_eq({ f.paths.get_config_dir(), f.paths.get_logs_dir() }, { DEFAULT_CONFIG, DEFAULT_LOGS })
		end)
	end)
end

--- A write that did not land.
local function recovery_cases()
	helpers.it("rolls both folders back when the unchanged file could not be written", function()
		with_defaults(function(f)
			f.paths.set_paths("/data/cfg", "/data")
			local before = f.files[ADJACENT]
			for _, reason in ipairs({ "disk full", false }) do
				f.fresh()
				f.on_write = function() return false, reason or nil end
				helpers.assert_eq({ f.paths.set_paths("/data/next", "/data/next") }, { false, reason or "atomic write failed" })
				helpers.assert_eq({ f.paths.get_config_dir(), f.paths.get_logs_dir() }, { "/data/cfg/", "/data/" .. APP .. "/" })
				helpers.assert_eq(f.lines, { "error Cannot publish paths file '" .. ADJACENT .. "'." })
				helpers.assert_eq({ f.located, f.followed }, { {}, {} })
			end
			f.on_write = nil
			helpers.assert_eq(f.files[ADJACENT], before)
			helpers.assert_eq(f.paths.set_paths("/data/next", nil), true, "the proven bytes still allow the next write")
		end)
	end)

	helpers.it("adopts what another process stored instead of the refused change", function()
		with_defaults(function(f)
			f.on_write = function(path) f.files[path] = 'ConfigDirPath = "/data/winner/"\n'; return false, "changed" end
			helpers.assert_eq({ f.paths.set_paths("/data/cfg", nil) }, { false, "changed" })
			helpers.assert_eq({ f.paths.get_config_dir(), f.followed }, { "/data/winner/", { "/data/winner/" } })
			f.on_write = nil
			helpers.assert_eq(f.paths.set_paths("/data/cfg", nil), true)
			f.on_write = function(path) f.files[path] = nil; return false, "vanished" end
			f.fresh()
			helpers.assert_eq({ f.paths.set_paths("/data/next", nil) }, { false, "vanished" })
			helpers.assert_eq({ f.paths.get_config_dir(), f.followed }, { DEFAULT_CONFIG, { DEFAULT_CONFIG } })
			helpers.assert_eq(f.reads, { ADJACENT }, "one read proves the new state")
			helpers.assert_eq(f.paths.set_paths("/data/next", nil), true, "an absent file is created")
			helpers.assert_eq(f.files[ADJACENT], document("/data/next/"))
			f.on_write = function(path) f.files[path] = "not = [toml"; return false, "broken" end
			f.fresh()
			helpers.assert_eq({ f.paths.set_paths("/data/last", nil) }, { false, "broken" })
			helpers.assert_eq({ f.paths.get_config_dir(), f.followed }, { "/data/next/", {} }, "a malformed winner is not adopted")
		end)
	end)

	helpers.it("adopts the absence of a target whose folder vanished", function()
		with_defaults(function(f)
			assert(f.paths.set_paths("/data/cfg", nil))
			f.on_write = function(path)
				f.read_faults = { [path] = { "lookup", "missing path prefix: /driver" } }
				return false, "vanished"
			end
			helpers.assert_eq({ f.paths.set_paths("/data/next", nil) }, { false, "vanished" })
			helpers.assert_eq(f.paths.get_config_dir(), DEFAULT_CONFIG)
		end)
	end)
end

--- A bootstrap that does not exist yet.
local function creation_cases()
	helpers.it("creates the managed file from folders read beside the driver", function()
		local adjacent
		with_paths(nil, function(f)
			f.paths.get_config_dir()
			adjacent = f.reads[1]
		end)
		with_paths({ managed = MANAGED }, function(f)
			f.files[adjacent] = 'LogsDirPath = "/data/ergopti/"\n'
			helpers.assert_eq({ f.paths.set_paths("/data/cfg", nil) }, { true })
			helpers.assert_eq(f.files[MANAGED], document("/data/cfg/", "/data/ergopti/"))
		end)
	end)

	helpers.it("creates the file it never found and refuses one that appeared meanwhile", function()
		with_paths({ managed = MANAGED }, function(f)
			helpers.assert_eq(f.paths.set_paths("/data/cfg", nil), true)
			helpers.assert_eq(f.files, { [MANAGED] = document("/data/cfg/") })
		end)
		with_paths({ managed = MANAGED }, function(f)
			f.on_create = function(path) f.files[path] = 'ConfigDirPath = "/data/winner/"\n' end
			helpers.assert_eq({ f.paths.set_paths("/data/cfg", nil) }, { false, "paths.toml appeared concurrently" })
			helpers.assert_eq(f.paths.get_config_dir(), "/data/winner/")
		end)
		for _, detail in ipairs({ "disk full", false }) do
			with_paths({ managed = MANAGED }, function(f)
				f.on_create = function() return false, "error", detail or nil end
				helpers.assert_eq({ f.paths.set_paths("/data/cfg", nil) }, { false, detail or "create-only publication failed" })
				helpers.assert_eq(f.paths.get_config_dir(), DEFAULT_CONFIG)
			end)
		end
	end)
end

helpers.describe("config paths writing", function()
	override_cases()
	recovery_cases()
	creation_cases()
end)
