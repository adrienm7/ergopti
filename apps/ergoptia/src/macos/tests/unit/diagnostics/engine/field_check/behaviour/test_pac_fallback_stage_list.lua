--- tests/unit/diagnostics/engine/field_check/behaviour/test_pac_fallback_stage_list.lua

--- ==============================================================================
--- MODULE: Field Check, PAC Fallback Stage Lists
--- DESCRIPTION:
--- Two stages must stay readable in the report: its value grammar has no comma,
--- so a comma-joined list was replaced by « redacted » as a whole.
--- ==============================================================================

local helpers = require("tests.helpers")
local Report = require("diagnostics.engine.field_check.report")
local Pac = require("diagnostics.engine.field_check.pac_fallback")

local function run(listed, log)
	local report = Report.new_report("pac_fallback")
	Pac.pac_fallback({
		today_log_path = function() return "/l" end,
		is_pac_fallback_stage = function() return listed end,
		exec = function(_, _, _, callback) callback(0, log) end,
	}, report, function() end)
	local by_id = {}
	for _, step in ipairs(report.result().steps) do by_id[step.id] = step end
	return by_id
end

local TWO_STAGES = "worked bb 1\nwarning aa 1\ntotals 1 1 0\n"

helpers.describe("pac fallback: several stages", function()
	helpers.it("lists both stages seen", function()
		helpers.assert_eq(run(true, TWO_STAGES).pac_fallback_stages.value, "aa+bb")
	end)

	helpers.it("names both unlisted stages", function()
		helpers.assert_eq(run(false, TWO_STAGES).pac_fallback_outcome.value, "unlisted_stage:aa+bb")
	end)
end)
