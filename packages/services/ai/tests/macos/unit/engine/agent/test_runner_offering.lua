--- tests/unit/ai/engine/agent/test_runner_offering.lua

--- ==============================================================================
--- MODULE: AI Agent Offers and Outcomes
--- DESCRIPTION:
--- What becomes of a System 2 answer (refused actions, no action, no block,
--- the candidates offered and their learning) and of an accepted action (what
--- the connector receives, the notice and the log of its outcome).
--- ==============================================================================

local helpers = require("tests.helpers")
local World = require("tests.support.ai.agent_world")
local Fixture = require("tests.support.ai.agent_runner_fixture")

local record = Fixture.recorder
local CONFIG = World.CONFIG

local REMINDER = 'ACTIONS: [{"type":"reminder","title":"Appeler Paul"}]'
local ALL_TYPES = 'ACTIONS: [{"type":"calendar","title":"Devis","start":"2026-10-01T14:00"},'
	.. '{"type":"reminder","title":"Rappeler"},{"type":"shortcut","name":"Mode focus"}]'
local MAIL = 'ACTIONS: [{"type":"mail","subject":"Devis","body":"Bonjour"}]'
local TAG = "ACTIONS:"

--- Watches the calls reaching the tooltip surface, still performing them.
local function watch_engine(engine)
	local calls = { open = {}, close = {}, show = {}, sessions = {} }
	for field, name in pairs({ open = "open_answer_surface", close = "close_answer_surface",
		show = "show_answers" }) do
		local real = engine[name]
		engine[name] = function(...)
			calls[field][#calls[field] + 1] = table.pack(...)
			local result = real(...)
			if field == "open" then calls.sessions[#calls.sessions + 1] = result end
			return result
		end
	end
	return calls
end

--- Replaces the learning store with recorders.
local function watch_learning(threshold)
	local records = {}
	package.loaded["ai.engine.agent.learning"] = {
		record = record(records), threshold = function() return threshold or 0.7 end,
	}
	return records
end

--- Offers the actions of one answer to the selection action, then accepts one.
--- @return table connector The recorded Connectors.run calls.
local function accept_one(world, runner, answer, index)
	local request = Fixture.select(world, runner)
	request.on_raw(answer)
	World.accept(world, index or 1)
	return world.runs
end

helpers.describe("AI agent answer handling", function()
	helpers.it("logs every refused action and offers the valid ones", function()
		Fixture.with_world(nil, function(world, runner)
			local request = Fixture.select(world, runner)
			request.on_raw('ACTIONS: [{"type":"launch"},{"type":"reminder"},{"type":"reminder","title":"Ok"}]')
			helpers.assert_true(Fixture.line(world, "warn", "Agent action refused: unknown type") ~= nil)
			helpers.assert_true(Fixture.line(world, "warn", "Agent action refused: title is missing") ~= nil)
			helpers.assert_true(Fixture.line(world, "info", "offers 1 action(s) (2 refused)") ~= nil)
			helpers.assert_eq(#world.renders[#world.renders].texts, 1)
		end)
	end)

	helpers.it("closes the surface and reports an answer without an actions block", function()
		Fixture.with_world(nil, function(world, runner)
			local calls = watch_engine(world.engine)
			local request = Fixture.select(world, runner)
			request.on_raw("No idea.")
			helpers.assert_eq(#calls.close, 1)
			helpers.assert_eq(calls.close[1][1], calls.sessions[1], "the run's own surface")
			helpers.assert_eq(world.notices[1], world.i18n.get("llm.agent.failed"))
			helpers.assert_eq(#world.notices, 1)
			helpers.assert_true(Fixture.line(world, "warn", "holds no " .. TAG .. " block (8 char(s))") ~= nil)
			helpers.assert_eq(#calls.show, 0)
		end)
	end)

	helpers.it("closes the surface and reports a block with no usable action", function()
		Fixture.with_world(nil, function(world, runner)
			local calls = watch_engine(world.engine)
			local request = Fixture.select(world, runner)
			request.on_raw('ACTIONS: [{"type":"launch"}]')
			helpers.assert_eq(#calls.close, 1)
			helpers.assert_eq(#calls.show, 0)
			helpers.assert_eq(#world.notices, 1)
			helpers.assert_eq(world.notices[1], world.i18n.get("llm.agent.no_action"))
			helpers.assert_true(Fixture.line(world, "info", "found no action (1 refused)") ~= nil)
		end)
	end)

	helpers.it("stays silent about an automatic answer with nothing to offer", function()
		for _, answer in ipairs({ "No idea.", "ACTIONS: []" }) do
			Fixture.with_world(nil, function(world, runner)
				local calls = watch_engine(world.engine)
				watch_learning()
				local triage, system2 = Fixture.type_and_pause(world, runner)
				triage[1][4]({ intent = "reminder", probability = 0.9 })
				system2[1][3](answer)
				helpers.assert_eq(#calls.open, 0, "no surface for nothing")
				helpers.assert_eq(#calls.close, 0)
				helpers.assert_eq(#world.notices, 0)
			end)
		end
	end)

	helpers.it("drops automatic suggestions when the tooltip cannot open", function()
		Fixture.with_world(nil, function(world, runner)
			watch_learning()
			local shown = {}
			world.engine.show_answers = record(shown, true)
			world.engine.open_answer_surface = function() return nil end
			local triage, system2 = Fixture.type_and_pause(world, runner)
			triage[1][4]({ intent = "reminder", probability = 0.9 })
			system2[1][3](REMINDER)
			helpers.assert_eq(#shown, 0)
			helpers.assert_true(Fixture.line(world, "warn", "tooltip could not be opened") ~= nil)
		end)
	end)
end)

helpers.describe("AI agent candidates and learning", function()
	helpers.it("shows the labels with one handler each on the run's surface", function()
		Fixture.with_world(nil, function(world, runner)
			local calls = watch_engine(world.engine)
			local request = Fixture.select(world, runner)
			request.on_raw(ALL_TYPES)
			local session, labels, expected, handlers, on_dismiss = table.unpack(calls.show[1], 1, 5)
			helpers.assert_eq(session, calls.sessions[1])
			helpers.assert_eq(#labels, 3)
			helpers.assert_eq(expected, 3, "no answer is still to come")
			helpers.assert_eq(#handlers, 3)
			helpers.assert_nil(on_dismiss, "a manual dismissal teaches nothing")
			helpers.assert_eq(#calls.open, 1, "the surface opened before the request")
		end)
	end)

	helpers.it("reports suggestions whose tooltip was replaced meanwhile", function()
		Fixture.with_world(nil, function(world, runner)
			world.engine.show_answers = function() return false end
			local request = Fixture.select(world, runner)
			request.on_raw(REMINDER)
			helpers.assert_true(Fixture.line(world, "info", "suggestions dropped: their tooltip was dismissed") ~= nil)
			helpers.assert_nil(Fixture.line(world, "info", "offers 1 action(s)"))
		end)
	end)

	helpers.it("records a dismissal and an acceptance of an automatic suggestion only", function()
		Fixture.with_world(nil, function(world, runner)
			local records = watch_learning()
			local triage, system2 = Fixture.type_and_pause(world, runner)
			triage[1][4]({ intent = "reminder", probability = 0.9 })
			system2[1][3](REMINDER)
			world.engine.reset()
			helpers.assert_eq(#records, 1)
			helpers.assert_eq(records[1][1], runner.config())
			helpers.assert_eq(records[1][2], "Notes")
			helpers.assert_eq(records[1][3], "reminder")
			helpers.assert_eq(records[1][4], false)

			runner.observe_typing(Fixture.SENTENCE .. " Puis envoie le devis à Paul")
			World.settle(world)
			triage[2][4]({ intent = "mail", probability = 0.9 })
			system2[2][3](MAIL)
			World.accept(world, 1)
			helpers.assert_eq(#records, 2, "an acceptance is not also a dismissal")
			helpers.assert_eq(records[2][3], "mail")
			helpers.assert_eq(records[2][4], true)
		end)
		Fixture.with_world(nil, function(world, runner)
			local records = watch_learning()
			accept_one(world, runner, REMINDER)
			helpers.assert_eq(#records, 0, "a manual run teaches nothing")
		end)
	end)
end)

helpers.describe("AI agent accepted actions", function()
	helpers.it("applies the candidate only when the connector started", function()
		for _, case in ipairs({ { true, true }, { false, false }, { "queued", false } }) do
			Fixture.with_world(nil, function(world, runner)
				local runs = {}
				package.loaded["ai.engine.agent.connectors"].run = record(runs, case[1])
				local request = Fixture.select(world, runner)
				request.on_raw(REMINDER)
				helpers.assert_eq(World.accept(world, 1), case[2])
				helpers.assert_eq(runs[1][1].title, "Appeler Paul")
				helpers.assert_eq(type(runs[1][2]), "function")
				helpers.assert_true(Fixture.line(world, "info", "Agent action 'reminder' accepted") ~= nil)
			end)
		end
	end)

	helpers.it("names what each kind of action carried out", function()
		local cases = {
			{ ALL_TYPES, 1, "llm.agent.done_calendar", "Devis" },
			{ ALL_TYPES, 2, "llm.agent.done_reminder", "Rappeler" },
			{ ALL_TYPES, 3, "llm.agent.done_shortcut", "Mode focus" },
			{ MAIL, 1, "llm.agent.done_mail" },
		}
		for _, case in ipairs(cases) do
			Fixture.with_world(nil, function(world, runner)
				local runs = accept_one(world, runner, case[1], case[2])
				runs[1].on_done(true)
				helpers.assert_eq(#world.notices, 1)
				helpers.assert_eq(world.notices[1], world.i18n.format(case[3], case[4]))
				helpers.assert_true(Fixture.line(world, "info", "carried out") ~= nil)
			end)
		end
	end)

	helpers.it("logs why a connector failed and shows the failure notice", function()
		local cases = {
			{ { reason = "exit 1" }, "Agent action 'reminder' failed: exit 1." },
			{ { reason = "exit 1", detail = 7 }, "Agent action 'reminder' failed: exit 1 (7)." },
			{ "no connector", "Agent action 'reminder' failed: no connector." },
		}
		for _, case in ipairs(cases) do
			Fixture.with_world(nil, function(world, runner)
				local runs = accept_one(world, runner, REMINDER)
				runs[1].on_done(false, case[1])
				helpers.assert_eq(Fixture.line(world, "error", "failed:"), case[2])
				helpers.assert_eq(#world.notices, 1)
				helpers.assert_eq(world.notices[1], world.i18n.get("llm.agent.connector_failed"))
				helpers.assert_nil(world.settings_opened)
			end)
		end
	end)

	helpers.it("asks for the refused permission and reports settings that cannot open", function()
		for _, opens in ipairs({ true, false }) do
			Fixture.with_world(nil, function(world, runner)
				local opened = {}
				package.loaded["ai.engine.agent.connectors"].open_automation_settings = record(opened, opens)
				local runs = accept_one(world, runner, REMINDER)
				runs[1].on_done(false, { reason = "refused", permission = "Reminders" })
				helpers.assert_eq(#opened, 1)
				helpers.assert_eq(#world.notices, 1, "the permission notice replaces the failure one")
				helpers.assert_eq(world.notices[1], world.i18n.format("llm.agent.permission_needed", "Reminders"))
				helpers.assert_eq(Fixture.line(world, "error", "Automation settings could not be opened") == nil, opens)
			end)
		end
	end)
end)
