--- tests/support/platform/boot_entry_fakes.lua

--- ==============================================================================
--- MODULE: Boot Entry Fakes
--- DESCRIPTION:
--- What every port and dependency of init.lua answers in a healthy boot. The
--- boot world records each call; a test overrides single fields.
---
--- FEATURES & RATIONALE:
--- 1. Only answers the entry point branches on are spelled out. Every other
---    function of a listed module answers true.
--- 2. User-facing text is the key it was read by, so a test names what the user
---    is told without copying a translation.
--- ==============================================================================

local M = {}

M.ABSENT = setmetatable({}, { __name = "absent" })

--- Modules loaded from their real file: the entry point's own orderings and
--- refusals run through them.
M.REAL = {
	["core.lifecycle.engine.startup_transaction"] = true,
	["core.lifecycle.engine.shutdown.teardown_transaction"] = true,
	["core.lifecycle.engine.shutdown.emergency_exit"] = true,
	["core.text.engine.number_policy"] = true,
	["core.text.engine.table_util"] = true,
	["diagnostics.engine.reports.error_description"] = true,
	["keyboard.engine.absent"] = true,
	["layouts.ui.menu.quit_layout"] = true,
	["onboarding.ui.asked_windows"] = true,
}

--- Dependencies whose healthy answer is plain success.
local PLAIN = {
	"_generated.action_catalogue", "ai.engine.bootstrap.boot_cleanup", "ai.engine.ollama.deps_checker",
	"ai.engine.local_servers.mlx_deps_checker", "ai.ui.menu.runtime_install_offer",
	"core.fs.adapters.file_system", "core.fs.engine.file_watchers", "core.lifecycle.engine.collector_pacing",
	"core.lifecycle.engine.direct_require", "core.lifecycle.engine.driver_control",
	"core.logger.engine.perf_budget", "core.text.engine.toml.reader", "core.text.engine.toml_codec.writer",
	"core.timing.engine.deferred_work", "core.ui.engine.dock_icon", "core.ui.ui.builder",
	"core.ui.ui.window_toggle", "diagnostics.adapters.reload_breadcrumb", "diagnostics.engine.field_run.field_run",
	"diagnostics.ui.field_check", "diagnostics.ui.healthcheck.report", "diagnostics.ui.report_shortcut",
	"clipboard.engine.history_owner", "shortcuts.engine.script_control",
	"hotstrings.engine.catalogue.extension_live", "hotstrings.engine.matcher.choice_catalogue",
	"hotstrings.engine.template.runtime", "hotstrings.ui.hotstring_editor", "hotstrings.ui.hotstring_editor.opening",
	"hotstrings.ui.hotstrings_config_window", "hotstrings.ui.hotstring_palette", "keyboard.ui.legacy_rules_cleanup",
	"layouts.engine.registry.install", "menu.engine.ui_restore", "menu.ui.builder.accessibility_rows",
	"onboarding.engine.import_request", "onboarding.engine.widgets_request", "onboarding.ui.permission_dialog", "onboarding.ui.permission_dialog.assistant",
	"onboarding.ui.permission_dialog.login_items_guide", "platform.input.keyboard_geometry",
	"settings.engine.folder_locality", "settings.engine.registry_cache", "settings.engine.scope.script_scope",
	"settings.ui.menu.unused_keys_cleanup", "tap_hold.ui.tap_holds_status", "updater.engine.boot_ready",
	"updater.engine.config_backup", "updater.engine.relocation_leftover",
}

