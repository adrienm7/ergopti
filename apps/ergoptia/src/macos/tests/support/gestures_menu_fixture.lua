--- tests/support/gestures_menu_fixture.lua

--- ==============================================================================
--- MODULE: Gestures Menu Fixture
--- DESCRIPTION:
--- Builds the real gestures menu through the real manifest renderer over a
--- controlled gesture runtime. Every boundary the menu talks to (dialog, picker,
--- deferred work, parameter prompt, logger) records what it receives.
--- ==============================================================================

local helpers = require("tests.helpers")

local M = {}

local OWNED = {
	"gestures.ui.menu.gestures", "gestures.engine", "menu.ui.builder.utils", "menu.ui.builder.accessibility_rows",
	"menu.ui.title_status", "core.ui.engine.dialog_util", "core.ui.engine.window_titles",
	"core.i18n.engine.i18n", "menu.engine.manifest_menu", "menu.engine.renderer",
	"menu.engine.manifest_reader", "shortcuts.ui.action_picker", "shortcuts.ui.menu.utils",
	"core.logger.engine.logger", "core.logger.engine.shim", "core.timing.engine.deferred_work",
	"gestures.ui.conflict_notice", "keyboard.engine.setting_editors", "keyboard.adapters.event_tap_gate",
}

--- Copies a flat table.
local function copy(source)
	local result = {}
	for key, value in pairs(source or {}) do result[key] = value end
	return result
end

--- Resolves a scripted outcome: "false", "nil", "throw", or a committed true.
local function outcome(mode)
	if mode == "throw" then error("scripted refusal") end
	if mode == "nil" then return nil end
	if mode == "false" then return false end
	return true
end

