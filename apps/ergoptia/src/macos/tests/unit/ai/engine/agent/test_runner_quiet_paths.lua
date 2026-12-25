--- tests/unit/ai/engine/agent/test_runner_quiet_paths.lua

--- ==============================================================================
--- MODULE: AI Agent Runner, what it asks and says when it does nothing
--- DESCRIPTION:
--- A refusal reads no more than it needs, a missing engine function is named
--- once, a plain answer is no decoding error, and the log names each applied
--- setting and why a pending pause was dropped.
--- ==============================================================================

local helpers = require("tests.helpers")
local Fixture = require("tests.support.ai.agent_runner_fixture")
local World = require("tests.support.ai.agent_world")
local with_world, count = Fixture.with_world, Fixture.count

helpers.describe("AI agent runner: the shared modes", function()
	helpers.it("refuses to load over a shared list without one of its modes, and names it", function()
		with_world(nil, function()
			local Agent = require("ai.engine.agent.agent")
			local modes = Agent.MODES
			Agent.MODES = { off = true, action = true }
			package.loaded["ai.engine.agent.runner"] = nil
			local ok, failure = pcall(require, "ai.engine.agent.runner")
			Agent.MODES = modes
			helpers.assert_eq(ok, false)
			helpers.assert_contains(tostring(failure), "the shared agent modes lack 'auto'")
		end)
	end)
end)

