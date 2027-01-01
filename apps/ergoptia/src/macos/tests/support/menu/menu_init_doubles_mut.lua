--- tests/support/menu/menu_init_doubles_mut.lua

--- ==============================================================================
--- MODULE: Doubles for the Menu Controller (mutation campaign)
--- DESCRIPTION:
--- The recording double of every module the menu controller wires: the real
--- module's names and arity, each call journaled by the world's port, each
--- answer scripted by the case.
--- ==============================================================================

local Native = require("tests.support.menu.menu_init_native_mut")

local M = {}

--- Deep-copies plain Lua data.
--- @param value any Value to copy.
--- @return any copy
local function clone(value)
	if type(value) ~= "table" then return value end
	local copy = {}
	for key, child in pairs(value) do copy[clone(key)] = clone(child) end
	return copy
end





-- =================================
-- =================================
-- ======= 1/ Module Doubles =======
-- =================================
-- =================================

--- Declares the modules every part reads.
local function common(w, mods)
	local port = w.port
	mods["core.ui.engine.notifications"] = { notify = port("notify", true) }
	mods["hotstrings.ui.hotstring_editor"] = {
		set_update_menu = port("editor.set_update_menu"),
		is_open = port("editor.is_open", true),
		is_editor_focused = port("editor.is_editor_focused", true),
		close = port("editor.close"),
		open = port("editor.open"),
	}
	mods["metrics.engine.perf.phase_stats"] = { add = port("PhaseStats.add"), count = port("PhaseStats.count") }
	mods["core.i18n.engine.i18n"] = {
		get = function(key) return "t:" .. key end,
		get_locale = function() return "fr" end,
	}
	mods["menu.engine.ui_restore"] = { name = "ui_restore" }
	mods["menu.engine.manifest_reader"] = {
		default_for = function(path) return path == "ui.menubar_icon" and "v1" or nil end,
		find_entry_by_path = function(path)
			return path == "ui.menubar_icon" and { enum_values = { "v1", "v2" } } or nil
		end,
	}
end

--- Declares the preferences and their transaction.
local function preferences(w, mods)
	local port = w.port
	w.state = { menubar_icon = "v1", trigger_char = "*", hotstrings = {}, script_control_shortcuts = {} }
	w.saved = { some = "value" }
	w.load_status = "ok"
	local snapshots = 0
	mods["settings.engine.preferences.preferences"] = {
		build_initial_state = port("Preferences.build_initial_state", function() return w.state end),
		load = port("Preferences.load", function() return w.saved, w.load_status end),
		merge_saved_data = port("Preferences.merge_saved_data"),
		snapshot = port("Preferences.snapshot", function()
			snapshots = snapshots + 1
			return { snapshot = snapshots }
		end),
		get_group_name = port("Preferences.get_group_name", function(file) return "group " .. file end),
	}
	w.checkpoint = { name = "checkpoint" }
	w.save = port("save", true)
	mods["settings.ui.menu.preferences_transaction"] = {
		clone = port("Transaction.clone", clone),
		restore_table = port("Transaction.restore_table", function(target, snapshot)
			for key in pairs(target) do target[key] = nil end
			for key, value in pairs(snapshot) do target[key] = clone(value) end
			return true
		end),
		bind = port("Transaction.bind", function() return w.save, w.checkpoint end),
	}
end

