--- tests/unit/ai/engine/bridge/test_bridge_requests.lua

--- ==============================================================================
--- MODULE: Bridge Request Forwarding Tests
--- DESCRIPTION:
--- The AI actions enter the engine through the bridge. Each one must reach its
--- owner with the caller's exact arguments and give back the owner's own answer,
--- and none may start while a synthetic action is still in flight: the request
--- would read a document the driver is in the middle of changing.
--- ==============================================================================

local helpers = require("tests.helpers")
local Fixture = require("tests.support.ai.bridge_interaction_fixture")
local with_world = Fixture.with_world

-- The bridge function, its arguments, the port it must reach and the reason it
-- logs when it refuses.
local GUARDED = {
	{ call = "request_manual_prediction", args = {}, port = "engine.request_manual_prediction",
		reason = "Manual prediction skipped: a synthetic action is still in flight." },
	{ call = "request_prompt_prediction", args = { "translate|3" }, port = "engine.request_prompt_prediction",
		reason = "Prompt prediction skipped: a synthetic action is still in flight." },
	{ call = "toggle_live_prompt", args = { "correct|2" }, port = "engine.toggle_live_prompt",
		reason = "Live mode toggle skipped: a synthetic action is still in flight." },
	{ call = "request_tone_step", args = { 1, true, "text_actions" }, port = "tone.step",
		reason = "Tone step skipped: a synthetic action is still in flight." },
	{ call = "request_screen_answers", args = { "gemini|flash", "region", "screenshots", "error" }, port = "screen.run",
		reason = "Screen reading skipped: a synthetic action is still in flight." },
	{ call = "request_selection_translation", args = { "de", "text_actions" }, port = "translation.run",
		reason = "Selection translation skipped: a synthetic action is still in flight." },
	{ call = "request_agent_selection", args = { "text_actions" }, port = "agent.run_selection",
		reason = "Agent on the selection skipped: a synthetic action is still in flight." },
	{ call = "request_agent_command", args = {}, port = "agent.run_command",
		reason = "Agent command skipped: a synthetic action is still in flight." },
}

