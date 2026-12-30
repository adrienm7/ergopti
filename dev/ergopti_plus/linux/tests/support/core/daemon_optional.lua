--- tests/support/core/daemon_optional.lua

--- ==============================================================================
--- MODULE: Daemon Optional Capabilities (Linux tests)
--- DESCRIPTION:
--- Recording stand-ins for the capabilities the daemon loads only when they are
--- available: the preview bubble, the AI, the dynamic rules, the desktop.
--- A case installs the ones it needs; the others stay absent, as on a machine
--- without them.
--- ==============================================================================

local Ports = require("tests.support.core.daemon_ports")

local M = {}

local NAMES = {
	preview = "core.ui.ui.tooltip.preview", overlay = "core.ui.ui.tooltip.llm",
	prediction = "ai.engine.prediction.engine", dynamic = "hotstrings.engine.dynamic.manager",
	shortcuts = "shortcuts.engine.manager", gestures = "gestures.engine.manager",
	window = "platform.focus.window_info", lifecycle = "core.process.adapters.lifecycle",
	notifier = "platform.focus.application_notifier", tray_icon = "tray.adapters.menu",
	menu_builder = "menu.ui.builder.builder", webview = "core.ui.ui.webview_manager",
	updater = "updater.engine.manager", watchers = "core.fs.engine.file_watchers",
}

--- A port whose listed functions are recorded under a prefix.
local function recorder(world, prefix, names, members)
	for _, name in ipairs(names) do
		members[name] = members[name] or function(...) Ports.note(world, prefix .. "." .. name, ...) end
	end
	return Ports.quiet(members)
end

local BUILDERS = {}

function BUILDERS.preview(world)
	return recorder(world, "preview", { "hide", "set_enabled", "init", "prewarm", "follow_caret" }, {
		request = function(rows, kind, drawn)
			local copy = {}
			for index, row in ipairs(rows) do copy[index] = row end
			Ports.note(world, "preview.request", copy, kind, drawn)
		end,
		is_offered = function() return world.offered == true end,
		destroy = function() Ports.note(world, "preview.destroy"); return world.preview_destroys ~= false end,
	})
end

function BUILDERS.overlay(world)
	return recorder(world, "overlay", { "hide" }, {
		init = function(options) world.overlay_options = options; return world.overlay_refuses ~= true end,
	})
end

function BUILDERS.prediction(world)
	return recorder(world, "prediction", { "init", "cancel", "withdraw", "on_pause_change", "drop_tone",
		"note_user_activity" }, {
		is_enabled = function() return true end,
		on_char = function(ch, context, meta)
			Ports.note(world, "prediction.on_char", ch, context, meta)
			if world.prediction_error then error(world.prediction_error, 0) end
		end,
		handle_shortcut = function() return world.prediction_takes == true end,
		shutdown_runtime = function() return true end,
		has_suggestions = function() return false end,
	})
end

function BUILDERS.dynamic(world)
	return recorder(world, "dynamic", { "init", "invalidate_user_code" }, {
		get_rules_count = function() return 3 end,
		is_enabled = function() return world.dynamic_on ~= false end,
		claims = function() return world.dynamic_claims == true end,
		stop_user_code = function() return true end,
		start_user_code = function(native) world.native = native; return true end,
		set_user_code_time_activation = function() return true end,
		set_user_code_enabled = function() return true end,
		preview_candidates = function() return world.dynamic_rows or {} end,
		on_trigger = function(buffer, ch, boundary, destination, within)
			Ports.note(world, "dynamic.on_trigger", buffer, ch, boundary, destination, within)
			if world.dynamic_fire then return world.dynamic_fire(buffer, ch, within) end
			return false
		end,
	})
end

function BUILDERS.shortcuts(world)
	return recorder(world, "shortcuts", { "init", "caps_word_observe_text", "caps_word_observe_control",
		"caps_word_observe_touch", "caps_word_observe_pointer_event", "cancel_caps_word" }, {
		is_enabled = function() return world.shortcuts_on ~= false end,
		is_caps_word_active = function() return world.caps_word == true end,
		configuration_admitted = function() return world.shortcuts_admitted ~= false end,
		is_wrap_on_type_enabled = function() return world.wrap_on_type ~= false end,
		get_wrap_pair = function(char) return char == "(" and ")" or nil end,
	})
end

