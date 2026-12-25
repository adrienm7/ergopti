--- tests/support/ai/engine/output/agent_world.lua

--- ==============================================================================
--- MODULE: Agent World Of The Prediction Engine
--- DESCRIPTION:
--- The real engine, agent helpers and shipped agent.json over a scripted agent:
--- its settings (mode, systems, excluded apps), chat modules, connectors,
--- learning store and missing-model offer, with the selection, the dialog, the
--- focus and the timers.
--- ==============================================================================

local M = {}

local Core = require("tests.support.ai.engine.output.engine_core")
local Json = require("core.text.engine.json")
local Paths = require("core.fs.engine.paths")

--- An answer of System 2 that proposes one mail.
M.MAIL = 'ACTIONS: [{"type":"mail","subject":"Devis","body":"Bonjour"}]'
--- A sentence long enough to be triaged.
M.SENTENCE = "On se voit jeudi"
--- A triage above the threshold.
M.TRIAGE = "INTENT: mail\nPROBABILITY: 0.8"

--- The shipped agent.json, decoded.
--- @return table config
local function shipped_config()
	local file = assert(io.open(assert(Paths.shared("ai/data/agent.json")), "r"))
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

--- @param opts table
--- @return table world
local function new_state(opts)
	return { notify_result = true, focus = "win-1", buffer = "", paused = false, mode = opts.mode or "action",
		config = shipped_config(), selection = "Envoie le devis", read_result = true, excluded = {},
		tools = { "Devis", "Facture" }, runs = {}, recorded = {}, thresholds = {}, threshold = 0.7, offers = {}, modes = {},
		dialogs = {}, reads = {}, hides = 0, modes_set = {}, window = { app = "Mail", title = "Re: devis" },
		zone = "Europe/Paris", reasons = {} }
end

--- Installs the backends of the menu's own predictions.
local function install_backends(world, opts)
	package.loaded["core.i18n.engine.i18n"] = {
		get_locale = function() return "de" end,
		get = function(key) return key:find("done_", 1, true) and key .. "={1}{9}" or key:find(".label.", 1, true)
			and key .. "={1}" or "<" .. key .. ">" end,
	}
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
	package.loaded["ai.engine.local_servers.warmup"] = { schedule = function() end, stop = function() return true end }
	package.loaded["ai.engine.prediction.vision_request"] = {
		cancel = function() return true end, config = function() return nil end }
end

--- Installs the agent's settings and its two systems.
local function install_agent_settings(world)
	world.system1, world.system2 = chat_module(), chat_module()
	world.targets = {
		system1 = { module = world.system1, target = "t1", model = "fast", kind = "api", backend = "b1", decision = false },
		system2 = { module = world.system2, target = "t2", model = "smart", kind = "api", backend = "b2", decision = false },
	}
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
end

--- Installs what an action runs and what it teaches.
local function install_connectors(world)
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
end

--- The init options that read the user's surroundings.
--- @return table options
local function surroundings(world)
	return {
		focus_id = function() return world.focus end,
		focused_window = function()
			if world.window_fails then error("no window") end
			return world.window
		end,
		-- The dialog answers at once unless the case holds the answer back.
		ask_text = function(title, prompt, on_answer)
			world.dialogs[#world.dialogs + 1] = { title = title, prompt = prompt, answer = on_answer }
			if world.dialog_fails then error("no dialog") end
			if world.dialog_refused then return false end
			if not world.hold_answer then on_answer(world.command) end
			return true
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
	}
end

--- @return table options The engine's init options.
local function options_of(world)
	local options = surroundings(world)
	options.is_paused = function() return world.paused end
	options.context = { text = function() return world.buffer end, replaced = function() end }
	options.notify = function(text) world.notices[#world.notices + 1] = text; return world.notify_result end
	options.overlay = {
		show = function(candidates, meta) world.shown = { candidates = candidates, meta = meta }; return true end,
		hide = function() world.hides = world.hides + 1; world.shown = nil; return true end,
		active_index = function() return world.active end,
	}
	options.privacy_guard = function() if world.on_guard then world.on_guard() end return world.private == true end
	options.on_offer = function(context) world.offer_context = context end
	options.on_agent_mode_change = function(mode)
		world.modes[#world.modes + 1] = mode
		if world.observer_fails then error("observer") end
	end
	return options
end

--- Adds typing and the pause that follows it.
local function add_typing(world)
	--- Types a whole text as one keystroke event.
	function world.type(text, context)
		world.buffer = text
		world.engine.on_char(text:sub(-1), text, context or { app_id = "mailer" })
	end

	--- Lets the agent's typing pause elapse.
	function world.pause() world.scheduler.test.advance(world.config.system1.pause_ms / 1000) end
end

local SPEC = {
	state = new_state,
	preferences = function() return { ["llm.models.selected"] = "api", ["llm.trigger.debounce_ms"] = -1,
		["llm.trigger.min_request_interval_ms"] = 500 } end,
	reloaded = { "ai.engine.settings.navigation_settings" },
	faked = { "ai.engine.settings.profiles", "ai.engine.api.api_ollama", "ai.engine.api.api_remote",
		"ai.engine.settings.api_entries", "ai.engine.settings.agent_settings", "ai.engine.agent.connectors",
		"ai.engine.agent.learning", "ai.engine.ollama.local_model_offer", "ai.engine.local_servers.warmup",
		"ai.engine.prediction.vision_request" },
	installers = { install_backends, install_agent_settings, install_connectors },
	options = options_of,
	finish = add_typing,
}

--- Runs body with a fresh engine over a scripted agent.
--- @param opts table|nil { mode?, prefs?, enabled?, init? (extra or false init options) }
--- @param body function Receives the world.
function M.with_engine(opts, body) Core.run(SPEC, opts, body) end

--- Runs the automatic mode up to System 2's request on the shared sentence.
--- @param world table
function M.reach_system2(world)
	world.type(M.SENTENCE)
	world.pause()
	world.system1.chats[1].on_done(M.TRIAGE)
	world.scheduler.test.advance(1)
end

return M
