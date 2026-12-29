--- tests/unit/settings/migration/test_outdated_scan_mutation.lua

--- ==============================================================================
--- MODULE: Outdated Entries Cleanup Scan Tests
--- DESCRIPTION:
--- A cleanup scan offers what was rejected while it ran. What another reader
--- rejects later must not slip into the list the user was already shown.
--- ==============================================================================

local helpers = require("tests.helpers")
local Outdated = require("settings.engine.migration.outdated")

local SILENT = { warn = function() end }

helpers.describe("config_outdated: a finished scan is closed", function()
	helpers.it("records nothing reported after it returned", function()
		local scan = Outdated.collect_reports(function()
			Outdated.report({ "scan_closed", "during" }, "retired", SILENT)
		end)
		Outdated.report({ "scan_closed", "after" }, "retired", SILENT)
		helpers.assert_eq(scan, { ["scan_closed.during"] = true })
	end)

	helpers.it("closes a scan that finishes while a later one is still open", function()
		local function scanning(name)
			return coroutine.wrap(function()
				return Outdated.collect_reports(function()
					coroutine.yield()
					Outdated.report({ "scan_interleaved", name }, "retired", SILENT)
					coroutine.yield()
				end)
			end)
		end
		local first, second = scanning("first"), scanning("second")
		first()
		second()
		first()
		local closed = first()
		second()
		helpers.assert_eq(closed, { ["scan_interleaved.first"] = true })
	end)
end)
