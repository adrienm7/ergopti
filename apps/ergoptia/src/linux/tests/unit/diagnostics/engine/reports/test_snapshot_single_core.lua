--- tests/unit/diagnostics/engine/reports/test_snapshot_single_core.lua

--- ==============================================================================
--- MODULE: Diagnostic Snapshot On One Processor (Linux)
--- DESCRIPTION:
--- A machine with a single processor reports one core, not none.
--- ==============================================================================

local helpers = require("tests.helpers")
local Doubles = require("tests.support.diagnostics.module_doubles")

local MODULE = "diagnostics.engine.reports.snapshot"

helpers.describe("linux snapshot: one processor", function()
	helpers.it("counts a single core", function()
		local logger = Doubles.logger()
		Doubles.with({
			["core.logger.engine.shim"] = logger,
			["core.ui.engine.display_server"] = { kind = function() return "x11" end,
				desktop = function() return "" end },
		}, { MODULE }, function()
			local files = { ["/proc/cpuinfo"] = "processor : 0\nmodel name : Small\n" }
			local facts = require(MODULE).system_facts({
				read = function(path) return files[path] end,
				exists = function() return false end })
			helpers.assert_eq(facts.cpu_cores, 1)
		end)
	end)
end)
