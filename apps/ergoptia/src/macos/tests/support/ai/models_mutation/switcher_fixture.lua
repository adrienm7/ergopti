--- tests/support/ai/models_mutation/switcher_fixture.lua

--- ==============================================================================
--- MODULE: Model Switcher Boundary Fixture
--- DESCRIPTION:
--- Builds one real model switcher around recording collaborators, so a test can
--- read every boundary the switcher crossed, in order and with its arguments.
---
--- FEATURES & RATIONALE:
--- 1. Ordered journal: `calls` holds the collaborator calls, `logs` the log
---    lines. Preference saves and menu redraws record the identity they saw, so
---    an order mistake between a mutation and its publication shows.
--- 2. Scripted refusals: `script(name, outcomes)` replaces the next outcomes of
---    one boundary by a value, `Fixture.NIL`, `Fixture.THROW` or `Fixture.OK`
---    (the default outcome).
--- 3. Real arities: the guarded callback, the timer scheduler, the lock registry
---    and the pause coordinator answer with the arity of the production modules.
--- ==============================================================================

local helpers = require("tests.helpers")

local M = {}

M.NIL = {}
M.THROW = {}
M.OK = {}

local STUBBED_MODULES = {
	"core.logger.engine.logger",
	"core.i18n.engine.i18n",
	"core.ui.engine.dialog_util",
	"core.ui.engine.notifications",
	"core.events.timer_scheduler",
	"ai.engine",
	"ai.ui.menu.profile_label",
	"ai.ui.menu.prediction_lock_registry",
	"ai.ui.menu.models.switcher",
}

-- Locale strings the switcher formats, with the placeholders they receive.
local FORMATTED_KEYS = {
	["menu.llm.profile_power_warning"]  = " %s|%s",
	["menu.llm.power_moe"]              = " %s/%s",
	["menu.llm.power_dense"]            = " %s",
	["menu.llm.profile_change_msg"]     = " %s|%s|%s|%s",
	["menu.llm.profile_already_ok_msg"] = " %s|%s|%s|%s",
}





-- ==================================
-- ==================================
-- ======= 1/ Journal Records =======
-- ==================================
-- ==================================

