--- tests/unit/ai/engine/prediction/test_engine_b_agent.lua

--- ==============================================================================
--- MODULE: AI Agent Flows Of The Prediction Engine
--- DESCRIPTION:
--- The real engine, agent helpers and shipped agent.json, with every neighbour
--- scripted: the agent settings (mode, systems, excluded apps), the chat
--- modules, the connectors, the learning store, the missing-model offer, the
--- selection, the dialog, the focus and the timers. Covers what each refusal
--- shows, what each request carries, and which event makes an answer stale.
--- ==============================================================================

local helpers = require("tests.helpers")
local Fakes = require("tests.fakes")
local Json = require("core.text.engine.json")
local Agent = require("ai.engine.agent.agent")
local PreferencesFixture = require("tests.support.ai.preferences_fixture")

local ENGINE = "ai.engine.prediction.engine"
local REPLACED = {
	ENGINE, "ai.engine.preferences", "ai.engine.settings.settings", "ai.engine.settings.trigger_settings",
	"ai.engine.settings.display_settings", "ai.engine.settings.profile_settings", "ai.engine.settings.navigation_settings",
	"core.logger.engine.shim", "core.i18n.engine.i18n", "ai.engine.settings.profiles", "ai.engine.api.api_ollama",
	"ai.engine.api.api_remote", "ai.engine.settings.api_entries", "ai.engine.settings.agent_settings",
	"ai.engine.agent.connectors", "ai.engine.agent.learning", "ai.engine.ollama.local_model_offer",
	"platform.focus.secure_field_detector", "ai.engine.local_servers.warmup", "ai.engine.prediction.vision_request",
}

local MAIL = 'ACTIONS: [{"type":"mail","subject":"Devis","body":"Bonjour"}]'
local SENTENCE = "On se voit jeudi"
local TRIAGE = "INTENT: mail\nPROBABILITY: 0.8"

--- The shipped agent.json, decoded.
--- @return table config
local function shipped_config()
	local file = assert(io.open(helpers.driver_root() .. "/../_shared/ai/data/agent.json", "r"))
	local text = file:read("*a")
	file:close()
	return assert(Json.decode(text))
end

