--- tests/unit/ai/ui/menu/startup/test_startup_refused_timer_report.lua

--- ==============================================================================
--- MODULE: Startup Refused Timer Report
--- DESCRIPTION:
--- Refuses a timer start that still returns its handle: the log must name the
--- refusal, never the address of the handle.
--- ==============================================================================

local helpers = require("tests.helpers")
local Fixture = require("tests.support.ai.ui.menu_startup_fixture")

--- A scheduler that hands the timer back without having started it.
local function refuse_start(handle)
	handle.timer = nil
	return handle, false
end

helpers.describe("startup timers: the report of a refused start", function()
	helpers.it("names the refusal of a startup timer", function()
		Fixture.with_startup(function(f)
			f.state.llm_model = nil
			f.answers["timer.after"] = refuse_start
			f.build()
			f.check()
			helpers.assert_eq(f.take_lines("error")[1],
				"error Startup timer 'reattach' could not be armed: false.")
		end)
	end)

	helpers.it("names the refusal of an activation resume stage", function()
		Fixture.with_owner(nil, function(f)
			f.begin()
			f.pause()
			f.answers["timer.after"] = refuse_start
			helpers.assert_eq(f.stage(), false)
			helpers.assert_eq(f.take_lines(),
				{ "error LLM activation resume-stage acquisition refused: false." })
		end)
	end)
end)
