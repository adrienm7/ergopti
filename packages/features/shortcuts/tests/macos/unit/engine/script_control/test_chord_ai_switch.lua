--- tests/unit/shortcuts/engine/script_control/test_chord_ai_switch.lua

--- ==============================================================================
--- MODULE: Script Chords Follow the AI Switch
--- DESCRIPTION:
--- A chord bound to an AI action is unarmed while the AI is off: the keys reach
--- the application, the remapper gets no rule for it, and the chord is armed
--- again by the switch-on, with no reload.
--- ==============================================================================

local helpers = require("tests.helpers")
local Desk = require("tests.unit.shortcuts.engine.script_control.script_control_desk")

local ENGINE = "ai.engine.prediction.engine"
local SLOT = "script_altgr_enter"

--- Runs a scenario with the chord bound to an AI action and a switchable AI.
--- @param scenario function Receives the desk and the AI's state.
local function with_ai_chord(scenario)
	helpers.with_stub_scope({ ENGINE, "shortcuts.engine.ai_actions" }, function()
		local ai = { on = false }
		Desk.run(function(desk)
			package.loaded[ENGINE] = { get_llm_enabled = function() return ai.on end }
			desk.enabled = false
			desk.start()
			helpers.assert_eq(desk.sc.set_shortcut_action(SLOT, "llm_generate_prediction"), true)
			desk.clear()
			scenario(desk, ai)
		end)
	end)
end

helpers.describe("script control: a chord bound to an AI action", function()
	helpers.it("leaves the keys to the application while the AI is off", function()
		with_ai_chord(function(desk)
			helpers.assert_eq(desk.chord(Desk.PHYSICAL[SLOT]), false)
			desk.run_deferred()
			helpers.assert_eq(#desk.executed, 0)
			helpers.assert_eq(desk.sc.slot_runs(SLOT), false)
			helpers.assert_eq(desk.sc.karabiner_chords().normal[SLOT], nil)
		end)
	end)

	helpers.it("runs the action again as soon as the AI is switched on", function()
		with_ai_chord(function(desk, ai)
			ai.on = true
			require("shortcuts.engine.ai_actions").notify()
			helpers.assert_eq(desk.sc.karabiner_chords().normal[SLOT], true)
			helpers.assert_eq(desk.chord(Desk.PHYSICAL[SLOT]), true)
			desk.run_deferred()
			helpers.assert_eq(desk.executed[1][1], "llm_generate_prediction")
		end)
	end)

	helpers.it("gives the chord back to the remapper's plan on each switch", function()
		with_ai_chord(function(desk, ai)
			desk.sc.karabiner_chords()
			ai.on = true
			require("shortcuts.engine.ai_actions").notify()
			helpers.assert_eq(#desk.later, 1, "switch-on redeploys the rules")
			table.remove(desk.later, 1).callback()
			helpers.assert_eq(#desk.regenerations, 1)
			desk.sc.karabiner_chords()
			ai.on = false
			require("shortcuts.engine.ai_actions").notify()
			helpers.assert_eq(#desk.later, 1, "switch-off redeploys the rules")
		end)
	end)

	helpers.it("keeps the other chords armed while the AI is off", function()
		with_ai_chord(function(desk)
			helpers.assert_eq(desk.sc.set_shortcut_action("script_altgr_backspace", "script_reload"), true)
			helpers.assert_eq(desk.chord(Desk.PHYSICAL.script_altgr_backspace), true)
			desk.run_deferred()
			helpers.assert_eq(desk.executed[1][1], "script_reload")
		end)
	end)
end)
