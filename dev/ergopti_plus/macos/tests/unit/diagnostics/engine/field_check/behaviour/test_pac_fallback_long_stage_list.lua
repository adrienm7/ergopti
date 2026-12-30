--- tests/unit/diagnostics/engine/field_check/behaviour/test_pac_fallback_long_stage_list.lua

--- ==============================================================================
--- MODULE: Field Check, PAC Fallback Long Stage Lists
--- DESCRIPTION:
--- A step value holds 48 characters: a longer list of stages was replaced by
--- « redacted » as a whole, losing the names the report exists to carry.
--- ==============================================================================

local helpers = require("tests.helpers")
local Report = require("diagnostics.engine.field_check.report")
local Pac = require("diagnostics.engine.field_check.pac_fallback")

local STAGES = { "native_pac_download", "native_route_refused", "native_route_timeout" }

local function values_of(listed)
	local lines = {}
	for index = #STAGES, 1, -1 do lines[#lines + 1] = "worked " .. STAGES[index] .. " 1" end
	lines[#lines + 1] = "totals 0 3 0\n"
	local report = Report.new_report("pac_fallback")
	Pac.pac_fallback({
		today_log_path = function() return "/l" end,
		is_pac_fallback_stage = function() return listed end,
		exec = function(_, _, _, callback) callback(0, table.concat(lines, "\n")) end,
	}, report, function() end)
	local values = {}
	for _, step in ipairs(report.result().steps) do values[step.id] = step.value end
	return values
end

helpers.describe("pac fallback: a list too long for one value", function()
	helpers.it("keeps the stages that fit and counts the others", function()
		helpers.assert_eq(values_of(true).pac_fallback_stages,
			"native_pac_download+native_route_refused+more_1")
	end)

	helpers.it("counts the unlisted stages a verdict cannot name", function()
		helpers.assert_eq(values_of(false).pac_fallback_outcome, "unlisted_stage:native_pac_download+more_2")
	end)

	helpers.it("renders the count with its own sentence", function()
		local translate = function(key)
			if key == "field_check.value.more_n" then return "{1} more" end
			return key
		end
		helpers.assert_eq({ Report.display_token("more_2", translate) }, { "2 more", true })
	end)
end)
