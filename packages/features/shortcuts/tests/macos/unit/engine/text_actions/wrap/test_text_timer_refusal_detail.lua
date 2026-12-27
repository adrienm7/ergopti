--- tests/unit/shortcuts/engine/text_actions/wrap/test_text_timer_refusal_detail.lua

--- ==============================================================================
--- MODULE: Text Timer Refusal Detail
--- DESCRIPTION:
--- A timer the scheduler hands out without committing is reported with its own
--- answer, never with the address of the handle it came with.
--- ==============================================================================

local helpers = require("tests.helpers")
local World = require("tests.unit.shortcuts.engine.text_actions.wrap.wrap_world")

local CASES = {
	{ name = "a wrap", line = "Wrap transaction aborted at restore timer: operation failed.",
		run = function(w) return w.text.wrap_selection("ab", "(", ")") end },
	{ name = "a selection transform", line = "Text transform failsafe timer was refused: false.",
		run = function(w) return w.text.toggle_uppercase() end },
}

helpers.describe("text timers: a scheduled but uncommitted handle", function()
	for _, case in ipairs(CASES) do
		helpers.it("reports the refusal of " .. case.name .. " by its answer", function()
			World.run(nil, function(w)
				w.plan.after = { function(timer) return timer.handle end }
				helpers.assert_eq(case.run(w), false)
				w.run_deferred()
				helpers.assert_true(World.logged(w, "error", case.line), case.line)
			end)
		end)
	end
end)