--- Declares the menu's own collaborators.
local function menu_parts(w, mods)
	local port = w.port
	w.tree = { { label = "row" } }
	w.timings = {}
	mods["menu.ui.builder.builder"] = {
		generate = port("Builder.generate", function() return w.tree end),
		invalidate_cache = port("Builder.invalidate_cache"),
		get_last_item_timings = port("Builder.get_last_item_timings", function() return w.timings end),
	}
	w.gate = {
		inherit = port("gate.inherit"),
		handoff = port("gate.handoff"),
		wrap = port("gate.wrap"),
		replay_inherited = port("gate.replay_inherited"),
	}
	mods["menu.ui.builder.click_gate"] = { new = port("ClickGate.new", function() return w.gate end) }
	mods["menu.ui.builder.branch_rows"] = { new = port("BranchRows.new", function()
		return {
			wrap = port("branch.wrap", function(menu_mods)
				w.menu_mods = menu_mods
				return menu_mods
			end),
			request = port("branch.request"),
			settle = port("branch.settle"),
			branch_of = port("branch.branch_of", function(title) return title == "Gestures" and "gestures" or nil end),
		}
	end) }
	mods["hotstrings.ui.menu.counter"] = { name = "counter" }
	mods["settings.ui.menu.paths"] = {
		is_initialized = port("MenuPaths.is_initialized", true),
		init = port("MenuPaths.init"),
		get = function(key) return "/cfg/" .. key end,
		open_editor = port("MenuPaths.open_editor"),
	}
	mods["menu.ui.builder.state"] = {
		sync_state_to_modules = port("sync", function()
			return true, { unsettled = {}, demotions = {}, failures = {}, repairs = {} }
		end),
		metrics_start_pending = port("metrics_start_pending"),
	}
	mods["menu.engine.wrap_mutation"] = { view = port("WrapMutation.view", function(state) return state end) }
	w.config_watcher = { stop = port("config_watcher.stop", true) }
	w.theme_watcher = { stop = port("theme_watcher.stop", true) }
	mods["menu.ui.builder.watchers"] = {
		start_config_watcher = port("start_config_watcher", function() return w.config_watcher end),
		start_theme_watcher = port("start_theme_watcher", function() return w.theme_watcher end),
	}
	mods["tray.adapters.menu"] = {
		adopt = port("Tray.adopt", true),
		setMenu = port("Tray.setMenu", true),
		destroy = port("Tray.destroy"),
	}
	mods["tray.adapters.menu_window"] = { name = "menu_window" }
	mods["menu.ui.builder.badge_measure"] = {
		start = port("Badge.start"),
		stop = port("Badge.stop", true),
		wants_open = port("Badge.wants_open", false),
		opened = port("Badge.opened"),
	}
end

--- Declares the system ports.
local function system(w, mods)
	local port = w.port
	mods["core.fs.engine.paths"] = { shared = function(rel) return "/shared/" .. rel end }
	mods["core.fs.adapters.storage"] = {
		get = port("Storage.get"),
		set = port("Storage.set", true),
		keys = port("Storage.keys"),
		delete = port("Storage.delete", true),
	}
	mods["core.fs.adapters.file_system"] = { remove_exact = port("remove_exact", true) }
	mods["core.events.timer_scheduler"] = {
		after = port("after", function() return {}, true end),
		awake_time = port("awake_time", 100),
	}
	mods["core.timing.engine.deferred_work"] = { after = port("defer", true) }
	mods["core.timing.engine.timings"] = {
		-- Each duration names itself, but the quit deadline is counted with.
		sec = function(section, key)
			if section .. "." .. key == "ui.user_quit_deadline_ms" then return 2 end
			return "sec " .. section .. "." .. key
		end,
		ms = function(section, key) return "ms " .. section .. "." .. key end,
	}
	mods["core.process.adapters.shell_runner"] = { open = port("open", true) }
	mods["core.lifecycle.engine.shutdown.termination_coordinator"] = {
		is_initialized = port("Termination.is_initialized", true),
		is_pending = port("Termination.is_pending", false),
		pending_kind = port("Termination.pending_kind"),
		request_reload = port("request_reload", true),
		request_reload_owned = port("request_reload_owned", true),
		request_user_exit = port("request_user_exit", true),
	}
	mods["core.lifecycle.engine.reload.guard"] = { is_reloading = port("is_reloading", false) }
	mods["core.lifecycle.engine.shutdown.quit_confirmation"] = { run = port("quit_confirmation.run", true) }
	mods["core.logger.engine.boot_profiler"] = { boot_complete_ms = function() return 321 end }
	mods["core.logger.engine.perf_budget"] = { judge = port("judge", false) }
	mods["diagnostics.engine.reports.snapshot"] = { emit_once = port("emit_once") }
	mods["settings.engine.paths"] = { get_config_dir = function() return "/cfg" end }
	mods["diagnostics.ui.log_openers"] = {
		open_logs_folder = port("open_logs_folder", true),
		open_today_log = port("open_today_log", true),
		open_today_errors = port("open_today_errors", true),
	}
	mods["core.ui.engine.dialog_util"] = { block_alert = port("block_alert") }
	mods["core.ui.ui.builder"] = {
		is_window_focused = port("is_window_focused", true),
		push_reading_preferences = port("push_reading_preferences"),
	}
	mods["core.ui.ui.reading_views"] = { refresh_dock_icon = port("refresh_dock_icon") }
	mods["core.ui.ui.window_toggle"] = { set_opener = port("set_opener") }
end

