--- tests/unit/updater/engine/install/test_config_backup_edges.lua

--- ==============================================================================
--- MODULE: Configuration Backup Edges (Linux)
--- DESCRIPTION:
--- A special endpoint is named "other" from its directory entry alone, and
--- defaults whose path is unknown are never read.
--- ==============================================================================

local helpers = require("tests.helpers")
local Paths = require("core.fs.engine.paths")

local WRITER = "core.text.engine.toml_codec.writer"
local BACKUP = "updater.engine.config_backup"

local function quote(value) return "'" .. tostring(value):gsub("'", "'\\''") .. "'" end

helpers.describe("configuration backup edges (Linux)", function()
	helpers.it("(backup-special) lists a pipe it cannot even stat without refusing the folder", function()
		local uv = require("luv")
		local dir = assert(uv.fs_mkdtemp(uv.os_tmpdir() .. "/ergopti-backup-edges-XXXXXX"))
		assert(os.execute("mkfifo " .. quote(dir .. "/pipe")))
		-- Readable but not searchable: entries are listed, none can be stat'ed.
		assert(os.execute("chmod 0400 " .. quote(dir)))
		local ok, entries, reason = pcall(helpers.load_module(BACKUP)._list, dir)
		os.execute("chmod 0700 " .. quote(dir) .. " && rm -rf " .. quote(dir))
		helpers.assert_true(ok, tostring(entries))
		helpers.assert_eq({ entries, reason }, { { { name = "pipe", kind = "other" } } })
	end)

	helpers.it("(backup-defaults-path) reads nothing when the shared defaults have no path", function()
		local real, held_writer, held_backup = Paths.shared, package.loaded[WRITER], package.loaded[BACKUP]
		local asked = 0
		package.loaded[WRITER] = { read_classified = function() asked = asked + 1; return nil, "error" end }
		package.loaded[BACKUP] = nil
		Paths.shared = function() return nil end
		local ok, owner, reason = pcall(function() return require(BACKUP).owner() end)
		Paths.shared, package.loaded[WRITER], package.loaded[BACKUP] = real, held_writer, held_backup
		helpers.assert_true(ok, tostring(owner))
		helpers.assert_eq({ owner, reason, asked }, { nil, "the shared updater defaults are unreadable", 0 })
	end)
end)
