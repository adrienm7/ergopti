--- tests/unit/ai/engine/agent/test_runner_admission_settings.lua

--- ==============================================================================
--- MODULE: AI Agent Refusals and Setters
--- DESCRIPTION:
--- The refusals every manual action meets before anything is read, in their
--- order, and what each setter accepts, stores and retires.
--- ==============================================================================

local helpers = require("tests.helpers")
local World = require("tests.support.ai.agent_world")
local Fixture = require("tests.support.ai.agent_runner_fixture")

local record = Fixture.recorder
local REMINDER = 'ACTIONS: [{"type":"reminder","title":"Appeler Paul"}]'

--- Runs the selection action and checks it was refused before any read.
--- @param world table
--- @param runner table
--- @param log string What the info log says.
--- @param notice string|nil The locale key shown, nil when silent.
local function refused(world, runner, log, notice)
	helpers.assert_eq(runner.run_selection(), false, log)
	helpers.assert_nil(world.reads, "nothing is read")
	helpers.assert_true(Fixture.line(world, "info", log) ~= nil, log)
	helpers.assert_eq(#world.notices, notice and 1 or 0, log)
	if notice then helpers.assert_eq(world.notices[1], world.i18n.get(notice)) end
end

local function pause()
	package.loaded["shortcuts.engine.script_control"] = { is_paused = function() return true end }
end

helpers.describe("AI agent refusals", function()
	helpers.it("reports the pause before the switch, the mode and System 2", function()
		Fixture.with_world({ mode = "off", system2 = "" }, function(world, runner)
			pause()
			world.engine.set_llm_enabled(false)
			refused(world, runner, "the script is paused", "llm.manual_prediction.paused")
		end)
	end)

	helpers.it("reports the AI switch before the mode and System 2", function()
		Fixture.with_world({ mode = "off", system2 = "" }, function(world, runner)
			world.engine.set_llm_enabled(false)
			refused(world, runner, "the AI is off", "llm.manual_prediction.disabled")
		end)
	end)

	helpers.it("reports its own mode before System 2", function()
		Fixture.with_world({ mode = "off", system2 = "" }, function(world, runner)
			refused(world, runner, "its mode is off", "llm.agent.off_notice")
		end)
	end)

	helpers.it("names why System 2 is unusable, without probing the focused field", function()
		Fixture.with_world({ system2 = "openai" }, function(world, runner)
			local probes = {}
			world.engine.is_focus_blocked = record(probes, false)
			refused(world, runner, "System 2 is not usable (no_entry)", "llm.agent.no_system2")
			helpers.assert_eq(#probes, 0)
		end)
	end)

	helpers.it("refuses a protected field silently, with no application list of its own", function()
		Fixture.with_world(nil, function(world, runner)
			local probes = {}
			world.engine.is_focus_blocked = record(probes, true)
			refused(world, runner, "focused field or window refuses AI text")
			helpers.assert_eq(type(probes[1][1]), "table")
			helpers.assert_nil(next(probes[1][1]), "the automatic exclusions do not apply to an asked action")
			helpers.assert_eq(runner.run_command(), false)
		end)
	end)

	helpers.it("refuses an action when the engine cannot tell about the field", function()
		Fixture.with_world(nil, function(world, runner)
			world.engine.is_focus_blocked = nil
			helpers.assert_eq(runner.run_selection(), false)
			helpers.assert_nil(world.reads)
			helpers.assert_true(Fixture.line(world, "error", "is_focus_blocked' is unavailable") ~= nil)
		end)
	end)
end)

helpers.describe("AI agent setters", function()
	helpers.it("accepts an empty or well-formed backend and keeps the previous value otherwise", function()
		Fixture.with_world(nil, function(world, runner)
			for _, number in ipairs({ 1, 2 }) do
				local set = runner["set_system" .. number]
				local key = "llm_agent_system" .. number
				helpers.assert_eq(set("cerebras|m1"), true)
				for _, bad in ipairs({ "Not A Backend", 12 }) do
					helpers.assert_eq(set(bad), false)
					helpers.assert_eq(select(2, runner.get_runtime_setting(key)), "cerebras|m1")
				end
				helpers.assert_eq(set(nil), false)
				helpers.assert_true(Fixture.line(world, "error",
					"System " .. number .. " setting refused: 'Not A Backend'") ~= nil)
				helpers.assert_eq(set(""), true)
				helpers.assert_eq(select(2, runner.get_runtime_setting(key)), "")
			end
		end)
	end)

	--- Changes a setting while a request is pending and counts what it still offers.
	local function after(change)
		local offered
		Fixture.with_world(nil, function(world, runner)
			local request = Fixture.select(world, runner)
			change(runner)
			request.on_raw(REMINDER)
			offered = #world.renders
		end)
		return offered
	end

	helpers.it("retires a pending run when System 2 or the mode off takes effect, not otherwise", function()
		helpers.assert_eq(after(function(runner) runner.set_system2("cerebras|other") end), 0)
		helpers.assert_eq(after(function(runner) runner.set_system2("cerebras") end), 1, "the same System 2")
		helpers.assert_eq(after(function(runner) runner.set_system1("cerebras|other") end), 1)
		helpers.assert_eq(after(function(runner) runner.set_mode("off") end), 0)
		helpers.assert_eq(after(function(runner) runner.set_mode("action") end), 1)
		helpers.assert_eq(after(function(runner) runner.set_mode("auto") end), 1)
	end)
end)

helpers.describe("AI agent mode, exclusions and persister", function()
	helpers.it("refuses an unknown mode and keeps the current one", function()
		Fixture.with_world(nil, function(world, runner)
			helpers.assert_eq(runner.set_mode("sometimes"), false)
			helpers.assert_eq(select(2, runner.get_runtime_setting("llm_agent_mode")), "action")
			helpers.assert_true(Fixture.line(world, "error", "'sometimes' is not a mode") ~= nil)
		end)
	end)

	helpers.it("disarms the pending typing pause on leaving the automatic mode", function()
		for _, mode in ipairs({ "off", "action", "auto" }) do
			Fixture.with_world({ mode = "auto", system1 = "cerebras" }, function(world, runner)
				local triage = Fixture.hold_transports(runner)
				runner.observe_typing(Fixture.SENTENCE)
				runner.set_mode(mode)
				-- Back to auto so only a cancelled timer can keep the pause silent
				runner.set_mode("auto")
				World.settle(world)
				helpers.assert_eq(#triage, mode == "auto" and 1 or 0, mode)
			end)
		end
	end)

	helpers.it("refuses an excluded-application list with a foreign entry, keeping the previous one", function()
		Fixture.with_world(nil, function(world, runner)
			helpers.assert_eq(runner.set_disabled_apps({ { name = "Slack" } }), true)
			helpers.assert_eq(runner.set_disabled_apps({ { name = "Mail" }, "Notes" }), false)
			helpers.assert_eq(runner.set_disabled_apps(nil), false)
			local _, apps = runner.get_runtime_setting("llm_agent_disabled_apps")
			helpers.assert_eq(#apps, 1)
			helpers.assert_eq(apps[1].name, "Slack")
			helpers.assert_true(Fixture.line(world, "error", "an entry is not an application") ~= nil)
			helpers.assert_true(Fixture.line(world, "error", "not a list") ~= nil)
		end)
	end)

	helpers.it("takes only a function or nil as the mode persister", function()
		Fixture.with_world(nil, function(_, runner)
			local ok, err = pcall(runner.set_mode_persister, "save")
			helpers.assert_eq(ok, false)
			helpers.assert_true(tostring(err):find("a function or nil is required", 1, true) ~= nil)
			local calls = {}
			runner.set_mode_persister(record(calls, true))
			helpers.assert_eq(runner.set_system1("cerebras"), true)
			helpers.assert_eq(runner.toggle_auto(), true)
			helpers.assert_eq(#calls, 1)
			runner.set_mode_persister(nil)
			helpers.assert_eq(runner.toggle_auto(), true)
			helpers.assert_eq(#calls, 1, "the cleared persister is not asked")
		end)
	end)
end)