--- Declares the transaction owners.
local function transactions(w, mods)
	local port = w.port
	w.owner = {
		reset_defaults = port("owner.reset_defaults", true),
		run_exclusive = port("exclusive", function(_, callback) return callback() end),
		is_pending = port("owner.is_pending", false),
		is_exclusive_blocked = port("owner.is_exclusive_blocked", false),
	}
	mods["menu.ui.transactions.global_actions_transaction"] = {
		create = port("GlobalActions.create", function() return w.owner end),
	}
	w.file_mover = { name = "file mover" }
	mods["menu.ui.transactions.recoverable_file_moves"] = {
		create = port("FileMoves.create", function() return w.file_mover end),
	}
	w.journal = { name = "journal" }
	mods["settings.engine.factory_reset_journal"] = {
		path_for = function(path) return path .. ".journal" end,
		create = port("Journal.create", function() return w.journal end),
	}
	--- Declares one transaction module whose new() answers a one-method owner.
	local function transaction(module_name, name, method)
		mods[module_name] = { new = port(name .. ".new", function()
			local owner = {
				pending = port(name .. ".pending", false),
				restore_runtime = port(name .. ".restore_runtime", true),
				rollback_modules = port(name .. ".rollback_modules", function(modules)
					return { from = name, over = modules }
				end),
			}
			owner[method] = port(name .. "." .. method, true)
			w[name] = owner
			return owner
		end) }
	end
	transaction("menu.ui.transactions.preview_transaction", "preview", "toggle")
	transaction("menu.ui.keyboard.base_delay_transaction", "base_delay", "set")
	transaction("menu.ui.llm_chatgpt_url_transaction", "chatgpt_url", "set")
	transaction("menu.ui.transactions.script_chords_transaction", "script_chords", "toggle")
	transaction("menu.ui.transactions.script_action_transaction", "script_action", "assign")
	transaction("menu.ui.transactions.program_parameter_transaction", "program_parameter", "apply")
	mods["menu.ui.script_switch"] = { flip = port("flip", true) }
	mods["menu.ui.transactions.uninstall"] = { run = port("uninstall", true) }
end

--- Declares the scoped owners.
local function scopes(w, mods)
	local port = w.port
	--- Declares one scope module whose new() answers an owner with apply().
	local function scope(module_name, name)
		mods[module_name] = { new = port(name .. ".new", function()
			return {
				name = name,
				apply = port(name .. ".apply", true),
				unavailable = port(name .. ".unavailable"),
			}
		end) }
	end
	scope("gestures.ui.menu.scope", "gestures_scope")
	scope("settings.engine.scope.script_scope", "script_scope")
	scope("shortcuts.ui.menu.scope", "shortcuts_scope")
	scope("ai.ui.menu.scope", "llm_scope")
	scope("metrics.ui.menu.scope", "metrics_scope")
	scope("hotstrings.ui.menu.scope", "hotstrings_scope")
	scope("settings.ui.menu.scoped_preferences", "layout_scope")
	scope("menu.ui.transactions.global_scope", "global_scope")
	mods["settings.engine.scope.script_scope"].rewrite_configured = port("rewrite_configured", true)
	mods["shortcuts.ui.menu.scope"].script_chord_rows = { name = "script chord rows" }
	mods["shortcuts.ui.menu.scope"].keyboard_group_rows = port("keyboard_group_rows", function(slots)
		return { rows = clone(slots) }
	end)
	mods["settings.engine.publication.reset_failure"] = {
		message = port("reset_failure.message", function() return "failed title", "failed message" end),
	}
	mods["settings.ui.menu.unused_keys_cleanup"] = { run_from_menu = port("unused_keys", "cleaned") }
end

