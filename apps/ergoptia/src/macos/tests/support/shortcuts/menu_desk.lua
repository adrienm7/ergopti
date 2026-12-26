--- tests/support/shortcuts/menu_desk.lua

--- ==============================================================================
--- MODULE: Shortcuts Submenu Desk
--- DESCRIPTION:
--- Builds shortcuts/ui/menu/shortcuts.lua over owners that answer from memory.
--- The declared templates and the parent row are the real shared renderer's;
--- only the whole-menu build is captured, so a case reads the commands, the
--- state getters and the row providers the module hands the renderer.
--- ==============================================================================

local helpers = require("tests.helpers")

local M = {}

local STUBBED = {
	"shortcuts.ui.menu.shortcuts", "shortcuts.engine", "shortcuts.engine.actions.text",
	"shortcuts.engine.actions.parameter_label", "shortcuts.engine.personal_features",
	"shortcuts.engine.menu_counts", "shortcuts.ui.menu.utils", "shortcuts.ui.script_action_picker",
	"shortcuts.ui.menu.user_workflows", "shortcuts.ui.sequences_editor",
	"menu.ui.builder.utils", "menu.ui.builder.accessibility_rows", "menu.ui.script_chord_labels",
	"menu.engine.manifest_menu", "keyboard.engine.setting_editors", "keyboard.ui.menu_caps_word",
	"layouts.ui.menu.keyboard_slots", "tap_hold.ui.menu_tap_keys", "tap_hold.ui.menu_tap_holds",
	"core.logger.engine.logger", "core.i18n.engine.i18n", "core.ui.engine.dialog_util",
	"metrics.engine.perf.phase_stats",
}

local function copy(value)
	if type(value) ~= "table" then return value end
	local out = {}
	for key, child in pairs(value) do out[key] = copy(child) end
	return out
end

