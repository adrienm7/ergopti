--- tests/unit/ai/engine/agent/test_runner_actions.lua

--- ==============================================================================
--- MODULE: AI Agent Actions
--- DESCRIPTION:
--- The three actions over held ports: which selection or command still reaches
--- System 2, what an unreadable source leaves untouched, and how the automatic
--- mode toggle commits or fails.
--- ==============================================================================

local helpers = require("tests.helpers")
local World = require("tests.support.ai.agent_world")
local Fixture = require("tests.support.ai.agent_runner_fixture")

local Agent = require("ai.engine.agent.agent")

local record = Fixture.recorder
local CONFIG = World.CONFIG
local REMINDER = 'ACTIONS: [{"type":"reminder","title":"Appeler Paul"}]'

--- Holds the selection reader.
--- @param started boolean|nil What the reader returns, true by default.
--- @return table reads One table.pack of { parent, on_selection, on_empty } per read.
local function hold_reader(started)
	local reads = {}
	package.loaded["shortcuts.engine.actions.text"] = {
		read_copied_selection = record(reads, started ~= false),
	}
	return reads
end

--- Replaces the timer admission with one a case settles.
local function hold_timer(results)
	local timer = { calls = {}, cancels = {} }
	local scheduler = require("core.events.timer_scheduler")
	scheduler.after = record(timer.calls, table.unpack(results or { {}, true }, 1, 2))
	scheduler.cancel = record(timer.cancels, true)
	return timer
end

local function focus_on(app)
	require("platform.focus.window_info").getFocused = function() return { appId = app, windowTitle = app } end
end