--- Declares the sub-menus and their engines.
local function menus(w, mods)
	local port = w.port
	for _, name in ipairs({ "gestures.ui.menu.gestures", "hotstrings.ui.menu.hotstrings", "metrics.ui.menu.metrics",
		"menu.ui.builder.keep_awake", "updater.ui.menu_about" }) do
		mods[name] = { module = name }
	end
	mods["shortcuts.ui.menu.shortcuts"] = { module = "shortcuts.ui.menu.shortcuts", scope_idle = port("scope_idle", true) }
	mods["tap_hold.ui.menu_tap_holds"] = { module = "tap_hold.ui.menu_tap_holds", prime = port("tap_holds.prime") }
	mods["apps.ui.menu.apps"] = { module = "apps.ui.menu.apps", prime = port("apps.prime") }
	mods["layouts.ui.menu.keyboard_layout"] = {
		module = "layouts.ui.menu.keyboard_layout",
		prime = port("layout.prime"),
		apply_quit_layout = port("apply_quit_layout", "switching"),
		schedule_pause_layout_switch = port("schedule_pause_layout_switch"),
		capture_scope = port("capture_scope", "captured"),
		apply_scope = port("apply_scope", "applied"),
		restore_scope = port("restore_scope", "restored"),
	}
	w.llm_handler = {
		check_startup = port("llm.check_startup"),
		set_llm_preference_runtime = port("llm.set_runtime", true),
		restore_preference_runtime = port("llm.restore_runtime", true),
		scope_runtime = { name = "llm runtime" },
		scope_profiles = { name = "llm profiles" },
	}
	mods["ai.ui.menu"] = { create = port("llm.create", function() return w.llm_handler end) }
	mods["ai.engine"] = { set_backend = port("set_backend", true) }
	mods["metrics.engine"] = { show_metrics = port("show_metrics") }
	mods["shortcuts.engine"] = {
		DEFAULT_STATE = { script_control_shortcuts = { escape = "script_quit" } },
		is_paused = port("is_paused", false),
		set_on_pause_change = port("set_on_pause_change"),
		set_shortcut_action = port("set_shortcut_action", true),
		set_script_chords_enabled = port("set_script_chords_enabled", true),
		set_extras = port("set_extras"),
		set_wrap_pairs_getter = port("set_wrap_pairs_getter"),
		set_chatgpt_url = port("set_chatgpt_url", true),
		start_script_control = port("start_script_control", "script control"),
		available_keyboard_slots = port("available_keyboard_slots", function(prefix)
			return { { id = prefix .. "_a" }, { id = prefix .. "_b" } }
		end),
		keyboard_binding_id = port("keyboard_binding_id"),
	}
	mods["hotstrings.engine.dynamic"] = { name = "dynamic module" }
	mods["keyboard.engine.capsword_auto_off"] = { name = "capsword" }
	mods["clipboard.engine.history_owner"] = { name = "clipboard history",
		on_usage = port("clipboard_history.on_usage") }
	mods["gestures.engine"] = {
		SINGLE_SLOTS = { "tap_4", "swipe_left" },
		DEFAULT_GESTURES = { swipe_left = "none", pinch_in = "zoom" },
	}
end

--- Declares the pages and the updater.
local function pages(w, mods)
	local port = w.port
	mods["onboarding.ui.menu_start_at_login"] = { request = port("start_at_login", "asked") }
	mods["onboarding.ui"] = { run_from_menu = port("wizard.run_from_menu") }
	mods["updater.engine"] = {
		is_local_source = port("is_local_source", false),
		current_version = function() return "9.8.7" end,
	}
	w.channel = { subscribe = port("channel.subscribe"), get = port("channel.get", "stable") }
	mods["updater.engine.channel"] = { new = port("Channel.new", function() return w.channel end) }
	w.checks = { stop = port("checks.stop", true), on_channel_changed = port("checks.on_channel_changed") }
	w.rates = { stop = port("rates.stop", true) }
	mods["hotstrings.engine.matcher.daily_rates"] = { start_session = port("rates.start", function() return w.rates end) }
	mods["updater.engine.auto_check"] = {
		start_session = port("start_session", function() return w.checks end),
		announce = port("announce", "announced"),
	}
	mods["updater.ui.changelog"] = {
		open = port("changelog.open", "changelog"),
		set_pending_install_observer = port("set_pending_install_observer"),
	}
	mods["diagnostics.ui.healthcheck"] = { show_window = port("healthcheck", "healthcheck") }
	mods["diagnostics.ui.console_window"] = { open = port("console", "console") }
	mods["diagnostics.ui.error_dialog"] = {
		is_enabled = port("error_dialog.is_enabled", true),
		set_enabled = port("error_dialog.set_enabled", true),
	}
	mods["layouts.ui.layout_manager"] = {
		open_editor_on_nav = port("open_editor_on_nav", "nav"),
		set_nav_applier = port("set_nav_applier"),
		set_emulation_applier = port("set_emulation_applier"),
		set_layout_change_handler = port("set_layout_change_handler"),
		set_extension_applier = port("set_extension_applier"),
		set_extension_reloader = port("set_extension_reloader"),
	}
	mods["keyboard.engine.layers.nav_layer_save"] = { apply_text = port("nav.apply_text", "nav saved") }
	mods["layouts.engine.registry.emulation_preferences"] = { choose = port("emulation.choose", true),
		bind_switch = port("emulation.bind_switch") }
	mods["layouts.engine.registry.emulation"] = {
		reload_if_started = port("emulation.reload_if_started", true),
		status = port("emulation.status", function() return { id = "bepo" } end),
	}
	mods["layouts.engine.emulation.number_row_live"] = { apply = port("number_row.apply") }
	mods["layouts.engine.registry.install"] = {
		SYSTEM_LAYOUTS_DIR = "/system layouts",
		USER_LAYOUTS_DIR = "/user layouts",
	}
	w.sources_cache = { stop = port("sources_cache.stop", true) }
	mods["layouts.engine.registry.sources_cache"] = { start = port("sources_cache.start", function() return w.sources_cache end) }
