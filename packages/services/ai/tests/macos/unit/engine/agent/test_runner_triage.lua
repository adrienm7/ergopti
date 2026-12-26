--- tests/unit/ai/engine/agent/test_runner_triage.lua

--- ==============================================================================
--- MODULE: AI Agent Triage
--- DESCRIPTION:
--- The automatic mode over held ports: which sentence is triaged and when a
--- triage may still wake System 2.
--- ==============================================================================

local helpers = require("tests.helpers")
local World = require("tests.support.ai.agent_world")
local Fixture = require("tests.support.ai.agent_runner_fixture")

local record = Fixture.recorder
local CONFIG = World.CONFIG
local MIN = CONFIG.system1.min_chars
local SENTENCE = Fixture.SENTENCE
local REMINDER = 'ACTIONS: [{"type":"reminder","title":"Appeler Paul"}]'
local ACT = { intent = "reminder", probability = 0.9 }
local with_pause = Fixture.with_paused_typing

helpers.describe("AI agent triage", function()
	helpers.it("counts characters, not bytes, without trailing blanks", function()
		with_pause(function(world, _, port)
			port.type(string.rep("é", MIN - 1) .. "      ")
			helpers.assert_eq(#port.system1, 0)
			helpers.assert_nil(Fixture.line(world, "debug", "already triaged"), "too short is silent")
			port.type(string.rep("é", MIN) .. "  ")
			helpers.assert_eq(port.system1[1][2], string.rep("é", MIN))
			helpers.assert_true(Fixture.line(world, "info", "triage requested (" .. MIN .. " char(s), app 'Notes')") ~= nil)
			port.type(string.rep("é", MIN) .. " ")
			helpers.assert_eq(#port.system1, 1)
			helpers.assert_true(Fixture.line(world, "debug", "this sentence was already triaged") ~= nil)
		end)
	end)

	helpers.it("names both systems' state when one is unusable, and triages that sentence later", function()
		for _, case in ipairs({ { "openai", "cerebras", "System 1 (no_entry) or System 2 (ok)" },
			{ "cerebras", "openai", "System 1 (ok) or System 2 (no_entry)" } }) do
			with_pause(function(world, runner, port)
				runner.set_system2(case[2])
				port.type(SENTENCE)
				helpers.assert_eq(#port.system1, 0)
				helpers.assert_true(Fixture.line(world, "debug", case[3]) ~= nil, case[3])
				runner.set_system1("cerebras")
				runner.set_system2("cerebras")
				port.type(SENTENCE)
				helpers.assert_eq(#port.system1, 1)
			end, { system1 = case[1] })
		end
	end)

	helpers.it("asks System 1's own backend under its use", function()
		with_pause(function(_, _, port)
			require("ai.engine").api_remote.set_entries({
				{ id = "c", provider = "cerebras", token = "t", model = World.MODEL },
				{ id = "j", provider = "typesafe", token = "k", model = "jev-latest" },
			})
			port.type(SENTENCE)
			helpers.assert_eq(port.system1[1][1].format, "decisions")
			helpers.assert_eq(port.system1[1][3].app, "Notes")
			helpers.assert_eq(port.system1[1][3].tools[1], "Mode focus")
		end, { system1 = "typesafe" })
	end)

	helpers.it("names an unknown application as empty", function()
		with_pause(function(_, _, port)
			require("platform.focus.window_info").getFocused = function() return {} end
			port.type(SENTENCE)
			helpers.assert_eq(port.system1[1][3].app, "")
			port.triage(ACT)
			helpers.assert_eq(port.thresholds[1][2], "")
		end)
	end)

	helpers.it("sends nothing for typing that moved on while the tools were listed", function()
		with_pause(function(_, runner, port)
			local list = {}
			package.loaded["ai.engine.agent.connectors"].list_tools = record(list, true)
			port.type(SENTENCE)
			runner.observe_typing(SENTENCE .. " e")
			list[1][2]({})
			helpers.assert_eq(#port.system1, 0)
		end)
	end)
end)

helpers.describe("AI agent triage answers", function()
	helpers.it("keeps the triage authorized while the typing is current and unblocked", function()
		with_pause(function(world, runner, port)
			port.type(SENTENCE)
			local current = port.system1[1][5]
			helpers.assert_eq(current(), true)
			world.hotstring_visible = true
			helpers.assert_eq(current(), false)
			world.hotstring_visible = false
			runner.observe_typing(SENTENCE .. " e")
			helpers.assert_eq(current(), false)
		end)
		with_pause(function(world, runner, port)
			port.type(SENTENCE)
			world.engine.get_live_prompt = function()
				runner.observe_typing(SENTENCE .. " e")
				return nil
			end
			helpers.assert_eq(port.system1[1][5](), false, "a keystroke during the check retires it")
		end)
	end)

	helpers.it("says why a triage wakes nothing", function()
		local cases = {
			{ nil, "warn", "Agent triage unreadable" },
			{ { intent = "mail", probability = 0.5 }, "info", "'mail' at 0.50, under 0.70" },
			{ ACT, "info", "the user typed since", function(runner) runner.observe_typing(SENTENCE .. " e") end },
		}
		for _, case in ipairs(cases) do
			with_pause(function(world, runner, port)
				port.type(SENTENCE)
				if case[4] then case[4](runner) end
				port.triage(case[1])
				helpers.assert_eq(#port.system2, 0, case[3])
				helpers.assert_true(Fixture.line(world, case[2], case[3]) ~= nil, case[3])
			end)
		end
	end)

	helpers.it("wakes System 2 at the learned threshold of the intent in the application", function()
		with_pause(function(world, runner, port)
			port.type(SENTENCE)
			port.triage({ intent = "reminder", probability = 0.7 })
			helpers.assert_eq(port.thresholds[1][1], runner.config())
			helpers.assert_eq(port.thresholds[1][2], "Notes")
			helpers.assert_eq(port.thresholds[1][3], "reminder")
			helpers.assert_eq(#port.system2, 1)
			helpers.assert_true(Fixture.line(world, "info", "'reminder' at 0.70 (threshold 0.70)") ~= nil)
			helpers.assert_true(Fixture.line(world, "info", "requested (typing") ~= nil)
		end)
	end)

	helpers.it("asks System 2 nothing when a blocker appeared during the triage", function()
		with_pause(function(world, _, port)
			port.type(SENTENCE)
			world.hotstring_visible = true
			port.triage(ACT)
			helpers.assert_eq(#port.system2, 0)
			helpers.assert_nil(Fixture.line(world, "info", "asking System 2"))
		end)
	end)

	helpers.it("supersedes a command still waiting for its dialog", function()
		with_pause(function(world, runner, port)
			runner.run_command()
			local open_dialog = port.timers[1].fire
			port.type(SENTENCE)
			port.triage(ACT)
			world.dialog_answer = { "OK", "réunion" }
			open_dialog()
			helpers.assert_eq(#world.dialogs, 0, "the older command run is retired")
			helpers.assert_eq(#port.system2, 1)
			port.system2[1][3](REMINDER)
			helpers.assert_eq(#world.renders, 1)
		end)
	end)
end)
