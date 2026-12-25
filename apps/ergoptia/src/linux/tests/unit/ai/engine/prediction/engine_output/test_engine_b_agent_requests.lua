--- tests/unit/ai/engine/prediction/engine_output/test_engine_b_agent_requests.lua

--- ==============================================================================
--- MODULE: Engine Agent, Manual Requests
--- DESCRIPTION:
--- What refuses a manual agent action, and what the request made from a
--- selection or a typed command carries.
--- ==============================================================================

local helpers = require("tests.helpers")
local World = require("tests.support.ai.engine.output.agent_world")
local Agent = require("ai.engine.agent.agent")
local with_engine, MAIL = World.with_engine, World.MAIL

helpers.describe("engine agent: a manual action is refused with its own notice", function()
	helpers.it("names the pause, then the AI switch, then the agent's mode", function()
		local cases = {
			{ paused = true, enabled = false, mode = "off", notice = "<llm.manual_prediction.paused>", log = "(paused)" },
			{ enabled = false, mode = "off", notice = "<llm.manual_prediction.disabled>", log = "the AI is off" },
			{ mode = "off", notice = "<llm.agent.off_notice>", log = "the agent is off" },
		}
		for _, case in ipairs(cases) do
			with_engine({ enabled = case.enabled, mode = case.mode }, function(world)
				world.paused, world.command = case.paused == true, "Appelle Paul"
				helpers.assert_eq(world.engine.agent_selection(), false)
				helpers.assert_eq(#world.reads, 0, "a refused request reads no selection")
				helpers.assert_eq(world.notices[1], case.notice)
				helpers.assert_true(world.logged("info: Agent selection refused", case.log))
				helpers.assert_eq(world.engine.agent_command(), false)
				helpers.assert_eq(#world.dialogs, 0, "a refused request opens no dialog")
				helpers.assert_eq(world.notices[2], case.notice)
				helpers.assert_true(world.logged("info: Agent command refused", case.log))
				helpers.assert_eq(#world.notices, 2)
				helpers.assert_eq(#world.system2.chats, 0)
			end)
		end
	end)

	helpers.it("a refusal nobody could show names its reason in the log", function()
		local cases = {
			{ change = function(world) world.paused = true end, reason = "paused" },
			{ change = function(world) world.mode = "off" end, reason = "agent_off" },
			{ change = function(world) world.targets.system2 = nil end, reason = "no_system2" },
			{ change = function(world) world.selection = " " end, reason = "no_selection" },
		}
		for _, case in ipairs(cases) do
			with_engine(nil, function(world)
				world.notify_result = false
				case.change(world)
				helpers.assert_eq(world.engine.agent_selection(), false)
				helpers.assert_true(world.logged("The '" .. case.reason .. "' refusal notice was not shown."), case.reason)
			end)
		end
		with_engine({ enabled = false }, function(world)
			world.notify_result = false
			world.engine.agent_selection()
			helpers.assert_true(world.logged("The 'disabled' refusal notice was not shown."))
		end)
	end)

	helpers.it("needs a System 2: off and no model are expected, another reason is a warning", function()
		for reason, level in pairs({ off = "info", no_model = "info", ["no API key"] = "warn" }) do
			with_engine(nil, function(world)
				world.targets.system2, world.reasons.system2 = nil, reason
				helpers.assert_eq(world.engine.agent_selection(), false)
				helpers.assert_eq(world.notices[1], "<llm.agent.no_system2>")
				helpers.assert_eq(#world.reads, 0)
				helpers.assert_true(world.logged(level .. ": Agent selection refused", "(" .. reason .. ")"), reason)
				world.command = "Appelle Paul"
				helpers.assert_eq(world.engine.agent_command(), false)
				helpers.assert_eq(#world.dialogs, 0)
				helpers.assert_true(world.logged(level .. ": Agent command refused", "(" .. reason .. ")"), reason)
			end)
		end
	end)

	helpers.it("an unreadable agent.json refuses without a notice", function()
		with_engine(nil, function(world)
			world.config = nil
			helpers.assert_eq(world.engine.agent_selection(), false)
			helpers.assert_eq(world.engine.agent_command(), false)
			helpers.assert_eq(#world.notices, 0)
			helpers.assert_eq(#world.reads + #world.dialogs, 0)
		end)
	end)
end)

helpers.describe("engine agent: a manual action is refused with its own notice, part 2", function()
	helpers.it("a secure field reads neither the selection nor a command", function()
		with_engine(nil, function(world)
			world.secure, world.command = true, "Appelle Paul"
			helpers.assert_eq(world.engine.agent_selection(), false)
			helpers.assert_eq(world.engine.agent_command(), false)
			helpers.assert_eq(#world.reads + #world.dialogs, 0)
			helpers.assert_eq(#world.system2.chats, 0)
		end)
	end)

	helpers.it("a daemon without a selection reader or a dialog refuses", function()
		with_engine({ init = { read_selection = false, ask_text = false } }, function(world)
			helpers.assert_eq(world.engine.agent_selection(), false)
			helpers.assert_eq(world.engine.agent_command(), false)
			helpers.assert_true(world.logged("error: Agent selection refused"))
			helpers.assert_true(world.logged("error: Agent command refused"))
			helpers.assert_eq(#world.system2.chats, 0)
		end)
	end)

	helpers.it("nothing of the agent runs during a configuration change or after shutdown", function()
		for _, close in ipairs({
			function(world) helpers.assert_true(world.engine.acquire_configuration({ pending = function() return false end })) end,
			function(world) world.engine.shutdown_runtime() end,
		}) do
			with_engine(nil, function(world)
				world.command = "Appelle Paul"
				close(world)
				helpers.assert_eq(world.engine.agent_selection(), false)
				helpers.assert_eq(world.engine.agent_command(), false)
				helpers.assert_eq(world.engine.set_agent_mode("off"), false)
				helpers.assert_eq(world.engine.toggle_agent_auto(), false)
				helpers.assert_eq(#world.reads + #world.dialogs + #world.modes_set + #world.modes + #world.notices, 0)
				helpers.assert_eq(world.mode, "action")
			end)
		end
	end)
end)

helpers.describe("engine agent: the request made from a selection or a command", function()
	helpers.it("sends the selection with its context, then offers the answer's actions", function()
		with_engine(nil, function(world)
			helpers.assert_eq(world.engine.agent_selection(), true)
			helpers.assert_eq(world.reads[1].focus, "win-1")
			local chat = world.system2.chats[1]
			helpers.assert_eq(chat.target, "t2")
			helpers.assert_eq(chat.model, "smart")
			helpers.assert_eq(#chat.messages, 2)
			helpers.assert_eq(chat.messages[1].role, "system")
			helpers.assert_eq(chat.messages[1].content, Agent.system2_prompt(world.config, { source = "selection",
				app = "Mail", window = "Re: devis", now = "now-77", weekday = "Tuesday", timezone = "Europe/Paris",
				language = "de", tools = world.tools }))
			helpers.assert_eq(chat.messages[2].role, "user")
			helpers.assert_eq(chat.messages[2].content, Agent.system2_user_text(world.config, "Envoie le devis"))
			helpers.assert_eq(chat.opts.max_tokens, world.config.system2.max_tokens)
			helpers.assert_eq(chat.opts.stream, false)
			helpers.assert_eq(chat.opts.verify_local_model, true)
			helpers.assert_nil(chat.opts.runtime_response, "an API backend has no managed runtime")
			helpers.assert_eq(world.tools_config, world.config)
			helpers.assert_eq(world.shown.meta.loading, true)
			helpers.assert_eq(world.shown.meta.model, "smart")
			helpers.assert_eq(world.shown.meta.profile, "<sg_actions.llm_agent_selection>")
			helpers.assert_eq(world.engine.is_predicting(), true)
			chat.on_done(MAIL)
			helpers.assert_eq(world.engine.is_predicting(), false)
			helpers.assert_eq(world.shown.meta.loading, false)
			helpers.assert_eq(world.offered(), "llm.agent.label.mail=Devis")
			helpers.assert_eq(world.shown.candidates[1].deletes, 0)
			helpers.assert_eq(#world.notices, 0)
			helpers.assert_eq(world.system2.cancels, 0)
			world.engine.dismiss()
			helpers.assert_eq(#world.recorded, 0, "dismissing a manual offer teaches nothing")
		end)
	end)

	helpers.it("sends a typed command from the window the user was in", function()
		with_engine(nil, function(world)
			local mail = world.window
			world.hold_answer = true
			helpers.assert_eq(world.engine.agent_command(), true)
			helpers.assert_eq(#world.system2.chats, 0, "nothing is sent before the answer")
			world.window = { app = "Dialog", title = "Dialog" }
			world.dialogs[1].answer("Appelle Paul")
			helpers.assert_eq(world.dialogs[1].title, "<dialog.agent.command_title>")
			helpers.assert_eq(world.dialogs[1].prompt, "<dialog.agent.command_prompt>")
			local chat = world.system2.chats[1]
			helpers.assert_eq(chat.messages[1].content, Agent.system2_prompt(world.config, { source = "command",
				app = mail.app, window = mail.title, now = "now-77", weekday = "Tuesday", timezone = "Europe/Paris",
				language = "de", tools = world.tools }))
			helpers.assert_eq(chat.messages[2].content, Agent.system2_user_text(world.config, "Appelle Paul"))
			helpers.assert_eq(world.shown.meta.profile, "<sg_actions.llm_agent_command>")
		end)
	end)

	helpers.it("a cancelled, blank, refused or failing dialog sends nothing", function()
		with_engine(nil, function(world)
			for _, command in ipairs({ false, "", " \n", 12 }) do
				world.command = command or nil
				helpers.assert_eq(world.engine.agent_command(), true, "the dialog opened")
			end
			world.command, world.dialog_refused = "Appelle Paul", true
			helpers.assert_eq(world.engine.agent_command(), false)
			world.dialog_refused, world.dialog_fails = false, true
			helpers.assert_eq(world.engine.agent_command(), false)
			helpers.assert_true(world.logged("error: Agent command dialog failed", "no dialog"))
			helpers.assert_eq(#world.dialogs, 6, "a closed dialog lets the next one open")
			helpers.assert_eq(#world.system2.chats, 0)
			helpers.assert_eq(#world.notices, 0)
		end)
	end)
end)

helpers.describe("engine agent: the request made from a selection or a command, part 2", function()
	helpers.it("names an unknown window and time zone without failing", function()
		local cases = {
			{ change = function(world) world.window = { app = 4, title = "T" } end, app = "", title = "T", zone = "Europe/Paris" },
			{ change = function(world) world.window = { app = "A" } end, app = "A", title = "", zone = "Europe/Paris" },
			{ change = function(world) world.window = nil end, app = "", title = "", zone = "Europe/Paris" },
			{ change = function(world) world.window_fails = true end, app = "", title = "", zone = "Europe/Paris" },
			{ change = function(world) world.zone = "" end, app = "Mail", title = "Re: devis", zone = "unknown" },
			{ change = function(world) world.zone = 3 end, app = "Mail", title = "Re: devis", zone = "unknown" },
			{ change = function(world) world.zone_fails = true end, app = "Mail", title = "Re: devis", zone = "unknown" },
			{ init = { focused_window = false }, app = "", title = "", zone = "Europe/Paris" },
			{ init = { timezone = false }, app = "Mail", title = "Re: devis", zone = "Europe/Berlin" },
		}
		for index, case in ipairs(cases) do
			with_engine({ init = case.init }, function(world)
				if case.change then case.change(world) end
				helpers.assert_eq(world.engine.agent_selection(), true)
				helpers.assert_eq(world.system2.chats[1].messages[1].content, Agent.system2_prompt(world.config,
					{ source = "selection", app = case.app, window = case.title, now = "now-77", weekday = "Tuesday",
						timezone = case.zone, language = "de", tools = world.tools }), "case " .. index)
			end)
		end
	end)

	helpers.it("an empty selection is told, a failed read is only logged", function()
		local cases = {
			{ selection = " \n", notice = true }, { selection = nil, notice = true },
			{ read_ok = false, read_err = "no_selection", notice = true },
			{ read_ok = false, read_err = "timeout", notice = false },
			{ read_ok = false, read_err = "timeout", selection = "text", notice = false },
		}
		for index, case in ipairs(cases) do
			with_engine(nil, function(world)
				world.selection, world.read_ok, world.read_err = case.selection, case.read_ok, case.read_err
				helpers.assert_eq(world.engine.agent_selection(), false, "case " .. index)
				helpers.assert_eq(#world.system2.chats, 0)
				helpers.assert_eq(world.notices[1], case.notice and "<llm.agent.no_selection>" or nil, "case " .. index)
				helpers.assert_eq(world.logged("warn: Agent selection ignored", "timeout"), not case.notice)
			end)
		end
	end)

	helpers.it("a selection still being read is accepted, a reader that refuses is not", function()
		with_engine(nil, function(world)
			world.defer_read = true
			helpers.assert_eq(world.engine.agent_selection(), true)
			helpers.assert_eq(world.reads[1].authorized(), true)
			world.reads[1].callback(true, "Envoie le devis")
			helpers.assert_eq(#world.system2.chats, 1)
			world.read_result = false
			helpers.assert_eq(world.engine.agent_selection(), false)
		end)
	end)

	helpers.it("typing while the selection is read refuses the action", function()
		with_engine(nil, function(world)
			world.on_read = function() world.engine.withdraw() end
			helpers.assert_eq(world.engine.agent_selection(), false)
			helpers.assert_eq(#world.system2.chats, 0)
		end)
	end)

	helpers.it("a repeated shortcut supersedes its own request, and only a repeated one", function()
		with_engine(nil, function(world)
			world.engine.agent_selection()
			helpers.assert_eq(world.logged("pressed again"), false)
			world.engine.agent_selection()
			helpers.assert_true(world.logged("Shortcut 'llm_agent_selection' pressed again"))
			helpers.assert_eq(world.system2.cancels, 1)
		end)
	end)
end)

helpers.describe("engine agent: the request made from a selection or a command, part 3", function()
	helpers.it("a request a private field no longer admits is dropped by name", function()
		with_engine(nil, function(world)
			world.defer_read = true
			world.engine.agent_selection()
			world.private = true
			world.reads[1].callback(true, "Envoie le devis")
			helpers.assert_eq(#world.system2.chats, 0)
			helpers.assert_true(world.logged("info: Agent request dropped: global text privacy"))
		end)
	end)

	helpers.it("a selection read for an action typing superseded is dropped", function()
		with_engine(nil, function(world)
			world.defer_read = true
			world.engine.agent_selection()
			world.engine.withdraw()
			helpers.assert_eq(world.reads[1].authorized(), false)
			world.reads[1].callback(true, "Envoie le devis")
			world.reads[1].callback(true, "")
			helpers.assert_eq(#world.system2.chats, 0)
			helpers.assert_eq(#world.notices, 0)
		end)
	end)

	helpers.it("a managed Ollama answers only for the runtime the request was made on", function()
		with_engine(nil, function(world)
			world.targets.system2.kind = "ollama"
			world.engine.agent_selection()
			local receipt = world.system2.chats[1].opts.runtime_response
			helpers.assert_eq(type(receipt), "table")
			helpers.assert_eq(world.engine.runtime_response_current(receipt, "t2"), true)
			local settings = package.loaded["ai.engine.settings.agent_settings"]
			local original = settings.chat_target
			settings.chat_target = function(system)
				world.engine.stop_runtime()
				return original(system)
			end
			helpers.assert_eq(world.engine.agent_selection(), false, "the runtime changed while the target was read")
			helpers.assert_true(world.logged("(runtime_source_changed)"))
			helpers.assert_eq(#world.system2.chats, 1)
		end)
	end)

	helpers.it("a request withdraws the tone step and the screen reading in flight", function()
		with_engine({ init = { cancel_selection = function() return true end } }, function(world)
			local reasons = {}
			world.engine.drop_vision = function(reason) reasons[#reasons + 1] = "vision:" .. reason end
			world.engine.drop_tone = function(reason) reasons[#reasons + 1] = "tone:" .. reason end
			world.engine.agent_selection()
			helpers.assert_eq(table.concat(reasons, "|"), "vision:superseded|tone:superseded")
		end)
	end)
end)
