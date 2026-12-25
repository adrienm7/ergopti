--- tests/support/ai/ui/settings_manager_harness.lua

--- ==============================================================================
--- MODULE: LLM Settings Manager Harness
--- DESCRIPTION:
--- Loads the real settings manager over in-memory fakes of its native ports
--- (storage, dialogs, notifications, translation, logger) and records every
--- boundary it reaches, in order, for the settings manager test files.
--- ==============================================================================

local helpers = require("tests.helpers")

local M = {}

local MODULES = {
	"ai.engine",
	"ai.engine.api.mlx",
	"ai.ui.menu.settings_manager",
	"core.fs.adapters.storage",
	"core.i18n.engine.i18n",
	"core.logger.engine.logger",
	"core.ui.engine.dialog_util",
	"core.ui.engine.notifications",
	"menu.engine.manifest_menu",
	"platform.input.keycodes.key_names",
	"settings.engine.value_check",
}

-- Translations that carry placeholders; every other key answers itself.
local TEMPLATES = {
	["menu.settings.reset_instruction"] = " RESET(%s)",
	["menu.settings.delay_prompt"] = "DELAY(%s)",
	["menu.settings.min_interval_prompt"] = "INTERVAL(%s)",
	["menu.llm.server_port_prompt"] = "PORT %s default %s",
	["menu.llm.server_port_title"] = "TITLE %s",
	["menu.settings.never"] = "Never",
}

local DEFAULTS = {
	llm_context_length = 1500,
	llm_debounce = 0.35,
	llm_min_request_interval = 0.5,
	llm_max_words = 20,
	llm_min_words = 4,
	llm_temperature = 0.1,
	llm_nav_modifiers = { "alt" },
	llm_val_modifiers = {},
}

local RUNTIME_SETTERS = {
	"set_llm_debounce", "set_llm_min_request_interval", "set_llm_max_words", "set_llm_min_words",
	"set_llm_temperature", "set_llm_context_length", "set_llm_nav_modifiers", "set_llm_val_modifiers",
}

local function copy(value)
	if type(value) ~= "table" then return value end
	local out = {}
	for k, v in pairs(value) do out[k] = copy(v) end
	return out
end

