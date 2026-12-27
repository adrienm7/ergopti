--- tests/unit/gestures/engine/actions/dispatch/test_question_across_resume.lua

--- ==============================================================================
--- MODULE: A question is only good until the next closing
--- DESCRIPTION:
--- Asks to confirm an action while a resume that ran inside the cleanup of another
--- one had opened the parent for a moment. The outer resume closes and opens it
--- again, so the answer given afterwards runs nothing, as after any pause.
--- ==============================================================================

local helpers = require("tests.helpers")
local Dispatch = require("tests.support.gestures.dispatch_fixture")
local eq = helpers.assert_eq

helpers.describe("a question asked inside the cleanup of a resume", function()
	for _, case in ipairs({
		{ "gestures", "tap_3" }, { "shortcut_bindings", "keyboard__primary_1" },
	}) do
		Dispatch.children_it("is out of date once that resume is over: " .. case[1], function(world)
			local parent, binding = case[1], case[2]
			local answer, done, asked = nil, 0, nil
			package.loaded["gestures.engine.action_confirm"] = { ask = function(_, on_confirmed)
				answer = on_confirmed
				return true
			end }
			package.loaded["gestures.engine.system_actions"] = { empty_trash = function()
				done = done + 1
				return true
			end }
			world.faults["screenshot.pending"] = function()
				world.faults = {}
				eq(world.actions.resume_after_cleanup(parent), true)
				asked = world.actions.execute_single("empty_trash", binding)
				return false
			end
			eq(world.actions.resume_after_cleanup(parent), true)
			eq(asked, true)
			answer("editor")
			eq(done, 0, "the parent was closed since the question")
			eq(world.logged("info", "'empty_trash' was confirmed after its scope was paused"), 1)
			eq(world.actions.execute_single("empty_trash", binding), true)
			answer("editor")
			eq(done, 1, "a new question runs from its answer")
		end)
	end
end)