--- A logger that keeps warnings and errors.
local function recording_logger(world)
	local logger = helpers.make_logger_stub()
	for _, level in ipairs({ "warn", "error" }) do
		logger[level] = function(tag, message, ...)
			world.logged[#world.logged + 1] = level .. ": " .. string.format(message, ...) .. " [" .. tag .. "]"
		end
	end
	return logger
end

local function translator()
	return {
		get = function(key)
			if key == "common.label_value" then return "{1}: {2}" end
			return "T:" .. key
		end,
		format = function(key) return key end,
		section = function(key) return "S:" .. key end,
		decorate_section = function(label) return label end,
	}
end

--- The wrap catalogue: a named family and an unnamed one.
local function wrap_groups()
	return {
		{ i18n = "group.brackets", pairs = { { left = "(", right = ")" }, { left = "[", right = "]" } } },
		{ pairs = { { left = "*", right = "*" } } },
	}
end

--- The dialogs: each prompt answers from its queue and is recorded.
local function dialogs(world)
	local function answer(kind, ...)
		world.prompts[#world.prompts + 1] = { kind = kind, ... }
		local queued = table.remove(world.answers, 1)
		assert(queued, "unexpected " .. kind .. " prompt")
		if queued.raise then error(queued.raise, 0) end
		return table.unpack(queued, 1, 2)
	end
	return {
		symbol_prompt = function(...) return answer("symbol", ...) end,
		text_prompt = function(...) return answer("text", ...) end,
		block_alert = function(...) world.alerts[#world.alerts + 1] = { ... } end,
	}
end

--- The shortcut lifecycle owner: `refuse[name]` spoils one answer.
local function lifecycle(world)
	local function act(name, ...)
		world.calls[#world.calls + 1] = { name, ... }
		local refusal = world.refuse[name]
		if type(refusal) == "number" then
			world.refuse[name] = refusal > 1 and refusal - 1 or nil
		end
		return not refusal
	end
	return {
		DEFAULT_STATE = { chatgpt_url = "https://default.test", shortcuts = true },
		list_shortcuts = function() return world.listed end,
		is_enabled = function(id) return world.enabled[id] end,
		enable = function(id)
			local ok = act("enable", id)
			if ok then world.enabled[id] = true end
			return ok
		end,
		disable = function(id)
			local ok = act("disable", id)
			if ok then world.enabled[id] = false end
			return ok
		end,
		pause_bindings = function(claim) return act("pause", claim) end,
		resume_bindings = function(claim) return act("resume", claim) end,
		set_feature_intent_under_pause = function(enabled) return act("intent", enabled) end,
		set_wrap_pairs_getter = function(getter) world.wrap_getter = getter end,
	}
end

local function install_menu_owners(world)
	local actual = require("menu.engine.manifest_menu")
	package.loaded["menu.engine.manifest_menu"] = {
		group_receiver = function(...)
			if world.no_parent then return nil end
			return actual.group_receiver(...)
		end,
		template_rows = function(key, ...)
			if world.missing_frame == key then return nil end
			return actual.template_rows(key, ...)
		end,
		status_rows = function(...) return { { label = table.concat({ ... }, "/") } } end,
		build = function(key, category, dynamic, groups, context, providers)
			world.built[key] = { category = category, dynamic = dynamic, groups = groups,
				ctx = context, providers = providers }
			return { { title = "built " .. key } }
		end,
	}
	package.loaded["menu.ui.builder.accessibility_rows"] = {
		provider = function(menu, id) return function() return { { label = menu .. "/" .. id } } end end,
		decorate = function(item) world.decorated = item; return item end,
	}
	package.loaded["menu.ui.builder.utils"] = {
		rows_from_menu = function(items)
			if world.refuse.external_rows then return nil end
			local rows = {}
			for index, item in ipairs(items) do rows[index] = { label = item.label, items = item.items } end
			return rows
		end,
	}
end

local function install_features(world)
	package.loaded["layouts.ui.menu.keyboard_slots"] = {
		provide_rows = function(ctx, disabled, leading)
			world.slots = { ctx = ctx, disabled = disabled, leading = leading }
			return { "slot rows" }
		end,
	}
	package.loaded["tap_hold.ui.menu_tap_keys"] = {
		provide_rows = function(ctx, disabled)
			world.tap_rows = { ctx = ctx, disabled = disabled }
			return { "tap rows" }
		end,
	}
	package.loaded["tap_hold.ui.menu_tap_holds"] = {
		build_key_combinations = function(ctx) return { "combinations", ctx } end,
	}
	package.loaded["keyboard.ui.menu_caps_word"] = {
		build = function(ctx) return { "caps", ctx } end,
		enabled_count = function() return 4 end,
	}
	package.loaded["shortcuts.ui.menu.user_workflows"] = { open = function() return "workflows opened" end }
	package.loaded["shortcuts.ui.sequences_editor"] = { open = function() return "sequences opened" end }
	package.loaded["shortcuts.ui.menu.utils"] = {}
	package.loaded["shortcuts.ui.script_action_picker"] = {
		open = function(ctx, control, slot, label) world.picked = { ctx, control, slot, label } end,
	}
	package.loaded["keyboard.engine.setting_editors"] = {
		offer = function(setting, open) world.offered[#world.offered + 1] = { setting = setting, open = open } end,
	}
	package.loaded["menu.ui.script_chord_labels"] = {
		label = function(slot, holder) return holder .. "+" .. slot end,
	}
end

local function install(world)
	package.loaded["core.logger.engine.logger"] = recording_logger(world)
	package.loaded["core.i18n.engine.i18n"] = translator()
	package.loaded["core.ui.engine.dialog_util"] = dialogs(world)
	package.loaded["shortcuts.engine"] = world.shortcuts
	package.loaded["shortcuts.engine.actions.text"] = {
		WRAP_GROUPS = wrap_groups(),
		active_wrap_pairs_for = function(typed, states, custom) return { typed, copy(states), copy(custom) } end,
	}
	package.loaded["shortcuts.engine.actions.parameter_label"] = {
		for_binding = function(label, _, binding) return label .. " @" .. tostring(binding) end,
	}
	package.loaded["shortcuts.engine.personal_features"] = {
		is_initialised = function() return world.personal ~= nil end,
		rows = function() return world.personal end,
		toggle = function(name) return "toggled " .. name end,
	}
	package.loaded["shortcuts.engine.menu_counts"] = {
		extension_entries = function(items) return #items end,
		personal_parts = function() return 6 end,
		awake_preset_count = function() return 7 end,
	}
	package.loaded["metrics.engine.perf.phase_stats"] = {
		now = function() return 100 end,
		stop = function(name, started) world.phases[#world.phases + 1] = { name, started } end,
	}
	install_features(world)
	install_menu_owners(world)
end

local function new_world()
	local world = {
		calls = {}, refuse = {}, logged = {}, prompts = {}, answers = {}, alerts = {}, offered = {},
		built = {}, phases = {}, notified = {}, saves = 0, updates = 0, save_answer = true,
		enabled = { wrap_text_if_selected = true },
		listed = { "junk", { label = "no id" }, { id = "ctrl_a", label = "Other", enabled = true },
			{ id = "wrap_text_if_selected", label = "  Wrap {t}  ", enabled = true } },
		state = { shortcuts = true, chatgpt_url = "https://typed.test", wrap_symbol_states = {},
			custom_wrap_symbols = {}, script_control_enabled = true, script_control_shortcuts = {} },
	}
	world.shortcuts = lifecycle(world)
	world.ctx = {
		shortcuts = world.shortcuts, state = world.state,
		applyTriggerChar = function(text) return (text:gsub("{t}", "★")) end,
		save_prefs = function()
			world.saves = world.saves + 1
			if world.save_answer == "raise" then error("disk full", 0) end
			return world.save_answer
		end,
		notify_feature = function(label, on) world.notified[#world.notified + 1] = { label, on } end,
		updateMenu = function() world.updates = world.updates + 1 end,
	}
	return world
end

--- Builds the submenu; answers what M.build returned.
function M.build(world)
	world.item = world.menu.build(world.ctx)
	return world.item
end

--- The context the submenu hands the renderer.
function M.root(world) return world.built.shortcuts_menu end

--- Runs a case over fresh modules.
--- @param body function (world)
--- @param prepare function|nil (world) before the module is loaded.
function M.run(body, prepare)
	helpers.with_fresh_modules(STUBBED, function()
		local world = new_world()
		if prepare then prepare(world) end
		install(world)
		world.menu = require("shortcuts.ui.menu.shortcuts")
		body(world)
	end)
end

--- One busted-style case over the desk.
function M.case(name, body, prepare)
	helpers.it(name, function() M.run(body, prepare) end)
end

--- Whether a line holding this text was logged at this level.
function M.logged(world, level, text)
	for _, line in ipairs(world.logged) do
		if line:find(level .. ": ", 1, true) == 1 and line:find(text, 1, true) then return true end
	end
	return false
end

return M
