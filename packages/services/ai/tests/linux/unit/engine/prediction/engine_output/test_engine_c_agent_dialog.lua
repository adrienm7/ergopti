--- tests/unit/ai/engine/prediction/engine_output/test_engine_c_agent_dialog.lua

--- ==============================================================================
--- MODULE: Engine Agent, The Command Dialog's Surroundings
--- DESCRIPTION:
--- The command dialog takes the focus while the user types in it: its actions
--- still belong to the field the user came from. A rebuilt engine forgets a
--- dialog left open and opens another.
--- ==============================================================================

local helpers = require("tests.helpers")
local World = require("tests.support.ai.engine.output.agent_world")

helpers.describe("engine agent: the command dialog", function()
	helpers.it("offers its actions for the field the user came from, not for the dialog", function()
		World.with_engine({}, function(world)
			world.hold_answer = true
			helpers.assert_eq(world.engine.agent_command(), true)
			world.focus = "agent-dialog"
			world.dialogs[1].answer("Envoie le devis")
			world.system2.chats[1].on_done(World.MAIL)
			helpers.assert_eq(#world.engine.get_suggestions(), 1)
			helpers.assert_eq(world.offer_context.focus, "win-1")
		end)
	end)

	helpers.it("opens a new dialog after a restart that found one open", function()
		World.with_engine({}, function(world)
			world.hold_answer = true
			helpers.assert_eq(world.engine.agent_command(), true)
			helpers.assert_eq(world.engine.agent_command(), false, "one dialog at a time")
			world.engine.init(world.options)
			helpers.assert_eq(world.engine.agent_command(), true)
			helpers.assert_eq(#world.dialogs, 2)
			world.dialogs[1].answer("Envoie le devis")
			helpers.assert_eq(#world.system2.chats, 0, "the forgotten dialog asks for nothing")
			world.dialogs[2].answer("Envoie le devis")
			helpers.assert_eq(#world.system2.chats, 1)
		end)
	end)
end)
