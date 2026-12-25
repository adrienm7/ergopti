--- tests/unit/diagnostics/engine/reports/test_crash_reporter_unknown_counts.lua

--- ==============================================================================
--- MODULE: Crash Report Counts Nobody Could Read (Linux)
--- DESCRIPTION:
--- A logger that cannot give the session's counts leaves them unknown in the
--- report: « 0 warnings, 0 errors » is a claim.
--- ==============================================================================

local helpers = require("tests.helpers")
local dumped = require("tests.support.diagnostics.crash_dump_world")
local Json = require("core.text.engine.json")

--- The counts written into one report over a logger answering `issues`.
local function counts(issues)
	local record = Json.decode(dumped(issues))
	return { record.session_warnings, record.session_errors }
end

helpers.describe("crash report: counts the logger cannot give (linux)", function()
	local answers = { ["raises"] = function() error("no counts", 0) end, ["answers no table"] = function() return 4 end,
		["holds no count"] = function() return {} end }
	for name, answer in pairs(answers) do
		helpers.it("says unknown when the logger " .. name, function()
			helpers.assert_eq(counts(answer), { "unknown", "unknown" })
		end)
	end

	helpers.it("keeps the counts it read, a true zero included", function()
		helpers.assert_eq(counts(function() return { warn_count = 0, err_count = 2 } end), { "0", "2" })
	end)
end)