end

--- Declares the engines reached lazily.
local function engines(w, mods)
	local port = w.port
	mods["hotstrings.engine.catalogue.extension_live"] = { apply = port("extension_live.apply", true) }
	mods["hotstrings.engine.catalogue.config"] = {
		publication_pending = port("publication_pending", false),
		get_override_path = function() return "/cfg/override.toml" end,
	}
	mods["hotstrings.engine.catalogue.personal_hotstrings"] = { is_personal_group = port("is_personal_group", "personal") }
	mods["hotstrings.engine.expander.game_chat_mode"] = { set_paused = port("game_chat.set_paused") }
	mods["hotstrings.engine.expander.section_keys"] = { clear = port("section_keys.clear") }
	mods["hotstrings.engine.magic_key_display"] = {
		display_text = port("display_text", function(text, char) return text .. "/" .. tostring(char) end),
	}
	mods["menu.ui.keyboard.keymap_lifecycle"] = { ensure_started = port("ensure_started", "started") }
	mods["metrics.ui.wpm.menubar"] = { name = "wpm menubar" }
	mods["metrics.ui.wpm.widget"] = { name = "wpm widget" }
	mods["metrics.ui.metrics_typing"] = { show = port("typing.show") }
	mods["metrics.ui.metrics_apps"] = { show = port("apps_time.show") }
	mods["shortcuts.engine.actions.auto_click"] = { on_change = port("auto_click.on_change") }
	mods["shortcuts.engine.actions.text"] = { active_wrap_pairs_for = port("active_wrap_pairs_for", "pairs") }
	mods["shortcuts.engine.bindings"] = { name = "bindings" }
	mods["shortcuts.engine.keyboard_shortcuts"] = { name = "keyboard shortcuts" }
	mods["shortcuts.engine.script_control"] = { name = "script control" }
	mods["shortcuts.engine.tap_keys"] = { name = "tap keys" }
	mods["shortcuts.engine.personal_features"] = { init = port("personal_features.init") }
	mods["shortcuts.engine.personal_shortcuts"] = { load = port("personal.load"), open = port("personal.open") }
	mods["shortcuts.engine.timed_pause_owner"] = { changed = port("timed_pause.changed") }
	-- A module a « reading choice » names; the controller requires it by name.
	mods["reading.choice"] = { set = port("reading.set", true) }
end





-- ===========================
-- ===========================
-- ======= 2/ Assembly =======
-- ===========================
-- ===========================

--- Creates every module double.
--- @param w table World whose journal the doubles write.
--- @return table mods Module name -> double.
function M.modules(w)
	w.logger = Native.logger(w)
	local mods = { ["core.logger.engine.logger"] = w.logger }
	for _, declare in ipairs({ common, preferences, menu_parts, system, transactions, scopes, menus, pages, engines }) do
		declare(w, mods)
	end
	return mods
end

--- Sets the arguments the driver boots the controller with.
--- @param w table World.
function M.arguments(w)
	w.gestures = { configure_program_admission = w.port("configure_program_admission", true) }
	w.keymap = {
		name = "keymap",
		get_sections = w.port("keymap.get_sections"),
		disable_group = w.port("keymap.disable_group", true),
		enable_group = w.port("keymap.enable_group", true),
		set_llm_enabled = w.port("keymap.set_llm_enabled", true),
		list_groups = w.port("keymap.list_groups", function() return {} end),
		stop = w.port("keymap.stop", true),
	}
	w.karabiner = { name = "karabiner" }
	w.dynamic = { name = "dynamic argument" }
	w.args = {
		base_dir = "/base/",
		hotfiles = { "one.toml", "two.toml" },
		sections = { name = "sections" },
		hotfile_paths = { ["one.toml"] = "/hot/one.toml" },
		packs = { name = "packs" },
		personal_files = { { path = "/personal/a.toml" } },
		personal_root = "/personal",
	}
	-- The controller's own logo reads: a present, decodable file.
	w.logo_files = {}
	w.logo = Native.image(w, "logo")
end

return M