helpers.describe("AI agent selection action", function()
	helpers.it("reads under the caller's parent and keeps the application it was asked in", function()
		Fixture.with_world(nil, function(world, runner)
			local reads = hold_reader()
			local _, system2 = Fixture.hold_transports(runner)
			helpers.assert_eq(runner.run_selection("parent.action"), true)
			helpers.assert_eq(reads[1][1], "parent.action")
			helpers.assert_true(Fixture.line(world, "info", "started on the selection") ~= nil)
			focus_on("Other")
			reads[1][2]("Un texte")
			helpers.assert_true(system2[1][2].system:find("Réunion devis", 1, true) ~= nil, "the source window")
			helpers.assert_eq(system2[1][2].text, Agent.system2_user_text(CONFIG, "Un texte"))
		end)
	end)

	helpers.it("refuses a selection that holds no text", function()
		for _, selection in ipairs({ " \n\t ", 12, false }) do
			Fixture.with_world(nil, function(world, runner)
				local reads = hold_reader()
				local _, system2 = Fixture.hold_transports(runner)
				runner.run_selection()
				reads[1][2](selection or nil)
				helpers.assert_eq(#system2, 0)
				helpers.assert_eq(world.notices[1], world.i18n.get("llm.agent.no_selection"))
				helpers.assert_true(Fixture.line(world, "info", "the selection holds no text") ~= nil)
			end)
		end
	end)

	helpers.it("ignores a selection or an empty result that arrives after a newer request", function()
		Fixture.with_world(nil, function(world, runner)
			local reads = hold_reader()
			local _, system2 = Fixture.hold_transports(runner)
			runner.run_selection()
			runner.run_selection()
			reads[1][2]("stale text")
			reads[1][3]()
			helpers.assert_eq(#system2, 0)
			helpers.assert_eq(#world.notices, 0)
			helpers.assert_eq(Fixture.count(world, "info", "Agent selection dropped"), 2)
			reads[2][3]()
			helpers.assert_eq(world.notices[1], world.i18n.get("llm.agent.no_selection"))
			helpers.assert_true(Fixture.line(world, "info", "nothing is selected") ~= nil)
		end)
	end)

	helpers.it("keeps the pending request when the selection cannot be read now", function()
		Fixture.with_world(nil, function(world, runner)
			local request = Fixture.select(world, runner)
			hold_reader(false)
			helpers.assert_eq(runner.run_selection(), false)
			helpers.assert_true(Fixture.line(world, "info", "the selection cannot be read now") ~= nil)
			request.on_raw(REMINDER)
			helpers.assert_eq(#world.renders, 1, "the earlier run still owns its answer")
		end)
	end)

	helpers.it("never revives an earlier run retired while the refused read ran", function()
		Fixture.with_world(nil, function(world, runner)
			local request = Fixture.select(world, runner)
			package.loaded["shortcuts.engine.actions.text"].read_copied_selection = function()
				runner.set_mode("off")
				return false
			end
			helpers.assert_eq(runner.run_selection(), false)
			request.on_raw(REMINDER)
			helpers.assert_eq(#world.renders, 0)
		end)
	end)
end)

helpers.describe("AI agent command action", function()
	helpers.it("admits a dialog on the next turn and asks with an empty field", function()
		Fixture.with_world(nil, function(world, runner)
			local timer = hold_timer()
			local _, system2 = Fixture.hold_transports(runner)
			helpers.assert_eq(runner.run_command(), true)
			helpers.assert_eq(timer.calls[1][1], 0)
			helpers.assert_eq(#world.dialogs, 0, "no modal inside the dispatching event tap")
			helpers.assert_true(Fixture.line(world, "info", "waits for a command") ~= nil)
			focus_on("Other")
			world.dialog_answer = { "OK", "  réunion demain  " }
			timer.calls[1][2]()
			local dialog = world.dialogs[1]
			helpers.assert_eq(dialog.default, "")
			helpers.assert_eq(dialog.ok, world.i18n.get("button.ok"))
			helpers.assert_eq(dialog.cancel, world.i18n.get("common.cancel"))
			helpers.assert_eq(system2[1][2].text, Agent.system2_user_text(CONFIG, "réunion demain"))
			helpers.assert_true(system2[1][2].system:find("Réunion devis", 1, true) ~= nil, "the source window")
			helpers.assert_eq(#timer.cancels, 0)
		end)
	end)

	helpers.it("ignores a callback delivered before the timer was admitted", function()
		Fixture.with_world(nil, function(world, runner)
			require("core.events.timer_scheduler").after = function(_, callback)
				callback()
				return {}, true
			end
			helpers.assert_eq(runner.run_command(), true)
			helpers.assert_eq(#world.dialogs, 0)
		end)
	end)

	helpers.it("refuses an admission without a handle or an explicit commit", function()
		for label, results in pairs({ scalar = { 12, true }, truthy = { {}, "yes" }, absent = { nil, true } }) do
			Fixture.with_world(nil, function(world, runner)
				local timer = hold_timer(results)
				helpers.assert_eq(runner.run_command(), false, label)
				helpers.assert_eq(#timer.cancels, label == "truthy" and 1 or 0, label)
				helpers.assert_true(Fixture.line(world, "error", "could not be scheduled") ~= nil)
			end)
		end
	end)
end)

helpers.describe("AI agent command dialog outcomes", function()
	helpers.it("sends nothing for a cancelled, unanswered or blank dialog", function()
		for _, answer in ipairs({ { "Cancel", "text" }, { "OK", nil }, { "OK", 12 }, { "OK", " \n " } }) do
			Fixture.with_world(nil, function(world, runner)
				local timer = hold_timer()
				local _, system2 = Fixture.hold_transports(runner)
				world.dialog_answer = answer
				runner.run_command()
				timer.calls[1][2]()
				helpers.assert_eq(#system2, 0)
				helpers.assert_true(Fixture.line(world, "info", "Agent command cancelled") ~= nil)
			end)
		end
	end)

	helpers.it("reports a dialog that raises or cannot be loaded, sending nothing", function()
		for label, dialog in pairs({ ["raised: no window"] = { text_prompt = function() error("no window") end },
			["text_prompt' is unavailable"] = {} }) do
			Fixture.with_world(nil, function(world, runner)
				local timer = hold_timer()
				local _, system2 = Fixture.hold_transports(runner)
				package.loaded["core.ui.engine.dialog_util"] = dialog
				runner.run_command()
				timer.calls[1][2]()
				helpers.assert_eq(#system2, 0)
				local found = false
				for _, line in ipairs(world.logs) do
					if line.level == "error" and line.text:find(label:match("^raised: (.*)") or label, 1, true) then
						found = true
					end
				end
				helpers.assert_true(found, label)
				helpers.assert_nil(Fixture.line(world, "info", "Agent command cancelled"), label)
			end)
		end
	end)

	helpers.it("opens no dialog, or sends nothing from it, once a newer request exists", function()
		for _, while_open in ipairs({ false, true }) do
			Fixture.with_world(nil, function(world, runner)
				local timer = hold_timer()
				local _, system2 = Fixture.hold_transports(runner)
				local prompts = {}
				package.loaded["core.ui.engine.dialog_util"].text_prompt = function(_, _, _, ok_label)
					prompts[#prompts + 1] = true
					if while_open then runner.reset() end
					return ok_label, "réunion"
				end
				runner.run_command()
				if not while_open then runner.reset() end
				timer.calls[1][2]()
				helpers.assert_eq(#prompts, while_open and 1 or 0)
				helpers.assert_eq(#system2, 0)
				helpers.assert_true(Fixture.line(world, "info", "Agent command dropped") ~= nil)
			end)
		end
	end)
end)

helpers.describe("AI agent automatic mode toggle", function()
	local function mode(runner) return select(2, runner.get_runtime_setting("llm_agent_mode")) end

	helpers.it("turns the automatic mode on from off, and off again without System 1", function()
		Fixture.with_world({ mode = "off", system1 = "cerebras" }, function(world, runner)
			helpers.assert_eq(runner.toggle_auto(), true)
			helpers.assert_eq(mode(runner), "auto")
			helpers.assert_true(Fixture.line(world, "warn", "without a persister") ~= nil)
			helpers.assert_true(Fixture.line(world, "info", "'off' -> 'auto'") ~= nil)
			runner.set_system1("")
			helpers.assert_eq(runner.toggle_auto(), true)
			helpers.assert_eq(mode(runner), "action")
			helpers.assert_eq(world.notices[2], world.i18n.get("llm.agent.auto_off"))
		end)
	end)

	helpers.it("changes and announces nothing when the persister does not commit", function()
		for label, persister in pairs({
			refused = function() return false end,
			truthy = function() return "saved" end,
			raised = function() error("disk full") end,
		}) do
			Fixture.with_world({ system1 = "cerebras" }, function(world, runner)
				runner.set_mode_persister(persister)
				helpers.assert_eq(runner.toggle_auto(), false, label)
				helpers.assert_eq(mode(runner), "action", "the persister owns the change")
				helpers.assert_eq(#world.notices, 0, label)
				helpers.assert_true(Fixture.line(world, "error", "Agent mode 'auto' could not be applied") ~= nil)
				helpers.assert_eq(Fixture.line(world, "error", "disk full") ~= nil, label == "raised")
			end)
		end
	end)
end)
