--- tests/unit/settings/paths/test_paths_storage_mutation.lua

--- ==============================================================================
--- MODULE: Config Paths, Migration, Folders and Personal Files
--- DESCRIPTION:
--- Pins the migration to the managed bootstrap, folder creation and the personal
--- files of a custom configuration folder.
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
local DEFAULT_CONFIG = Fixture.DEFAULT_CONFIG





-- ===================================
-- ===================================
-- ======= 1/ Legacy Migration =======
-- ===================================
-- ===================================

helpers.describe("config paths migration to the managed bootstrap", function()
	local STORED = 'ConfigDirPath = "/data/cfg/"\n'

	helpers.it("copies the adjacent folders into the managed file, once", function()
		with_paths({ managed = MANAGED }, function(f)
			f.files[ADJACENT] = STORED
			helpers.assert_eq(f.paths.init(BASE), true)
			helpers.assert_eq(f.files, { [ADJACENT] = STORED, [MANAGED] = document("/data/cfg/") })
			helpers.assert_eq(f.reads, { MANAGED, ADJACENT })
			helpers.assert_eq(f.lines, { START, "info Migrating paths from '" .. ADJACENT .. "' to '" .. MANAGED .. "'.",
				success("/data/cfg/") })
			helpers.assert_eq(f.paths.set_paths("/data/other/", nil), true)
			helpers.assert_eq(f.files[MANAGED], document("/data/other/"))
		end)
	end)

	helpers.it("prefers the managed file and looks no further when both are one path", function()
		with_paths({ managed = ADJACENT }, function(f)
			helpers.assert_eq(f.paths.init(BASE), true)
			helpers.assert_eq(f.reads, { ADJACENT })
		end)
		with_paths({ managed = MANAGED }, function(f)
			f.files[ADJACENT], f.files[MANAGED] = STORED, 'ConfigDirPath = "/data/managed/"\n'
			helpers.assert_eq(f.paths.init(BASE), true)
			helpers.assert_eq({ f.paths.get_config_dir(), f.reads }, { "/data/managed/", { MANAGED } })
		end)
		with_paths({ managed = MANAGED }, function(f)
			helpers.assert_eq(f.paths.init(BASE), true)
			helpers.assert_eq(f.reads, { MANAGED, ADJACENT })
			helpers.assert_eq(f.files, { [MANAGED] = document() })
		end)
	end)

	helpers.it("refuses a malformed file on either side", function()
		for _, broken in ipairs({ MANAGED, ADJACENT }) do
			with_paths({ managed = MANAGED }, function(f)
				f.files[broken] = 'ConfigDirPath = "cfg"\n'
				helpers.assert_eq(f.paths.init(BASE), false)
				helpers.assert_contains(f.lines[2], "default publication refused (ConfigDirPath must be an absolute path)")
			end)
		end
	end)

	helpers.it("adopts a concurrent managed file, or says why the copy failed", function()
		with_paths({ managed = MANAGED }, function(f)
			f.files[ADJACENT] = STORED
			f.on_create = function(path) f.files[path] = 'ConfigDirPath = "/data/winner/"\n' end
			helpers.assert_eq(f.paths.init(BASE), true)
			helpers.assert_eq(f.paths.get_config_dir(), "/data/winner/")
			f.on_create = nil
			helpers.assert_eq(f.paths.set_paths("/data/other/", nil), true)
		end)
		with_paths({ managed = MANAGED }, function(f)
			f.files[ADJACENT] = STORED
			f.on_create = function(path) f.files[path] = "not = [toml" end
			helpers.assert_eq(f.paths.init(BASE), false)
			helpers.assert_eq(f.lines[3],
				"error Concurrent paths.toml migration target could not be loaded (invalid paths.toml syntax).")
		end)
		with_paths({ managed = MANAGED }, function(f)
			f.files[ADJACENT] = STORED
			f.on_create = function() return false, "error", "disk full" end
			helpers.assert_eq(f.paths.init(BASE), false)
			helpers.assert_eq(f.lines[3], "error paths.toml migration failed (disk full).")
		end)
	end)
end)





-- ==================================
-- ==================================
-- ======= 2/ Folder Creation =======
-- ==================================
-- ==================================

