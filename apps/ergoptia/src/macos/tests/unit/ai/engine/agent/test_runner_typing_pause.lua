--- tests/unit/ai/engine/agent/test_runner_typing_pause.lua

--- ==============================================================================
--- MODULE: AI Agent Typing Pause and Lifecycle
--- DESCRIPTION:
--- The automatic mode over held ports: which keystroke arms the pause, what
--- forbids looking at the typing, and what a reset or the AI switch retires.
--- ==============================================================================

local helpers = require("tests.helpers")
local World = require("tests.support.ai.agent_world")
local Fixture = require("tests.support.ai.agent_runner_fixture")

local record = Fixture.recorder
local CONFIG = World.CONFIG
local MIN = CONFIG.system1.min_chars
local SENTENCE = Fixture.SENTENCE
local REMINDER = 'ACTIONS: [{"type":"reminder","title":"Appeler Paul"}]'
local with_pause = Fixture.with_paused_typing

helpers.describe("AI agent typing pause", function()
	helpers.it("arms one pause of pause_ms per keystroke and cancels the previous one", function()
		with_pause(function(world, runner, port)
			runner.observe_typing(SENTENCE)
			helpers.assert_eq(port.timers[1].delay, CONFIG.system1.pause_ms / 1000)
			helpers.assert_eq(#port.cancels, 0)
			runner.observe_typing(SENTENCE .. "!")
			helpers.assert_eq(#port.cancels, 1)
			helpers.assert_eq(port.cancels[1][1], port.timers[1].handle)
			helpers.assert_true(Fixture.line(world, "debug", "pause timer cancelled (keystroke)") ~= nil)
			port.timers[1].fire()
			helpers.assert_eq(#port.system1, 0, "the pause of an earlier keystroke is dead")
			port.timers[2].fire()
			helpers.assert_eq(#port.system1, 1)
		end)
	end)

	helpers.it("arms nothing for a buffer shorter than min_chars bytes or no buffer", function()
		with_pause(function(_, runner, port)
			runner.observe_typing(string.rep("a", MIN - 1))
			runner.observe_typing(nil)
			runner.observe_typing(12)
			helpers.assert_eq(#port.timers, 0)
			runner.observe_typing(string.rep("a", MIN))
			helpers.assert_eq(#port.timers, 1)
			port.timers[1].fire()
			helpers.assert_eq(#port.system1, 1, "exactly min_chars characters are triaged")
		end)
	end)

	helpers.it("arms nothing outside the automatic mode or with the AI off", function()
		with_pause(function(world, runner, port)
			runner.set_mode("action")
			runner.observe_typing(SENTENCE)
			helpers.assert_eq(#port.timers, 0)
			runner.set_mode("auto")
			runner.observe_typing(SENTENCE)
			world.engine.get_llm_enabled = function() return false end
			runner.observe_typing(SENTENCE .. "!")
			helpers.assert_eq(#port.timers, 1)
			helpers.assert_eq(#port.cancels, 1, "what was armed is withdrawn")
		end)
	end)

	helpers.it("keeps no timer whose arming was not committed", function()
		with_pause(function(world, runner, port)
			port.commit = "yes"
			runner.observe_typing(SENTENCE)
			helpers.assert_true(Fixture.line(world, "error", "pause timer could not be armed") ~= nil)
			port.commit = true
			runner.observe_typing(SENTENCE)
			helpers.assert_eq(#port.cancels, 0, "there was nothing to cancel")
		end)
	end)

	helpers.it("has no timer left to cancel once the pause fired", function()
		with_pause(function(_, runner, port)
			port.type(SENTENCE)
			runner.observe_typing(SENTENCE .. " suite")
			helpers.assert_eq(#port.cancels, 0)
		end)
	end)
end)

helpers.describe("AI agent automatic blockers", function()
	--- Arms a pause, changes the world, then lets it elapse.
	local function fired_over(change, check)
		with_pause(function(world, runner, port)
			runner.observe_typing(SENTENCE)
			change(world, runner)
			port.timers[1].fire()
			check(world, port)
		end)
	end

	helpers.it("names what forbids looking at the typing", function()
		local cases = {
			paused = function()
				package.loaded["shortcuts.engine.script_control"] = { is_paused = function() return true end }
			end,
			["AI off"] = function(world) world.engine.get_llm_enabled = function() return false end end,
			["live mode"] = function(world) world.engine.get_live_prompt = function() return {} end end,
			["AI action in flight or shown"] = function(world)
				world.engine.ai_activity = function() return "explicit" end
			end,
			["hotstring tooltip shown"] = function(world) world.hotstring_visible = true end,
			["excluded field or application"] = function(world)
				world.engine.is_focus_blocked = function() return true end
			end,
		}
		for label, change in pairs(cases) do
			fired_over(change, function(world, port)
				helpers.assert_eq(#port.system1, 0, label)
				helpers.assert_true(Fixture.line(world, "debug", "Agent triage skipped (" .. label .. ")") ~= nil, label)
			end)
		end
	end)

	helpers.it("waits for any tooltip but an automatic prediction", function()
		for _, case in ipairs({ { nil, true, 0 }, { "automatic", true, 1 }, { nil, false, 1 }, { "automatic", false, 1 } }) do
			fired_over(function(world)
				world.engine.ai_activity = function() return case[1] end
				world.engine.is_visible = function() return case[2] end
			end, function(_, port) helpers.assert_eq(#port.system1, case[3]) end)
		end
	end)

	helpers.it("is not blocked by a missing or unsure tooltip and field answer", function()
		for label, change in pairs({
			["no tooltip"] = function() package.loaded["core.ui.ui.tooltip"] = "none" end,
			["no preview query"] = function() package.loaded["core.ui.ui.tooltip"] = {} end,
			["unsure preview"] = function()
				package.loaded["core.ui.ui.tooltip"] = { is_hotstring_visible = function() return "maybe" end }
			end,
			["unsure field"] = function(world) world.engine.is_focus_blocked = function() return "maybe" end end,
		}) do
			fired_over(change, function(_, port) helpers.assert_eq(#port.system1, 1, label) end)
		end
	end)

	helpers.it("asks about the field with the excluded applications", function()
		local probes = {}
		fired_over(function(world, runner)
			-- set_disabled_apps only stores the list: the armed pause stays
			runner.set_disabled_apps({ { name = "Slack" } })
			world.engine.is_focus_blocked = record(probes, false)
		end, function(_, port)
			helpers.assert_eq(probes[1][1][1].name, "Slack")
			helpers.assert_eq(#port.system1, 1)
		end)
	end)
end)

helpers.describe("AI agent lifecycle", function()
	helpers.it("retires the pending run and pause and forgets the triaged sentence on reset", function()
		with_pause(function(world, runner, port)
			port.type(SENTENCE)
			helpers.assert_eq(#port.system1, 1)
			runner.run_selection()
			runner.observe_typing(SENTENCE .. " e")
			runner.reset()
			helpers.assert_eq(port.cancels[#port.cancels][1], port.timers[2].handle)
			helpers.assert_true(Fixture.line(world, "debug", "pause timer cancelled (reset)") ~= nil)
			helpers.assert_true(Fixture.line(world, "debug", "generation advanced to") ~= nil)
			port.system2[1][3](REMINDER)
			helpers.assert_eq(#world.renders, 0)
			-- The retired run left its loading row up, which would hold the agent back
			world.engine.reset()
			helpers.assert_eq(select(2, runner.get_runtime_setting("llm_agent_mode")), "off", "back to the default")
			runner.set_mode("auto")
			runner.set_system1("cerebras")
			runner.set_system2("cerebras")
			port.type(SENTENCE)
			helpers.assert_eq(#port.system1, 2, "the sentence is new again")
		end)
	end)

	helpers.it("keeps a pending run when the AI switch is committed on", function()
		with_pause(function(world, runner, port)
			runner.run_selection()
			runner.observe_typing(SENTENCE)
			require("shortcuts.engine.ai_actions").notify()
			helpers.assert_eq(#port.cancels, 0)
			port.system2[1][3](REMINDER)
			helpers.assert_eq(#world.renders, 1)
		end)
	end)
end)
