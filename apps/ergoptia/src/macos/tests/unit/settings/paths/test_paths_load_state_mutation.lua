--- tests/unit/settings/paths/test_paths_load_state_mutation.lua

--- ==============================================================================
--- MODULE: Config Paths, Load State
--- DESCRIPTION:
--- Pins what a load of paths.toml leaves behind: an empty folder is no folder,
--- an unreadable file refuses every write until a later initialization reads it,
--- and a driver folder that cannot be created is reported once.
--- ==============================================================================

local helpers = require("tests.helpers")
local Fixture = require("tests.support.settings.paths_mutation_fixture")
local with_paths = Fixture.with_paths
local document = Fixture.document
local BASE = Fixture.BASE
local ADJACENT = Fixture.ADJACENT
local MANAGED = Fixture.MANAGED
local APP = Fixture.APP
local DEFAULT_CONFIG = Fixture.DEFAULT_CONFIG
local DEFAULT_LOGS = Fixture.DEFAULT_LOGS

local MALFORMED = 'ConfigDirPath = "cfg"\n'
local REFUSED = "paths.toml is unreadable or malformed"





-- ===============================
-- ===============================
-- ======= 1/ Empty Values =======
-- ===============================
-- ===============================

helpers.describe("config paths stored empty folders", function()
	helpers.it("reads an empty folder as the default one", function()
		with_paths({ managed = MANAGED }, function(f)
			f.files[MANAGED] = 'ConfigDirPath = ""\nLogsDirPath = ""\n'
			helpers.assert_eq(f.paths.get_config_dir(), DEFAULT_CONFIG)
			helpers.assert_eq(f.paths.get_logs_dir(), DEFAULT_LOGS)
		end)
	end)

	helpers.it("answers the default logs folder again once the override is cleared", function()
		with_paths(nil, function(f)
			assert(f.paths.init(BASE))
			helpers.assert_eq(f.paths.set_paths(nil, "/data"), true)
			helpers.assert_eq(f.paths.set_paths(nil, ""), true)
			helpers.assert_eq(f.paths.get_logs_dir(), DEFAULT_LOGS)
			helpers.assert_eq(f.files[ADJACENT], document())
		end)
	end)
end)





-- ====================================
-- ====================================
-- ======= 2/ Unreadable Source =======
-- ====================================
-- ====================================

helpers.describe("config paths unreadable bootstrap", function()
	helpers.it("refuses a write after an early read found the file malformed", function()
		with_paths({ managed = MANAGED }, function(f)
			f.files[MANAGED] = MALFORMED
			helpers.assert_eq(f.paths.get_config_dir(), DEFAULT_CONFIG)
			f.fresh()
			helpers.assert_eq({ f.paths.set_paths("/data/cfg", nil) }, { false, REFUSED })
			helpers.assert_eq(f.made, {}, "no folder is created for a refused write")
			helpers.assert_eq(f.files[MANAGED], MALFORMED)
		end)
	end)

	helpers.it("accepts writes again once initialization reads the file", function()
		for _, repaired in ipairs({ "absent", "fixed" }) do
			with_paths({ managed = MANAGED }, function(f)
				f.files[MANAGED] = MALFORMED
				f.paths.get_config_dir()
				f.files[MANAGED] = repaired == "fixed" and 'ConfigDirPath = "/data/old/"\n' or nil
				helpers.assert_eq(f.paths.init(BASE), true)
				helpers.assert_eq({ f.paths.set_paths("/data/cfg", nil) }, { true }, repaired)
				helpers.assert_eq(f.files[MANAGED], document("/data/cfg/"))
			end)
		end
	end)

	helpers.it("drops what an earlier read held when initialization finds the file malformed", function()
		with_paths({ managed = MANAGED }, function(f)
			f.files[MANAGED] = 'ConfigDirPath = "/data/old/"\n'
			helpers.assert_eq(f.paths.get_config_dir(), "/data/old/")
			f.files[MANAGED] = MALFORMED
			helpers.assert_eq(f.paths.init(BASE), false)
			f.fresh()
			helpers.assert_eq(f.paths.get_config_dir(), DEFAULT_CONFIG)
			helpers.assert_eq(f.reads, {})
		end)
	end)
end)





-- =======================================
-- =======================================
-- ======= 3/ Initialization Edges =======
-- =======================================
-- =======================================

helpers.describe("config paths initialization edges", function()
	helpers.it("keeps the adjacent folders when the managed path is taken but holds no file", function()
		with_paths({ managed = MANAGED }, function(f)
			f.files[ADJACENT] = 'ConfigDirPath = "/data/cfg/"\n'
			f.on_create = function() return false, "exists" end
			helpers.assert_eq(f.paths.init(BASE), true)
			helpers.assert_eq(f.paths.get_config_dir(), "/data/cfg/")
			helpers.assert_eq(f.files[MANAGED], nil)
		end)
	end)

	helpers.it("reports a driver folder it cannot create once", function()
		with_paths(nil, function(f)
			f.sealed = true
			helpers.assert_eq(f.paths.init(BASE), false)
			local warnings = 0
			for _, line in ipairs(f.lines) do
				if line:find("warn Could not create '" .. BASE .. "'", 1, true) then warnings = warnings + 1 end
			end
			helpers.assert_eq(warnings, 1, table.concat(f.lines, " / "))
		end)
	end)

	helpers.it("stays beside a driver required through a relative search path", function()
		with_paths({ home = false }, function(f)
			local real = debug.getinfo
			-- What Lua reports for a chunk found through a cwd-relative package.path.
			debug.getinfo = function(level, what)
				local info = real(level + 1, what)
				if info and info.source:find("/settings/engine/paths%.lua$") then info.source = "@settings/engine/paths.lua" end
				return info
			end
			package.loaded["settings.engine.paths"] = nil
			local ok, paths = pcall(require, "settings.engine.paths")
			debug.getinfo = real
			assert(ok, paths)
			helpers.assert_eq(paths.get_default_config_dir(), "./")
			helpers.assert_eq(paths.get_default_logs_dir(), "/tmp/" .. APP .. "/")
			paths.get_config_dir()
			helpers.assert_eq(f.reads, { "./paths.toml" })
		end)
	end)
end)