--- Replaces the logger, translation, dialog, notification and storage ports.
--- @param env table Scenario environment.
--- @param options table Scenario options.
--- @param event function Records a boundary crossing.
--- @param log function Records a log line.
local function fake_ports(env, options, event, log)
	local logger = {
		callback = function(module, label, fn, ...)
			env.modules[module] = true
			env.labels[#env.labels + 1] = label
			return pcall(fn, ...)
		end,
	}
	for _, level in ipairs({ "debug", "info", "warn", "error", "start", "success", "trace", "done" }) do
		logger[level] = function(module, ...)
			env.modules[module] = true
			log(level, ...)
		end
	end
	package.loaded["core.logger.engine.logger"] = logger
	package.loaded["core.i18n.engine.i18n"] = {
		get = options.i18n or function(key) return TEMPLATES[key] or key end,
		section = function() return {} end,
	}
	package.loaded["core.ui.engine.dialog_util"] = {
		text_prompt = function(title, message, default, ok, cancel)
			env.prompts[#env.prompts + 1] = { title = title, message = message, default = default, ok = ok, cancel = cancel }
			if env.behaviour.prompt then return env.behaviour.prompt() end
			return env.button, env.raw
		end,
	}
	package.loaded["core.ui.engine.notifications"] = {
		notify = function(title, body_text, kind)
			env.notes[#env.notes + 1] = { title = title, body = body_text, kind = kind }
			if env.behaviour.notify then return env.behaviour.notify() end
			return true
		end,
	}
	package.loaded["core.fs.adapters.storage"] = {
		-- Returned as stored: a copy would not preserve an array border.
		get = function(key) return env.native[key] end,
		read_exact = function(key)
			event("read", key)
			if env.behaviour.read then return env.behaviour.read(key) end
			return true, copy(env.native[key])
		end,
		set = function(key, value)
			event("set", key)
			if env.behaviour.set then return env.behaviour.set(key, value) end
			env.native[key] = copy(value)
			return true
		end,
		delete_exact = function(key)
			event("delete", key)
			env.deleted[#env.deleted + 1] = key
			if env.behaviour.delete then return env.behaviour.delete(key) end
			env.native[key] = nil
			return true
		end,
	}
	if options.mlx then package.loaded["ai.engine.api.mlx"] = options.mlx end
	if options.manifest_menu then package.loaded["menu.engine.manifest_menu"] = options.manifest_menu end
end

--- Builds the state, keymap and injected dependencies of the manager.
--- @param env table Scenario environment.
--- @param options table Scenario options.
--- @param event function Records a boundary crossing.
local function build_deps(env, options, event)
	env.state = options.state or {
		llm_context_length = 300, llm_debounce = 0.5, llm_min_request_interval = 0.25,
		llm_max_words = 7, llm_min_words = 2, llm_temperature = 0.2,
	}
	env.runtime = options.runtime or copy(env.state)
	env.runtime_calls = {}
	local keymap = {
		get_llm_runtime_setting = function(key)
			if env.behaviour.get_runtime then return env.behaviour.get_runtime(key) end
			return true, copy(env.runtime[key])
		end,
	}
	for _, name in ipairs(RUNTIME_SETTERS) do
		keymap[name] = function(value)
			event(name)
			env.runtime_calls[#env.runtime_calls + 1] = { name = name, value = value }
			if env.behaviour[name] then return env.behaviour[name](value) end
			env.runtime[(name:gsub("^set_", ""))] = copy(value)
		end
	end
	env.keymap = keymap
	env.saves = {}
	env.deps = {
		state = env.state,
		keymap = keymap,
		save_prefs = function()
			event("save")
			env.saves[#env.saves + 1] = copy(env.state)
			if env.behaviour.save then return env.behaviour.save() end
			return true
		end,
		update_menu = function()
			event("menu")
			if env.behaviour.menu then return env.behaviour.menu() end
			return true
		end,
	}
	for k, v in pairs(options.deps or {}) do env.deps[k] = v ~= false and v or nil end
end

--- Runs one scenario over a fresh manager.
--- @param options table|nil state, defaults, keymap, deps, mlx, i18n, manifest_menu, storage.
--- @param body function Receives the environment table.
function M.run(options, body)
	options = options or {}
	helpers.with_fresh_modules(MODULES, function()
		local env = {
			events = {}, logs = {}, labels = {}, modules = {}, prompts = {}, notes = {}, deleted = {},
			native = options.storage or {}, raw = options.raw, button = options.button or "button.ok",
			behaviour = {},
		}
		local function event(...) env.events[#env.events + 1] = table.concat({ ... }, ":") end
		local function log(level, fmt, ...)
			local text = select("#", ...) > 0 and string.format(fmt, ...) or fmt
			env.logs[#env.logs + 1] = level .. " " .. text
		end

		local defaults = copy(DEFAULTS)
		for k, v in pairs(options.defaults or {}) do defaults[k] = v end
		env.defaults = defaults
		package.loaded["ai.engine"] = { DEFAULT_STATE = defaults }

		fake_ports(env, options, event, log)
		build_deps(env, options, event)

		env.module = require("ai.ui.menu.settings_manager")
		env.manager = env.module.new(env.deps)

		--- Whether a log line with this exact level and text was written.
		function env.logged(line)
			for _, entry in ipairs(env.logs) do if entry == line then return true end end
			return false
		end
		function env.clear()
			for _, list in ipairs({ env.events, env.logs, env.labels, env.runtime_calls, env.saves }) do
				for i = #list, 1, -1 do list[i] = nil end
			end
		end
		body(env)
	end)
end

return M
