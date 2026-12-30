--- tests/support/ai/ui/menu/root_collaborators.lua

--- ==============================================================================
--- MODULE: AI Menu Root Collaborators
--- DESCRIPTION:
--- The recording doubles around ai/ui/menu/init.lua: the engine, the menu's own
--- owners and the driver services. Each function is a port of the world's
--- recorder, and its default answer is the one of a healthy driver.
--- ==============================================================================

local M = {}

local helpers = require("tests.helpers")

-- Locale keys whose text takes a value: the echo keeps the slot, so a caption
-- shows both the key it came from and the value it was given
local VALUE_KEYS = {
	["menu.llm.num_predictions_label"] = "%s",
	["menu.llm.context_length_label"] = "%s",
	["menu.llm.min_words_label"] = "%s",
	["menu.llm.max_words_label"] = "%s",
	["menu.llm.reset_label"] = "%s",
	["menu.llm.val_label"] = "%s",
	["menu.llm.delete_model_body"] = "%s",
	["menu.llm.prediction_count_label_one"] = "%d",
	["menu.llm.prediction_count_label_other"] = "%d",
}

--- Echoes a locale key, with its value slot when its text takes one.
--- @param key string
--- @return string
local function echo(key)
	local slot = VALUE_KEYS[key]
	return slot and (key .. " " .. slot) or key
end

