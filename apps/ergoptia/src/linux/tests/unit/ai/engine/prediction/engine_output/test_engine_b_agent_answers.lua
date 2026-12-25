--- tests/unit/ai/engine/prediction/engine_output/test_engine_b_agent_answers.lua

--- ==============================================================================
--- MODULE: Engine Agent, Answers And Mode
--- DESCRIPTION:
--- What the answer of a manual agent request offers or tells, what an accepted
--- action runs, and who may change the agent's mode.
--- ==============================================================================

local helpers = require("tests.helpers")
local World = require("tests.support.ai.engine.output.agent_world")
local Agent = require("ai.engine.agent.agent")
local with_engine, MAIL, SENTENCE = World.with_engine, World.MAIL, World.SENTENCE

helpers.describe("engine agent: the answer of a manual request", function()
	helpers.it("a failure, an unreadable answer and an empty one are each told", function()
		local cases = {
			{ err = "HTTP 500: secret", notice = "<llm.agent.failed>", reason = "failed", log = "HTTP 500" },
			{ text = "nothing readable", notice = "<llm.agent.failed>", reason = "failed", log = "no readable ACTIONS: block (16 chars)" },
			{ notice = "<llm.agent.failed>", reason = "failed", log = "no readable ACTIONS: block (0 chars)" },
			{ text = "ACTIONS: []", notice = "<llm.agent.no_action>", reason = "no_action", log = "holds no action" },
		}
		for index, case in ipairs(cases) do
			with_engine(nil, function(world)
				world.notify_result = false
				world.engine.agent_selection()
				world.system2.chats[1].on_done(case.text, case.err)
				helpers.assert_eq(#world.notices, 1, "case " .. index)
				helpers.assert_eq(world.notices[1], case.notice, "case " .. index)
				helpers.assert_true(world.logged("The '" .. case.reason .. "' refusal notice"))
				helpers.assert_true(world.logged(case.log), "case " .. index)
				helpers.assert_eq(world.logged("secret"), false)
				helpers.assert_nil(world.shown, "the loading tooltip goes")
				helpers.assert_eq(world.engine.is_predicting(), false)
				helpers.assert_eq(#world.engine.get_suggestions(), 0)
			end)
		end
	end)

	helpers.it("a missing local model is offered instead of a failure", function()
		with_engine(nil, function(world)
			local failure = { reason = "model_missing", model = "smart", base_url = "http://ollama" }
			world.offer_handled = true
			world.engine.agent_selection()
			world.system2.chats[1].on_done(nil, failure)
			helpers.assert_eq(world.offers[1].failure, failure)
			helpers.assert_eq(#world.notices, 0)
			helpers.assert_nil(world.shown)
			world.offer_handled = false
			world.engine.agent_selection()
			world.system2.chats[2].on_done(nil, failure)
			helpers.assert_eq(world.notices[1], "<llm.agent.failed>")
		end)
	end)

	helpers.it("an answered request leaves nothing for a configuration change to wait for", function()
		with_engine(nil, function(world)
			world.engine.agent_selection()
			world.system2.chats[1].on_done("ACTIONS: []")
			local owner = { pending = function() return false end }
			helpers.assert_true(world.engine.acquire_configuration(owner))
			helpers.assert_eq(world.engine.configuration_snapshot(owner).enabled, true)
		end)
	end)

	helpers.it("refused actions are counted and logged, the valid ones offered in order", function()
		with_engine(nil, function(world)
			world.engine.agent_selection()
			world.system2.chats[1].on_done('ACTIONS: [{"type":"reminder","title":"Un"},{"type":"boat"},'
				.. '{"type":"shortcut","name":"Facture"},{"type":"shortcut","name":"Autre"}]')
			helpers.assert_eq(world.offered(), "llm.agent.label.reminder=Un|llm.agent.label.shortcut=Facture")
			helpers.assert_true(world.logged("Agent action refused: unknown type."))
			helpers.assert_true(world.logged("Agent action refused: name is not one of the user's tools."))
			helpers.assert_true(world.logged("Agent actions on offer: 2 (2 refused)."))
		end)
	end)

	helpers.it("a JSON null counts as an absent field", function()
		with_engine(nil, function(world)
			world.engine.agent_selection()
			world.system2.chats[1].on_done('ACTIONS: [{"type":"reminder","title":"Un","due":null}]')
			helpers.assert_eq(world.offered(), "llm.agent.label.reminder=Un")
		end)
	end)
end)

helpers.describe("engine agent: the answer of a manual request, part 2", function()
	helpers.it("a pause while the request ran drops its answer silently", function()
		with_engine(nil, function(world)
			world.engine.agent_selection()
			world.paused = true
			world.system2.chats[1].on_done(MAIL)
			helpers.assert_eq(#world.engine.get_suggestions(), 0)
			helpers.assert_nil(world.shown)
			helpers.assert_eq(#world.notices, 0)
			helpers.assert_eq(world.engine.is_predicting(), false)
			world.paused = false
			helpers.assert_eq(world.engine.has_suggestions(), false)
		end)
	end)

	helpers.it("an answer superseded by a dismissal, a configuration change or a shutdown is ignored", function()
		local cases = {
			function(world) world.engine.dismiss() end,
			function(world) world.engine.acquire_configuration({ pending = function() return false end }) end,
			function(world) world.engine.shutdown_runtime() end,
		}
		for index, supersede in ipairs(cases) do
			with_engine(nil, function(world)
				world.engine.agent_selection()
				supersede(world)
				local shown = world.shown
				world.system2.chats[1].on_done(MAIL)
				world.system2.chats[1].on_done(nil, "late failure")
				helpers.assert_eq(#world.engine.get_suggestions(), 0, "case " .. index)
				helpers.assert_eq(#world.notices, 0, "case " .. index)
				helpers.assert_eq(world.shown, shown, "the tooltip is left as it was")
			end)
		end
	end)

	helpers.it("dismissing the offer cancels the request of its own backend", function()
		with_engine(nil, function(world)
			world.engine.agent_selection()
			world.engine.dismiss()
			helpers.assert_eq(world.system2.cancels, 1)
			helpers.assert_eq(world.text.cancels, 0)
			world.engine.agent_selection()
			world.system2.chats[2].on_done(MAIL)
			world.engine.dismiss()
			helpers.assert_eq(world.system2.cancels, 1, "a finished request is not cancelled")
		end)
	end)
end)

helpers.describe("engine agent: an accepted action", function()
	helpers.it("a bare Tab runs the action the tooltip has selected, the first by default", function()
		for _, case in ipairs({ { active = 2, title = "Deux" }, { title = "Un" }, { active = "2", title = "Deux" } }) do
			with_engine(nil, function(world)
				world.engine.agent_selection()
				world.system2.chats[1].on_done('ACTIONS: [{"type":"reminder","title":"Un"},{"type":"reminder","title":"Deux"}]')
				helpers.assert_eq(world.offer_context.agent.source, "selection")
				world.active = case.active
				helpers.assert_eq(world.engine.handle_shortcut({ code = 15, mods = {} }), true)
				helpers.assert_eq(world.runs[1].action.title, case.title)
			end)
		end
		with_engine({ init = { overlay = { show = function() return true end, hide = function() return true end } } },
			function(world)
				world.engine.agent_selection()
				world.system2.chats[1].on_done(MAIL)
				helpers.assert_eq(world.engine.handle_shortcut({ code = 15, mods = {} }), true)
				helpers.assert_eq(#world.runs, 1, "a tooltip that cannot tell selects the first")
			end)
	end)

	helpers.it("runs its connector and announces its own success", function()
		local cases = {
			{ '{"type":"calendar","title":"Paul","start":"2026-10-01T14:00"}', "llm.agent.done_calendar=Paul{9}", "calendar" },
			{ '{"type":"reminder","title":"Pain"}', "llm.agent.done_reminder=Pain{9}", "reminder" },
			{ '{"type":"shortcut","name":"Devis"}', "llm.agent.done_shortcut=Devis{9}", "shortcut" },
			{ '{"type":"mail","body":"Bonjour"}', "llm.agent.done_mail={1}{9}", "mail" },
		}
		for _, case in ipairs(cases) do
			with_engine(nil, function(world)
				world.notify_result = false
				world.engine.agent_selection()
				world.system2.chats[1].on_done("ACTIONS: [" .. case[1] .. "]")
				local committed
				helpers.assert_eq(world.engine.accept(1, function(ack) committed = ack end), true)
				helpers.assert_eq(committed, true)
				helpers.assert_eq(#world.runs, 1)
				helpers.assert_eq(world.runs[1].config, world.config)
				helpers.assert_eq(world.runs[1].action.type, case[3])
				helpers.assert_eq(#world.notices, 0, "nothing before the connector's outcome")
				helpers.assert_eq(#world.engine.get_suggestions(), 0, "the offer is taken")
				world.runs[1].on_done(true)
				helpers.assert_eq(#world.notices, 1)
				helpers.assert_eq(world.notices[1], case[2])
				helpers.assert_true(world.logged("The 'agent " .. case[3] .. " done' notice was not shown."))
				helpers.assert_eq(#world.recorded, 0, "a manual action teaches nothing")
			end)
		end
	end)

	helpers.it("an offer that ends while privacy is checked runs nothing", function()
		for index, lose in ipairs({ function(world) world.engine.dismiss() end,
			function(world) world.engine.acquire_configuration({ pending = function() return false end }) end,
			function(world) world.engine.shutdown_runtime() end }) do
			with_engine(nil, function(world)
				world.engine.agent_selection()
				world.system2.chats[1].on_done(MAIL)
				world.on_guard = function() world.on_guard = nil; lose(world) end
				helpers.assert_eq(world.engine.accept(1), false, "case " .. index)
				helpers.assert_eq(#world.runs, 0)
			end)
		end
	end)

	helpers.it("a connector that raises leaves the action on offer", function()
		with_engine(nil, function(world)
			world.connector_raises = true
			world.engine.agent_selection()
			world.system2.chats[1].on_done(MAIL)
			local committed
			helpers.assert_eq(world.engine.accept(1, function(ack) committed = ack end), false)
			helpers.assert_eq(committed, false)
			helpers.assert_eq(world.offered(), "llm.agent.label.mail=Devis")
			helpers.assert_true(world.logged("error: Prediction acceptance failed", "no launcher"))
		end)
	end)
end)

helpers.describe("engine agent: an accepted action, part 2", function()
	helpers.it("a connector that fails is told as such", function()
		with_engine(nil, function(world)
			world.notify_result = false
			world.engine.agent_selection()
			world.system2.chats[1].on_done(MAIL)
			world.engine.accept(1)
			world.runs[1].on_done(false, "spawn failed")
			helpers.assert_eq(#world.notices, 1)
			helpers.assert_eq(world.notices[1], "<llm.agent.connector_failed>")
			helpers.assert_true(world.logged("The 'connector_failed' refusal notice"))
			helpers.assert_true(world.logged("error: Agent mail action failed: spawn failed"))
		end)
	end)
end)

helpers.describe("engine agent: changing the mode", function()
	helpers.it("the automatic mode needs both systems, each named by its own notice", function()
		for system, notice in pairs({ system1 = "no_system1", system2 = "no_system2" }) do
			with_engine(nil, function(world)
				world.notify_result = false
				world.targets[system], world.reasons[system] = nil, "no key"
				helpers.assert_eq(world.engine.set_agent_mode("auto"), false)
				helpers.assert_eq(world.mode, "action")
				helpers.assert_eq(#world.modes_set, 0)
				helpers.assert_eq(#world.notices, 1)
				helpers.assert_eq(world.notices[1], "<llm.agent." .. notice .. ">")
				helpers.assert_true(world.logged("The '" .. notice .. "' refusal notice"))
				helpers.assert_true(world.logged("Automatic agent refused", "(no key)"))
				helpers.assert_eq(world.engine.set_agent_mode("off"), true, "another mode needs no system")
			end)
		end
	end)

	helpers.it("announces the automatic mode's start and end only", function()
		with_engine(nil, function(world)
			world.notify_result = false
			helpers.assert_eq(world.engine.set_agent_mode("auto"), true)
			helpers.assert_eq(world.notices[1], "<llm.agent.auto_on>")
			helpers.assert_true(world.logged("The 'agent auto on' notice"))
			helpers.assert_eq(world.engine.set_agent_mode("auto"), true, "already on")
			helpers.assert_eq(#world.modes_set, 1, "and stored once")
			helpers.assert_eq(#world.notices, 1)
			helpers.assert_eq(world.engine.set_agent_mode("action"), true)
			helpers.assert_eq(world.notices[2], "<llm.agent.auto_off>")
			helpers.assert_true(world.logged("The 'agent auto off' notice"))
			helpers.assert_eq(world.engine.set_agent_mode("off"), true)
			helpers.assert_eq(#world.notices, 2, "off from action says nothing")
			helpers.assert_eq(world.mode, "off")
			world.refuse_mode = true
			helpers.assert_eq(world.engine.set_agent_mode("action"), false)
			helpers.assert_eq(world.engine.set_agent_mode("auto"), false)
			helpers.assert_eq(#world.notices, 2, "a refused write announces nothing")
		end)
	end)

	helpers.it("leaving the automatic mode withdraws the pause it armed", function()
		with_engine({ mode = "auto" }, function(world)
			world.type(SENTENCE)
			helpers.assert_eq(world.scheduler.activeCount(), 1)
			world.refuse_mode = true
			world.engine.set_agent_mode("action")
			helpers.assert_eq(world.scheduler.activeCount(), 1, "a refused change keeps it")
			world.refuse_mode = false
			world.engine.set_agent_mode("auto")
			helpers.assert_eq(world.scheduler.activeCount(), 1)
			world.engine.set_agent_mode("action")
			helpers.assert_eq(world.scheduler.activeCount(), 0)
		end)
		with_engine({ mode = "action" }, function(world)
			local reasons = {}
			world.engine.drop_agent_triage = function(reason) reasons[#reasons + 1] = reason end
			world.engine.set_agent_mode("auto")
			helpers.assert_eq(#reasons, 0, "turning it on withdraws nothing")
			world.engine.set_agent_mode("action")
			helpers.assert_eq(table.concat(reasons, "|"), "automatic mode off")
		end)
	end)
end)

helpers.describe("engine agent: changing the mode, part 2", function()
	helpers.it("the toggle switches between automatic and on request, and tells the tray", function()
		with_engine({ mode = "off" }, function(world)
			helpers.assert_eq(world.engine.toggle_agent_auto(), true)
			helpers.assert_eq(world.mode, "auto")
			helpers.assert_eq(world.engine.toggle_agent_auto(), true)
			helpers.assert_eq(world.mode, "action")
			helpers.assert_eq(table.concat(world.modes, "|"), "auto|action")
			helpers.assert_eq(world.logged("Agent mode observer failed"), false)
			world.observer_fails = true
			helpers.assert_eq(world.engine.toggle_agent_auto(), true, "a failing tray does not undo the change")
			helpers.assert_true(world.logged("warn: Agent mode observer failed"))
			helpers.assert_eq(#world.modes, 3)
			world.refuse_mode = true
			helpers.assert_eq(world.engine.toggle_agent_auto(), false)
			helpers.assert_eq(#world.modes, 3, "a refused change redraws nothing")
		end)
		with_engine({ mode = "off", init = { on_agent_mode_change = false } }, function(world)
			helpers.assert_eq(world.engine.toggle_agent_auto(), true)
			helpers.assert_eq(world.logged("observer failed"), false)
		end)
	end)
end)
