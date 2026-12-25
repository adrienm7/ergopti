--- tests/support/layouts/keyboard_layout_ports.lua

--- ==============================================================================
--- MODULE: Keyboard Layout Menu Ports
--- DESCRIPTION:
--- Builds layouts/ui/menu/keyboard_layout over recorded owners. The manifest
--- renderer keeps its real declared frames, while its `build` only keeps what
--- the menu handed it, so each provider and command is then run on its own.
--- ==============================================================================

local helpers = require("tests.helpers")
local Recorders = require("tests.support.layouts.keyboard_slot_ports")

local M = {}

local NAMES = {
	"layouts.ui.menu.keyboard_layout",
	"layouts.ui.layout_manager",
	"layouts.engine.input_sources",
	"layouts.engine.registry.sources_cache",
	"layouts.engine.registry.emulation",
	"layouts.engine.registry.emulation_preferences",
	"layouts.engine.registry.registry",
	"layouts.engine.emulation.menu",
	"layouts.engine.emulation.number_row_live",
	"layouts.engine.emulation.game_keys",
	"layouts.engine.emulation.game_chat",
	"layouts.engine.emulation.game_chat_vision",
	"layouts.engine.emulation.saved_port",
	"layouts.engine.layout.number_row_policy",
	"menu.engine.manifest_menu",
	"core.logger.engine.logger",
	"core.timing.engine.deferred_work",
	"core.timing.engine.timings",
	"core.ui.engine.notifications",
	"core.ui.engine.dialog_util",
	"core.process.adapters.shell_runner",
	"core.text.engine.fold_collation",
	"core.fs.adapters.file_system",
	"platform.focus.window_info",
	"platform.input.keycodes.key_names",
	"platform.system.game_chat_ports",
	"hotstrings.engine.expander.game_chat_mode",
	"hotstrings.engine.expander.game_chat_capture",
}

