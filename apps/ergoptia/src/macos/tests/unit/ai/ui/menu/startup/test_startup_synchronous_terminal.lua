--- tests/unit/ai/ui/menu/startup/test_startup_synchronous_terminal.lua

--- ==============================================================================
--- MODULE: Startup Synchronous Terminal
--- DESCRIPTION:
--- Ends the requirement check of the real startup controller inside its own
--- dispatch, while the requirement task cannot retire yet: the terminal must
--- finish once that task retires, without a pause.
--- ==============================================================================

local helpers = require("tests.helpers")
local Fixture = require("tests.support.ai.ui.menu_startup_fixture")

local with_startup = Fixture.with_startup

--- Boots and ends the check from inside its dispatch, below a live task.
--- @param port string Port of the requirement check.
--- @param position number Position of the terminal in the arguments of the check.
local function end_inside_dispatch(f, port, position)
	f.answers.pause_requirements = false
	f.answers[port] = function(...)
		(select(position, ...))("exit 3")
		return true
	end
	f.boot()
	f.fire(1)
	f.answers.pause_requirements = nil
	f.forget()
	f.retired()
end

helpers.describe("startup settlement: a terminal inside its own dispatch", function()
	helpers.it("finishes the switch-off once the requirement task retired", function()
		with_startup(function(f)
			f.state.llm_backend = "ollama"
			end_inside_dispatch(f, "check", 3)
			helpers.assert_eq(f.take_calls(), { "unobserve", "timer.after 0" })
			helpers.assert_eq(f.idle(), false)
			f.fire(0)
			helpers.assert_eq(f.take_calls(), {
				"timer.cancel 0", "pause_requirements", "lock.preference false", "save", "disarm", "menu",
			})
			helpers.assert_eq(f.idle(), true)
			helpers.assert_eq(f.state.llm_enabled, false)
		end)
	end)

	helpers.it("unlocks the predictions of a success once the requirement task retired", function()
		with_startup(function(f)
			end_inside_dispatch(f, "mlx_check", 2)
			f.fire(0)
			helpers.assert_eq(f.take_calls(),
				{ "unobserve", "timer.after 0", "timer.cancel 0", "pause_requirements", "lock.release" })
			helpers.assert_eq(f.idle(), true)
			helpers.assert_eq(f.state.llm_enabled, true)
		end)
	end)
end)