--- Renders one recorded argument.
--- @param fx table Fixture instance.
--- @param value any Argument.
--- @return string text Stable text.
local function render(fx, value)
	if type(value) == "string" then return '"' .. value .. '"' end
	if type(value) == "table" and fx.names[value] then return fx.names[value] end
	if type(value) == "function" then return "<function>" end
	if type(value) ~= "table" then return tostring(value) end
	local parts = {}
	for key, item in pairs(value) do parts[#parts + 1] = tostring(key) .. "=" .. render(fx, item) end
	table.sort(parts)
	return "{" .. table.concat(parts, ", ") .. "}"
end

--- Records one call, then answers with its scripted or default outcome.
--- @param fx table Fixture instance.
--- @param name string Boundary name.
--- @param default function Default behaviour.
--- @param ... any Call arguments.
--- @return any ... Outcome of the boundary.
local function cross(fx, name, default, ...)
	local parts = {}
	for index = 1, select("#", ...) do parts[index] = render(fx, (select(index, ...))) end
	fx.calls[#fx.calls + 1] = name .. "(" .. table.concat(parts, ", ") .. ")"
	return fx.answer(name, default, ...)
end

--- Renders the identity a preference save or a menu redraw publishes.
--- @param state table Shared preference state.
--- @return string text Model, power, per-backend models and profile.
local function identity(state)
	return string.format("%s/%s/%s/%s/%s", tostring(state.llm_model), tostring(state.llm_model_power),
		tostring(state.llm_model_mlx), tostring(state.llm_model_ollama), tostring(state.llm_active_profile))
end





-- =======================================
-- =======================================
-- ======= 2/ Collaborator Doubles =======
-- =======================================
-- =======================================

--- Builds the logger double: the guarded callback logs like the real one.
--- @param fx table Fixture instance.
--- @return table logger
local function build_logger(fx)
	local logger = helpers.make_logger_stub()
	local function record(level)
		return function(module_name, message, ...)
			local text = select("#", ...) > 0 and string.format(message, ...) or message
			local prefix = module_name == "model_switcher" and "" or "[" .. tostring(module_name) .. "] "
			-- A raised error reads as its first line; the text after its trace stays.
			fx.logs[#fx.logs + 1] = level .. " " .. prefix .. text:gsub("\nstack traceback:.*: in %?", "")
		end
	end
	for _, level in ipairs({ "debug", "info", "warn", "error" }) do logger[level] = record(level:upper()) end
	logger.callback = function(module_name, label, callback, ...)
		if fx.guard_raises == label then error("guard down", 0) end
		if type(callback) ~= "function" then
			logger.error(module_name, "Callback '%s' is not callable.", tostring(label))
			return false, "not callable"
		end
		local results = table.pack(xpcall(callback, debug.traceback, ...))
		if not results[1] then
			logger.error(module_name, "Callback '%s' raised: %s", tostring(label), tostring(results[2]))
		end
		return table.unpack(results, 1, results.n)
	end
	return logger
end

--- Builds the timer scheduler double with the handle life cycle of the real one.
--- @param fx table Fixture instance.
--- @return table scheduler
local function build_scheduler(fx)
	return {
		after = function(delay, callback)
			local handle = { timer = {}, fire = callback }
			fx.names[handle] = "<timer " .. (#fx.timers + 1) .. ">"
			fx.timers[#fx.timers + 1] = handle
			return cross(fx, "timer.after", function() return handle, true end, delay, callback)
		end,
		cancel = function(handle)
			return cross(fx, "timer.cancel", function()
				handle.timer = nil
				return true
			end, handle)
		end,
		onSettled = function(handle, observer)
			return cross(fx, "timer.onSettled", function()
				handle.observer = observer
				return true
			end, handle, observer)
		end,
	}
end

--- Builds the prediction-lock registry double.
--- @param fx table Fixture instance.
--- @return table locks
local function build_locks(fx)
	local function operation(name)
		return function(id)
			if fx.lease == nil and type(id) == "table" then
				fx.lease = id
				fx.names[id] = "<lease>"
			end
			return cross(fx, "locks." .. name, function() return true end, id)
		end
	end
	return {
		acquire = operation("acquire"),
		ensure_locked = operation("ensure_locked"),
		release = operation("release"),
	}
end

--- Builds the models manager double.
--- @param fx table Fixture instance.
--- @return table manager
local function build_manager(fx)
	return {
		create_requirement_owner = function(...)
			return cross(fx, "create_requirement_owner", function() return fx.requirement_owner end, ...)
		end,
		pause_requirements = function(...)
			return cross(fx, "pause_requirements", function() return true end, ...)
		end,
		check_requirements = function(model, on_ok, on_fail, opts)
			fx.probes[#fx.probes + 1] = { model = model, ok = on_ok, fail = on_fail, opts = opts }
			return cross(fx, "check_requirements", function() return true end, model, opts)
		end,
		get_presets = function() return fx.answer("get_presets", function() return fx.presets end) end,
		get_model_info = function(name)
			return fx.answer("get_model_info", function() return fx.infos[name] end, name)
		end,
		get_actual_model_name = function(name)
			return fx.answer("get_actual_model_name", function() return "actual:" .. tostring(name) end, name)
		end,
	}
end





-- ===============================
-- ===============================
-- ======= 3/ Construction =======
-- ===============================
-- ===============================

--- Builds the instance record: the scripted world and the preference state.
--- @param overrides table|nil State overrides; `Fixture.NIL` clears one.
--- @return table fx
local function build_instance(overrides)
	local fx = {
		calls = {}, logs = {}, probes = {}, timers = {}, names = {}, scripts = {},
		infos = {}, presets = {}, runtime_profile = "basic",
		paused = false, epoch = 7, running = true,
		requirement_owner = {},
		state = {
			llm_enabled = true, llm_backend = "ollama", llm_num_predictions = 1,
			llm_model = "old", llm_model_power = 1, llm_model_mlx = "old-mlx",
			llm_model_ollama = "old-ollama", llm_active_profile = "basic",
			llm_auto_profile_for_model = false,
		},
	}
	fx.names[fx.requirement_owner] = "<owner>"
	fx.names[fx.state] = "<state>"
	for key, value in pairs(overrides or {}) do
		if value == M.NIL then value = nil end
		fx.state[key] = value
	end
	return fx
end

--- Gives the instance its scripting methods.
--- @param fx table Fixture instance.
local function attach_scripts(fx)
	--- Replaces the next outcomes of one boundary, in order.
	--- @param name string Boundary name.
	--- @param outcomes table Values, functions, Fixture.NIL, Fixture.THROW or Fixture.OK.
	function fx.script(name, outcomes)
		fx.scripts[name] = { next = 1, outcomes = outcomes }
	end

	--- Answers one boundary with its next scripted outcome, or by default.
	function fx.answer(name, default, ...)
		local script = fx.scripts[name]
		local outcome = script and script.outcomes[script.next]
		if script then script.next = script.next + 1 end
		if outcome == nil or outcome == M.OK then return default(...) end
		if outcome == M.THROW then error(name .. " down", 0) end
		if outcome == M.NIL then return nil end
		if type(outcome) == "function" then return outcome(default, ...) end
		return outcome
	end
end

--- Gives the instance its journal assertions.
--- @param fx table Fixture instance.
local function attach_journal(fx)
	--- Asserts the calls crossed since the last read, then clears them.
	--- @param expected table Ordered call texts.
	function fx.expect_calls(expected, message)
		local seen = fx.calls
		fx.calls = {}
		helpers.assert_eq(table.concat(seen, "\n"), table.concat(expected, "\n"), message)
	end

	--- Asserts the log lines written since the last read, then clears them.
	--- @param expected table Ordered log lines.
	function fx.expect_logs(expected, message)
		local seen = fx.logs
		fx.logs = {}
		helpers.assert_eq(table.concat(seen, "\n"), table.concat(expected, "\n"), message)
	end

	--- Forgets the journal of a preparation step.
	function fx.clear()
		fx.calls = {}
		fx.logs = {}
	end

	--- Asserts the published identity: model/power/mlx/ollama/profile.
	--- @param expected string Identity text.
	function fx.expect_identity(expected)
		helpers.assert_eq(identity(fx.state), expected)
	end
end

--- Builds a double that journals each call and answers true by default.
--- @param fx table Fixture instance.
--- @param name string Boundary name.
--- @return function boundary
local function accepting(fx, name)
	return function(...) return cross(fx, name, function() return true end, ...) end
end

--- Builds a boundary that journals the identity it publishes.
--- @param fx table Fixture instance.
--- @param name string "save" or "menu".
--- @return function boundary
local function publishing(fx, name)
	return function()
		fx.calls[#fx.calls + 1] = name .. "[" .. identity(fx.state) .. "]"
		return fx.answer(name, function() return true end)
	end
end

--- Attaches every collaborator double.
--- @param fx table Fixture instance.
local function attach_collaborators(fx)
	fx.scheduler = build_scheduler(fx)
	fx.locks = build_locks(fx)
	fx.manager = build_manager(fx)
	fx.engine = {
		DEFAULT_STATE = { llm_num_predictions = 4 },
		get_active_profile = function()
			return fx.answer("get_active_profile", function() return { id = fx.runtime_profile } end)
		end,
		set_active_profile = function(...)
			return cross(fx, "set_active_profile", function(id)
				fx.runtime_profile = id
				return true
			end, ...)
		end,
	}
	fx.keymap = {
		set_llm_enabled = function() return true end,
		set_llm_model = accepting(fx, "set_llm_model"),
		set_llm_display_model_name = accepting(fx, "set_llm_display_model_name"),
	}
	fx.names[fx.keymap] = "<keymap>"
	fx.control = {
		is_paused = function() return fx.answer("is_paused", function() return fx.paused end) end,
		register_pause_owner = function(name, owner)
			fx.owner = owner
			fx.names[owner] = "<pause owner>"
			return cross(fx, "register_pause_owner", function() return true end, name, owner)
		end,
	}
end

--- Builds the context the menu hands to the switcher.
--- @param fx table Fixture instance.
--- @return table ctx
local function build_context(fx)
	return {
		state = fx.state,
		models_mgr = fx.manager,
		keymap = fx.keymap,
		script_control = fx.control,
		prediction_locks = fx.locks,
		save_prefs = publishing(fx, "save"),
		update_menu = publishing(fx, "menu"),
		runtime_gate = function() return fx.answer("runtime_gate", function() return fx.running end) end,
		pause_epoch = function() return fx.epoch end,
		profile_mutation_gate = function(capability)
			fx.capability = capability
			if type(capability) == "table" then fx.names[capability] = "<recovery capability>" end
			return cross(fx, "profile_gate", function() return true end, capability)
		end,
	}
end

--- Installs the module doubles the switcher captures when it loads.
--- @param fx table Fixture instance.
local function install_modules(fx)
	local loaded = package.loaded
	loaded["core.logger.engine.logger"] = build_logger(fx)
	loaded["core.i18n.engine.i18n"] = {
		get = function(key)
			return fx.answer("i18n", function() return "t(" .. key .. ")" .. (FORMATTED_KEYS[key] or "") end)
		end,
	}
	loaded["core.ui.engine.dialog_util"] = {
		block_alert = function(...)
			return cross(fx, "block_alert", function() return "t(button.confirm)" end, ...)
		end,
	}
	loaded["core.ui.engine.notifications"] = { notify = accepting(fx, "notify") }
	loaded["core.events.timer_scheduler"] = fx.scheduler
	loaded["ai.engine"] = fx.engine
	loaded["ai.ui.menu.profile_label"] = {
		format = function(label, count) return label .. "x" .. tostring(count) end,
	}
	loaded["ai.ui.menu.prediction_lock_registry"] = {
		new = function(...) return cross(fx, "PredictionLockRegistry.new", function() return fx.locks end, ...) end,
	}
end

--- Builds one switcher and its journal.
--- @param options table|nil Fields: `state` overrides (use Fixture.NIL to clear
---   one), `ctx` a function that edits the context before construction,
---   `before` a function that scripts the fixture before construction.
--- @return table fx Fixture with `switcher`, `state`, `calls`, `logs`, `script`.
function M.new(options)
	options = options or {}
	local fx = build_instance(options.state)
	attach_scripts(fx)
	attach_journal(fx)
	attach_collaborators(fx)
	fx.ctx = build_context(fx)
	if options.ctx then options.ctx(fx.ctx, fx) end
	if options.before then options.before(fx) end
	helpers.with_fresh_modules(STUBBED_MODULES, function()
		install_modules(fx)
		fx.switcher = require("ai.ui.menu.models.switcher").new(fx.ctx)
	end)
	return fx
end

--- Builds a continuation that records its name and arguments.
--- @param seen table Receives one text per call.
--- @param name string Continuation name.
--- @param answer any Result, true when nil; `Fixture.THROW` raises.
--- @return function continuation
function M.recorder(seen, name, answer)
	return function(...)
		local parts = { name }
		for index = 1, select("#", ...) do parts[#parts + 1] = tostring((select(index, ...))) end
		seen[#seen + 1] = table.concat(parts, " ")
		if answer == M.THROW then error(name .. " down", 0) end
		if answer == nil then return true end
		return answer
	end
end

--- Builds one switcher and forgets its construction journal.
--- @param options table|nil See `new`.
--- @return table fx
function M.ready(options)
	local fx = M.new(options)
	fx.clear()
	return fx
end

return M