helpers.describe("AI agent runner: a refusal", function()
	helpers.it("does not ask about the focused field of a paused script", function()
		with_world(nil, function(world, runner)
			local asked = {}
			world.engine.is_focus_blocked = Fixture.recorder(asked, false)
			package.loaded["shortcuts.engine.script_control"] = { is_paused = function() return true end }
			helpers.assert_eq(runner.run_selection(), false)
			helpers.assert_eq(#asked, 0)
			package.loaded["shortcuts.engine.script_control"] = nil
		end)
	end)

	helpers.it("shows no notice for a field that refuses AI text", function()
		with_world(nil, function(world, runner)
			world.engine.is_focus_blocked = function() return true end
			local shown = {}
			package.loaded["core.ui.ui.tooltip"].show = Fixture.recorder(shown, true)
			helpers.assert_eq(runner.run_selection(), false)
			helpers.assert_eq(#shown, 0)
			helpers.assert_eq(count(world, "warn", "was not shown"), 0)
		end)
	end)

	helpers.it("says that the automatic mode lacks System 1", function()
		with_world(nil, function(world, runner)
			helpers.assert_eq(runner.toggle_auto(), false)
			helpers.assert_eq(count(world, "info", "Automatic mode refused: System 1 is not chosen."), 1)
		end)
	end)

	helpers.it("stops at an engine that cannot open its surface, and names the function", function()
		with_world(nil, function(world, runner)
			world.engine.open_answer_surface = nil
			helpers.assert_eq(runner.run_selection(), true)
			World.settle(world)
			helpers.assert_eq(count(world, "error", "ai.engine.prediction.engine.open_answer_surface"), 1)
			helpers.assert_eq(count(world, "error", ""), 1, "nothing is raised afterwards")
		end)
	end)
end)

helpers.describe("AI agent runner: an answer in plain text", function()
	helpers.it("is refused without a decoding error", function()
		with_world(nil, function(world, runner)
			local request = Fixture.select(world, runner)
			world.logs = {}
			request.on_raw("ACTIONS: no action here")
			helpers.assert_eq(count(world, "error", ""), 0)
			helpers.assert_eq(count(world, "warn", "the answer holds no"), 1)
		end)
	end)

	helpers.it("never reaches the decoder, which would report it, when Jev replies with it", function()
		with_world(nil, function(world, runner)
			local decoded = {}
			runner.config()
			require("core.fs.adapters.json_codec").decode = Fixture.recorder(decoded, nil, "not JSON")
			require("ai.engine.api.remote").request_backboard = function(_, _, on_answer)
				on_answer({ content = "plain words" })
			end
			local triages = {}
			runner.system1_transport({ kind = "remote", format = "backboard", provider = "backboard",
				model = "typesafe/jev" }, Fixture.SENTENCE, { app = "Notes", tools = {} }, Fixture.recorder(triages))
			helpers.assert_eq(#triages, 1)
			helpers.assert_nil(triages[1][1])
			helpers.assert_eq(count(world, "warn", "no answers in the reply"), 1)
			helpers.assert_eq(#decoded, 0)
		end)
	end)

	helpers.it("runs its Shortcuts list consumer without reporting one that raised", function()
		with_world(nil, function(world, runner)
			local lists = {}
			runner.refresh_tools(true, function(tools) lists[#lists + 1] = tools end)
			helpers.assert_eq(lists, { { "Mode focus" } })
			helpers.assert_eq(count(world, "error", "consumer raised"), 0)
		end)
	end)
end)

helpers.describe("AI agent runner: the command dialog", function()
	helpers.it("carries its own title and question", function()
		with_world(nil, function(world, runner)
			world.dialog_answer = { "Cancel", "" }
			helpers.assert_eq(runner.run_command(), true)
			World.settle(world)
			helpers.assert_eq(#world.dialogs, 1)
			helpers.assert_eq(world.dialogs[1].title, world.i18n.get("dialog.agent.command_title"))
			helpers.assert_eq(world.dialogs[1].message, world.i18n.get("dialog.agent.command_prompt"))
		end)
	end)
end)

helpers.describe("AI agent runner: the settings in the log", function()
	helpers.it("names each applied value", function()
		with_world(nil, function(world, runner)
			world.logs = {}
			runner.set_system1("cerebras")
			runner.set_system2("cerebras|other")
			runner.set_mode("off")
			runner.set_disabled_apps({ { name = "Notes" }, { name = "Mail" } })
			runner.set_mode_persister(function() return true end)
			runner.set_mode_persister(nil)
			local said = {}
			for _, line in ipairs(world.logs) do
				if line.level == "debug" then said[#said + 1] = line.text end
			end
			helpers.assert_eq(said, { "System 1: 'cerebras'.", "System 2: 'cerebras|other'.", "Agent mode: 'off'.",
				"Agent excluded applications: 2.", "Agent mode persister registered.", "Agent mode persister cleared." })
		end)
	end)
end)

helpers.describe("AI agent automatic mode: a dropped pause", function()
	helpers.it("is dropped once, by the change of mode or the switch-off that caused it", function()
		for reason, change in pairs({
			["mode action"] = function(_, runner) runner.set_mode("action") end,
			["AI disabled"] = function(world) world.engine.set_llm_enabled(false) end,
		}) do
			Fixture.with_paused_typing(function(world, runner, port)
				runner.observe_typing(Fixture.SENTENCE)
				helpers.assert_eq(#port.timers, 1)
				change(world, runner)
				local pending = 0
				for _, call in ipairs(port.cancels) do
					if call[1] == port.timers[1].handle then pending = pending + 1 end
				end
				helpers.assert_eq(pending, 1, reason)
				helpers.assert_eq(count(world, "debug", "Agent pause timer cancelled (" .. reason .. ")."), 1)
				runner.observe_typing(Fixture.SENTENCE)
				helpers.assert_eq(count(world, "debug", "Agent pause timer cancelled"), 1, "nothing is left to cancel")
			end)
		end
	end)
end)

helpers.describe("AI agent automatic mode: what a pause asks", function()
	--- Counts the questions one pause asks the engine.
	local function questions(arrange)
		local asked = { live = {}, focus = {} }
		Fixture.with_paused_typing(function(world, _, port)
			world.engine.get_live_prompt = Fixture.recorder(asked.live, nil)
			world.engine.is_focus_blocked = Fixture.recorder(asked.focus, false)
			arrange(world, asked)
			port.type(Fixture.SENTENCE)
			package.loaded["shortcuts.engine.script_control"] = nil
		end)
		return #asked.live, #asked.focus
	end

	helpers.it("reads the engine only for a script that runs", function()
		local live, focus = questions(function()
			package.loaded["shortcuts.engine.script_control"] = { is_paused = function() return true end }
		end)
		helpers.assert_eq({ live, focus }, { 0, 0 })
	end)

	helpers.it("asks about the focused field only when nothing else holds it back", function()
		for name, arrange in pairs({
			live = function(world) world.engine.get_live_prompt = function() return { profile_id = "rewrite" } end end,
			busy = function(world) world.engine.ai_activity = function() return "explicit" end end,
			hotstring = function(world) world.hotstring_visible = true end,
		}) do
			local _, focus = questions(arrange)
			helpers.assert_eq(focus, 0, name)
		end
		local _, focus = questions(function() end)
		helpers.assert_true(focus >= 1)
	end)
end)
