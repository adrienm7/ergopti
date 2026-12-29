--- tests/unit/shortcuts/engine/lifecycle/facade_desk.lua

--- ==============================================================================
--- MODULE: Shortcuts Facade Desk
--- DESCRIPTION:
--- Loads the real Shortcuts facade over recording children: every lifecycle
--- call appears in one ordered log, and a case chooses what each call answers
--- or does while it runs.
--- ==============================================================================

local helpers = require("tests.helpers")

local M = {}

local OWNED = {
	"shortcuts.engine", "shortcuts.engine.init", "shortcuts.engine.bindings",
	"shortcuts.engine.layer_wheel", "shortcuts.engine.script_control",
	"shortcuts.engine.timed_pause_owner", "shortcuts.engine.keyboard_shortcuts",
	"shortcuts.engine.sequences", "gestures.engine.actions",
	"platform.input.hotkey_registrar", "platform.input.text_sender",
	"platform.focus.running_application", "core.ui.engine.notifications",
	"core.logger.engine.logger", "core.lifecycle.engine.startup_transaction",
}

local BINDINGS_METHODS = {
	"start", "stop", "pause", "resume_after_pause", "resume_rebind_after_pause",
	"resume_hotkeys_after_pause", "pause_hotkeys_only", "rebind",
	"release_pause_admission", "has_pause_debt",
}
local KEYBOARD_METHODS = {
	"start", "stop", "pause", "resume_after_pause", "release_pause_admission",
}

--- Builds one recording child method.
local function method(desk, key)
	return function(...)
		desk.calls[#desk.calls + 1] = key
		desk.args[key] = { n = select("#", ...), ... }
		local hook = desk.hooks[key]
		if hook then hook(...) end
		local answer = desk.answers[key]
		if answer == "raise" then error("RAISED:" .. key) end
		if answer == "nil" then return nil end
		if answer == nil then return true end
		return answer
	end
end

--- Builds a child exposing the listed methods.
local function child(desk, name, methods)
	local out = {}
	for _, key in ipairs(methods) do out[key] = method(desk, name .. "." .. key) end
	return out
end

--- Runs a scenario over a freshly loaded facade.
--- @param options table|nil `without` lists child methods that do not exist.
--- @param scenario function Receives (facade, desk).
function M.with_facade(options, scenario)
	local desk = { calls = {}, args = {}, answers = {}, hooks = {}, errors = {}, script_paused = false }
	helpers.with_stub_scope(OWNED, function()
		local logger = helpers.make_logger_stub()
		logger.error = function(tag, message, ...)
			desk.errors[#desk.errors + 1] = tag .. ": " .. string.format(message, ...)
		end
		package.loaded["core.logger.engine.logger"] = logger
		local bindings = child(desk, "bindings", BINDINGS_METHODS)
		bindings.DEFAULT_CHATGPT_URL = "https://example.invalid/"
		bindings.is_started = function() return desk.bindings_started == true end
		for _, name in ipairs({ "list_shortcuts", "enable", "disable", "is_enabled", "is_bound",
			"set_wrap_pairs_getter", "set_chatgpt_url", "get_chatgpt_url" }) do
			bindings[name] = function() return name end
		end
		local keyboard = child(desk, "keyboard", KEYBOARD_METHODS)
		keyboard.SLOT_GROUPS = { "group" }
		for _, name in ipairs({ "set_action", "get_action", "get_slot_label", "get_slot_chord",
			"get_assignments", "get_keyboard_group_label", "get_keyboard_group_modifiers_label",
			"available_slots", "assigned_slots", "binding_id", "configure_star_slot" }) do
			keyboard[name] = function() return name end
		end
		local wheel = child(desk, "wheel", { "start", "stop", "pause", "resume", "is_bound" })
		local script = child(desk, "script", { "start", "stop" })
		script.ACTIONS, script.ACTION_LABELS = { "a" }, { "l" }
		script.PAUSE_OWNER_IDS, script.BINDING_PREFIX = { "owner" }, "prefix__"
		script.is_paused = function() return desk.script_paused end
		for _, name in ipairs({ "is_pause_transition_pending", "get_pause_epoch", "register_pause_owner",
			"set_shortcut_action", "get_shortcut_actions", "set_chords_enabled", "chords_enabled",
			"slots", "slot_runs", "hint_slot", "chord_holder", "karabiner_chords",
			"set_on_pause_change", "set_extras", "toggle" }) do
			script[name] = function() return name end
		end
		for _, entry in ipairs(options and options.without or {}) do
			local owner, key = entry:match("^(%a+)%.(.+)$")
			local subject = ({ bindings = bindings, keyboard = keyboard })[owner]
			subject[key] = nil
		end
		desk.children = { bindings = bindings, keyboard = keyboard, wheel = wheel, script = script }
		package.loaded["shortcuts.engine.bindings"] = bindings
		package.loaded["shortcuts.engine.keyboard_shortcuts"] = keyboard
		package.loaded["shortcuts.engine.layer_wheel"] = wheel
		package.loaded["shortcuts.engine.script_control"] = script
		package.loaded["shortcuts.engine.timed_pause_owner"] = {
			install = function(owner) desk.timed_pause_installed_on = owner end,
		}
		local actions = child(desk, "actions", { "resume_after_cleanup", "force_cleanup" })
		actions.get_label = function(action) return "label of " .. action end
		actions.execute_single = function(action, binding) return action .. "@" .. binding end
		package.loaded["gestures.engine.actions"] = actions
		package.loaded["platform.input.hotkey_registrar"] = {
			set_delivery_guard = function(guard) desk.guard = guard end,
		}
		desk.sequences = child(desk, "sequences", { "start", "stop", "set_feature" })
		package.loaded["shortcuts.engine.sequences"] = desk.sequences
		package.loaded["shortcuts.engine"] = nil
		package.loaded["shortcuts.engine.init"] = nil
		scenario(require("shortcuts.engine"), desk)
	end)
end

--- The calls made since the last take, comma-separated.
--- @param desk table
--- @return string
function M.take(desk)
	local text = table.concat(desk.calls, ",")
	desk.calls = {}
	return text
end

--- Whether one logged ERROR holds the text.
--- @return boolean
function M.logged(desk, text)
	for _, line in ipairs(desk.errors) do
		if line:find(text, 1, true) then return true end
	end
	return false
end

return M