--- A logger that keeps each formatted line by level.
--- @param world table
--- @return table logger
local function recording_logger(world)
	local logger = helpers.make_logger_stub()
	for _, level in ipairs({ "debug", "info", "warn", "error" }) do
		logger[level] = function(source, message, ...)
			local line = select("#", ...) > 0 and string.format(message, ...) or message
			-- A caught error carries its traceback: the first line names the cause
			line = line:gsub("\nstack traceback:.*", " <traceback>")
			world.log[#world.log + 1] = { level = level, source = source, text = line }
		end
	end
	return logger
end





-- ======================================
-- ======================================
-- ======= 1/ Faked Collaborators =======
-- ======================================
-- ======================================

--- The engine: its live identity follows the setters unless the case answers.
local function install_engine(world, port)
	local runtime = world.runtime
	local engine = {
		DEFAULT_STATE = {
			llm_enabled = false, llm_debounce = 0.35, llm_min_request_interval = 1.5,
			llm_model_mlx = "default-mlx", llm_model_ollama = "default-ollama",
			llm_context_length = 4096, llm_reset_on_nav = true, llm_temperature = 0.4,
			llm_num_predictions = 3, llm_arrow_nav_enabled = "arrow-default",
			llm_nav_modifiers = { "ctrl" }, llm_show_info_bar = "info-default",
			llm_val_modifiers = { "alt" }, llm_pred_indent = -2, llm_active_profile = "basic",
			llm_after_hotstring = "after-default", llm_auto_raise_temp = "raise-default",
			llm_min_words = 2, llm_max_words = 24, llm_streaming = "stream-default",
			llm_streaming_multi = "multi-default", llm_instant_on_word_end = "instant-default",
			llm_inline_autotype = "inline-default",
		},
		get_backend = port("engine.get_backend", function() return runtime.backend end),
		set_backend = port("engine.set_backend", function(value) runtime.backend = value; return true end),
		get_current_model = port("engine.get_current_model", function() return runtime.model end),
		set_llm_model_mlx = port("engine.set_llm_model_mlx", function(value) runtime.model = value; return true end),
		set_llm_model_ollama = port("engine.set_llm_model_ollama", function(value) runtime.model = value; return true end),
		is_backend_ready = port("engine.is_backend_ready", false),
		is_backend_load_failed = port("engine.is_backend_load_failed", false),
		configuration_idle = port("engine.configuration_idle", true),
		get_all_profiles = function() return {} end,
	}
	world.engine = engine
	package.loaded["ai.engine"] = engine

	package.loaded["ai.engine.api.mlx"] = {
		get_base_url = port("mlx.get_base_url", "http://127.0.0.1:3460"),
		get_port = port("mlx.get_port", 3460),
	}
	package.loaded["ai.engine.ollama.endpoint"] = {
		UNREACHABLE = "ollama-unreachable",
		get_base_url = port("ollama.get_base_url", "http://127.0.0.1:11435"),
	}
	package.loaded["ai.engine.api.ollama"] = {
		startup_idle = port("ollama.startup_idle", true),
		ensure_running = port("ollama.ensure_running", true),
		stop_owned_server = port("ollama.stop_owned_server", true),
		retire_owned_server = port("ollama.retire_owned_server", true),
	}
	package.loaded["ai.engine.ollama.deps_checker"] = {
		provisioning_idle = port("ollama.provisioning_idle", true),
		check_and_install_deps = port("ollama.check_and_install_deps", true),
	}
	world.mlx_deps_checker = {}
	package.loaded["ai.engine.local_servers.mlx_deps_checker"] = world.mlx_deps_checker
	package.loaded["ai.engine.ollama.local_model_offer"] = { set_installer = port("offer.set_installer") }
	package.loaded["ai.engine.agent.runner"] = { set_mode_persister = port("runner.set_mode_persister") }
	package.loaded["ai.engine.runtimes.mtplx"] = nil
end

--- Installs one module of the menu.
--- @param name string Module name under the menu.
--- @param members table
local function owner(name, members) package.loaded["ai.ui.menu." .. name] = members end

--- The menu's own owners: managers, panels, controllers.
local function install_menu_owners(world, port)
	world.models = {
		get_presets = port("models.get_presets", function() return {} end),
		get_actual_model_name = port("models.get_actual_model_name", function(name) return name end),
		backend_actual_model_name = port("models.backend_actual_model_name", function(_, name) return "actual:" .. name end),
		get_model_info = port("models.get_model_info", function() return {} end),
		create_requirement_owner = port("models.create_requirement_owner", function() return world.requirement_owner end),
		pause_requirements = port("models.pause_requirements", function() return true, false end),
		check_requirements = port("models.check_requirements", true),
		stop_mlx_server_if_needed = port("models.stop_mlx_server_if_needed", true),
		pull_ollama_model = port("models.pull_ollama_model", true),
		delete_ollama_model = port("models.delete_ollama_model", true),
	}
	world.requirement_owner = { "requirement-owner" }
	owner("models.manager", { new = port("models.new", function() return world.models end) })

	world.profiles_menu = { { title = "profile-child", fn = port("profile.child", "picked") } }
	world.profiles = {
		scope_idle = port("profiles.scope_idle", true),
		get_menu_item = port("profiles.get_menu_item", function()
			return { label = "profile-label", menu = world.profiles_menu }
		end),
	}
	owner("profiles_manager", { new = port("profiles.new", function() return world.profiles end) })

	world.settings = { scope_idle = port("settings.scope_idle", true),
		build_nav_modifier_menu = function() return { { title = "nav-child" } } end,
		build_val_modifier_menu = function() return { { title = "val-child" } } end }
	for _, name in ipairs({ "set_context_length", "reset_context_length", "set_min_words", "reset_min_words",
		"set_max_words", "reset_max_words", "apply_setting_transaction" }) do
		world.settings[name] = port("settings." .. name, "settings." .. name)
	end
	owner("settings_manager", { new = port("settings.new", function() return world.settings end) })

	world.switcher = { scope_idle = port("switcher.scope_idle", true),
		get_display_model_name = port("switcher.get_display_model_name", function(name) return name end),
		get_model_power_level = port("switcher.get_model_power_level", 7) }
	for _, name in ipairs({ "switch_model", "disable_model", "apply_recommended_prompt_profile",
		"guarded_check_requirements", "set_llm_profile", "settle_recovery_debts",
		"dispatch_resumable_requirements" }) do
		world.switcher[name] = port("switcher." .. name, true)
	end
	owner("models.switcher", { new = port("switcher.new", function() return world.switcher end) })

	world.trigger = {}
	for _, name in ipairs({ "bind_hotkey", "activate_hotkey", "apply_llm_profile_shortcut", "arm_shortcuts",
		"disarm_shortcuts", "restore_shortcuts" }) do
		world.trigger[name] = port("trigger." .. name, true)
	end
	owner("trigger_orchestrator", { new = port("trigger.new", function() return world.trigger end) })

	world.startup_runtime = { arm = port("startup.arm", true), disarm = port("startup.disarm", true) }
	world.check_startup = function() return "startup" end
	owner("startup_controller", { new = port("startup.new", function()
		return world.check_startup, port("startup.scope_idle", true), world.startup_runtime
	end) })
end

--- The menu's parts that hold no transaction of their own: locks, probe, page, panels.
local function install_menu_parts(world, port)
	world.locks = { apply_preference = port("locks.apply_preference", true), scope_idle = port("locks.scope_idle", true) }
	owner("prediction_lock_registry", { new = port("locks.new", function() return world.locks end) })

	world.probe = { request = port("probe.request", true), cancel = port("probe.cancel", true),
		is_pending = port("probe.is_pending", false), scope_idle = port("probe.scope_idle", true) }
	owner("models.ollama_enable_probe", { new = function() return world.probe end })

	owner("scope_runtime", { new = port("scope.new", function() return { "scope-runtime" } end) })
	owner("warmup_controller", { warmup = function() end })
	owner("runtime_install_offer", { select = port("install.select", true),
		select_ollama = port("install.select_ollama", true), install_ollama = port("install.install_ollama", true),
		is_installed = port("install.is_installed", true) })
	owner("unreachable_backend_offer", { offer = port("unreachable.offer", true) })
	owner("models.mlx_repair_offer", { set_resume = port("repair.set_resume") })
	owner("models.selector_page", { bind = port("page.bind"), refresh = port("page.refresh"),
		caption = port("page.caption", "page-caption"), open = port("page.open", "opened"),
		is_bound = port("page.is_bound", false), use_local_server = port("page.use_local_server", "switching") })

	owner("panels.backend_panel", { is_apple_silicon = port("backend.is_apple_silicon", false),
		scope_idle = port("backend.scope_idle", true), runtime_label = function() return "label" end })
	owner("panels.api_panel", { active_entry_caption_text = port("api.caption", "api-entry") })
	owner("panels.agent_panel", { build = port("agent.build", "agent-item") })
	owner("panels.trigger_panel", { build = port("trigger_panel.build", function()
		return { { title = "trigger-child" } }
	end) })
	owner("panels.streaming_panel", { build = port("stream_panel.build", function()
		return { { title = "display-child" } }
	end) })
	owner("panels.temperature_panel", { build = port("temperature_panel.build", function()
		return { commands = { llm_auto_raise_temperature = function() end },
			state_getters = { llm_auto_raise_enabled = function() return true end,
				llm_auto_raise_ready = function() return true end } }
	end) })
end

--- The driver services under the menu: files, processes, dialogs, timers.
function M.install_services(world, port)
	package.loaded["core.logger.engine.logger"] = recording_logger(world)
	package.loaded["core.ui.engine.notifications"] = { notify = port("notify", true) }
	package.loaded["core.ui.engine.dialog_util"] = { block_alert = port("dialog.block_alert", "button.cancel") }
	package.loaded["core.i18n.engine.i18n"] = { get = echo, section = echo }
	package.loaded["shortcuts.ui.menu.utils"] = {}
	package.loaded["core.process.adapters.shell_runner"] = { spawn = port("shell.spawn", function()
		return { start = port("shell.start", true) }
	end) }
	package.loaded["core.ui.ui.window_toggle"] = { set_opener = port("window.set_opener") }
	package.loaded["settings.ui.menu.paths"] = { get = port("paths.get", "/config/config.toml") }
	package.loaded["settings.engine.migration.migrate"] = {
		read_only_reason = port("migrate.read_only_reason"), read_only_status = port("migrate.read_only_status") }
	package.loaded["core.events.timer_scheduler"] = {
		every = port("timer.every", function(_, tick) world.tick = tick; return { timer = {} }, true end),
		after = port("timer.after", function(_, callback)
			local handle = { timer = {} }
			world.resume_timer = function() handle.timer = nil; callback() end
			return handle, true
		end),
		cancel = port("timer.cancel", function(handle) handle.timer = nil; return true end),
	}
	package.loaded["updater.ui.download_window"] = nil
end

--- Installs the engine and every owner of the menu.
--- @param world table
--- @param port function The recorder's port builder.
function M.install_owners(world, port)
	install_engine(world, port)
	install_menu_owners(world, port)
	install_menu_parts(world, port)
end

return M
