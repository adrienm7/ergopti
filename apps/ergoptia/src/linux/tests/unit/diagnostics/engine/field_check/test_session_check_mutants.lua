--- tests/unit/diagnostics/engine/field_check/test_session_check_mutants.lua

--- ==============================================================================
--- MODULE: Session Health Check Answers (Linux)
--- DESCRIPTION:
--- The value of a loaded focus script, a token of any word, and a check that
--- waits for a command and a bus answer that arrive later.
--- ==============================================================================

local helpers = require("tests.helpers")
local Check = require("diagnostics.engine.field_check.session_check")
local Report = require("diagnostics.engine.field_check.report")

--- The recorded step `id` of a report.
local function step(report, id)
	for _, entry in ipairs(report.result().steps) do
		if entry.id == id then return { entry.state, entry.value } end
	end
	return nil
end

helpers.describe("session check answers", function()
	helpers.it("keeps any non-empty word as its own token", function()
		helpers.assert_eq(Check.token("mutated"), "mutated")
		helpers.assert_nil(Check.token(""))
	end)

	helpers.it("names a loaded KDE focus script", function()
		local report = Report.new_report("session")
		Check.run({
			facts = function() return { focus = { desktop = "kde", script_state = "loaded" } } end,
			run = function() return nil, "not_found" end,
			bus = function() return nil, "not_found" end,
		}, report, function() end)
		helpers.assert_eq(step(report, "focus_script"), { "pass", "loaded" })
	end)

	helpers.it("waits for a command that answers later", function()
		local report = Report.new_report("session")
		local pending, finished = {}, 0
		Check.run({
			facts = function() return { devices = { keyboard = "/dev/input/event1" } } end,
			run = function(_, done)
				pending[#pending + 1] = done
				return {}
			end,
			bus = function() return nil, "not_found" end,
		}, report, function() finished = finished + 1 end)
		helpers.assert_nil(step(report, "virtual_keyboard_class"), "nothing is decided before the answer")
		helpers.assert_eq(#pending, 1)
		pending[1](0, "ID_INPUT_KEYBOARD=1\n")
		helpers.assert_eq(step(report, "virtual_keyboard_class"), { "pass" })
		pending[2](0, "")
		helpers.assert_eq(finished, 1)
	end)
end)
