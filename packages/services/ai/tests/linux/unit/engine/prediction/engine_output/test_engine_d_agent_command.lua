--- tests/unit/ai/engine/prediction/engine_output/test_engine_d_agent_command.lua

--- ==============================================================================
--- MODULE: Agent Command, What Its Dialog Leaves Behind
--- DESCRIPTION:
--- The command dialog answers whenever the user confirms it, so what refused
--- the command is named in the log under the action's name, a refused dialog
--- is told apart from a broken one, and a dialog opened from another one's
--- answer keeps waiting for its own.
--- ==============================================================================

local helpers = require("tests.helpers")
local Agent = require("tests.support.ai.engine.output.agent_world")

local COMMAND = "Envoie le devis"

helpers.describe("engine agent: what the command dialog leaves behind", function()
	helpers.it("names the second command refused while the first dialog waits", function()
		Agent.with_engine(nil, function(world)
			world.hold_answer = true
			helpers.assert_eq(world.engine.agent_command(), true)
			helpers.assert_eq(world.engine.agent_command(), false)
			helpers.assert_eq(#world.dialogs, 1)
			helpers.assert_true(world.logged("info: Agent command ignored: its dialog is already open."))
		end)
	end)

	helpers.it("names the command an app paused meanwhile refuses", function()
		Agent.with_engine(nil, function(world)
			world.hold_answer = true
			world.engine.agent_command()
			world.paused = true
			world.dialogs[1].answer(COMMAND)
			helpers.assert_eq(#world.system2.chats, 0)
			helpers.assert_true(world.logged("info: Agent command refused (paused)."))
		end)
	end)

	helpers.it("names the command a System 2 switched off meanwhile refuses", function()
		Agent.with_engine(nil, function(world)
			world.hold_answer = true
			world.engine.agent_command()
			world.targets.system2, world.reasons.system2 = nil, "off"
			world.dialogs[1].answer(COMMAND)
			helpers.assert_eq(#world.system2.chats, 0)
			helpers.assert_true(world.logged("info: Agent command refused: no System 2 is configured (off)."))
		end)
	end)

	helpers.it("the dialog opened even when System 2 is gone by its immediate answer", function()
		Agent.with_engine(nil, function(world)
			local asked = 0
			world.command = COMMAND
			world.on_target = function()
				asked = asked + 1
				if asked == 2 then world.targets.system2, world.reasons.system2 = nil, "off" end
			end
			helpers.assert_eq(world.engine.agent_command(), true)
			helpers.assert_eq({ asked, #world.notices }, { 2, 1 }, "the user is told once why nothing was asked")
			helpers.assert_eq(world.logged("Agent command dialog failed"), false)
		end)
	end)

	helpers.it("a dialog that declines to open is no failure", function()
		Agent.with_engine(nil, function(world)
			world.dialog_refused = true
			helpers.assert_eq(world.engine.agent_command(), false)
			helpers.assert_eq(world.logged("Agent command dialog failed"), false)
			world.dialog_refused, world.dialog_fails = nil, true
			helpers.assert_eq(world.engine.agent_command(), false)
			helpers.assert_true(world.logged("error: Agent command dialog failed", "no dialog"))
		end)
	end)

	helpers.it("a dialog opened from a canceled one's answer keeps waiting for its own", function()
		local engine, answers = nil, {}
		local function ask_text(_, _, on_answer)
			answers[#answers + 1] = on_answer
			if #answers > 1 then return true end
			on_answer("")
			helpers.assert_eq(engine.agent_command(), true, "the canceled dialog makes room")
			return false
		end
		Agent.with_engine({ init = { ask_text = ask_text } }, function(world)
			engine = world.engine
			helpers.assert_eq(engine.agent_command(), false)
			helpers.assert_eq(#answers, 2)
			answers[2](COMMAND)
			helpers.assert_eq(#world.system2.chats, 1, "the second command is asked")
		end)
	end)
end)