--- A native timer that can be stopped.
local function native_timer(world, delay, fn)
	local timer = { delay = delay, fn = fn }
	function timer.stop(self)
		world:record("hs.timer.stop", self.delay)
		self.cancelled = true
		return true
	end
	world.native_timers = world.native_timers or {}
	world.native_timers[#world.native_timers + 1] = timer
	return timer
end

--- The `os` library of the boot: the environment a launcher exports.
function M.os_port(world, options)
	local env = {
		HOME = "/Users/probe",
		ERGOPTI_LAUNCHER_PID = "4321",
		ERGOPTI_LAUNCHER_VERSION = "1.2.3",
		ERGOPTI_LAUNCHER_DEVICE = "7",
		ERGOPTI_LAUNCHER_INODE = "99",
	}
	for name, value in pairs(options.env or {}) do env[name] = value or nil end
	return {
		getenv = function(name) return env[name] end,
		exit = function(code)
			world.exits[#world.exits + 1] = code
			world:record("os.exit", code)
		end,
		time = os.time,
		date = os.date,
		clock = os.clock,
	}
end

--- The `io` library of the boot: only the files the test declares exist, and a
--- mode or a format the real library refuses is refused here too.
function M.io_port(world)
	return {
		open = function(path, mode)
			assert(mode == nil or mode:match("^[rwa]%+?b?$"), "bad argument #2 to 'open' (invalid mode)")
			local text = world.files and world.files[path]
			if text == nil then return nil, path .. ": No such file or directory" end
			world:record("io.open", path)
			return {
				read = function(_, format)
					assert(format == "a" or format == "*a", "bad argument #1 to 'read' (invalid format)")
					return text
				end,
				close = function()
					world:record("io.close", path)
					return true
				end,
			}
		end,
	}
end

--- The `hs` global of the boot.
function M.hs_port(world, options)
	world.files = options.files or {}
	world.dirs = options.dirs or {}
	local function attributes(path)
		if world.files[path] then return { mode = "file" } end
		if world.dirs[path] then return { mode = "directory" } end
		return nil
	end
	local hs = {
		configdir = "/Users/probe/.hammerspoon",
		processInfo = { processID = 1234, bundleID = "fr.probe.driver", bundlePath = "/Applications/Probe.app" },
		fs = {
			currentDir = function() return "/cwd" end,
			attributes = attributes,
			pathToAbsolute = function(path) return path end,
		},
		logger = {
			new = function(id, level)
				world:record("hs.logger.new", id, level)
				return {}
			end,
		},
		notify = {
			new = function(opts)
				world:record("hs.notify.new", opts)
				return { send = function() end }
			end,
		},
		timer = {
			doAfter = function(delay, fn)
				world:record("hs.timer.doAfter", delay)
				return native_timer(world, delay, fn)
			end,
			secondsSinceEpoch = function() return 1000 end,
		},
		dialog = {
			blockAlert = function(title, text, button)
				world:record("hs.dialog.blockAlert", title, text, button)
				world.dialogs[#world.dialogs + 1] = { title = title, text = text, button = button }
				return button
			end,
		},
		settings = {},
		reload = function(...) world:record("hs.reload", ...) end,
	}
	for key, value in pairs(options.hs or {}) do hs[key] = value end
	return hs
end

--- The central logger: every line is kept with its level.
local function logger_spec(world)
	local spec = {}
	for _, level in ipairs({ "trace", "debug", "done", "info", "start", "success", "warn", "error", "evidence" }) do
		spec[level] = function(name, fmt, ...)
			local text = select("#", ...) > 0 and string.format(fmt, ...) or tostring(fmt)
			world.logs[#world.logs + 1] = { level = level, name = name, text = text }
		end
	end
	spec.classify_async_sink_boot_environment = function() return "managed" end
	spec.callback = function(_, _, fn) return fn() end
	spec.pcall = function(_, fn) return pcall(fn) end
	spec.logs_dir = function() return "/Users/probe/Logs" end
	spec.today_log_path = function() return "/Users/probe/Logs/today.log" end
	spec.today_errors_path = function() return "/Users/probe/Logs/today-errors.log" end
	spec.set_async_sink_failure_handler = function(handler)
		world.sink_failure = handler
		return true
	end
	spec.set_error_notification_handler = function(handler) world.error_handler = handler end
	return spec
end

--- The timer scheduler: deferred work runs only when the test asks.
local function scheduler_spec(world)
	return {
		RAW = { "after", "cancel" },
		after = function(delay, fn)
			local handle = { delay = delay, fn = fn }
			world.timers[#world.timers + 1] = handle
			return handle, true
		end,
		every = function(delay, fn) return { delay = delay, fn = fn }, true end,
		cancel = function(handle)
			if handle then handle.cancelled = true end
			return true
		end,
		now = function() return 500 end,
	}
end

--- The keyboard-owning modules.
local function owner_specs(world)
	local personal = { enabled = nil }
	return {
		["gestures.engine"] = {},
		["shortcuts.engine"] = {
			karabiner_script_chords = function() return {} end,
		},
		["hotstrings.engine.expander"] = {
			get_trigger_char = function() return "★" end,
			get_base_delay = function() return 0.5 end,
			with_hotstring_delays = function() return true end,
			get_sections = function() return nil end,
			list_toml_groups = function() return {} end,
			collision_report = function() return nil end,
		},
		["hotstrings.engine.dynamic"] = {
			DEFAULT_STATE = { dynamichotstrings_user_code_time_activation_seconds = 2,
				dynamichotstrings_user_code_enabled = false, personal_info = true },
			set_enabled = function(value)
				personal.enabled = value
				return true
			end,
			is_enabled = function() return personal.enabled end,
		},
		["keyboard.engine"] = {
			get_enabled = function() return false end,
			virtual_keyboard_form = function() return "ansi" end,
		},
		["keyboard.adapters.karabiner.lease_controller"] = {
			is_initialized = function() return false end,
			status = function() return "uninitialized" end,
		},
		["keyboard.adapters.karabiner.lease_helper"] = { resolve = function() return "/Applications/helper" end },
		["keyboard.adapters.karabiner.ke_lifecycle"] = { HS_BOOT_READY_SETTING_KEY = "boot_ready" },
		["keyboard.adapters.event_tap_gate"] = {
			is_open = function() return true end,
			on_change = function(name, fn) world.gate_listener = { name = name, fn = fn } end,
		},
		["platform.input.synthetic_input"] = {},
		["menu.ui"] = { start = function() return "menubar" end },
		["onboarding.ui"] = { should_run = function() return false end },
	}
end

--- Everything about the launcher process, its identity and its authority.
local function lifecycle_specs(world)
	return {
		boot_guard = { is_guarded = function(first) return first == "guarded" end },
		["core.lifecycle.engine.dev_source"] = {
			root = function() return nil end,
			is_active = function() return false end,
			payload_driver_dir = function() return "/payload" end,
			payload_searcher = function() return function() return nil end end,
		},
		["core.lifecycle.engine.reload.instance_admission"] = {
			ADMIT = "admit",
			LAUNCHER_BUNDLE_ID = "fr.probe.launcher",
			decide = function() return "admit" end,
			may_exit_process = function() return false end,
			shows_dialog = function() return false end,
			describe = function() return "pid 1234" end,
		},
		["core.lifecycle.engine.reload.guard"] = {
			take_started = function() return nil end,
			is_reloading = function() return false end,
		},
		["core.lifecycle.engine.reload.pause_handoff"] = {},
		["core.lifecycle.engine.launcher_environment"] = { presence = function() return { "PID" }, {} end },
		["core.lifecycle.engine.launcher_guard"] = {
			watch_quit_request = function(fn)
				world.quit_request = fn
				return true
			end,
			watch_activation = function() return function() end end,
		},
		["core.lifecycle.engine.shutdown.termination_coordinator"] = {
			is_initialized = function() return world.coordinator ~= nil end,
			init = function(ports)
				world.coordinator = ports
				return true
			end,
			request_reload = function() return true end,
			pending_kind = function() return "reload" end,
			pending_reason = function() return "probe" end,
		},
		["updater.engine"] = { is_local_source = function() return false end },
		["platform.focus.running_application"] = { by_bundle_id = function() return nil end },
		["core.text.engine.identifiers"] = { field_report = { environment = "ERGOPTI_FIELD_RUN_ROOT" } },
	}
end

--- Onboarding, permissions and the folders the boot resolves.
local function environment_specs(world)
	return {
		["onboarding.adapters.accessibility_permission"] = { is_trusted = function() return true end },
		["onboarding.engine.accessibility_wait"] = { POLL_SECONDS = 1, is_waiting = function() return false end,
			ask_again = function() return false end },
		["onboarding.engine.accessibility_monitor"] = {
			start = function(ports)
				world.monitor = ports
				return true
			end,
		},
		["onboarding.engine.former_identity_notice"] = {
			production_deps = function() return {} end,
			run = function() return false end,
			run_rename_failure = function() return false end,
			run_engine_rename = function() return false end,
		},
		["core.fs.adapters.legacy_folder_migration"] = { stop_on_failure = function() return false end },
		["core.fs.adapters.storage"] = { get = function() return nil end },
		["core.fs.adapters.toml_cache"] = { stats = function() return { hits = 1, misses = 2, writes = 3, enabled = true } end },
		["core.fs.engine.app_dirs"] = { macos = { cache_relative = "Library/Caches/Probe" } },
		["core.fs.engine.dir"] = { entries = function(path) return world.dirs[path] or {} end },
		["core.fs.engine.native_path"] = {
			directory_prefix = function(path) return path:match("^(.*/)") end,
			with_trailing_separator = function(path) return (path:gsub("/*$", "/")) end,
			without_trailing_separators = function(path) return (path:gsub("/+$", "")) end,
		},
		["core.fs.engine.paths"] = { shared = function(relative) return "/shared/" .. relative end },
		["settings.engine.paths"] = {
			get_config_dir = function() return "/cfg/" end,
			get_logs_dir = function() return "/Users/probe/Logs" end,
			get = function(key) return "/cfg/" .. key .. "/" end,
		},
		["settings.engine.factory_reset_journal"] = {
			path_for = function(path) return path .. ".reset" end,
			create = function() return { reconcile = function() return true end } end,
		},
	}
end

--- Settings, locale, profiler and diagnostics.
local function service_specs(world, options)
	local complete = false
	local stage = "start"
	return {
		["core.logger.engine.logger"] = logger_spec(world),
		["core.events.timer_scheduler"] = scheduler_spec(world),
		["core.logger.adapters.boot_journal"] = {
			read_privacy_policy = function() return "{}" end,
			describe_path = function() return "local" end,
		},
		["core.logger.engine.boot_profiler"] = {
			stage = function(name) stage = name end,
			current_stage = function() return stage end,
			complete = function() complete = true end,
			is_complete = function() return complete end,
		},
		["core.i18n.engine.i18n"] = {
			get = function(key, ...)
				local parts = { "i18n:" .. key, ... }
				return table.concat(parts, "|")
			end,
		},
		["core.i18n.engine.locale"] = {
			set_display_provider = function(provider) world.display_provider = provider end,
		},
		["core.ui.engine.notifications"] = {
			notify = function(title, body, kind)
				world.notifications[#world.notifications + 1] = { title = title, body = body, kind = kind }
				return true
			end,
		},
		["diagnostics.adapters.boot_fatal"] = {
			KIND_RUNTIME = "runtime",
			report = function() return options.launcher_listens ~= false end,
			presentation = function(owner, booted, running)
				if booted then return "runtime", owner, "startup.runtime_stopped" end
				return "boot", running, "dialog.fatal_error.cannot_start"
			end,
		},
		["diagnostics.engine.reports.crash_reporter"] = { report = function(err) return { err = err } end },
		["diagnostics.ui.error_dialog"] = {},
		["metrics.engine.perf.phase_stats"] = { now = function() return 0 end, stop = function() return 1 end },
		["core.timing.engine.timings"] = { sec = function() return 1 end, ms = function() return 100 end },
		["menu.engine.manifest_reader"] = {
			find_entry_by_path = function() return { default = "INFO" } end,
			default_for = function(key) return "default:" .. key end,
		},
		["settings.engine.keys"] = {
			KEY = { SCRIPT_LOG_LEVEL = "log_level", HOTSTRINGS_TRIGGER_CHAR = "trigger_char",
				LLM_ENABLED = "llm_enabled", LAYOUT_VIRTUAL_KEYBOARD = "virtual_keyboard" },
			LEAF = { LOG_LEVEL = "log_level_leaf" },
		},
		["settings.engine.overrides"] = { read_native_value = function() return nil end },
		["settings.engine.preferences.preferences"] = {
			load = function() return {} end,
			current_view = function() return {} end,
		},
		["settings.engine.migration.migrate"] = {
			REGISTRY_PATH = "settings/data/migrations.toml",
			load_context = function() return { context = true } end,
			boot = function() return { outcome = "current" } end,
			read_only_notice_key = function() return nil end,
		},
		["tap_hold.engine.file"] = {
			config_toml_path_for = function() return "/cfg/ConfigTomlPath/" end,
		},
		["tap_hold.engine.shared_file"] = { FILE_NAME = "tap_hold.toml" },
	}
end

--- The hotstring catalogue, the layouts and the AI backend.
local function catalogue_specs()
	return {
		["ai.engine"] = { DEFAULT_STATE = { llm_enabled = false } },
		["ai.engine.api.backend_detector"] = {
			BACKEND_MLX = "mlx",
			BACKEND_OLLAMA = "ollama",
			effective_backend = function() return "mlx" end,
		},
		["hotstrings.engine.catalogue.files"] = {
			is_category_file = function(name) return name:match("%.toml$") ~= nil and name:sub(1, 1) ~= "_" end,
		},
		["hotstrings.engine.catalogue.extension_packs"] = {
			route = function(_, own) return own, nil end,
			unbundled_routes = function() return {} end,
			catalogue = function() return {} end,
			load = function() return {} end,
			source = function() return nil end,
		},
		["hotstrings.engine.catalogue.config"] = {},
		["hotstrings.engine.catalogue.personal_files"] = { components = function() return nil end },
		["hotstrings.engine.catalogue.personal_hotstrings"] = {
			load = function() return {} end,
			is_personal_group = function() return false end,
		},
		["hotstrings.engine.common_hotstrings_boot"] = { load = function() return { committed = true } end },
		["hotstrings.engine.languages"] = {
			packs = function() return {} end,
			group_id = function(language, stem) return language .. "_" .. stem end,
		},
		["hotstrings.engine.extensions"] = { parse_category_key = function() return nil end },
		["hotstrings.engine.magic_key_display"] = { display_text = function(text) return text end },
		["hotstrings.engine.expander.game_chat_mode"] = { listed_games = function() return {} end },
		["hotstrings.engine.dynamic.typography.typography_settings"] = { of_state = function() return {} end },
		["core.text.engine.toml_codec.codec"] = { decode = function() return {} end },
		["dictionary.engine.dictionary_layer"] = { of_state = function(state) return { of_state = state } end },
		["dictionary.engine.layer_ports"] = { production = function() return {} end },
		["layouts.engine.registry.emulation"] = { caps_lock_level = function() return false end },
		["layouts.engine.pending_layout_activation"] = { production_deps = function() return {} end },
		["layouts.engine.probe_leftovers"] = {
			production_deps = function() return {} end,
			run = function(resume) resume() end,
		},
	}
end

--- Builds every module's answers for one boot.
--- @param world table
--- @param options table The boot options; `modules` overrides single fields.
--- @return table specs Module name to fields.
function M.specs(world, options)
	local specs = {}
	for _, name in ipairs(PLAIN) do specs[name] = {} end
	for _, group in ipairs({ owner_specs(world), lifecycle_specs(world), environment_specs(world),
		service_specs(world, options), catalogue_specs() }) do
		for name, spec in pairs(group) do specs[name] = spec end
	end
	for name, fields in pairs(options.modules or {}) do
		specs[name] = specs[name] or {}
		for key, value in pairs(fields) do specs[name][key] = value end
	end
	return specs
end

return M
