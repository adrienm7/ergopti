--- tests/unit/settings/migration/test_legacy_folder_rows_mutation.lua

--- ==============================================================================
--- MODULE: Legacy Folder Report Rows Tests
--- DESCRIPTION:
--- What goes back to a former folder, and what the report still says afterwards,
--- when the setting naming that folder cannot be stored.
--- ==============================================================================

local helpers = require("tests.helpers")
local Rows = require("settings.engine.migration.legacy_folder_rows")

--- Native effects that succeed and record what they were asked.
local function working_ports()
	local calls = { made = {}, renamed = {} }
	return {
		make_dir = function(dir) calls.made[#calls.made + 1] = dir; return true end,
		rename = function(from, to) calls.renamed[#calls.renamed + 1] = { from, to }; return true end,
	}, calls
end

--- A report as apply hands it over, before anything came back.
local function applied_report(moved, removed)
	return { moved = moved, backed_up = {}, kept = {}, removed = removed }
end

helpers.describe("legacy folder rows: what is inside a folder", function()
	helpers.it("answers the part below the folder, separator first", function()
		helpers.assert_eq(Rows.below("/old/data/sub", "/old/data"), "/sub")
		helpers.assert_eq(Rows.below("/old/data/sub/", "/old/data/"), "/sub")
	end)

	helpers.it("does not count the folder itself, however it is spelled", function()
		helpers.assert_nil(Rows.below("/old/data", "/old/data"))
		helpers.assert_nil(Rows.below("/old/data/", "/old/data"))
		helpers.assert_nil(Rows.below("/old/database", "/old/data"))
	end)
end)

helpers.describe("legacy folder rows: moving back", function()
	helpers.it("records what came back in a report that restored nothing yet", function()
		local ports = working_ports()
		local entry = { from = "/old/data/a", to = "/new/data/a" }
		local report = applied_report({ entry }, {})
		Rows.move_back(report, entry, ports)
		helpers.assert_eq(report.restored, { { from = "/new/data/a", to = "/old/data/a" } })
		helpers.assert_eq(report.moved, {})
	end)

	helpers.it("takes out of the report the entry that came back, not another one", function()
		local ports = working_ports()
		local first = { from = "/old/a/one", to = "/new/a/one" }
		local second = { from = "/old/b/two", to = "/new/b/two" }
		local report = applied_report({ first, second }, {})
		Rows.move_back(report, second, ports)
		helpers.assert_eq(report.moved, { first })
	end)

	helpers.it("still reports the other removed folders once one is created again", function()
		local ports, calls = working_ports()
		local entry = { from = "/old/data/a", to = "/new/data/a" }
		local report = applied_report({ entry }, { "/old/first", "/old/data", "/old/last" })
		Rows.move_back(report, entry, ports)
		helpers.assert_eq(calls.made, { "/old/data" })
		helpers.assert_eq(report.removed, { "/old/first", "/old/last" })
	end)

	helpers.it("creates no folder when the migration removed none on the way", function()
		local ports, calls = working_ports()
		local entry = { from = "/old/data/a", to = "/new/data/a" }
		local report = applied_report({ entry }, { "/old/other" })
		Rows.move_back(report, entry, ports)
		helpers.assert_eq(calls.made, {})
		helpers.assert_eq(report.removed, { "/old/other" })
	end)
end)