helpers.describe("config paths folder creation", function()
	helpers.it("creates each missing ancestor in process, then only rechecks", function()
		with_paths(nil, function(f)
			f.folders["/a/"] = "directory"
			helpers.assert_eq(f.paths.ensure_dir("/a/b/c/"), true)
			helpers.assert_eq({ f.made, f.shell }, { { "/a/b/", "/a/b/c/" }, {} })
			f.fresh()
			helpers.assert_eq(f.paths.ensure_dir("/a/b/c/"), true)
			helpers.assert_eq({ f.made, f.stats }, { {}, 1 }, "a remembered folder costs one recheck")
			f.folders["/a/b/"], f.folders["/a/b/c/"] = nil, nil
			helpers.assert_eq(f.paths.ensure_dir("/a/b/c/"), true, "a folder removed since is made again")
			helpers.assert_eq(f.made, { "/a/b/", "/a/b/c/" })
			f.fresh()
			helpers.assert_eq(f.paths.ensure_dir("rel/x/"), true)
			helpers.assert_eq(f.made, { "rel/", "rel/x/" }, "a relative path stays relative")
			for _, path in ipairs({ false, "" }) do helpers.assert_eq(f.paths.ensure_dir(path), false) end
			helpers.assert_eq(f.lines, {})
		end)
	end)

	helpers.it("falls back to one quoted shell command after a refusal", function()
		local command = "/bin/mkdir -p '/a b/c/'"
		with_paths(nil, function(f)
			f.sealed = true
			f.on_shell = function() f.folders["/a b/c/"] = "directory" end
			helpers.assert_eq(f.paths.ensure_dir("/a b/c/"), true)
			helpers.assert_eq({ f.made, f.shell }, { { "/a b/" }, { command } }, "the walk stops at the refusal")
		end)
		with_paths(nil, function(f)
			f.hs.fs.mkdir = function() error("mkdir raised") end
			f.on_shell = function() f.folders["/a b/c/"] = "directory" end
			helpers.assert_eq(f.paths.ensure_dir("/a b/c/"), true)
			helpers.assert_eq(f.shell, { command })
		end)
		with_paths(nil, function(f)
			f.hs.fs.mkdir = nil
			f.on_shell = function() f.folders["/a b/c/"] = "directory" end
			helpers.assert_eq(f.paths.ensure_dir("/a b/c/"), true)
			helpers.assert_eq(f.shell, { command })
		end)
	end)

	helpers.it("never remembers a folder that does not exist afterwards", function()
		local warning = "warn Could not create '/a/' — not memoised, will retry on next use."
		with_paths(nil, function(f)
			f.sealed = true
			for _ = 1, 2 do
				f.fresh()
				helpers.assert_eq(f.paths.ensure_dir("/a/"), false)
				helpers.assert_eq({ f.lines, #f.shell }, { { warning }, 1 })
			end
			f.sealed, f.folders["/a/"] = false, "file"
			f.fresh()
			helpers.assert_eq(f.paths.ensure_dir("/a/"), false, "a file is no folder")
			helpers.assert_eq(f.lines, { warning })
			f.folders["/a/"], f.stat_raises = "directory", true
			f.fresh()
			helpers.assert_eq(f.paths.ensure_dir("/a/"), false)
			helpers.assert_eq(f.lines, { warning })
			f.stat_raises = false
			helpers.assert_eq(f.paths.ensure_dir("/a/"), true)
			-- A remembered folder that became a file, or cannot be read, is checked again.
			f.folders["/a/"] = "file"
			helpers.assert_eq(f.paths.ensure_dir("/a/"), false)
			f.folders["/a/"] = "directory"
			helpers.assert_eq(f.paths.ensure_dir("/a/"), true)
			f.stat_raises = true
			helpers.assert_eq(f.paths.ensure_dir("/a/"), false)
		end)
	end)
end)





-- =================================
-- =================================
-- ======= 3/ Personal Files =======
-- =================================
-- =================================

local CONFIG = "/data/cfg/"
local HOTSTRINGS = CONFIG .. "hotstrings/"
local PERSONAL = HOTSTRINGS .. "personal_hotstrings.toml"

--- Runs one case over an initialized resolver of a custom folder.
local function with_config(body)
	with_paths(nil, function(f)
		f.files[ADJACENT] = 'ConfigDirPath = "/data/cfg"\n'
		assert(f.paths.init(BASE))
		f.fresh()
		body(f)
	end)
end

--- Declared keys and the driver folder.
local function resolution_cases()
	helpers.it("answers each declared key and nothing for another", function()
		with_config(function(f)
			for key, expected in pairs({
				PersonalInfoTomlPath = CONFIG .. "personal_info.toml", HotstringsDirPath = CONFIG,
				PersonalHotstringsDir = HOTSTRINGS, PersonalTomlPath = PERSONAL,
				ConfigTomlPath = CONFIG .. "hammerspoon/config.toml", TapHoldConfigPath = CONFIG .. "hammerspoon/tap_hold.toml",
				MlxActiveModelPath = CONFIG .. "hammerspoon/mlx_active_model.txt",
				PersonalShortcutsLuaPath = CONFIG .. "hammerspoon/personal_shortcuts.lua", Unknown = "",
			}) do
				helpers.assert_eq(f.paths.get(key), expected, key)
			end
		end)
	end)

	helpers.it("creates the driver folder once and answers from memory after", function()
		with_config(function(f)
			f.paths.get("ConfigTomlPath")
			helpers.assert_eq(f.made, { "/data/", "/data/cfg/", "/data/cfg/hammerspoon/" })
			f.folders = {}
			f.fresh()
			helpers.assert_eq(f.paths.get("ConfigTomlPath"), CONFIG .. "hammerspoon/config.toml")
			helpers.assert_eq(f.made, {}, "a resolved key does no folder work")
			f.paths.get("TapHoldConfigPath")
			helpers.assert_eq(#f.made, 3, "another key proves the folder itself")
			helpers.assert_eq(f.paths.set_config_dir("/data/moved"), true)
			helpers.assert_eq(f.paths.get("ConfigTomlPath"), "/data/moved/hammerspoon/config.toml")
			f.sealed, f.folders = true, {}
			helpers.assert_eq(f.paths.set_config_dir(""), true)
			f.fresh()
			for _ = 1, 2 do helpers.assert_eq(f.paths.get("ConfigTomlPath"), DEFAULT_CONFIG .. "hammerspoon/config.toml") end
			helpers.assert_eq(#f.shell, 2, "an unproved folder is tried again")
		end)
	end)
end

--- The personal hotstrings baseline.
local function baseline_cases()
	helpers.it("seeds the personal hotstrings file only where none exists", function()
		with_config(function(f)
			helpers.assert_eq(f.paths.get("PersonalHotstringsDir"), HOTSTRINGS)
			helpers.assert_eq(f.files[PERSONAL], "")
			helpers.assert_eq(f.reads, { PERSONAL })
			f.paths.get("PersonalHotstringsDir")
			helpers.assert_eq(#f.reads, 1, "a settled folder is answered from memory")
		end)
		with_config(function(f)
			f.files[PERSONAL] = "[[mine]]\n"
			f.on_create = function() error("an existing file needs no baseline") end
			f.paths.get("PersonalHotstringsDir")
			f.paths.get("PersonalHotstringsDir")
			helpers.assert_eq({ f.files[PERSONAL], #f.reads, f.lines }, { "[[mine]]\n", 1, {} })
		end)
		with_config(function(f)
			f.on_create = function() return false, "exists" end
			f.paths.get("PersonalHotstringsDir")
			f.paths.get("PersonalHotstringsDir")
			helpers.assert_eq({ #f.reads, f.lines }, { 1, {} }, "a concurrent baseline settles the folder")
		end)
	end)

	helpers.it("retries an unsettled baseline and logs the refusal without content", function()
		with_config(function(f)
			f.on_create = function() return false, "error", "secret detail" end
			for _ = 1, 2 do helpers.assert_eq(f.paths.get("PersonalHotstringsDir"), HOTSTRINGS) end
			local failure = "error Personal hotstrings baseline did not commit."
			helpers.assert_eq({ #f.reads, f.lines }, { 2, { failure, failure } })
			f.fresh()
			f.read_faults = { [PERSONAL] = { "open", "secret detail" } }
			for _ = 1, 2 do helpers.assert_eq(f.paths.get("PersonalHotstringsDir"), HOTSTRINGS) end
			local refusal = "error Personal hotstrings path could not be read; baseline creation refused (failure content withheld)."
			helpers.assert_eq({ #f.reads, f.lines }, { 2, { refusal, refusal } })
		end)
	end)
end

helpers.describe("config paths personal files", function()
	resolution_cases()
	baseline_cases()
end)
