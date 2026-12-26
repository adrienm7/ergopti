--- tests/unit/metrics/engine/privacy/test_left_files_refusals.lua

--- ==============================================================================
--- MODULE: Left Files That Cannot Be Checked Or Removed
--- DESCRIPTION:
--- The clean-up of a stopped job answers whether nothing typed remains. A file
--- or a folder that stays, or a cache that cannot be listed, is never reported
--- as removed, and nothing is raised into the start that runs it.
--- ==============================================================================

local helpers = require("tests.helpers")

local MODULE = "metrics.engine.left_files"

--- Sweeps over stand-in ports.
--- @param case table { entries, list_raises, list_code, delete, remove }
--- @return boolean removed
--- @return table seen { deleted, commands }
local function sweep(case, options)
	local FileSystem = require("core.fs.adapters.file_system")
	local Directory = require("core.fs.engine.native_directory")
	local Shell = require("core.process.adapters.shell_runner")
	local delete, entries, exec = FileSystem.delete, Directory.entries, Shell.exec_checked
	local seen = { deleted = {}, commands = {} }
	FileSystem.delete = function(path)
		seen.deleted[#seen.deleted + 1] = path
		if case.delete then return case.delete(path) end
		return true
	end
	Directory.entries = function()
		if case.list_raises then error(case.list_raises) end
		if case.list_code then return nil, "cannot list", case.list_code end
		return case.entries or {}
	end
	Shell.exec_checked = function(command)
		seen.commands[#seen.commands + 1] = command
		return case.remove ~= false
	end
	local ok, answer = pcall(function() return helpers.fresh_module(MODULE).sweep(options or {}) end)
	FileSystem.delete, Directory.entries, Shell.exec_checked = delete, entries, exec
	assert(ok, answer)
	return answer, seen
end

helpers.describe("left statistics files: what the sweep answers", function()
	helpers.it("names a work folder by its process, and takes the unowned ones of earlier versions", function()
		local LeftFiles = helpers.fresh_module(MODULE)
		local own = LeftFiles.work_folder_name("00ff")
		helpers.assert_true(own:match("^transfer%-%d+%-%d+%-00ff$") ~= nil, own)
		local removed, seen = sweep({ entries = { { name = own }, { name = "transfer-0a1b" },
			{ name = "transfer-notes" }, { name = "other" } } })
		helpers.assert_eq(removed, true)
		helpers.assert_eq(#seen.commands, 1)
		helpers.assert_true(seen.commands[1]:find("/transfer-0a1b", 1, true) ~= nil, seen.commands[1])
	end)

	helpers.it("takes a missing cache folder for nothing left", function()
		helpers.assert_eq(sweep({ list_code = "ENOENT" }), true)
	end)

	helpers.it("answers false for a cache it cannot list", function()
		helpers.assert_eq(sweep({ list_code = "EACCES" }), false)
		helpers.assert_eq(sweep({ list_raises = "no directory functions" }), false)
	end)

	helpers.it("says why a runtime without directory functions listed nothing", function()
		local logger, lines = require("tests.support.metrics.module_world").recorder()
		local shim = package.loaded["core.logger.engine.shim"]
		package.loaded["core.logger.engine.shim"] = logger
		local ok, failure = pcall(function()
			helpers.assert_eq(sweep({ list_raises = "no directory functions" }), false)
		end)
		package.loaded["core.logger.engine.shim"] = shim
		if not ok then error(failure, 0) end
		helpers.assert_contains(require("tests.support.metrics.module_world").said(lines, "error"),
			"no directory functions")
	end)

	helpers.it("answers false for a work folder that stays", function()
		helpers.assert_eq(sweep({ entries = { { name = "transfer-0a1b" } }, remove = false }), false)
	end)

	helpers.it("answers false for a staging file that stays, and still tries the others", function()
		local removed, seen = sweep({ delete = function(path) return not path:find("data.sql", 1, true) end },
			{ store = "/nowhere/metrics.sqlite", ledger = "/nowhere/by_device/x" })
		helpers.assert_eq(removed, false)
		helpers.assert_eq(#seen.deleted, 3)
		helpers.assert_eq(seen.deleted[3], "/nowhere/by_device/x/data.sql.rebuild")
	end)

	helpers.it("answers false, raising nothing, when a check itself fails", function()
		helpers.assert_eq(sweep({ delete = function() error("read-only filesystem") end }), false)
	end)
end)