helpers.describe("AI bridge: requests started by an action", function()
	for _, case in ipairs(GUARDED) do
		helpers.it(case.call .. " hands its arguments to the owner and returns the owner's answer", function()
			with_world(function(world)
				local answer = { "the owner's own answer" }
				world.on[case.port] = function() return answer end
				helpers.assert_true(world.bridge[case.call](table.unpack(case.args)) == answer,
					"the owner's answer must reach the caller unchanged")
				local calls = world.calls_of(case.port)
				helpers.assert_eq(#calls, 1)
				for index, expected in ipairs(case.args) do
					helpers.assert_eq(calls[1][index], expected, "argument " .. index)
				end
				helpers.assert_eq(world.logged("info"), {}, "an admitted request states no refusal")
			end)
		end)

		helpers.it(case.call .. " is refused, with its reason, while an action is in flight", function()
			with_world(function(world)
				world.quarantine()
				helpers.assert_eq(world.bridge[case.call](table.unpack(case.args)), false)
				helpers.assert_eq(world.count(case.port), 0, "nothing may start")
				helpers.assert_eq(world.logged("info"), { case.reason })
			end)
		end)
	end

	helpers.it("the menu's test prediction runs even while an action is in flight", function()
		with_world(function(world)
			world.quarantine()
			world.on["engine.test_prediction"] = function() return "sent" end
			helpers.assert_eq(world.bridge.test_prediction(), "sent")
			helpers.assert_eq(world.count("engine.test_prediction"), 1)
		end)
	end)

	helpers.it("the agent's automatic mode is toggled by its owner alone", function()
		with_world(function(world)
			world.quarantine()
			world.on["agent.toggle_auto"] = function() return "changed" end
			helpers.assert_eq(world.bridge.toggle_agent_auto(), "changed")
			helpers.assert_eq(world.count("agent.toggle_auto"), 1)
		end)
	end)
end)

helpers.describe("AI bridge: the internal prediction check", function()
	helpers.it("forwards the force flag and the profile label", function()
		with_world(function(world)
			world.bridge._perform_llm_check(true, "Correct")
			local calls = world.calls_of("engine.perform_check")
			helpers.assert_eq(#calls, 1)
			helpers.assert_eq({ calls[1][1], calls[1][2] }, { true, "Correct" })
		end)
	end)

	helpers.it("asks nothing while an action is in flight", function()
		with_world(function(world)
			world.quarantine()
			world.bridge._perform_llm_check(true, "Correct")
			helpers.assert_eq(world.count("engine.perform_check"), 0)
		end)
	end)
end)

helpers.describe("AI bridge: live mode set from the menu", function()
	helpers.it("a prompt starts live mode and returns the engine's answer", function()
		with_world(function(world)
			world.on["engine.start_live_prompt"] = function() return "started" end
			helpers.assert_eq(world.bridge.set_live_prompt("correct"), "started")
			helpers.assert_eq(world.calls_of("engine.start_live_prompt")[1][1], "correct")
			helpers.assert_eq(world.count("engine.stop_live_prompt"), 0)
		end)
	end)

	helpers.it("nil stops live mode with a visible notice and confirms it is off", function()
		with_world(function(world)
			local live = { profile_id = "correct" }
			world.on["engine.get_live_prompt"] = function() return live end
			world.on["engine.stop_live_prompt"] = function() live = nil; return true end
			helpers.assert_eq(world.bridge.set_live_prompt(nil), true)
			local stops = world.calls_of("engine.stop_live_prompt")
			helpers.assert_eq(#stops, 1)
			helpers.assert_eq({ stops[1][1], stops[1][2] }, { "menu", false }, "the user's own stop is not silent")
			helpers.assert_eq(world.count("engine.start_live_prompt"), 0)
		end)
	end)

	helpers.it("reports a stop that left live mode on", function()
		with_world(function(world)
			world.on["engine.get_live_prompt"] = function() return { profile_id = "correct" } end
			helpers.assert_eq(world.bridge.set_live_prompt(nil), false)
		end)
	end)

	helpers.it("reads the live prompt the engine holds", function()
		with_world(function(world)
			local live = { profile_id = "correct", num_predictions = 2 }
			world.on["engine.get_live_prompt"] = function() return live end
			helpers.assert_true(world.bridge.get_live_prompt() == live)
		end)
	end)
end)

helpers.describe("AI bridge: the timer re-armed after a text replacement", function()
	helpers.it("arms the word-end timer when the context ends at a word boundary", function()
		with_world(function(world)
			helpers.assert_eq(world.bridge.start_timer(), true)
			helpers.assert_eq(world.count("engine.start_timer_word_end"), 1)
		end, { context = "a finished word " })
	end)

	helpers.it("arms nothing inside a word, and that is a success", function()
		with_world(function(world)
			helpers.assert_eq(world.bridge.start_timer(), true)
			helpers.assert_eq(world.count("engine.start_timer_word_end"), 0)
		end, { context = "unfinish" })
	end)

	helpers.it("reports, and names, a timer the engine refused", function()
		with_world(function(world)
			world.on["engine.start_timer_word_end"] = function() return false end
			helpers.assert_eq(world.bridge.start_timer(), false)
			helpers.assert_eq(world.logged("error"), { "Public word-end LLM timer did not commit (result: false)." })
		end, { context = "a finished word " })
	end)

	helpers.it("arms nothing while an action is in flight", function()
		with_world(function(world)
			world.quarantine()
			helpers.assert_eq(world.bridge.start_timer(), false)
			helpers.assert_eq(world.count("engine.start_timer_word_end"), 0)
		end, { context = "a finished word " })
	end)
end)

helpers.describe("AI bridge: the doubles of these tests", function()
	helpers.it("offer only what the real ports offer", function()
		-- A double with an invented function would prove a call production cannot make.
		with_world(function()
			for _, port in pairs(Fixture.PORTS) do package.loaded[port.module] = nil end
			package.loaded["ai.engine.bridge"] = nil
			for alias, port in pairs(Fixture.PORTS) do
				local real = require(port.module)
				for key in pairs(port.keys) do
					helpers.assert_eq(type(real[key]), "function", alias .. "." .. key .. " must exist in " .. port.module)
				end
			end
			local provenance = require("diagnostics.adapters.event_provenance")
			for key, value in pairs(Fixture.PROVENANCE_STATUSES) do helpers.assert_eq(provenance[key], value, key) end
		end)
	end)
end)