--- Appends the arguments of one call to the named log.
local function record(world, name, ...)
	local log = world.calls[name] or {}
	log[#log + 1] = { n = select("#", ...), ... }
	world.calls[name] = log
end

--- A port function that records its call and answers `world.answers[name]`.
local function port(world, name)
	return function(...)
		record(world, name, ...)
		return world.answers[name]
	end
end

--- The menu speaks for macOS alone.
local function on_macos(os_name) helpers.assert_eq(os_name, "macos") end

local function install_platform(world)
	Recorders.install_recorders(world)
	local logger = package.loaded["core.logger.engine.logger"]
	for _, level in ipairs({ "info", "debug", "warn" }) do
		logger[level] = function(_, message, ...) record(world, level, string.format(message, ...)) end
	end
	local timings = require("core.timing.engine.timings")
	package.loaded["core.timing.engine.timings"] = setmetatable({ sec = function(_, key)
		return ({ post_install_refresh_ms = 5, tis_call_delay_ms = 3 })[key] or 0
	end }, { __index = timings })
	package.loaded["core.ui.engine.notifications"] = { notify = port(world, "notify") }
	package.loaded["core.process.adapters.shell_runner"] = { open = port(world, "open_url") }
	package.loaded["layouts.ui.layout_manager"] = { menu_command = function() return "manager command" end }
	package.loaded["core.fs.adapters.file_system"] = { remove_exact = port(world, "remove_file"), read = function() end }
	package.loaded["core.text.engine.fold_collation"] = { load = function() return "fold" end }
	package.loaded["core.ui.engine.dialog_util"] = {
		text_prompt = function(...)
			record(world, "prompt", ...)
			local answer = table.remove(world.prompts, 1)
			if not answer then error("no prompt") end
			return answer[1], answer[2]
		end,
		block_alert = port(world, "alert"),
	}
end

local function install_layouts(world)
	package.loaded["layouts.engine.registry.sources_cache"] = { read = function() return { installed = {} } end }
	package.loaded["layouts.engine.registry.emulation"] = {
		status = function() return world.status end,
		reload_if_started = port(world, "reload"),
	}
	package.loaded["layouts.engine.registry.emulation_preferences"] = {
		switch = function(_, path) return world.switches[path] == true end,
		set_switch = function(_, _, path, value) record(world, "set_switch", path, value); return world.committed end,
		choose = function(_, _, choice) record(world, "choose", choice); return world.committed end,
		settings = function() return "settings" end,
		game_keys = function() return "game settings" end,
		set_game_keys = function(_, _, app, choice) record(world, "set_game_keys", app, choice); return world.committed end,
		game_chat = function() return { default_keys = "defaults", resync_key = "resync" } end,
		set_game_chat_keys = function(_, _, app, codes) record(world, "set_chat", app, codes); return world.committed end,
		game_chat_vision = function() return "vision" end,
		set_game_chat_vision = function(_, _, app, ref) record(world, "set_vision", app, ref); return world.committed end,
	}
	package.loaded["layouts.engine.registry.registry"] = { snapshot = function() return "snapshot" end }
	package.loaded["layouts.engine.emulation.menu"] = {
		switch_row = function(options) return options end,
		choice_rows = function(options) return options end,
		game_keys_rows = function(options) return options end,
	}
	package.loaded["layouts.engine.emulation.saved_port"] = { new = function(_, choose) return { choose = choose } end }
	package.loaded["layouts.engine.emulation.number_row_live"] = {
		REASON_NO_SOURCE = "no_source",
		available = function() return world.live, "why" end,
		apply = function(stored, on_done) record(world, "apply", stored, on_done) end,
	}
	package.loaded["layouts.engine.layout.number_row_policy"] = {
		mode = function(value) return value end,
		native_rows = function(_, commands, options) record(world, "native_rows", commands, options); return { "row" } end,
	}
end

local function install_games(world)
	package.loaded["platform.focus.window_info"] = {
		frontmost_application = function() return world.front end,
		frontmost_application_name = function() return world.front_name end,
	}
	package.loaded["platform.input.keycodes.key_names"] = { label = function(key, os_name) return key .. "@" .. os_name end }
	package.loaded["layouts.engine.emulation.game_keys"] = {
		MODE_EMULATION = "emulation",
		MODE_INSTALLED = "installed",
		choice_for = function(_, os_name, app)
			on_macos(os_name)
			return world.own_choice, app ~= nil and world.overridden
		end,
		route = function(os_name, mode, choice, options) return table.concat({ os_name, mode, choice,
			tostring(options.game) }, "/") end,
	}
	package.loaded["layouts.engine.emulation.game_chat"] = {
		format = function(keys) return "[" .. tostring(keys) .. "]" end,
		keys_for = function(_, os_name) on_macos(os_name); return "keys", world.own_keys end,
		label = function(key) return "label " .. key end,
		parse = function(text)
			if text:find("bad", 1, true) then return nil, "bad%1" end
			return "codes:" .. text
		end,
	}
	package.loaded["layouts.engine.emulation.game_chat_vision"] = {
		ref_for = function(_, os_name) on_macos(os_name); return world.ref end,
		reason_key = function(reason) return "reason." .. reason end,
	}
	package.loaded["hotstrings.engine.expander.game_chat_mode"] = {
		reload_if_started = port(world, "chat_reload"),
		vision_refusal = function() return world.refusal end,
		qwerty_missing = function() return world.no_qwerty end,
	}
	package.loaded["hotstrings.engine.expander.game_chat_capture"] = {
		run = function(ports, app, on_done) record(world, "capture", ports, app, on_done) end,
		reason_key = function(reason) return "capture." .. reason end,
	}
	package.loaded["platform.system.game_chat_ports"] = {
		capture_ports = function(save) return { save = save } end,
		vision_ports = function() return { reference_path = function(image) return "/refs/" .. image end } end,
	}
end

--- The input sources and the renderer are the real modules, with the calls that
--- reach the system or render a whole menu replaced.
local function install_wrapped(world)
	local sources = require("layouts.engine.input_sources")
	sources.list_active_keyboard_layouts = function() return world.records end
	sources.set_input_source_async = function(localised, kl_name, on_done)
		record(world, "set_source", localised, kl_name, on_done)
		return true
	end
	sources.resolve_installed_ergopti_version = function() return world.version end
	sources.format_ergopti_display = function(id) return world.pretty[id] end
	local renderer = require("menu.engine.manifest_menu")
	renderer.build = function(section, category, dynamic, groups, context, providers)
		helpers.assert_eq(category, "Layout")
		if section == "layout_emulated_rows_group" then return { "rendered" } end
		world.groups, world.context, world.providers, world.dynamic = groups, context, providers, dynamic
		return { "submenu" }
	end
	renderer.native_child_rows = function(rendered) return world.child_rows and { rendered } or nil end
	renderer.group_row = function(_, _, submenu) return { submenu = submenu } end
end

--- A fresh world. Fields may be changed before `world.build`.
local function new_world()
	return {
		calls = {}, answers = { reload = true }, deferred = {}, errors = 0, prompts = {}, switches = {}, pretty = {},
		records = { { id = "org.example.sample", name = "Sample", selected = false } },
		status = { active = false, number_row = false }, committed = true, live = true, child_rows = true,
		front = { bundle_id = "org.example.game" }, front_name = "Sample game", redraws = 0, saved = true,
	}
end

--- Runs `run` with a world able to build the menu.
--- @param run function run(world); world.build(ctx?) builds it.
function M.with_menu(run)
	helpers.with_stub_scope(NAMES, function()
		local world = new_world()
		install_platform(world)
		install_layouts(world)
		install_games(world)
		install_wrapped(world)
		local layout = require("layouts.ui.menu.keyboard_layout")
		world.state = { layout_pause_switch_enabled = false, menubar_icon = "v1", layout_virtual_keyboard = "auto",
			layout_number_row_mode = "native" }
		world.update = function() world.redraws = world.redraws + 1 end
		world.context_of = function()
			return { state = world.state, updateMenu = world.update,
				save_prefs = function() record(world, "save"); return world.saved end }
		end
		world.build = function(ctx)
			world.layout = layout
			return layout.build(ctx or world.context_of())
		end
		run(world)
		-- The menu shows each failure through a protected call, which would hide an
		-- assertion raised inside it.
		for _, notice in ipairs(M.calls(world, "notify")) do
			helpers.assert_eq({ notice[2], notice[3] }, { nil, "error" }, "a notice of the menu is an error")
		end
	end)
end

--- The calls recorded under a name, empty when none.
function M.calls(world, name)
	return world.calls[name] or {}
end

return M