--- Returns a controllable gesture runtime.
--- @param f table Fixture record.
--- @return table runtime
local function make_runtime(f)
	local runtime = {
		DEFAULT_STATE = { gestures = true },
		SG_NAMES = { "none", "static_name" },
		RECOMMENDED_GESTURES = {},
		actions = {}, modes = {}, sensitivities = {}, parameters = {}, specs = {},
		enabled = true, pinch = nil, conflicts = {}, slot_states = {},
		-- outcomes scripted per method, consumed call by call: { "false", "true" }
		script = {},
	}
	local function step(name)
		local queue = runtime.script[name]
		if type(queue) == "table" then return table.remove(queue, 1) or "true" end
		return queue or "true"
	end
	local function record(...) f.calls[#f.calls + 1] = { ... } end
	runtime.enable_all = function() record("enable_all"); runtime.enabled = true; return outcome(step("enable_all")) end
	runtime.disable_all = function() record("disable_all"); runtime.enabled = false; return outcome(step("disable_all")) end
	runtime.is_enabled = function() return runtime.enabled end
	runtime.is_suspended = function() return runtime.suspended == true end
	runtime.set_enabled_under_suspension = function(value)
		record("suspended", value); runtime.enabled = value
		return outcome(step("set_enabled_under_suspension"))
	end
	local function store(kind, field, default)
		runtime["get_" .. kind] = function(slot)
			if runtime.script["get_" .. kind] then
				local mode = step("get_" .. kind)
				if mode == "throw" then error("scripted read refusal") end
				if mode == "nil" then return nil end
			end
			local value = runtime[field][slot]
			if value == nil then return default end
			return value
		end
		runtime["set_" .. kind] = function(slot, value, held)
			record("set_" .. kind, slot, value, held)
			local mode = step("set_" .. kind)
			if mode ~= "ignore" then runtime[field][slot] = value end
			return outcome(mode)
		end
	end
	store("action", "actions", "none")
	store("mode", "modes", "x1")
	store("sensitivity", "sensitivities", 4)
	runtime.begin_click_binding_change = function(slot, previous)
		record("begin_click", slot, previous)
		if step("begin_click_binding_change") ~= "true" then return nil end
		f.token = { slot = slot }
		return f.token
	end
	runtime.finish_click_binding_change = function(token, committed)
		record("finish_click", token, committed)
		return outcome(step("finish_click_binding_change"))
	end
	runtime.get_action_label = function(action) return action and ("label:" .. action) or nil end
	runtime.get_action_parameter = function(slot, action) return runtime.parameters[slot .. "__" .. tostring(action)] or "" end
	runtime.get_action_parameter_spec = function(action) return runtime.specs[action] end
	runtime.on_action_changed = function(slot, action)
		record("on_action_changed", slot, action)
		return runtime.conflict
	end
	runtime.system_slot_state = function(slot) return runtime.slot_states[slot] or "free" end
	runtime.system_gesture_conflicts = function() return runtime.conflicts end
	runtime.system_pinch_enabled = function() return runtime.pinch end
	runtime.open_system_gestures = function(...)
		record("open_system_gestures", ...)
		return outcome(step("open_system_gestures"))
	end
	runtime.refresh_system_gestures = function(callback) record("refresh", callback); return true end
	runtime.set_system_gestures_listener = function(callback) record("listener", callback) end
	runtime.get_sg_names = function() return runtime.names or { "none", "lookup" } end
	return runtime
end

--- Replaces every boundary the menu talks to with a recording one.
--- @param f table Fixture record.
local function install_boundaries(f)
	local logger = helpers.make_logger_stub()
	for _, level in ipairs({ "error", "warn" }) do
		logger[level] = function(module, format, ...)
			f.logs[#f.logs + 1] = { level = level, module = module, text = string.format(format, ...) }
		end
	end
	package.loaded["core.logger.engine.logger"] = logger
	package.loaded["core.logger.engine.shim"] = logger
	package.loaded["core.i18n.engine.i18n"] = {
		get = function(key, argument)
			if f.translations and f.translations[key] then return f.translations[key] end
			if argument ~= nil then return key .. " " .. tostring(argument) end
			return key
		end,
		section = function(key) return "§" .. key end,
		decorate_section = function(value) return value end,
	}
	package.loaded["core.ui.engine.dialog_util"] = {
		block_alert = function(...)
			f.dialogs[#f.dialogs + 1] = { ... }
			return f.reply
		end,
	}
	package.loaded["core.timing.engine.deferred_work"] = { after = function(delay, work, name)
		if f.refuse_deferred then return false end
		f.deferred[#f.deferred + 1] = { delay = delay, work = work, name = name }
		return true
	end }
	package.loaded["shortcuts.ui.action_picker"] = {
		open = function(spec, picked) f.pickers[#f.pickers + 1] = { spec = spec, picked = picked } end,
	}
	package.loaded["shortcuts.ui.menu.utils"] = {
		picker_parameter_fields = function(gestures, items, slot)
			f.fields[#f.fields + 1] = { gestures = gestures, items = items, slot = slot }
			return {
				send_vocabulary = "vocabulary", parameter_strings = "strings", prompt_choices = "choices",
				default_count = 3, vision_choices = "vision", language_choices = "languages",
				edit_current_label = "edit",
			}
		end,
		prompt_action_parameter = function(gestures, slot, action, spec, picked, mutation, transaction)
			f.prompts[#f.prompts + 1] = { gestures = gestures, slot = slot, action = action, spec = spec,
				picked = picked, mutation = mutation, transaction = transaction }
			return f.prompt(mutation)
		end,
	}
	package.loaded["gestures.ui.conflict_notice"] = {
		show = function(conflict) f.notices[#f.notices + 1] = conflict; return true end,
	}
	package.loaded["menu.ui.builder.utils"] = {}
end

--- Returns the menu context whose ports record into `f`.
--- @param f table Fixture record.
--- @param options table Scenario options.
--- @return table ctx
local function make_context(f, options)
	local ctx = {
		gestures = f.runtime, state = f.state, paused = options.paused == true,
		updateMenu = function() f.updates = f.updates + 1 end,
		save_prefs = function()
			f.saves = f.saves + 1
			local mode = f.save_mode
			if type(mode) == "table" then mode = table.remove(mode, 1) end
			return outcome(mode or "true")
		end,
		notify_feature = function(label, value) f.notified[#f.notified + 1] = { label, value } end,
		apply_gesture_scope = function(mode)
			f.scopes[#f.scopes + 1] = mode
			return f.scope_result == nil and true or f.scope_result
		end,
		commit_program_parameter = function() end,
	}
	if options.context then options.context(ctx) end
	return ctx
end

--- Runs one scenario over a freshly loaded menu module.
--- @param options table|nil { state, paused, setup(runtime, f), no_receiver }.
--- @param body function Receives the fixture.
function M.run(options, body)
	options = options or {}
	helpers.with_stub_scope(OWNED, function()
		for _, name in ipairs(OWNED) do package.loaded[name] = nil end
		local f = {
			calls = {}, logs = {}, dialogs = {}, deferred = {}, pickers = {}, prompts = {}, fields = {},
			notices = {}, updates = 0, saves = 0, notified = {}, scopes = {}, replies = {},
		}
		install_boundaries(f)

		f.runtime = make_runtime(f)
		package.loaded["gestures.engine"] = f.runtime
		f.state = options.state or { gestures = true }
		if options.setup then options.setup(f.runtime, f) end

		f.ctx = make_context(f, options)

		f.menu = require("gestures.ui.menu.gestures")
		f.build = function()
			f.item = f.menu.build(f.ctx)
			return f.item
		end
		body(f)
	end)
end

--- Returns the first row of a tree (depth first) whose title is exactly `title`.
function M.find(rows, title)
	for _, row in ipairs(rows or {}) do
		if row.title == title then return row end
		local nested = M.find(row.menu, title)
		if nested then return nested end
	end
	return nil
end

--- Returns the row of the gesture slot `slot` (its title begins with the slot key).
function M.slot_row(rows, slot)
	local prefix = "gesture.slots." .. slot
	for _, row in ipairs(rows or {}) do
		local title = type(row.title) == "string" and row.title or ""
		if title:sub(1, #prefix) == prefix and title:sub(#prefix + 1, #prefix + 1):match("[ :]") then return row end
	end
	return nil
end

--- Returns the errors and warnings whose text holds `fragment`.
function M.logged(f, fragment)
	local found = {}
	for _, entry in ipairs(f.logs) do
		if entry.text:find(fragment, 1, true) then found[#found + 1] = entry end
	end
	return found
end

--- Returns the recorded runtime calls of one name.
function M.calls(f, name)
	local found = {}
	for _, call in ipairs(f.calls) do
		if call[1] == name then found[#found + 1] = call end
	end
	return found
end

M.copy = copy

return M
