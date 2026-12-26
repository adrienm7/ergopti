--- tests/unit/ai/engine/agent/test_command_dialog.lua

--- ==============================================================================
--- MODULE: AI Agent Command Dialog (Linux)
--- DESCRIPTION:
--- llm_agent_command asks for its command in a dialog that never blocks the
--- daemon, so the layout emulation and the hotstrings type in its field
--- (maintainer decision of 2026-11-25). The answer comes later: the request
--- keeps the window it was called from and checks the pause again. The real
--- engine runs; only its boundaries are scripted (agent_scenario.lua).
--- ==============================================================================

local helpers = require("tests.helpers")
local Scenario = require("tests.support.ai.agent_scenario")

local ANSWER = 'ACTIONS: [{"type":"calendar","title":"Devis","start":"2026-10-01T14:00"},{"type":"reminder","title":"Devis"}]'
-- What has the focus while the user types the command.
local DIALOG_WINDOW = { app = "command-dialog-app", title = "Command" }

helpers.describe("AI agent: the command dialog", function()
	helpers.it("waits for the dialog without blocking and keeps where the user was (own-fields-recording)", function()
		Scenario.run({ dialog_waits = true }, function(world)
			local origin = { app = world.window.app, title = world.window.title }
			helpers.assert_eq(world.handlers.llm_agent_command("tap_3"), true)
			helpers.assert_eq(#world.posts, 0, "nothing is asked before the answer")
			helpers.assert_eq(world.handlers.llm_agent_command("tap_3"), false, "one dialog at a time")
			helpers.assert_eq(#world.dialogs, 1)
			-- The dialog has the focus while the user types in it.
			world.window = DIALOG_WINDOW
			world.dialogs[1].answer("réunion demain 9h")
			world.wait_for(1)
			helpers.assert_eq(#world.posts, 1, "the answer is asked once")
			local prompt = world.posts[1].body.messages[1].content
			helpers.assert_contains(prompt, origin.title, "the context is the window the action was used in")
			helpers.assert_eq(prompt:find(DIALOG_WINDOW.app, 1, true), nil, "not the dialog")
			world.window = origin
			world.respond(1, ANSWER)
			helpers.assert_eq(#world.offered(), 2)
			world.dialogs[1].answer("réunion demain 9h")
			world.wait_for(1)
			helpers.assert_eq(#world.posts, 1, "an answer is used once")
		end)
	end)

	helpers.it("asks nothing when the app was paused while the dialog was open (own-fields-recording)", function()
		Scenario.run({ dialog_waits = true }, function(world)
			helpers.assert_eq(world.handlers.llm_agent_command("tap_3"), true)
			world.paused = true
			world.dialogs[1].answer("réunion demain 9h")
			world.wait_for(1)
			helpers.assert_eq(#world.posts, 0)
			world.paused = false
			helpers.assert_eq(world.handlers.llm_agent_command("tap_3"), true, "the next command opens its dialog")
			helpers.assert_eq(#world.dialogs, 2)
		end)
	end)

	helpers.it("a dialog that cannot open leaves the next command possible (own-fields-recording)", function()
		Scenario.run({ dialog_refused = true }, function(world)
			helpers.assert_eq(world.handlers.llm_agent_command("tap_3"), false)
			helpers.assert_eq(world.handlers.llm_agent_command("tap_3"), false)
			helpers.assert_eq(#world.dialogs, 2, "the refused dialog is not taken for an open one")
		end)
	end)
end)
