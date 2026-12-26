--- tests/unit/metrics/engine/privacy/test_left_files_reports.lua

--- ==============================================================================
--- MODULE: What The Clean-Up Of Left Statistics Files Reports
--- DESCRIPTION:
--- Removing what a killed daemon left is privacy work the user cannot see: the
--- log says which folder was removed, which one stayed and what stopped the
--- clean-up.
--- ==============================================================================

local helpers = require("tests.helpers")
local World = require("tests.support.metrics.module_world")

local MODULE = "metrics.engine.left_files"

--- Sweeps a cache holding one unowned work folder.
--- @param case table { list_code, remove, delete_raises }
--- @return table lines The recorded log.
--- @return boolean removed
local function sweep(case)
	local FileSystem = require("core.fs.adapters.file_system")
	local Directory = require("core.fs.engine.native_directory")
	local Shell = require("core.process.adapters.shell_runner")
	local delete, entries, exec = FileSystem.delete, Directory.entries, Shell.exec_checked
	FileSystem.delete = function()
		if case.delete_raises then error(case.delete_raises) end
		return true
	end
	Directory.entries = function()
		if case.list_code then return nil, "cannot list it", case.list_code end
		return { { name = "transfer-0a1b" } }
	end
	Shell.exec_checked = function() return case.remove ~= false end
	local recorded, removed
	local ok, failure = pcall(World.with, {}, { MODULE }, function(lines)
		recorded, removed = lines, require(MODULE).sweep({})
	end)
	FileSystem.delete, Directory.entries, Shell.exec_checked = delete, entries, exec
	assert(ok, failure)
	return recorded, removed
end

helpers.describe("left statistics files: the report", function()
	helpers.it("left-report: a removed work folder is told", function()
		local lines, removed = sweep({})
		helpers.assert_eq(removed, true)
		helpers.assert_contains(World.said(lines, "info"), "stopped statistics copy")
		helpers.assert_eq(World.said(lines, "error"), "")
		World.assert_tag(lines, MODULE)
	end)

	helpers.it("left-report: a work folder that stays is named", function()
		local lines, removed = sweep({ remove = false })
		helpers.assert_eq(removed, false)
		helpers.assert_contains(World.said(lines, "error"), "transfer-0a1b")
		helpers.assert_eq(World.said(lines, "info"), "")
	end)

	helpers.it("left-report: a cache that cannot be listed says why", function()
		local lines, removed = sweep({ list_code = "EACCES" })
		helpers.assert_eq(removed, false)
		helpers.assert_contains(World.said(lines, "error"), "cannot list it")
	end)

	helpers.it("left-report: a clean-up that raises is told and answers false", function()
		local lines, removed = sweep({ delete_raises = "disk gone" })
		helpers.assert_eq(removed, false)
		helpers.assert_contains(World.said(lines, "error"), "could not be checked")
		helpers.assert_contains(World.said(lines, "error"), "disk gone")
	end)
end)
