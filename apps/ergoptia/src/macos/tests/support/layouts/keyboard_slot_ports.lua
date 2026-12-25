--- tests/support/layouts/keyboard_slot_ports.lua

--- ==============================================================================
--- MODULE: Keyboard Slot Menu Ports
--- DESCRIPTION:
--- Loads layouts/ui/menu/keyboard_slots over a two-group shortcut facade, a
--- recording picker, parameter prompt and dialog, and a deferral the suite runs
--- by hand, so each collaborator's refusal can be driven.
--- ==============================================================================

local helpers = require("tests.helpers")

local M = {}

local NAMES = {
	"layouts.ui.menu.keyboard_slots",
	"keyboard.engine.setting_editors",
	"core.logger.engine.logger",
	"core.timing.engine.deferred_work",
	"core.timing.engine.timings",
	"core.ui.engine.dialog_util",
	"core.process.adapters.shell_runner",
	"shortcuts.engine",
	"shortcuts.engine.input_source_conflict",
	"shortcuts.ui.action_picker",
	"shortcuts.ui.menu.utils",
}

local GROUPS = { { prefix = "secondary_" }, { prefix = "alt_" } }

--- The shortcut facade over `world.bound` (slot id -> action).
local function facade(world)
	local function assigned(prefix)
		local slots = {}
		for _, key in ipairs({ "a", "b", "space" }) do
			local action = world.bound[prefix .. key]
			if action and action ~= "none" then slots[#slots + 1] = { id = prefix .. key, action = action } end
		end
		return slots
	end
	return {
		get_keyboard_slot_groups = function() return world.groups or GROUPS end,
		get_keyboard_group_label = function(group) return "Group " .. group.prefix end,
		get_keyboard_group_modifiers_label = function(group) return "Mods " .. group.prefix end,
		assigned_keyboard_slots = assigned,
		available_keyboard_slots = function(prefix)
			return { { id = prefix .. "a" }, { id = prefix .. "b" } }
		end,
		get_keyboard_slot_label = function(id) return "Slot " .. id end,
		get_keyboard_slot_chord = function(id)
			if id ~= "unbindable" then return { "ctrl" }, "space:" .. id end
		end,
		get_keyboard_action = function(id) return world.bound[id] or "none" end,
		set_keyboard_action = function(id, action, on_error, observer)
			world.writes[#world.writes + 1] = { id, action, on_error, observer }
			if world.refuse_write then return false end
			world.bound[id] = action
			return true
		end,
		keyboard_binding_id = function(id) return "kb:" .. id end,
	}
end

--- Counts logged errors and warnings in `world.errors` and `world.warnings` and keeps deferred work in
--- `world.deferred`, for every suite of a keyboard menu.
--- @param world table
function M.install_recorders(world)
	local logger = helpers.make_logger_stub()
	logger.error = function() world.errors = world.errors + 1 end
	logger.warn = function() world.warnings = (world.warnings or 0) + 1 end
	package.loaded["core.logger.engine.logger"] = logger
	package.loaded["core.timing.engine.deferred_work"] = { after = function(delay, run, name)
		world.deferred[#world.deferred + 1] = { delay = delay, run = run, name = name }
		return true
	end }
end

local function install(world)
	M.install_recorders(world)
	package.loaded["core.timing.engine.timings"] = { sec = function(section, key)
		return section == "ui" and (key == "ui_handoff_ms" and 7 or key == "slot_conflict_notice_delay_ms" and 9) or 0
	end }
	package.loaded["core.ui.engine.dialog_util"] = { block_alert = function(...)
		world.dialogs[#world.dialogs + 1] = { ... }
		if world.dialog_raises then error("no dialog") end
		return world.clicked
	end }
	package.loaded["core.process.adapters.shell_runner"] = {
		open = function(url) world.opened[#world.opened + 1] = url end }
	package.loaded["shortcuts.engine"] = facade(world)
	package.loaded["shortcuts.engine.input_source_conflict"] = { SETTINGS_URL = "prefs:url",
		check = function(mods, key, on_result)
			world.checked[#world.checked + 1] = { mods, key }
			on_result(world.conflicts)
			return true
		end }
	package.loaded["shortcuts.ui.action_picker"] = { open = function(options, confirm)
		world.pickers[#world.pickers + 1] = { options = options, confirm = confirm }
	end }
	package.loaded["shortcuts.ui.menu.utils"] = {
		picker_parameter_fields = function(_, items, binding)
			world.editor_binding, world.editor_items = binding, items
			return { send_vocabulary = "v", parameter_strings = "s", prompt_choices = "p", default_count = "d",
				vision_choices = "i", language_choices = "l", edit_current_label = "e" }
		end,
		prompt_action_parameter = function(_, binding, action, spec, picked, mutation, transaction)
			world.prompt = { binding = binding, action = action, spec = spec, picked = picked,
				mutation = mutation, transaction = transaction }
			return world.prompt_answer
		end,
	}
end

--- A menu context counting its redraws.
--- @param world table
--- @return table ctx
function M.context(world)
	return {
		gestures = {
			get_sg_names = function() return { "#Top", "lookup", "-", "##Sub", "none", "--", "open_url" } end,
			get_action_label = function(id) if id ~= "open_url" then return "L:" .. id end end,
			get_action_parameter_spec = function(id) if id == "open_url" then return "url" end end,
		},
		updateMenu = function() world.redraws = world.redraws + 1 end,
		commit_program_parameter = "commit",
	}
end

--- Runs `run` with a freshly loaded menu module.
--- @param run function run(ui, world)
function M.with_menu(run)
	helpers.with_stub_scope(NAMES, function()
		local world = { bound = {}, writes = {}, errors = 0, warnings = 0, deferred = {}, dialogs = {}, opened = {},
			checked = {}, conflicts = {}, pickers = {}, redraws = 0, clicked = "ok" }
		install(world)
		run(require("layouts.ui.menu.keyboard_slots"), world)
	end)
end

--- Runs the deferred work queued at `index` and answers what it returned.
function M.run_deferred(world, index)
	return world.deferred[index or #world.deferred].run()
end

return M
