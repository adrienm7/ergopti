--- tests/unit/ai/engine/agent/test_flow.lua

--- ==============================================================================
--- MODULE: AI Agent On Action (Linux)
--- DESCRIPTION:
--- llm_agent_selection and llm_agent_command send one request to the System 2
--- backend (llm.agent_system2, not the AI menu's) with the shared System 2
--- prompt and the local context, validate the actions the model proposes and
--- offer them as tooltip candidates. Accepting one runs its connector; nothing
--- is typed.
---
--- The real engine, agent settings, connectors and remote client run; only the
--- boundaries are scripted (tests/support/ai/agent_scenario.lua).
---
--- ROOT CAUSE ENCODED:
--- The agent's shared core existed with no Linux caller: the three catalogue
--- actions were listed and ran nothing.
--- ==============================================================================

local helpers = require("tests.helpers")
local Scenario = require("tests.support.ai.agent_scenario")
local Agent = require("ai.engine.agent.agent")

local SELECTION = "On se voit jeudi 14h avec Paul pour le devis"
local ANSWER = 'ACTIONS: [{"type":"calendar","title":"Devis avec Paul","start":"2026-10-01T14:00"},'
	.. '{"type":"mail","to":["paul@example.com"],"subject":"Devis","body":"Bonjour Paul,\\nÀ jeudi."}]'
local CEREBRAS_URL = "https://api.cerebras.ai/v1/chat/completions"

helpers.describe("AI agent: missing local model admission", function()
	helpers.it("accepts optional JSON null fields without accepting invalid null actions", function()
		Scenario.run({ selection = SELECTION }, function(world)
			helpers.assert_true(world.handlers.llm_agent_selection("tap_3"))
			world.wait_for(1)
			world.respond(1, 'ACTIONS: [{"type":"calendar","title":"Meeting","start":"2026-10-01T14:00","location":null,"attendees":null},'
				.. '{"type":"reminder","title":null},{"type":"calendar","title":"Invalid","start":"2026-10-01T14:00","attendees":[null]}]')
			helpers.assert_eq(world.offered(), { Scenario.text("llm.agent.label.calendar", { "Meeting", "2026-10-01 14:00" }) })
		end)
	end)
	helpers.it("asks tags before local System 2 and offers the exact model without sending selection text", function()
		Scenario.run({ local_backend = true, selection = SELECTION,
			stored = { ["llm.agent_system2"] = "local" }, download_choice = true }, function(world)
			helpers.assert_true(world.handlers.llm_agent_selection("tap_3"))
			world.scheduler.test.advance(1)
			helpers.assert_eq(#world.probes, 1)
			helpers.assert_eq(#world.posts, 0)
			world.probes[1].callback({ ok = true, status = 200, body = '{"models":[]}' })
			helpers.assert_eq(#world.posts, 0)
			helpers.assert_eq(#world.model_offers, 1)
			helpers.assert_true(world.model_offers[1].text:find("qwen2.5:7b", 1, true) ~= nil)
			helpers.assert_eq(#world.model_installs, 1)
			helpers.assert_eq(world.model_installs[1].model, "qwen2.5:7b")
			helpers.assert_eq(world.model_installs[1].base_url, "http://127.0.0.1:11434")
			helpers.assert_eq(#world.typed, 0)
		end)
	end)

	helpers.it("runs the actual local agent after the listing acknowledges its model", function()
		Scenario.run({ local_backend = true, selection = SELECTION,
			stored = { ["llm.agent_system2"] = "local" } }, function(world)
			helpers.assert_true(world.handlers.llm_agent_selection("tap_3"))
			world.scheduler.test.advance(1)
			world.probes[1].callback({ ok = true, status = 200,
				body = '{"models":[{"name":"qwen2.5:7b"}]}' })
			helpers.assert_eq(#world.posts, 1)
			helpers.assert_eq(world.posts[1].body.model, "qwen2.5:7b")
			world.respond(1, ANSWER)
			helpers.assert_eq(#world.offered(), 2)
			helpers.assert_eq(#world.model_offers, 0)
			helpers.assert_eq(#world.model_installs, 0)
		end)
	end)

	helpers.it("a withdrawn local agent preflight cannot offer or start a download", function()
		Scenario.run({ local_backend = true, selection = SELECTION,
			stored = { ["llm.agent_system2"] = "local" }, download_choice = true }, function(world)
			helpers.assert_true(world.handlers.llm_agent_selection("tap_3"))
			world.scheduler.test.advance(1)
			local probe = world.probes[1]
			world.engine.dismiss()
			probe.callback({ ok = true, status = 200, body = '{"models":[]}' })
			helpers.assert_eq(#world.posts, 0)
			helpers.assert_eq(#world.model_offers, 0)
			helpers.assert_eq(#world.model_installs, 0)
		end)
	end)
end)

--- The System 2 prompt the scenario's context must produce.
--- @param world table
--- @param source string
--- @return string
local function expected_prompt(world, source)
	return Agent.system2_prompt(world.config, {
		source = source, app = world.window.app, window = world.window.title, now = "2026-09-29T14:05",
		weekday = "Tuesday", timezone = "Europe/Paris", language = require("core.i18n.engine.i18n").get_locale(),
		tools = world.tools,
	})
end





-- ==============================================
-- ==============================================
-- ======= 1/ The selection, end to end =========
-- ==============================================
-- ==============================================

helpers.describe("AI agent: the selection's actions offered and run", function()

	helpers.it("registers the three actions", function()
		Scenario.run({}, function(world)
			for _, id in ipairs({ "llm_agent_selection", "llm_agent_command", "llm_agent_auto_toggle" }) do
				helpers.assert_eq(type(world.handlers[id]), "function", id)
			end
		end)
	end)

	helpers.it("asks System 2, offers the valid actions and runs the accepted one's connector", function()
		Scenario.run({ selection = SELECTION }, function(world)
			helpers.assert_eq(world.handlers.llm_agent_selection("tap_3"), true)
			helpers.assert_eq(world.reads, 1, "the selection is read once")
			world.wait_for(1)
			helpers.assert_eq(#world.posts, 1, "one request")
			local post = world.posts[1]
			helpers.assert_eq(post.url, CEREBRAS_URL, "System 2's backend")
			helpers.assert_eq(post.body.model, "qwen-3.8-27b", "the provider's default model")
			helpers.assert_eq(post.body.messages[1].role, "system")
			helpers.assert_eq(post.body.messages[1].content, expected_prompt(world, "selection"),
				"now, weekday, time zone, application, window and tools filled")
			helpers.assert_eq(post.body.messages[2].content, Agent.system2_user_text(world.config, SELECTION))
			helpers.assert_eq(post.body.max_tokens, world.config.system2.max_tokens)
			helpers.assert_eq(post.body.stream, false)
			helpers.assert_eq(world.shown and world.shown.meta.loading, true, "the tooltip says it is working")

			world.respond(1, ANSWER)
			helpers.assert_eq(table.concat(world.offered(), "|"), table.concat({
				Scenario.text("llm.agent.label.calendar", { "Devis avec Paul", "2026-10-01 14:00" }),
				Scenario.text("llm.agent.label.mail_to", { "Devis", "paul@example.com" }),
			}, "|"), "two candidates, labelled")
			helpers.assert_eq(#world.runs, 0, "nothing runs before acceptance")

			helpers.assert_eq(world.engine.handle_shortcut({ key = "1", mods = {} }), true, "1 accepts")
			helpers.assert_eq(#world.typed, 0, "nothing is typed")
			helpers.assert_eq(#world.runs, 1, "the calendar connector runs")
			helpers.assert_eq(world.runs[1].executable, "xdg-open")
			helpers.assert_eq(world.runs[1].args[1], "/run/user/1000/ergopti-agent.TEST/event.ics")
			local action = { type = "calendar", title = "Devis avec Paul", start = "2026-10-01T14:00",
				["end"] = "2026-10-01T15:00" }
			helpers.assert_eq(world.written[1].content,
				Agent.ics(world.config, action, "0123456789abcdef@ergopti", "20260929T120500Z"),
				"the validated action, its end defaulted")
			helpers.assert_eq(#world.engine.get_suggestions(), 0, "the offer is gone")
			helpers.assert_eq(#world.notices, 0, "no notice before the connector answers")
			world.runs[1].callback({ ok = true, code = 0 })
			helpers.assert_eq(world.notices[1], Scenario.text("llm.agent.done_calendar", { "Devis avec Paul" }))
		end)
	end)

	helpers.it("Tab runs the selected action, Down moves the selection", function()
		Scenario.run({ selection = SELECTION }, function(world)
			world.handlers.llm_agent_selection("tap_3")
			world.wait_for(1)
			world.respond(1, ANSWER)
			local EvdevCodes = require("platform.input.evdev_codes")
			helpers.assert_eq(world.engine.handle_shortcut({ code = EvdevCodes.KEY_DOWN, mods = {} }), true)
			helpers.assert_eq(world.engine.handle_shortcut({ code = EvdevCodes.KEY_TAB, mods = {} }), true)
			helpers.assert_eq(#world.runs, 1)
			helpers.assert_eq(world.runs[1].executable, "xdg-open", "the mail draft, without xdg-email")
			helpers.assert_contains(world.runs[1].args[1], "mailto:paul@example.com?subject=Devis&body=")
			world.runs[1].callback({ ok = true, code = 0 })
			helpers.assert_eq(world.notices[1], Scenario.text("llm.agent.done_mail"))
		end)
	end)

	helpers.it("does not log private text echoed by a failing provider", function()
		local previous = package.loaded["core.logger.engine.shim"]
		local logger = assert(dofile(require("core.fs.engine.paths").shared("core/logger/engine/init.lua")))
		local lines = {}
		logger.set_level("trace")
		logger.set_sink(function(line) lines[#lines + 1] = line end)
		package.loaded["core.logger.engine.shim"] = logger
		local ok, err = pcall(function()
			Scenario.run({ selection = SELECTION }, function(world)
				world.handlers.llm_agent_selection("tap_3")
				world.wait_for(1)
				world.refuse(1, 400, "private_server_echo_628")
			end)
			local log = table.concat(lines, "\n")
			helpers.assert_nil(log:find("private_server_echo_628", 1, true))
			helpers.assert_true(log:find("HTTP 400", 1, true) ~= nil, "the status remains diagnosable")
		end)
		package.loaded["core.logger.engine.shim"] = previous
		if not ok then error(err, 0) end
	end)

	helpers.it("does not log arbitrary model-provided action type or field text", function()
		local previous = package.loaded["core.logger.engine.shim"]
		local logger = assert(dofile(require("core.fs.engine.paths").shared("core/logger/engine/init.lua")))
		local lines = {}
		logger.set_level("trace")
		logger.set_sink(function(line) lines[#lines + 1] = line end)
		package.loaded["core.logger.engine.shim"] = logger
		local ok, err = pcall(function()
			Scenario.run({ selection = SELECTION }, function(world)
				world.handlers.llm_agent_selection("tap_3")
				world.wait_for(1)
				world.respond(1, 'ACTIONS: [{"type":"private_type_829"},{"type":"reminder","private_field_493":"x","title":"OK"}]')
			end)
			local log = table.concat(lines, "\n")
			helpers.assert_nil(log:find("private_type_829", 1, true))
			helpers.assert_nil(log:find("private_field_493", 1, true))
			helpers.assert_true(log:find("Agent action refused", 1, true) ~= nil, "a generic refusal is still reported")
		end)
		package.loaded["core.logger.engine.shim"] = previous
		if not ok then error(err, 0) end
	end)

	helpers.it("drops the invalid actions and logs why, never offering them", function()
		Scenario.run({ selection = SELECTION }, function(world)
			world.handlers.llm_agent_selection("tap_3")
			world.wait_for(1)
			world.respond(1, 'ACTIONS: [{"type":"calendar","title":"Sans date"},{"type":"shell","cmd":"rm -rf ~"},'
				.. '{"type":"shortcut","name":"Pas un outil"},{"type":"reminder","title":"Appeler Paul"}]')
			helpers.assert_eq(table.concat(world.offered(), "|"), Scenario.text("llm.agent.label.reminder",
				{ "Appeler Paul" }), "only the valid reminder")
		end)
	end)

	helpers.it("tells the user when the model proposes nothing or cannot be read", function()
		Scenario.run({ selection = SELECTION }, function(world)
			world.handlers.llm_agent_selection("tap_3")
			world.wait_for(1)
			world.respond(1, "ACTIONS: []")
			helpers.assert_eq(world.notices[1], Scenario.text("llm.agent.no_action"))
			world.handlers.llm_agent_selection("tap_3")
			world.wait_for(2)
			world.respond(2, "I cannot help with that.")
			helpers.assert_eq(world.notices[2], Scenario.text("llm.agent.failed"))
			helpers.assert_eq(#world.engine.get_suggestions(), 0)
		end)
	end)

	helpers.it("a failing connector is told, and logged with its reason", function()
		Scenario.run({ selection = SELECTION }, function(world)
			world.handlers.llm_agent_selection("tap_3")
			world.wait_for(1)
			world.respond(1, ANSWER)
			world.engine.accept(1)
			world.runs[1].callback({ ok = false, code = 4, error = "exit code 4" })
			helpers.assert_eq(world.notices[1], Scenario.text("llm.agent.connector_failed"))
		end)
		Scenario.run({ selection = SELECTION, run_fails = true }, function(world)
			world.handlers.llm_agent_selection("tap_3")
			world.wait_for(1)
			world.respond(1, ANSWER)
			world.engine.accept(1)
			helpers.assert_eq(world.notices[1], Scenario.text("llm.agent.connector_failed"),
				"a program that cannot start is a failure too")
		end)
	end)

	helpers.it("typing while it runs drops the answer", function()
		Scenario.run({ selection = SELECTION }, function(world)
			world.handlers.llm_agent_selection("tap_3")
			world.wait_for(1)
			world.type("x")
			world.respond(1, ANSWER)
			helpers.assert_eq(#world.engine.get_suggestions(), 0)
		end)
	end)
end)





-- ===================================
-- ===================================
-- ======= 2/ Refusals ===============
-- ===================================
-- ===================================

helpers.describe("AI agent: what it refuses", function()

	helpers.it("without System 2: a notice and no request", function()
		Scenario.run({ selection = SELECTION, stored = { ["llm.agent_system2"] = "" } }, function(world)
			helpers.assert_eq(world.handlers.llm_agent_selection("tap_3"), false)
			world.wait_for(1)
			helpers.assert_eq(#world.posts, 0)
			helpers.assert_eq(world.reads, 0, "the selection is not even read")
			helpers.assert_eq(world.notices[1], Scenario.text("llm.agent.no_system2"))
		end)
	end)

	helpers.it("a provider with no default model and no model named counts as no System 2", function()
		Scenario.run({ selection = SELECTION, stored = { ["llm.agent_system2"] = "openai_compat" } }, function(world)
			helpers.assert_eq(world.handlers.llm_agent_selection("tap_3"), false)
			helpers.assert_eq(world.notices[1], Scenario.text("llm.agent.no_system2"))
		end)
	end)

	helpers.it("the agent off or a pause refuse with their notice", function()
		Scenario.run({ selection = SELECTION, stored = { ["llm.agent_mode"] = "off" } }, function(world)
			helpers.assert_eq(world.handlers.llm_agent_selection("tap_3"), false)
			helpers.assert_eq(world.notices[1], Scenario.text("llm.agent.off_notice"))
		end)
		Scenario.run({ selection = SELECTION, paused = true }, function(world)
			helpers.assert_eq(world.handlers.llm_agent_selection("tap_3"), false)
			helpers.assert_eq(world.notices[1], Scenario.text("llm.manual_prediction.paused"))
		end)
	end)

	-- The agent uses no prediction backend (it was refused whenever the
	-- predictions had none), but with the AI off nothing of it runs: the manual
	-- actions refuse with the AI menu's notice, as the other AI actions do.
	helpers.it("works without a prediction backend when the AI is on", function()
		Scenario.run({ command = "Écris à Paul", active_entry = false }, function(world)
			helpers.assert_eq(world.engine.is_enabled(), true, "the AI menu is on")
			helpers.assert_eq(world.engine.get_prediction_model(), nil, "no prediction backend is ready")
			helpers.assert_eq(world.handlers.llm_agent_command("tap_3"), true)
			world.wait_for(1)
			helpers.assert_eq(#world.posts, 1, "System 2 is asked")
			helpers.assert_eq(world.posts[1].url, CEREBRAS_URL)
			world.respond(1, ANSWER)
			helpers.assert_eq(#world.offered(), 2, "and its actions offered")
			helpers.assert_eq(#world.notices, 0, "no refusal")
		end)
	end)

	helpers.it("refuses both manual actions with the AI notice while the AI is off (ai-off-agent)", function()
		Scenario.run({ selection = SELECTION, command = "Écris à Paul", disabled = true }, function(world)
			helpers.assert_eq(world.engine.is_enabled(), false, "the AI menu is off")
			helpers.assert_eq(world.handlers.llm_agent_selection("tap_3"), false)
			helpers.assert_eq(world.handlers.llm_agent_command("tap_3"), false)
			world.wait_for(1)
			helpers.assert_eq(#world.posts, 0, "System 2 is not asked")
			helpers.assert_eq(world.reads, 0, "the selection is not read")
			helpers.assert_eq(#world.dialogs, 0, "the command dialog is not opened")
			helpers.assert_eq(world.notices[1], Scenario.text("llm.manual_prediction.disabled"))
			helpers.assert_eq(world.notices[2], Scenario.text("llm.manual_prediction.disabled"))
		end)
	end)

	helpers.it("a System 2 provider without a stored key counts as no System 2", function()
		Scenario.run({ selection = SELECTION, stored = { ["llm.agent_system2"] = "groq" } }, function(world)
			helpers.assert_eq(world.handlers.llm_agent_selection("tap_3"), false)
			helpers.assert_eq(world.notices[1], Scenario.text("llm.agent.no_system2"))
			helpers.assert_eq(#world.posts, 0)
		end)
	end)

	helpers.it("nothing selected: a notice and no request", function()
		Scenario.run({}, function(world)
			helpers.assert_eq(world.handlers.llm_agent_selection("tap_3"), false)
			helpers.assert_eq(world.notices[1], Scenario.text("llm.agent.no_selection"))
			helpers.assert_eq(#world.posts, 0)
		end)
	end)

	helpers.it("a secure field refuses silently", function()
		Scenario.run({ selection = SELECTION }, function(world)
			world.secure = true
			helpers.assert_eq(world.handlers.llm_agent_selection("tap_3"), false)
			helpers.assert_eq(world.reads, 0)
			helpers.assert_eq(#world.posts, 0)
		end)
	end)
end)





-- =====================================
-- =====================================
-- ======= 3/ The command dialog =======
-- =====================================
-- =====================================

helpers.describe("AI agent: a typed command", function()

	helpers.it("sends the command with its own source kind", function()
		Scenario.run({ command = "réunion demain 9h avec l'équipe produit" }, function(world)
			helpers.assert_eq(world.handlers.llm_agent_command("tap_3"), true)
			helpers.assert_eq(world.dialogs[1].title, Scenario.text("dialog.agent.command_title"))
			helpers.assert_eq(world.dialogs[1].prompt, Scenario.text("dialog.agent.command_prompt"))
			world.wait_for(1)
			helpers.assert_eq(world.posts[1].body.messages[1].content, expected_prompt(world, "command"))
			helpers.assert_eq(world.posts[1].body.messages[2].content,
				Agent.system2_user_text(world.config, "réunion demain 9h avec l'équipe produit"))
		end)
	end)

	helpers.it("cancelling the dialog, or confirming nothing, does nothing", function()
		Scenario.run({ command = nil }, function(world)
			helpers.assert_eq(world.handlers.llm_agent_command("tap_3"), true, "the dialog opened")
			helpers.assert_eq(#world.dialogs, 1)
			world.wait_for(1)
			helpers.assert_eq(#world.posts, 0)
			helpers.assert_eq(#world.notices, 0)
		end)
		Scenario.run({ command = "  " }, function(world)
			helpers.assert_eq(world.handlers.llm_agent_command("tap_3"), true, "the dialog opened")
			helpers.assert_eq(#world.posts, 0)
			helpers.assert_eq(#world.notices, 0)
		end)
	end)
end)


helpers.describe("AI agent: native missing-model modal ownership", function()
	local function native_case(effect, refuse_regrab)
		local Hook = helpers.load_module("platform.input.keyboard_hook")
		local Reader = require("platform.input.evdev_reader")
		local saved_hook, saved_grab = package.loaded["platform.input.keyboard_hook"], Reader.grab
		package.loaded["platform.input.keyboard_hook"] = Hook
		local observed, caught, world_active, desyncs = nil, nil, nil, 0
		if refuse_regrab then Reader.grab = function() return false end end
		Hook._test_drive({ { type = 1, code = 30, value = 1 } }, {
			onChar = function()
				local ok, err = xpcall(function()
					Scenario.run({ local_backend = true, selection = SELECTION,
						stored = { ["llm.agent_system2"] = "local" }, native_model_dialog = true,
						download_choice = true, on_model_confirm = effect }, function(world)
						world_active = world
						assert(world.handlers.llm_agent_selection("tap_3"))
						world.scheduler.test.advance(1)
						world.probes[1].callback({ ok = true, status = 200, body = '{"models":[]}' })
						observed = { offers = #world.model_offers, installs = #world.model_installs,
							posts = #world.posts, running = Hook.isRunning() }
					end)
				end, debug.traceback)
				if not ok then caught = err end
			end,
			onDesync = function()
				desyncs = desyncs + 1
				if world_active then world_active.engine.cancel() end
			end,
			onEmitRaw = function() return true end,
		}, true)
		Reader.grab, package.loaded["platform.input.keyboard_hook"] = saved_grab, saved_hook
		helpers.assert_eq(caught, nil, "assertions inside the real runtime guard must be collected, never swallowed")
		helpers.assert_true(observed ~= nil, "the actual decoded reader event starts the scenario")
		observed.desyncs = desyncs
		return observed
	end

	helpers.it("real while_released resync cancellation preserves only its acknowledged consent", function()
		local actual = native_case(nil, false)
		helpers.assert_eq(actual.offers, 1, "actual confirm reaches the native shell boundary through core.ui.ui.modal")
		helpers.assert_eq(actual.desyncs, 1, "the actual hook delivers the daemon cancellation after regrab")
		helpers.assert_eq(actual.installs, 1, "that bounded resynchronisation does not invalidate valid manual consent")
		helpers.assert_eq(actual.posts, 0, "missing-model inference still never carries private text")
		helpers.assert_true(actual.running)
	end)

	for _, effect in ipairs({ "new_action", "endpoint", "shutdown", "pause", "reinitialise" }) do
		helpers.it("actual modal affirmative cannot launch after " .. effect, function()
			local actual = native_case(function(world)
				if effect == "new_action" then world.engine.dismiss()
				elseif effect == "endpoint" then world.base_url = "http://127.0.0.1:11435"
				elseif effect == "shutdown" then world.engine.cancel()
				elseif effect == "pause" then world.paused = true
				elseif effect == "reinitialise" then world.engine.init() end
			end, false)
			helpers.assert_eq(actual.offers, 1)
			helpers.assert_eq(actual.installs, 0, "a genuine newer/lifecycle/endpoint state revokes consent before /api/pull")
			helpers.assert_eq(actual.posts, 0)
		end)
	end

	helpers.it("an emergency regrab refusal revokes the affirmative native receipt", function()
		local actual = native_case(nil, true)
		helpers.assert_eq(actual.offers, 1)
		helpers.assert_eq(actual.desyncs, 0, "failed restoration never fabricates acknowledged resync")
		helpers.assert_eq(actual.installs, 0)
		helpers.assert_eq(actual.running, false)
	end)
end)


helpers.describe("AI agent: asynchronous model consent continuation", function()
	helpers.it("linux-model-consent-continuation: accepted pull stays authorized after its modal returns", function()
		Scenario.run({ local_backend = true, selection = SELECTION,
			stored = { ["llm.agent_system2"] = "local" }, download_choice = true }, function(world)
			local admission
			require("ai.engine.ollama.local_model_offer")._reset_for_test({
				confirm = function() return true end,
				install = function(base_url, model, on_done, current) admission = current; return true end,
				notify = function() return true end,
			})
			helpers.assert_true(world.handlers.llm_agent_selection("tap_3"))
			world.scheduler.test.advance(1)
			world.probes[1].callback({ ok = true, status = 200, body = '{"models":[]}' })
			helpers.assert_eq(type(admission), "function")
			helpers.assert_eq(admission(), true, "The asynchronous pull must retain its accepted consent after the dialog returns.")
			world.base_url = "http://127.0.0.1:11435"
			helpers.assert_eq(admission(), false, "An endpoint replacement still revokes the captured consent.")
		end)
	end)
end)


helpers.describe("AI agent: model consent terminal and withdrawal receipts", function()
	for _, boundary in ipairs({ "withdrawal", "success", "retirement" }) do
		helpers.it("linux-model-consent-continuation: exact " .. boundary .. " retires accepted consent", function()
			Scenario.run({ local_backend = true, selection = SELECTION,
				stored = { ["llm.agent_system2"] = "local" }, download_choice = true }, function(world)
				local admission, completed, retired
				require("ai.engine.ollama.local_model_offer")._reset_for_test({
					confirm = function() return true end,
					install = function(base_url, model, on_done, current, on_retired)
						admission, completed, retired = current, on_done, on_retired
						return true
					end,
					notify = function() return true end,
				})
				helpers.assert_true(world.handlers.llm_agent_selection("tap_3"))
				world.scheduler.test.advance(1)
				world.probes[1].callback({ ok = true, status = 200, body = '{"models":[]}' })
				helpers.assert_eq(admission(), true)
				if boundary == "withdrawal" then world.engine.dismiss()
				elseif boundary == "success" then completed(true)
				else retired() end
				helpers.assert_eq(admission(), false)
			end)
		end)
	end

	for _, receipt in ipairs({ "cancel", "refusal", "error", "truthy" }) do
		helpers.it("linux-model-consent-continuation: " .. receipt .. " grants no asynchronous holder", function()
			Scenario.run({ local_backend = true, selection = SELECTION,
				stored = { ["llm.agent_system2"] = "local" } }, function(world)
				local admission, asking, installs = nil, nil, 0
				require("ai.engine.ollama.local_model_offer")._reset_for_test({
					confirm = function(title, text, opts) asking = opts.current; return receipt ~= "cancel" end,
					install = function(base_url, model, on_done, current)
						admission, installs = current, installs + 1
						if receipt == "error" then error("Controlled installer refusal.") end
						return receipt == "truthy" and "accepted" or false
					end,
					notify = function() return true end,
				})
				helpers.assert_true(world.handlers.llm_agent_selection("tap_3"))
				world.scheduler.test.advance(1)
				world.probes[1].callback({ ok = true, status = 200, body = '{"models":[]}' })
				helpers.assert_eq(asking(), false)
				helpers.assert_eq(installs, receipt == "cancel" and 0 or 1)
				if admission then helpers.assert_eq(admission(), false) end
			end)
		end)
	end
end)


helpers.describe("AI agent: real asynchronous model download composition", function()
	helpers.it("linux-model-consent-continuation: actual engine and pull owner accept progress after modal return", function()
		Scenario.run({ local_backend = true, selection = SELECTION,
			stored = { ["llm.agent_system2"] = "local" }, download_choice = true }, function(world)
			local names = { "ai.engine.local_servers.model_download", "updater.ui.download_window.bridge" }
			local saved = {}
			for _, name in ipairs(names) do saved[name] = package.loaded[name]; package.loaded[name] = nil end
			local updates, completes, admission = 0, 0, nil
			local controls = {}
			require("tests.support.owned_http_fixture").attach(package.loaded["core.network.adapters.http_client"], controls)
			package.loaded["updater.ui.download_window.bridge"] = {
				show = function() return 19 end,
				update = function() updates = updates + 1; return true end,
				complete = function() completes = completes + 1; return true end,
				session_id = function() return 19 end,
				retire = function(id) return id == 19 end,
				focus = function(id) return id == 19 end,
			}
			local Download = require("ai.engine.local_servers.model_download")
			local start = Download.start
			Download.start = function(base_url, tag, label, on_done, current, on_retired)
				admission = current
				return start(base_url, tag, label, on_done, current, on_retired)
			end
			require("ai.engine.ollama.local_model_offer")._reset_for_test({
				confirm = function() return true end, notify = function() return true end,
			})
			local ok, err = xpcall(function()
				helpers.assert_true(world.handlers.llm_agent_selection("tap_3"))
				world.scheduler.test.advance(1)
				world.probes[1].callback({ ok = true, status = 200, body = '{"models":[]}' })
				helpers.assert_eq(#world.posts, 1)
				helpers.assert_eq(world.posts[1].url, "http://127.0.0.1:11434/api/pull")
				helpers.assert_eq(world.posts[1].body.name, "qwen2.5:7b")
				helpers.assert_eq(admission(), true)
				world.posts[1].on_chunk('{"status":"pulling","completed":1,"total":4}\n')
				helpers.assert_eq(updates, 1, "Actual post-modal chunk reaches the retained pull owner.")
				world.posts[1].on_chunk('{"status":"success"}\n')
				world.posts[1].callback({ ok = true, status = 200 })
				helpers.assert_eq(completes, 1)
				helpers.assert_eq(admission(), false, "Only the matching completed consent is retired.")
				helpers.assert_true(Download.shutdown())
			end, debug.traceback)
			for _, name in ipairs(names) do package.loaded[name] = saved[name] end
			if not ok then error(err, 0) end
		end)
	end)
end)


helpers.describe("AI agent: superseded model consent settlement", function()
	helpers.it("linux-model-consent-continuation: old completion and retirement cannot clear successor owner", function()
		Scenario.run({ local_backend = true, selection = SELECTION,
			stored = { ["llm.agent_system2"] = "local" }, download_choice = true }, function(world)
			local holders = {}
			require("ai.engine.ollama.local_model_offer")._reset_for_test({
				confirm = function() return true end,
				install = function(base_url, model, complete, current, retired)
					holders[#holders + 1] = { complete = complete, current = current, retired = retired }
					return true
				end,
				notify = function() return true end,
			})
			for index = 1, 2 do
				helpers.assert_true(world.handlers.llm_agent_selection("tap_3"))
				world.scheduler.test.advance(1)
				world.probes[index].callback({ ok = true, status = 200, body = '{"models":[]}' })
			end
			helpers.assert_eq(#holders, 2)
			helpers.assert_eq(holders[1].current(), false)
			helpers.assert_eq(holders[2].current(), true)
			holders[1].complete(true)
			holders[1].retired()
			helpers.assert_eq(holders[2].current(), true, "A stale receipt cannot release the successor holder.")
			holders[2].complete(true)
			helpers.assert_eq(holders[2].current(), false)
		end)
	end)
end)


helpers.describe("AI agent: existing model pull is focus without new consent custody", function()
	for _, origin in ipairs({ "same", "different" }) do
		helpers.it("linux-model-consent-focus: existing same-tag pull on " .. origin .. " origin grants no successor holder", function()
			Scenario.run({ local_backend = true, selection = SELECTION,
				stored = { ["llm.agent_system2"] = "local" }, download_choice = true }, function(world)
				local names = { "ai.engine.local_servers.model_download", "updater.ui.download_window.bridge" }
				local saved = {}
				for _, name in ipairs(names) do saved[name] = package.loaded[name]; package.loaded[name] = nil end
				local old_done, old_retired, completed, focused, admission = 0, 0, 0, 0, nil
				local controls = {}
				require("tests.support.owned_http_fixture").attach(package.loaded["core.network.adapters.http_client"], controls)
				package.loaded["updater.ui.download_window.bridge"] = {
					show = function() return 29 end,
					update = function() return true end,
					complete = function() completed = completed + 1; return true end,
					session_id = function() return 29 end,
					retire = function(id) return id == 29 end,
					focus = function(id) focused = focused + 1; return id == 29 end,
				}
				local Download = require("ai.engine.local_servers.model_download")
				local ok, err = xpcall(function()
					helpers.assert_true(Download.start(world.base_url, "qwen2.5:7b", "Existing pull",
						function() old_done = old_done + 1 end, nil, function() old_retired = old_retired + 1 end))
					local handled, acquired = Download.start(world.base_url, "qwen2.5:7b", "Existing pull")
					helpers.assert_eq(handled, true, "Existing menu focus behavior remains handled.")
					local menu_receipt = { world.engine.download_model("qwen2.5:7b", "Existing pull") }
					helpers.assert_eq(#menu_receipt, 1, "The public menu download API returns one Boolean only.")
					helpers.assert_eq(menu_receipt[1], true)
					local start = Download.start
					Download.start = function(base_url, tag, label, on_done, current, on_retired)
						admission = current
						return start(base_url, tag, label, on_done, current, on_retired)
					end
					require("ai.engine.ollama.local_model_offer")._reset_for_test({
						confirm = function() return true end, notify = function() return true end,
					})
					if origin == "different" then world.base_url = "http://127.0.0.1:11435" end
					helpers.assert_true(world.handlers.llm_agent_selection("tap_3"))
					world.scheduler.test.advance(1)
					world.probes[1].callback({ ok = true, status = 200, body = '{"models":[]}' })
					helpers.assert_eq(type(admission), "function")
					helpers.assert_eq(admission(), false, "A focused old pull cannot orphan a successor consent owner.")
					helpers.assert_eq(acquired, false, "Focus does not retain the new callbacks or grant new operation custody.")
					helpers.assert_eq(#world.posts, 1, "No additional HTTP operation is admitted.")
					helpers.assert_eq(world.posts[1].url, "http://127.0.0.1:11434/api/pull")
					helpers.assert_eq(focused, 3, "All focus-only actions remain directed to the existing window.")
					world.posts[1].on_chunk('{"status":"success"}\n')
					world.posts[1].callback({ ok = true, status = 200 })
					helpers.assert_eq(old_done, 1, "The original operation keeps its original completion callback.")
					helpers.assert_eq(completed, 1)
					helpers.assert_true(Download.shutdown())
					helpers.assert_eq(old_retired, 1, "The original cleanup callback remains retained.")
				end, debug.traceback)
				for _, name in ipairs(names) do package.loaded[name] = saved[name] end
				if not ok then error(err, 0) end
			end)
		end)
	end
end)