function BUILDERS.gestures(world)
	local settled = function() return world.gestures_settled ~= false end
	return recorder(world, "gestures", { "release_clicks", "release_clicks_on_activity", "set_program_paused",
		"set_window_switch_paused", "set_effect_observer", "init", "pump", "stop_reading" }, {
		stop_window_switches = settled, stop_programs = settled,
		stop_reading = function() Ports.note(world, "gestures.stop_reading"); return true end,
		set_click_observer = function(fn) world.click_observer = fn end,
		set_effect_observer = function(fn) world.effect_observer = fn end,
		execute_action = function(action, binding)
			Ports.note(world, "gestures.execute_action", action, binding)
			return world.action_accepted
		end,
		emit_combo_for = function(action) return world.combos and world.combos[action] end,
		get_executable_action_names = function() return { "copy", "paste" } end,
	})
end

function BUILDERS.window(world)
	return recorder(world, "window", { "start_compositor_focus", "use_native_x11" }, {
		metrics_sources = function() return world.sources or {} end,
		getFocused = function() return { appId = "editor", windowTitle = "notes" } end,
		stop_compositor_focus = function() return true end,
		start_privacy_context = function() return "capture" end,
	})
end

function BUILDERS.lifecycle(world)
	return recorder(world, "lifecycle", { "start", "stop", "tick" }, {
		onFocusChange = function(fn) world.focus_change = fn end,
		getForegroundApp = function() return world.foreground end,
	})
end

function BUILDERS.notifier(world)
	return recorder(world, "notifier", {}, {
		send = function(text, options) Ports.note(world, "notifier.send", text, options); return true end,
	})
end

function BUILDERS.tray_icon(world)
	-- The daemon refuses to start on a host without the tray's library, which the
	-- machines of CI lack: what the host has is no part of these cases.
	package.loaded["core.ui.engine.gui_stack"] = Ports.quiet({ check_at_start = function() return nil end })
	return recorder(world, "tray", { "setPaused", "setFallbackMenu", "pump", "destroy" }, {
		start = function() Ports.note(world, "tray.start"); return world.tray_starts ~= false end,
		setMenu = function(items) Ports.note(world, "tray.setMenu", items); return true end,
		wait_companion = function() return world.tray_companion end,
	})
end

function BUILDERS.menu_builder(world)
	package.loaded["core.ui.engine.gui_stack"] = Ports.quiet({
		check_at_start = function(options) world.gui = options; return world.gui_refusal end })
	package.loaded["tray.host_check"] = { schedule = function(options) world.host_check = options end }
	package.loaded["tray.adapters.status_notifier_host"] = Ports.quiet({})
	package.loaded["menu.ui.command"] = Ports.quiet({})
	package.loaded["menu.ui.builder.timed_build"] = { run = function(build, context) return build(context) end }
	package.loaded["shortcuts.engine.actions.auto_click"] = { on_change = function(fn) world.auto_click = fn end }
	package.loaded["onboarding.ui.menu_start_at_login"] = { watch = function(fn) world.login_watch = fn end }
	return { build = function(context)
		Ports.note(world, "menu.build", context)
		world.menu = context
		return { { title = "row" } }
	end }
end

function BUILDERS.webview(world)
	return recorder(world, "webview", { "shutdown" }, {
		shutdown = function() return true end,
		show = function(app) Ports.note(world, "webview.show", app); return world.shows ~= false end,
		set_daemon_state = function(state)
			Ports.note(world, "webview.state", state)
			world.daemon_state = state
		end,
		get_daemon_state = function() return world.daemon_state end,
	})
end

function BUILDERS.updater(world)
	return recorder(world, "updater", { "stop_background_checks", "cancel_update" }, {
		init = function(options) world.updater_options = options end,
		installed_root = function() return world.installed_root end,
		installed_launcher = function() return "launcher" end,
		installation_kind = function() return "tarball" end,
		installation_refusal = function() return nil end,
		releases_page_url = function() return "https://example.invalid/releases" end,
		CHANNELS = { channel = function(id) return id == "stable" and { label_key = "button.ok" } or nil end },
	})
end

function BUILDERS.watchers(world)
	return recorder(world, "watchers", { "pump" }, {
		start = function(options) world.watch_options = options end,
		stop = function() Ports.note(world, "watchers.stop"); return world.watchers_stop ~= false end,
		has_inotify = function() return world.inotify == true end,
	})
end

--- Installs the named capabilities into a world before it boots.
--- @param names table Array of short capability names.
--- @param also function|nil Runs afterwards on the world.
--- @return function prepare For the world's `prepare` option.
function M.with(names, also)
	return function(world)
		for _, short in ipairs(names) do
			local port = BUILDERS[short](world)
			world.optional[NAMES[short]] = port
			package.loaded[NAMES[short]] = port
		end
		if also then also(world) end
	end
end

return M