--- A chat module that records its requests and answers when told to.
--- @return table module
local function chat_module()
	local module = { chats = {}, decisions = {}, cancels = 0, cancel_result = true, busy = false }
	function module.chat(target, model, messages, opts, on_chunk, on_done)
		module.chats[#module.chats + 1] = { target = target, model = model, messages = messages, opts = opts,
			on_chunk = on_chunk, on_done = on_done }
	end
	function module.decide(target, state, questions, on_done)
		module.decisions[#module.decisions + 1] = { target = target, state = state, questions = questions, on_done = on_done }
	end
	function module.cancel() module.cancels = module.cancels + 1; return module.cancel_result end
	function module.is_active() if module.on_busy then module.on_busy() end return module.busy end
	return module
end

--- Runs body with a fresh engine over scripted neighbours.
--- @param opts table|nil { mode?, prefs?, enabled?, init? (extra or false init options) }
--- @param body function Receives the world.
local function with_engine(opts, body)
	opts = opts or {}
	local restore = helpers.keep_loaded(REPLACED)
	local world = { logs = {}, notices = {}, notify_result = true, focus = "win-1", buffer = "", paused = false,
		mode = opts.mode or "action", config = shipped_config(), selection = "Envoie le devis", read_result = true,
		excluded = {}, tools = { "Devis", "Facture" }, runs = {}, recorded = {}, thresholds = {}, threshold = 0.7,
		offers = {}, modes = {}, dialogs = {}, reads = {}, shown = nil, hides = 0, modes_set = {} }
	local logger = helpers.make_logger_stub()
	for _, level in ipairs({ "debug", "info", "warn", "error" }) do
		logger[level] = function(_, format, ...)
			local ok, text = pcall(string.format, format, ...)
			world.logs[#world.logs + 1] = level .. ": " .. (ok and text or "UNFORMATTABLE " .. format)
		end
	end
	package.loaded["core.logger.engine.shim"] = logger
	package.loaded["core.i18n.engine.i18n"] = {
		get_locale = function() return "de" end,
		get = function(key) return key:find("done_", 1, true) and key .. "={1}{9}" or key:find(".label.", 1, true)
			and key .. "={1}" or "<" .. key .. ">" end,
	}
	local stored = { ["llm.models.selected"] = "api", ["llm.trigger.debounce_ms"] = -1,
		["llm.trigger.min_request_interval_ms"] = 500 }
	for key, value in pairs(opts.prefs or {}) do stored[key] = value end
	package.loaded["ai.engine.preferences"] = PreferencesFixture.new({ initial = stored })
	package.loaded["ai.engine.settings.profiles"] = {
		init = function() return true end, is_enabled = function() return opts.enabled ~= false end,
		get_current_model = function() return "text-model" end, get_base_url = function() return "http://ollama" end,
		cancel_model_inventory = function() return true end, model_inventory_pending = function() return false end,
		disable = function() return true end,
	}
	world.text = chat_module()
	package.loaded["ai.engine.api.api_ollama"] = world.text
	package.loaded["ai.engine.api.api_remote"] = { cancel = function() return true end,
		provider = function() return { default_model = "remote" } end, serves = function() return true end }
	package.loaded["ai.engine.settings.api_entries"] = { active = function() return nil end }
	package.loaded["platform.focus.secure_field_detector"] = {
		isSecureField = function() return world.secure == true end,
		isSecureApp = function() return false end, isUrlBar = function() return false end,
	}
	package.loaded["ai.engine.local_servers.warmup"] = { schedule = function() end, stop = function() return true end }
	package.loaded["ai.engine.prediction.vision_request"] = {
		cancel = function() return true end, config = function() return nil end }
	world.system1, world.system2 = chat_module(), chat_module()
	world.targets = {
		system1 = { module = world.system1, target = "t1", model = "fast", kind = "api", backend = "b1", decision = false },
		system2 = { module = world.system2, target = "t2", model = "smart", kind = "api", backend = "b2", decision = false },
	}
	world.reasons = {}
	package.loaded["ai.engine.settings.agent_settings"] = {
		get_mode = function() world.mode_reads = (world.mode_reads or 0) + 1; return world.mode end,
		set_mode = function(mode)
			world.modes_set[#world.modes_set + 1] = mode
			if world.refuse_mode then return false end
			world.mode = mode
			return true
		end,
		config = function() if world.on_config then world.on_config() end return world.config end,
		is_app_disabled = function(app) world.checked_app = app; return world.excluded[app] == true end,
		chat_target = function(system)
			if world.on_target then world.on_target(system) end
			local target = world.targets[system]
			if not target then return nil, world.reasons[system] end
			local copy = {}
			for key, value in pairs(target) do copy[key] = value end
			return copy, nil
		end,
		time_context = function(now) return { now = "now-" .. tostring(now), weekday = "Tuesday" } end,
		timezone = function() return "Europe/Berlin" end,
	}
	package.loaded["ai.engine.agent.connectors"] = {
		tools = function(config) world.tools_config = config; return world.tools end,
		run = function(config, action, on_done)
			if world.connector_raises then error("no launcher") end
			world.runs[#world.runs + 1] = { config = config, action = action, on_done = on_done }
		end,
	}
	package.loaded["ai.engine.agent.learning"] = {
		threshold = function(config, app, intent)
			world.thresholds[#world.thresholds + 1] = { config = config, app = app, intent = intent }
			return world.threshold
		end,
		record = function(config, app, intent, accepted)
			world.recorded[#world.recorded + 1] = { config = config, app = app, intent = intent, accepted = accepted }
		end,
	}
	package.loaded["ai.engine.ollama.local_model_offer"] = { handle = function(failure, options)
		world.offers[#world.offers + 1] = { failure = failure, options = options }
		return world.offer_handled == true, false
	end }
	for _, name in ipairs({ ENGINE, "ai.engine.settings.settings", "ai.engine.settings.trigger_settings",
		"ai.engine.settings.display_settings", "ai.engine.settings.profile_settings", "ai.engine.settings.navigation_settings" }) do
		package.loaded[name] = nil
	end
	local scheduler = Fakes.timer_scheduler()
	world.scheduler = scheduler
	local options = {
		scheduler = scheduler, clock_ms = function() return world.clock or scheduler.now * 1000 end,
		is_paused = function() return world.paused end,
		context = { text = function() return world.buffer end, replaced = function() end },
		notify = function(text) world.notices[#world.notices + 1] = text; return world.notify_result end,
		focus_id = function() if world.on_focus then world.on_focus() end return world.focus end,
		focused_window = function()
			if world.window_fails then error("no window") end
			return world.window
		end,
		ask_text = function(title, prompt)
			world.dialogs[#world.dialogs + 1] = { title = title, prompt = prompt }
			if world.dialog_fails then error("no dialog") end
			return world.command
		end,
		now = function() return 77 end,
		timezone = function() if world.zone_fails then error("no zone") end return world.zone end,
		read_selection = function(focus, authorized, callback)
			world.reads[#world.reads + 1] = { focus = focus, authorized = authorized, callback = callback }
			if world.on_read then world.on_read() end
			if not world.defer_read then
				callback(world.read_ok ~= false, world.selection, world.read_err)
			end
			return world.read_result
		end,
		overlay = {
			show = function(candidates, meta) world.shown = { candidates = candidates, meta = meta }; return true end,
			hide = function() world.hides = world.hides + 1; world.shown = nil; return true end,
			active_index = function() return world.active end,
		},
		privacy_guard = function() if world.on_guard then world.on_guard() end return world.private == true end,
		on_offer = function(context) world.offer_context = context end,
		on_agent_mode_change = function(mode)
			world.modes[#world.modes + 1] = mode
			if world.observer_fails then error("observer") end
		end,
	}
	world.window, world.zone = { app = "Mail", title = "Re: devis" }, "Europe/Paris"
	for key, value in pairs(opts.init or {}) do options[key] = value or nil end
	world.engine = require(ENGINE)
	world.engine.init(options)

	--- Types a whole text as one keystroke event.
	function world.type(text, context)
		world.buffer = text
		world.engine.on_char(text:sub(-1), text, context or { app_id = "mailer" })
	end

	--- Lets the agent's typing pause elapse.
	function world.pause() scheduler.test.advance(world.config.system1.pause_ms / 1000) end

	--- Whether one log line contains every given text.
	function world.logged(...)
		for _, line in ipairs(world.logs) do
			local found = true
			for _, text in ipairs({ ... }) do if not line:find(text, 1, true) then found = false end end
			if found then return true end
		end
		return false
	end

	--- The texts on offer.
	function world.offered()
		local texts = {}
		for index, candidate in ipairs(world.engine.get_suggestions()) do texts[index] = candidate.to_type end
		return table.concat(texts, "|")
	end

	local ok, err = pcall(body, world)
	restore()
	if not ok then error(err, 0) end
end

--- Runs the automatic mode up to System 2's request on the shared sentence.
--- @param world table
local function reach_system2(world)
	world.type(SENTENCE)
	world.pause()
	world.system1.chats[1].on_done(TRIAGE)
	world.scheduler.test.advance(1)
end





-- =========================================================
-- =========================================================
-- ====================== 1/ Refusals ======================
-- =========================================================
-- =========================================================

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





-- =========================================================
-- =========================================================
-- ====================== 2/ Requests ======================
-- =========================================================
-- =========================================================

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
			world.command = "Appelle Paul"
			local mail = world.window
			local original = world.dialogs
			world.dialogs = setmetatable({}, { __newindex = function(list, index, value)
				rawset(list, index, value)
				world.window = { app = "Dialog", title = "Dialog" }
			end })
			helpers.assert_eq(#original, 0)
			helpers.assert_eq(world.engine.agent_command(), true)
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

	helpers.it("a cancelled, blank or failing dialog sends nothing", function()
		with_engine(nil, function(world)
			for _, command in ipairs({ false, "", " \n", 12 }) do
				world.command = command or nil
				helpers.assert_eq(world.engine.agent_command(), false)
			end
			world.command, world.dialog_fails = "Appelle Paul", true
			helpers.assert_eq(world.engine.agent_command(), false)
			helpers.assert_true(world.logged("error: Agent command dialog failed", "no dialog"))
			helpers.assert_eq(#world.dialogs, 5)
			helpers.assert_eq(#world.system2.chats, 0)
			helpers.assert_eq(#world.notices, 0)
		end)
	end)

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





-- ==========================================================
-- ==========================================================
-- ======================= 3/ Answers =======================
-- ==========================================================
-- ==========================================================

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





-- =========================================================
-- =========================================================
-- ====================== 4/ The mode ======================
-- =========================================================
-- =========================================================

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





-- ===============================================
-- ===============================================
-- ============ 5/ The automatic mode ============
-- ===============================================
-- ===============================================

helpers.describe("engine agent: the pause that wakes the automatic mode", function()
	helpers.it("waits exactly the configured pause after the last keystroke", function()
		with_engine({ mode = "auto" }, function(world)
			world.type("On se voit jeud")
			world.scheduler.test.advance(0.8)
			world.type(SENTENCE)
			world.scheduler.test.advance(0.89)
			helpers.assert_eq(#world.system1.chats, 0)
			world.scheduler.test.advance(0.011)
			helpers.assert_eq(#world.system1.chats, 1)
			helpers.assert_eq(world.scheduler.activeCount(), 0)
			helpers.assert_eq(world.system1.chats[1].messages[2].content, SENTENCE)
		end)
	end)

	helpers.it("arms nothing in another mode, with the AI off, over a preview, in live mode or without text", function()
		local cases = {
			{ opts = { mode = "action" } }, { opts = { mode = "auto", enabled = false }, expired = true },
			{ opts = { mode = "auto" }, context = { app_id = "a", hotstring_preview_visible = true } },
			{ opts = { mode = "auto" }, text = "" },
			{ opts = { mode = "auto" }, before = function(world) world.config = nil end },
		}
		for index, case in ipairs(cases) do
			with_engine(case.opts, function(world)
				if case.before then case.before(world) end
				if case.expired then world.engine.on_hotstring_expired(SENTENCE, { app_id = "a" })
				else world.engine.on_char("i", case.text or SENTENCE, case.context) end
				helpers.assert_eq(world.scheduler.activeCount(), 0, "case " .. index)
			end)
		end
		with_engine({ mode = "auto" }, function(world)
			world.engine.on_char("i", SENTENCE, { hotstring_preview_visible = false })
			helpers.assert_eq(world.scheduler.activeCount(), 1)
			world.engine.on_char("i", SENTENCE, "no table")
			helpers.assert_eq(world.scheduler.activeCount(), 1)
		end)
	end)

	helpers.it("remembers the last application typed in, whatever the mode", function()
		with_engine({ mode = "off" }, function(world)
			helpers.assert_nil(world.engine.get_agent_last_app())
			world.type("a", { app_id = "editor" })
			helpers.assert_eq(world.engine.get_agent_last_app(), "editor")
			for _, context in ipairs({ { app_id = "" }, { app_id = 4 }, {}, "x" }) do world.type("a", context) end
			helpers.assert_eq(world.engine.get_agent_last_app(), "editor", "an unnamed one changes nothing")
		end)
	end)

	helpers.it("a preview's expiry replaces the pause already armed", function()
		with_engine({ mode = "auto" }, function(world)
			world.type(SENTENCE)
			local _, first = next(world.scheduler.pending)
			world.scheduler.test.advance(0.5)
			world.engine.on_hotstring_expired(SENTENCE, { app_id = "mailer" })
			helpers.assert_eq(world.scheduler.activeCount(), 1)
			local _, second = next(world.scheduler.pending)
			helpers.assert_true(second ~= first, "a fresh pause")
			helpers.assert_eq(second.at, 0.5 + world.config.system1.pause_ms / 1000)
			world.pause()
			helpers.assert_eq(#world.system1.chats, 1)
			world.engine.on_hotstring_expired(5, { app_id = "mailer" })
			helpers.assert_eq(world.scheduler.activeCount(), 0, "no text, no pause")
		end)
	end)

	helpers.it("a pause that fired late leaves the newer one alone", function()
		with_engine({ mode = "auto" }, function(world)
			local cancelled = {}
			local cancel = world.scheduler.cancel
			world.scheduler.cancel = function(timer) cancelled[timer] = (cancelled[timer] or 0) + 1; return cancel(timer) end
			world.type("On se voit jeud")
			local _, old = next(world.scheduler.pending)
			world.type(SENTENCE)
			local _, newer = next(world.scheduler.pending)
			helpers.assert_eq(cancelled[old], 1)
			old.fn()
			helpers.assert_eq(cancelled[old], 2, "a late timer is retired once more")
			world.pause()
			helpers.assert_eq(#world.system1.chats, 1)
			helpers.assert_eq(world.system1.chats[1].messages[2].content, SENTENCE)
			helpers.assert_eq(cancelled[newer], 1, "a fired timer is retired too")
		end)
	end)

	helpers.it("each timer is retired through the scheduler method that was there when it was armed", function()
		with_engine({ mode = "auto" }, function(world)
			local original, later = 0, 0
			local cancel = world.scheduler.cancel
			world.scheduler.cancel = function(timer) original = original + 1; return cancel(timer) end
			world.type(SENTENCE)
			world.scheduler.cancel = function(timer) later = later + 1; return cancel(timer) end
			world.engine.withdraw()
			helpers.assert_eq(original, 1, "the pause")
			helpers.assert_eq(later, 0)
			world.system1.busy = true
			world.type(SENTENCE)
			world.pause()
			later = 0
			world.scheduler.cancel = function(timer) original = original + 1; return cancel(timer) end
			world.engine.withdraw()
			helpers.assert_eq(later, 1, "the wait for a backend")
			helpers.assert_eq(original, 1)
		end)
	end)

	helpers.it("a timer that cannot be cancelled is never joined by another", function()
		with_engine({ mode = "auto" }, function(world)
			world.scheduler.cancel = function() return false end
			world.type("On se voit jeud")
			world.type(SENTENCE)
			helpers.assert_eq(world.scheduler.activeCount(), 1)
		end)
		with_engine({ mode = "auto" }, function(world)
			world.type(SENTENCE)
			world.scheduler.cancel = function() return false end
			world.type(SENTENCE)
			world.system1.busy = true
			world.pause()
			helpers.assert_eq(world.scheduler.activeCount(), 0)
			helpers.assert_eq(world.logged("Agent triage waits"), false)
		end)
	end)

	helpers.it("a pause refused its replacement is forgotten once it is cancelled", function()
		with_engine({ mode = "auto" }, function(world)
			local refused = false
			local cancel = world.scheduler.cancel
			world.scheduler.cancel = function(timer) if refused then return false end return cancel(timer) end
			world.type(SENTENCE)
			refused = true
			world.engine.on_hotstring_expired(SENTENCE, { app_id = "mailer" })
			helpers.assert_eq(world.scheduler.activeCount(), 1, "nothing joins a timer that will not stop")
			refused = false
			helpers.assert_eq(world.engine.runtime_pending(), false)
			helpers.assert_eq(world.scheduler.activeCount(), 0)
			local owner = { pending = function() return false end }
			helpers.assert_true(world.engine.acquire_configuration(owner))
			helpers.assert_not_nil(world.engine.configuration_snapshot(owner))
		end)
	end)

	helpers.it("a wait that ends is retired once", function()
		with_engine({ mode = "auto" }, function(world)
			local cancelled = {}
			local cancel = world.scheduler.cancel
			world.scheduler.cancel = function(timer) cancelled[timer] = (cancelled[timer] or 0) + 1; return cancel(timer) end
			world.system1.busy = true
			world.type(SENTENCE)
			world.pause()
			local _, wait = next(world.scheduler.pending)
			helpers.assert_nil(cancelled[wait])
			world.system1.busy = false
			world.scheduler.test.advance(5)
			helpers.assert_eq(#world.system1.chats, 1)
			helpers.assert_eq(cancelled[wait], 1)
		end)
	end)

	helpers.it("a configuration change while the pause is being armed arms none", function()
		for index, close in ipairs({
			function(world) world.engine.acquire_configuration({ pending = function() return false end }) end,
			function(world) world.engine.shutdown_runtime() end,
		}) do
			with_engine({ mode = "auto" }, function(world)
				world.on_config = function() world.on_config = nil; close(world) end
				world.type(SENTENCE)
				helpers.assert_eq(world.scheduler.activeCount(), 0, "case " .. index)
			end)
		end
	end)

	helpers.it("no finished, cancelled or failed timer holds up a configuration change", function()
		local owner = { pending = function() return false end }
		local function settled(world, text)
			helpers.assert_true(world.engine.acquire_configuration(owner))
			helpers.assert_not_nil(world.engine.configuration_snapshot(owner), text)
			helpers.assert_true(world.engine.release_configuration(owner))
		end
		with_engine({ mode = "auto" }, function(world)
			world.type(SENTENCE)
			helpers.assert_true(world.engine.acquire_configuration(owner))
			helpers.assert_nil(world.engine.configuration_snapshot(owner), "an armed pause does")
			helpers.assert_true(world.engine.release_configuration(owner))
			world.engine.withdraw()
			settled(world, "a cancelled pause")
			world.system1.busy = true
			world.type("court")
			world.pause()
			settled(world, "a pause that asked nothing")
			world.type(SENTENCE)
			world.pause()
			world.engine.withdraw()
			settled(world, "a cancelled wait")
			world.type(SENTENCE)
			world.pause()
			world.system1.busy = false
			world.scheduler.test.advance(5)
			helpers.assert_eq(#world.system1.chats, 1)
			world.system1.chats[1].on_done("INTENT: none\nPROBABILITY: 1")
			settled(world, "a wait that sent its request")
			world.scheduler.after = function() return { armed = false } end
			world.type(SENTENCE)
			settled(world, "a pause that could not be armed")
		end)
		with_engine({ mode = "auto" }, function(world)
			world.system1.busy = true
			world.type(SENTENCE)
			world.scheduler.after = function() return { armed = false } end
			world.pause()
			settled(world, "a wait that could not be armed")
		end)
	end)

	helpers.it("a scheduler that cannot arm or fires at once leaves no pause and says so", function()
		for index, after in ipairs({
			function() return nil end, function() return { armed = false } end,
			function(_, fn) fn(); return { armed = true } end, function() return "handle" end,
		}) do
			with_engine({ mode = "auto" }, function(world)
				world.scheduler.after = after
				world.type(SENTENCE)
				helpers.assert_eq(#world.system1.chats, 0, "case " .. index)
				helpers.assert_true(world.logged("error: The agent's typing pause could not be armed"), "case " .. index)
				local notices = #world.logs
				world.engine.drop_agent_triage("check")
				helpers.assert_eq(#world.logs, notices)
			end)
		end
		with_engine({ mode = "auto" }, function(world)
			world.type(SENTENCE)
			helpers.assert_eq(world.logged("could not be armed"), false)
		end)
	end)

	helpers.it("retires an unarmed pause through the scheduler that made it", function()
		with_engine({ mode = "auto" }, function(world)
			local handle, cancelled = { armed = false }, {}
			world.scheduler.after = function() return handle end
			world.scheduler.cancel = function(timer) cancelled[#cancelled + 1] = timer; return true end
			world.type(SENTENCE)
			helpers.assert_eq(#cancelled, 1)
			helpers.assert_eq(cancelled[1], handle)
		end)
	end)
end)

helpers.describe("engine agent: the sentence it triages", function()
	helpers.it("sends System 1 the trimmed sentence and its application's window", function()
		with_engine({ mode = "auto" }, function(world)
			world.type("Bonjour. " .. SENTENCE .. " ")
			world.pause()
			local chat = world.system1.chats[1]
			helpers.assert_eq(chat.target, "t1")
			helpers.assert_eq(chat.model, "fast")
			helpers.assert_eq(#chat.messages, 2)
			helpers.assert_eq(chat.messages[1].role, "system")
			helpers.assert_eq(chat.messages[1].content, Agent.system1_prompt(world.config, { app = "Mail", tools = world.tools }))
			helpers.assert_eq(chat.messages[2].role, "user")
			helpers.assert_eq(chat.messages[2].content, SENTENCE)
			helpers.assert_eq(chat.opts.max_tokens, world.config.system1.max_tokens)
			helpers.assert_eq(chat.opts.verify_local_model, true)
			helpers.assert_nil(chat.opts.runtime_response)
			helpers.assert_eq(world.checked_app, "mailer")
			helpers.assert_eq(world.tools_config, world.config)
			helpers.assert_true(world.logged("Agent triage sent", "chat, 16 char(s)"))
			helpers.assert_nil(world.shown, "a triage shows nothing")
		end)
	end)

	helpers.it("counts characters, not bytes, against the minimum length", function()
		with_engine({ mode = "auto" }, function(world)
			helpers.assert_eq(world.config.system1.min_chars, 12)
			world.type("été été été")
			world.pause()
			helpers.assert_eq(#world.system1.chats, 0, "11 characters in 17 bytes")
			world.type("été été étés")
			world.pause()
			helpers.assert_eq(#world.system1.chats, 1, "12 characters")
		end)
	end)

	helpers.it("an excluded application, a secure field or a system that cannot answer stops it", function()
		local cases = {
			function(world) world.excluded.mailer = true end, function(world) world.secure = true end,
			function(world) world.targets.system1 = nil end, function(world) world.targets.system2 = nil end,
			function(world) world.paused = true end, function(world) world.mode = "action" end,
			function(world) world.config = nil end,
		}
		for index, block in ipairs(cases) do
			with_engine({ mode = "auto" }, function(world)
				world.type(SENTENCE)
				local config = world.config
				block(world)
				world.scheduler.test.advance(config.system1.pause_ms / 1000)
				helpers.assert_eq(#world.system1.chats, 0, "case " .. index)
				helpers.assert_eq(#world.notices, 0, "the automatic mode asks nothing of the user")
				if index == 5 or index == 6 then helpers.assert_nil(world.checked_app, "blocked before any look") end
			end)
		end
		with_engine({ mode = "auto" }, function(world)
			world.targets.system1, world.reasons.system1 = nil, "no key"
			world.type(SENTENCE)
			world.pause()
			helpers.assert_true(world.logged("System 1 (no key) or System 2 (ready)"))
		end)
		with_engine({ mode = "auto" }, function(world)
			world.targets.system2, world.reasons.system2 = nil, "no key"
			world.type(SENTENCE)
			world.pause()
			helpers.assert_true(world.logged("System 1 (ready) or System 2 (no key)"))
		end)
	end)

	helpers.it("a paused engine is not asked for the agent's mode", function()
		with_engine({ mode = "auto" }, function(world)
			world.type(SENTENCE)
			world.paused = true
			local reads = world.mode_reads
			world.pause()
			helpers.assert_eq(world.mode_reads, reads)
		end)
	end)

	helpers.it("a keystroke received while the systems are read asks nothing", function()
		with_engine({ mode = "auto" }, function(world)
			world.on_target = function(system)
				if system == "system2" then world.on_target = nil; world.engine.withdraw() end
			end
			world.type(SENTENCE)
			world.pause()
			helpers.assert_eq(#world.system1.chats, 0)
			world.type(SENTENCE)
			world.pause()
			helpers.assert_eq(#world.system1.chats, 1, "and the sentence was not counted as triaged")
		end)
	end)

	helpers.it("remembers the last 32 sentences and asks again about an older one", function()
		with_engine({ mode = "auto", prefs = { ["llm.trigger.min_request_interval_ms"] = 0 } }, function(world)
			local function triage(index)
				world.type(string.format("Phrase numero %02d", index))
				world.pause()
				return #world.system1.chats
			end
			for index = 1, 32 do helpers.assert_eq(triage(index), index) end
			helpers.assert_eq(triage(1), 32, "the oldest of 32 is still remembered")
			helpers.assert_eq(triage(32), 32)
			helpers.assert_eq(triage(33), 33)
			helpers.assert_eq(triage(2), 33, "one more forgets only the oldest")
			helpers.assert_eq(triage(1), 34)
		end)
	end)

	helpers.it("a Jev System 1 answers its typed question instead of a chat", function()
		with_engine({ mode = "auto" }, function(world)
			world.targets.system1.decision = true
			world.type(SENTENCE)
			world.pause()
			helpers.assert_eq(#world.system1.chats, 0)
			local decision = world.system1.decisions[1]
			helpers.assert_eq(decision.target, "t1")
			helpers.assert_eq(decision.state, "App: Mail\nText: " .. SENTENCE)
			helpers.assert_eq(decision.questions.intent.type, "choice")
			helpers.assert_true(world.logged("Agent triage sent", "Jev decision"))
			decision.on_done({ intent = { choice = "mail", probabilities = { mail = 0.9 } } })
			world.scheduler.test.advance(1)
			helpers.assert_eq(#world.system2.chats, 1, "a confident decision wakes System 2")
		end)
		with_engine({ mode = "auto" }, function(world)
			world.targets.system1.decision = true
			world.type(SENTENCE)
			world.pause()
			world.system1.decisions[1].on_done(nil, "HTTP 500")
			world.scheduler.test.advance(1)
			helpers.assert_eq(#world.system2.chats, 0)
			helpers.assert_true(world.logged("Agent triage failed: HTTP 500"))
			helpers.assert_eq(world.logged("Agent triage unreadable"), false)
		end)
	end)

	helpers.it("a managed Ollama System 1 carries its runtime receipt", function()
		with_engine({ mode = "auto" }, function(world)
			world.targets.system1.kind = "ollama"
			world.type(SENTENCE)
			world.pause()
			helpers.assert_eq(type(world.system1.chats[1].opts.runtime_response), "table")
		end)
	end)
end)

helpers.describe("engine agent: what follows a triage", function()
	helpers.it("wakes System 2 at the learnt threshold of the intent in the application", function()
		for probability, expected in pairs({ [0.69] = 0, [0.7] = 1, [0.95] = 1 }) do
			with_engine({ mode = "auto" }, function(world)
				world.type(SENTENCE)
				world.pause()
				world.system1.chats[1].on_done("INTENT: mail\nPROBABILITY: " .. probability)
				world.scheduler.test.advance(1)
				helpers.assert_eq(#world.system2.chats, expected, tostring(probability))
				helpers.assert_eq(world.thresholds[1].config, world.config)
				helpers.assert_eq(world.thresholds[1].app, "mailer")
				helpers.assert_eq(world.thresholds[1].intent, "mail")
			end)
		end
	end)

	helpers.it("a failed or unreadable triage asks nothing more", function()
		with_engine({ mode = "auto" }, function(world)
			local failure = { reason = "model_missing", model = "fast", base_url = "http://ollama" }
			world.type(SENTENCE)
			world.pause()
			world.system1.chats[1].on_done(nil, failure)
			helpers.assert_eq(#world.offers, 1)
			helpers.assert_eq(world.offers[1].failure, failure)
			helpers.assert_eq(world.offers[1].options.automatic, true)
			world.type(SENTENCE .. " midi")
			world.pause()
			world.system1.chats[2].on_done("no idea")
			world.type(SENTENCE .. " soir")
			world.pause()
			world.system1.chats[3].on_done(nil)
			world.scheduler.test.advance(5)
			helpers.assert_eq(#world.system2.chats, 0)
			helpers.assert_eq(#world.thresholds, 0)
			helpers.assert_true(world.logged("Agent triage unreadable."))
			helpers.assert_eq(#world.notices, 0)
		end)
		with_engine({ mode = "auto" }, function(world)
			world.type(SENTENCE)
			world.pause()
			world.paused = true
			world.system1.chats[1].on_done(nil, "HTTP 500")
			helpers.assert_eq(#world.offers, 0, "a paused driver offers no download")
			helpers.assert_eq(world.logged("Agent triage unreadable"), false)
		end)
	end)

	helpers.it("System 2 reads the sentence as typing, silently, then offers its actions", function()
		with_engine({ mode = "auto" }, function(world)
			reach_system2(world)
			local chat = world.system2.chats[1]
			helpers.assert_eq(chat.messages[1].content, Agent.system2_prompt(world.config, { source = "typing",
				app = "Mail", window = "Re: devis", now = "now-77", weekday = "Tuesday", timezone = "Europe/Paris",
				language = "de", tools = world.tools }))
			helpers.assert_eq(chat.messages[2].content, Agent.system2_user_text(world.config, SENTENCE))
			helpers.assert_eq(chat.model, "smart")
			helpers.assert_nil(world.shown)
			helpers.assert_eq(world.engine.is_predicting(), false)
			chat.on_done(MAIL)
			helpers.assert_eq(world.offered(), "llm.agent.label.mail=Devis")
			helpers.assert_eq(world.shown.meta.loading, false)
			helpers.assert_eq(world.shown.meta.profile, "<menu.agent.title>")
			helpers.assert_eq(world.shown.meta.model, "smart")
			helpers.assert_eq(world.engine.is_predicting(), false)
			helpers.assert_eq(world.system2.cancels, 0, "its own finished request is not cancelled")
			helpers.assert_eq(#world.notices, 0)
		end)
	end)

	helpers.it("accepting lowers and dismissing raises the threshold of that intent in that application", function()
		for _, accepted in ipairs({ true, false }) do
			with_engine({ mode = "auto" }, function(world)
				reach_system2(world)
				world.system2.chats[1].on_done(MAIL)
				helpers.assert_eq(#world.recorded, 0)
				if accepted then world.engine.accept(1) else world.engine.withdraw() end
				helpers.assert_eq(#world.recorded, 1, "learnt once")
				helpers.assert_eq(world.recorded[1].config, world.config)
				helpers.assert_eq(world.recorded[1].app, "mailer")
				helpers.assert_eq(world.recorded[1].intent, "mail")
				helpers.assert_eq(world.recorded[1].accepted, accepted)
				helpers.assert_eq(#world.runs, accepted and 1 or 0)
			end)
		end
	end)

	helpers.it("a failed, unreadable or empty System 2 answer stays silent", function()
		for index, answer in ipairs({ { nil, "HTTP 500" }, { "no block" }, { "ACTIONS: []" } }) do
			with_engine({ mode = "auto" }, function(world)
				reach_system2(world)
				world.system2.chats[1].on_done(answer[1], answer[2])
				helpers.assert_eq(#world.notices, 0, "case " .. index)
				helpers.assert_nil(world.shown)
				helpers.assert_eq(#world.engine.get_suggestions(), 0)
				helpers.assert_eq(#world.offers, answer[2] and 1 or 0)
				if answer[2] then helpers.assert_eq(world.offers[1].options.automatic, true) end
				helpers.assert_eq(world.logged("Agent answer dropped"), index == 2)
			end)
		end
		with_engine({ mode = "auto" }, function(world)
			reach_system2(world)
			world.paused = true
			world.system2.chats[1].on_done(nil, "HTTP 500")
			helpers.assert_eq(#world.offers, 0)
			helpers.assert_true(world.logged("warn: Agent request failed: HTTP 500"))
		end)
	end)

	helpers.it("a keystroke withdraws the request in flight and makes its answer stale", function()
		with_engine({ mode = "auto" }, function(world)
			world.type(SENTENCE)
			world.pause()
			world.type(SENTENCE .. "!")
			helpers.assert_eq(world.system1.cancels, 1)
			helpers.assert_true(world.logged("Agent request withdrawn (typing)."))
			world.system1.chats[1].on_done(TRIAGE)
			world.system1.chats[1].on_done(nil, "late")
			helpers.assert_eq(#world.thresholds + #world.offers, 0)
			world.type("autre")
			helpers.assert_eq(world.system1.cancels, 1, "nothing is left to withdraw")
		end)
		with_engine({ mode = "auto" }, function(world)
			reach_system2(world)
			world.system2.cancel_result = false
			world.engine.withdraw()
			helpers.assert_eq(world.system2.cancels, 1)
			helpers.assert_eq(world.system1.cancels, 0, "the finished triage is not cancelled")
			helpers.assert_true(world.logged("error: The agent's request could not be withdrawn."))
			world.system2.chats[1].on_done(MAIL)
			world.system2.chats[1].on_done(nil, "late")
			helpers.assert_eq(#world.engine.get_suggestions(), 0)
			helpers.assert_eq(#world.offers, 0)
		end)
	end)

	helpers.it("a shutdown withdraws the request in flight and says so", function()
		with_engine({ mode = "auto" }, function(world)
			world.type(SENTENCE)
			world.pause()
			world.engine.shutdown_runtime()
			helpers.assert_eq(world.system1.cancels, 1)
			helpers.assert_true(world.logged("Agent request withdrawn (runtime shutdown)."))
		end)
	end)

	helpers.it("a finished request is not withdrawn by the next keystroke", function()
		with_engine({ mode = "auto" }, function(world)
			world.type(SENTENCE)
			world.pause()
			world.system1.chats[1].on_done("INTENT: none\nPROBABILITY: 1")
			world.type("a")
			helpers.assert_eq(world.system1.cancels, 0)
			reach_system2(world)
		end)
		with_engine({ mode = "auto" }, function(world)
			reach_system2(world)
			world.system2.chats[1].on_done("ACTIONS: []")
			world.type("a")
			helpers.assert_eq(world.system2.cancels, 0)
			helpers.assert_eq(world.logged("Agent request withdrawn"), false)
		end)
	end)

	helpers.it("an answer after a configuration change or a shutdown changes nothing", function()
		for index, close in ipairs({
			function(world) world.engine.acquire_configuration({ pending = function() return false end }) end,
			function(world) world.engine.shutdown_runtime() end,
		}) do
			with_engine({ mode = "auto" }, function(world)
				world.type(SENTENCE)
				world.pause()
				close(world)
				world.system1.chats[1].on_done(TRIAGE)
				world.system1.chats[1].on_done(nil, "late")
				world.scheduler.test.advance(5)
				helpers.assert_eq(#world.system2.chats + #world.offers + #world.thresholds, 0, "case " .. index)
			end)
			with_engine({ mode = "auto" }, function(world)
				reach_system2(world)
				close(world)
				world.system2.chats[1].on_done(MAIL)
				world.system2.chats[1].on_done(nil, "late")
				helpers.assert_eq(#world.engine.get_suggestions() + #world.offers, 0, "case " .. index)
				helpers.assert_nil(world.shown)
			end)
			with_engine({ mode = "auto" }, function(world)
				world.type(SENTENCE)
				close(world)
				world.pause()
				helpers.assert_eq(#world.system1.chats, 0, "case " .. index)
				helpers.assert_nil(world.checked_app)
			end)
		end
	end)
end)

helpers.describe("engine agent: waiting for a backend and for the screen", function()
	helpers.it("waits the rest of the minimum interval before System 2", function()
		with_engine({ mode = "auto", prefs = { ["llm.trigger.min_request_interval_ms"] = 800 } }, function(world)
			world.type(SENTENCE)
			world.pause()
			world.scheduler.test.advance(0.3)
			world.system1.chats[1].on_done(TRIAGE)
			helpers.assert_eq(#world.system2.chats, 0)
			helpers.assert_true(world.logged("debug: Agent request waits 500 ms"))
			world.scheduler.test.advance(0.49)
			helpers.assert_eq(#world.system2.chats, 0)
			world.scheduler.test.advance(0.02)
			helpers.assert_eq(#world.system2.chats, 1)
			helpers.assert_eq(world.scheduler.activeCount(), 0)
		end)
	end)

	helpers.it("waits even the last millisecond, or less, of the interval", function()
		for remaining, shown in pairs({ [1] = 1, [0.5] = 0 }) do
			with_engine({ mode = "auto" }, function(world)
				world.clock = 1000
				world.type(SENTENCE)
				world.pause()
				world.clock = 1500 - remaining
				world.system1.chats[1].on_done(TRIAGE)
				helpers.assert_eq(#world.system2.chats, 0, tostring(remaining))
				local _, timer = next(world.scheduler.pending)
				helpers.assert_eq(timer.at, world.scheduler.now + remaining / 1000)
				helpers.assert_true(world.logged("Agent request waits " .. shown .. " ms"))
			end)
		end
		with_engine({ mode = "auto" }, function(world)
			world.clock = 1000
			world.type(SENTENCE)
			world.pause()
			world.clock = 1500
			world.system1.chats[1].on_done(TRIAGE)
			helpers.assert_eq(#world.system2.chats, 1, "the interval is over")
		end)
	end)

	helpers.it("a change made while the backend tells it is busy ends the wait at once", function()
		for index, close in ipairs({
			function(world) world.engine.acquire_configuration({ pending = function() return false end }) end,
			function(world) world.engine.shutdown_runtime() end, function(world) world.engine.withdraw() end,
		}) do
			with_engine({ mode = "auto" }, function(world)
				world.system1.busy = true
				world.system1.on_busy = function() close(world) end
				world.type(SENTENCE)
				world.pause()
				helpers.assert_eq(world.scheduler.activeCount(), 0, "case " .. index)
				helpers.assert_eq(world.logged("Agent triage waits"), false)
			end)
		end
	end)

	helpers.it("System 2's request starts the next interval", function()
		with_engine({ mode = "auto", prefs = { ["llm.trigger.min_request_interval_ms"] = 3000 } }, function(world)
			world.type(SENTENCE)
			world.pause()
			world.system1.chats[1].on_done("INTENT: none\nPROBABILITY: 1")
			world.type(SENTENCE .. " midi")
			world.pause()
			helpers.assert_eq(#world.system1.chats, 1, "the triage waits its turn")
			helpers.assert_true(world.logged("debug: Agent triage waits 2100 ms"))
			world.scheduler.test.advance(2.11)
			helpers.assert_eq(#world.system1.chats, 2)
		end)
	end)

	helpers.it("waits while its backend is busy, at least the interval and the recheck delay", function()
		local recheck = require("core.timing.engine.timings").ms("llm", "backend_busy_recheck_ms")
		for _, interval in ipairs({ 0, recheck * 3 }) do
			with_engine({ mode = "auto", prefs = { ["llm.trigger.min_request_interval_ms"] = interval } }, function(world)
				world.system1.busy = true
				world.type(SENTENCE)
				world.pause()
				helpers.assert_eq(#world.system1.chats, 0)
				helpers.assert_true(world.logged(string.format("debug: Agent triage waits %d ms", math.max(interval, recheck))))
				world.scheduler.test.advance(math.max(interval, recheck) / 1000)
				helpers.assert_eq(#world.system1.chats, 0, "still busy")
				helpers.assert_eq(world.scheduler.activeCount(), 1)
				world.system1.busy = false
				world.scheduler.test.advance(math.max(interval, recheck) / 1000)
				helpers.assert_eq(#world.system1.chats, 1)
			end)
		end
	end)

	helpers.it("a module that cannot tell whether it is busy is asked at once", function()
		with_engine({ mode = "auto" }, function(world)
			world.system1.is_active = nil
			world.type(SENTENCE)
			world.pause()
			helpers.assert_eq(#world.system1.chats, 1)
		end)
	end)

	helpers.it("a keystroke or a configuration change ends the wait", function()
		with_engine({ mode = "auto" }, function(world)
			world.system1.busy = true
			world.type(SENTENCE)
			world.pause()
			helpers.assert_eq(world.scheduler.activeCount(), 1)
			world.engine.withdraw()
			helpers.assert_eq(world.scheduler.activeCount(), 0)
			world.system1.busy = false
			world.scheduler.test.advance(10)
			helpers.assert_eq(#world.system1.chats, 0)
		end)
		for index, close in ipairs({
			function(world) world.engine.acquire_configuration({ pending = function() return false end }) end,
			function(world) world.engine.shutdown_runtime() end,
		}) do
			with_engine({ mode = "auto" }, function(world)
				world.system1.busy = true
				world.type(SENTENCE)
				world.pause()
				close(world)
				world.system1.busy = false
				world.scheduler.test.advance(10)
				helpers.assert_eq(#world.system1.chats, 0, "case " .. index)
			end)
		end
	end)

	helpers.it("a wait that cannot be armed is dropped and says so", function()
		for index, after in ipairs({
			function() return nil end, function() return { armed = false } end,
			function(_, fn) fn(); return { armed = true } end, function() return "handle" end,
		}) do
			with_engine({ mode = "auto" }, function(world)
				world.system1.busy = true
				world.type(SENTENCE)
				world.scheduler.after = after
				world.pause()
				helpers.assert_true(world.logged("error: Agent triage could not wait for its backend"), "case " .. index)
				helpers.assert_eq(#world.system1.chats, 0)
			end)
		end
		with_engine({ mode = "auto" }, function(world)
			local handle, cancelled = { armed = false }, {}
			world.system1.busy = true
			world.type(SENTENCE)
			world.scheduler.after = function() return handle end
			world.scheduler.cancel = function(timer) cancelled[#cancelled + 1] = timer; return true end
			world.pause()
			helpers.assert_eq(#cancelled, 1)
			helpers.assert_eq(cancelled[1], handle, "the unusable timer is retired")
		end)
	end)

	helpers.it("a stale wait neither sends nor discards the newer one", function()
		with_engine({ mode = "auto" }, function(world)
			world.system1.busy = true
			world.type(SENTENCE)
			world.pause()
			local _, old = next(world.scheduler.pending)
			world.type(SENTENCE .. " midi")
			local _, newer = next(world.scheduler.pending)
			world.system1.busy = false
			local late = 0
			world.scheduler.cancel = function(timer) if timer == old then late = late + 1 end return true end
			old.fn()
			helpers.assert_eq(#world.system1.chats, 0)
			helpers.assert_eq(newer.armed, true)
			helpers.assert_eq(late, 1, "the late timer is retired")
			world.pause()
			helpers.assert_eq(#world.system1.chats, 1)
			newer.fn()
			helpers.assert_eq(#world.system1.chats, 1, "a timer that already fired asks nothing")
		end)
	end)

	helpers.it("another offer on screen stops the triage, its request and its answer", function()
		-- A manual agent offer fills the screen at three moments of the automatic flow.
		with_engine({ mode = "auto" }, function(world)
			world.type(SENTENCE)
			world.engine.agent_selection()
			world.pause()
			helpers.assert_eq(#world.system1.chats, 0, "while a manual request runs")
		end)
		with_engine({ mode = "auto" }, function(world)
			world.type(SENTENCE)
			world.engine.agent_selection()
			world.system2.chats[1].on_done(MAIL)
			world.pause()
			helpers.assert_eq(#world.system1.chats, 0, "while its offer is shown")
			helpers.assert_eq(world.offered(), "llm.agent.label.mail=Devis")
		end)
		with_engine({ mode = "auto" }, function(world)
			world.system1.busy = true
			world.type(SENTENCE)
			world.pause()
			world.engine.agent_selection()
			world.system1.busy = false
			world.scheduler.test.advance(5)
			helpers.assert_eq(#world.system1.chats, 0, "a wait that ends under an offer sends nothing")
			helpers.assert_true(world.logged("Agent triage not sent"))
		end)
		with_engine({ mode = "auto" }, function(world)
			world.type(SENTENCE)
			world.pause()
			world.engine.agent_selection()
			world.system1.chats[1].on_done(TRIAGE)
			world.scheduler.test.advance(5)
			helpers.assert_true(world.logged("Agent triage not followed"))
			helpers.assert_eq(world.logged("asking System 2"), false)
			helpers.assert_eq(#world.system2.chats, 1, "only the manual request")
		end)
		with_engine({ mode = "auto" }, function(world)
			world.type(SENTENCE)
			world.pause()
			world.system1.chats[1].on_done(TRIAGE)
			world.engine.agent_selection()
			world.scheduler.test.advance(5)
			helpers.assert_true(world.logged("Agent request not sent"))
			helpers.assert_eq(#world.system2.chats, 1)
		end)
		with_engine({ mode = "auto" }, function(world)
			reach_system2(world)
			world.engine.agent_selection()
			world.system2.chats[1].on_done(MAIL)
			helpers.assert_true(world.logged("Agent actions not shown"))
			helpers.assert_eq(#world.engine.get_suggestions(), 0)
			helpers.assert_eq(world.shown.meta.profile, "<sg_actions.llm_agent_selection>")
		end)
	end)

	helpers.it("the automatic prediction does not stop it, and its actions replace that prediction", function()
		with_engine({ mode = "auto", prefs = { ["llm.models.selected"] = "ollama", ["llm.trigger.debounce_ms"] = 100,
			["llm.trigger.min_request_interval_ms"] = 0, ["llm.profiles.active"] = "basic",
			["llm.profiles.auto_profile_for_model"] = false } }, function(world)
			world.type(SENTENCE .. " ", { app_id = "mailer", focus = "win-1" })
			world.scheduler.test.advance(0.1)
			helpers.assert_true(#world.text.chats > 0, "the automatic prediction asked its own backend")
			helpers.assert_eq(world.engine.is_predicting(), true)
			world.scheduler.test.advance(0.81)
			helpers.assert_eq(#world.system1.chats, 1)
			world.system1.chats[1].on_done(TRIAGE)
			world.scheduler.test.advance(0.1)
			world.system2.chats[1].on_done(MAIL)
			helpers.assert_eq(world.offered(), "llm.agent.label.mail=Devis")
			helpers.assert_true(world.logged("Agent actions replace the automatic prediction."))
			helpers.assert_true(world.text.cancels > 0, "the prediction in flight is withdrawn")
			world.engine.dismiss()
			helpers.assert_eq(world.recorded[1].accepted, false)
		end)
	end)

	helpers.it("a single finished prediction is replaced too", function()
		with_engine({ mode = "auto", prefs = { ["llm.models.selected"] = "ollama", ["llm.trigger.debounce_ms"] = 100,
			["llm.trigger.min_request_interval_ms"] = 0, ["llm.profiles.active"] = "basic",
			["llm.profiles.auto_profile_for_model"] = false, ["llm.profiles.num_predictions"] = 1 } }, function(world)
			world.type(SENTENCE .. " ", { app_id = "mailer", focus = "win-1" })
			world.scheduler.test.advance(0.1)
			world.text.chats[1].on_done("avec Paul demain")
			helpers.assert_eq(#world.engine.get_suggestions(), 1)
			helpers.assert_eq(world.engine.is_predicting(), false)
			world.scheduler.test.advance(0.81)
			world.system1.chats[1].on_done(TRIAGE)
			world.scheduler.test.advance(0.1)
			world.system2.chats[1].on_done(MAIL)
			helpers.assert_true(world.logged("Agent actions replace the automatic prediction."))
			helpers.assert_eq(world.offered(), "llm.agent.label.mail=Devis")
			helpers.assert_eq(world.offer_context.app_id, "mailer", "the metrics know where it was offered")
			helpers.assert_eq(world.offer_context.agent.source, "typing")
		end)
	end)

	helpers.it("without a prediction to replace, nothing is said to be replaced", function()
		with_engine({ mode = "auto" }, function(world)
			reach_system2(world)
			world.system2.chats[1].on_done(MAIL)
			helpers.assert_eq(world.logged("Agent actions replace"), false)
		end)
	end)
end)
