--- tests/unit/gestures/engine/actions/registry/test_ai_actions.lua

--- ==============================================================================
--- MODULE: What the AI actions ask of the hotstring engine's bridge
--- DESCRIPTION:
--- Predictions, tone steps, screen reading, translation and the agent all go
--- through the bridge that owns the AI engine. Each action must send its own
--- request once, with the binding's value and the asking parent, give back the
--- bridge's answer, and say so when the value or the bridge is missing.
--- ==============================================================================

local helpers = require("tests.helpers")
local Registry = require("tests.support.gestures.registry_fixture")
local Tone = require("ai.engine.prediction.tone")
local eq = helpers.assert_eq

local BRIDGE = "hotstrings.engine.expander"
local PARENTS = { [Registry.GESTURE] = "gestures", [Registry.KEYBOARD] = "shortcut_bindings" }
local MODES = { MODE_REGION = "the region", MODE_FULL = "the screen",
	ANSWERS_SCREEN = "its answers", ANSWERS_ERROR = "its explanation" }

-- Action -> the bridge function, the value its binding stores, a value it
-- refuses, and the arguments the bridge receives. `quiet`: a refused value is
-- not logged; `any_value`: the bridge judges the value itself.
local REQUESTS = {
	llm_generate_prediction = { "request_manual_prediction" },
	llm_prompt_prediction = { "request_prompt_prediction", value = "rewrite|2", bad = "a b",
		args = function() return { "rewrite|2" } end },
	llm_live_prompt_toggle = { "toggle_live_prompt", value = "rewrite", any_value = true,
		args = function() return { "rewrite" } end },
	llm_tone_more_formal = { "request_tone_step", args = function(parent) return { Tone.MORE_FORMAL, false, parent } end },
	llm_tone_more_familiar = { "request_tone_step", args = function(parent) return { Tone.MORE_FAMILIAR, false, parent } end },
	llm_tone_more_formal_cycle = { "request_tone_step", args = function(parent) return { Tone.MORE_FORMAL, true, parent } end },
	llm_tone_more_familiar_cycle = { "request_tone_step",
		args = function(parent) return { Tone.MORE_FAMILIAR, true, parent } end },
	llm_screen_region = { "request_screen_answers", value = "local|eye", bad = "Local!",
		args = function(parent) return { "local|eye", "the region", parent, "its answers" } end },
	llm_screen_full = { "request_screen_answers", value = "local|eye", bad = "Local!",
		args = function(parent) return { "local|eye", "the screen", parent, "its answers" } end },
	llm_screen_error = { "request_screen_answers", value = "local|eye", bad = "Local!",
		args = function(parent) return { "local|eye", "the region", parent, "its explanation" } end },
	llm_translate_context = { "request_prompt_prediction", value = "Breton", bad = "?", quiet = true,
		args = function() return { "translate|1|Breton" } end },
	llm_translate_selection = { "request_selection_translation", value = "Breton", bad = "?",
		args = function(parent) return { "Breton", parent } end },
	llm_agent_selection = { "request_agent_selection", args = function(parent) return { parent } end },
	llm_agent_command = { "request_agent_command" },
	llm_agent_auto_toggle = { "toggle_agent_auto" },
}

--- @param value string|nil Stored for the action under both bindings.
local function open_ai(open, action, value)
	local params = {}
	for binding in pairs(PARENTS) do params[binding .. "__" .. action] = value end
	local world = open({ state = { action_params = params } })
	package.loaded["ai.engine.prediction.screen_answer"] = MODES
	package.loaded["ai.engine.prediction.selection_translation"] = {
		is_valid = function(target) return target == "Breton" end,
	}
	return world
end

helpers.describe("AI actions", function()
	Registry.it("send their own request with the binding's value", function(open)
		for action, request in pairs(REQUESTS) do
			local world = open_ai(open, action, request.value)
			local bridge = Registry.install_owner(BRIDGE, { request[1] })
			for binding, parent in pairs(PARENTS) do
				eq(world.run(action, binding), bridge.answers[request[1]], action .. " gives the bridge's answer")
				eq(#bridge.calls, 1, action .. " asks once")
				local call = table.remove(bridge.calls)
				local expected = request.args and request.args(parent) or {}
				eq(call.n, #expected, action .. " arguments")
				for index = 1, call.n do eq(call[index], expected[index], action .. " argument " .. index) end
			end
			world.expect_quiet()
		end
	end)

	Registry.it("ask for nothing without the bridge, and say so", function(open)
		for action, request in pairs(REQUESTS) do
			local world = open_ai(open, action, request.value)
			Registry.expect_refusals(world, action, BRIDGE, { answer = false })
		end
	end)

	Registry.it("ask for nothing with a value they cannot use", function(open)
		for action, request in pairs(REQUESTS) do
			if request.bad then
				local world = open_ai(open, action, request.bad)
				local bridge = Registry.install_owner(BRIDGE, { request[1] })
				eq(world.run(action), false, action)
				eq(#bridge.calls, 0, action)
				if request.quiet then world.expect_quiet()
				else world.expect_line("warn", action, Registry.GESTURE, "'" .. request.bad .. "'") end
			end
		end
	end)

	Registry.it("let a live binding without a valid prompt switch live mode off", function(open)
		local world = open_ai(open, "llm_live_prompt_toggle", "a b")
		local bridge = Registry.install_owner(BRIDGE, { "toggle_live_prompt" })
		eq(world.run("llm_live_prompt_toggle"), bridge.answers.toggle_live_prompt)
		eq(bridge.calls[1][1], "a b", "the engine refuses it itself, and only to turn live mode on")
	end)
end)

helpers.describe("one action per built-in prompt", function()
	local PROFILES = "ai.engine.settings.profile_selector"

	--- Loads the registry over a list of built-in profiles.
	local function open_with_profiles(open, profiles)
		package.loaded[PROFILES] = { load_built_in_profiles = function() return profiles end }
		return pcall(open)
	end

	Registry.it("asks for its own prompt, even when there is only one", function(open)
		local loaded, world = open_with_profiles(open, { { id = "solo" } })
		eq(loaded, true, tostring(world))
		local bridge = Registry.install_owner(BRIDGE, { "request_prompt_prediction" })
		eq(world.run("llm_predict_solo"), bridge.answers.request_prompt_prediction)
		eq(bridge.calls[1][1], "solo")
		Registry.expect_refusals(world, "llm_predict_solo", BRIDGE, { answer = false })
	end)

	Registry.it("refuses to load without any built-in prompt", function(open)
		local loaded, failure = open_with_profiles(open, {})
		eq(loaded, false, "the llm_predict actions would be missing without a word")
		helpers.assert_contains(tostring(failure), "profiles.json holds no built-in profile")
		helpers.assert_contains(tostring(failure), "llm_predict_* actions cannot be registered")
	end)
end)

helpers.describe("the generated keystrokes", function()
	Registry.it("must be there for the registry to load", function(open)
		for index = 1, 2 do
			Registry.set_loader("_generated.gesture_emit_actions", Registry.BROKEN[index].loader)
			local loaded, failure = pcall(open)
			eq(loaded, false, Registry.BROKEN[index].name)
			helpers.assert_contains(tostring(failure), "gesture_emit_actions.lua is missing or invalid")
			helpers.assert_contains(tostring(failure), "npm run gen")
		end
	end)
end)
