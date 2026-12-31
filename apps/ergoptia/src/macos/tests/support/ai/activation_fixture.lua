--- tests/support/ai/activation_fixture.lua

--- ==============================================================================
--- MODULE: LLM Activation Fixture
--- DESCRIPTION:
--- Owns direct injections and cached consumers for construction and callback work.
--- ==============================================================================

local helpers = require("tests.helpers")

local OWNED_MODULES = {
	"core.network.adapters.http_client",
	"ai.ui.menu.models.ollama_enable_probe",
	"ai.engine.settings.enable_admission_core",
	"core.logger.engine.logger",
	"menu.engine.manifest_reader",
	"core.ui.engine.notifications",
	"core.i18n.engine.i18n",
	"shortcuts.ui.menu.utils",
	"ai.engine",
	"ai.ui.menu.models.manager",
	"ai.ui.menu.profiles_manager",
	"ai.engine.settings.profiles",
	"ai.ui.menu.settings_manager",
	"ai.ui.menu.panels.temperature_panel",
	"ai.ui.menu.panels.streaming_panel",
	"ai.ui.menu.warmup_controller",
	"ai.ui.menu.panels.backend_panel",
	"ai.ui.menu.panels.trigger_panel",
	"ai.ui.menu.panels.api_panel",
	"ai.ui.menu.models.selector_page",
	"ai.ui.menu.models.switcher",
	"ai.engine.api.mlx",
	"ai.ui.menu.startup_controller",
	"ai.ui.menu.trigger_orchestrator",
	"ai.ui.menu.layout",
	"menu.engine.manifest_menu",
	"ai.engine.local_servers.mlx_deps_checker",
	"ai.engine.ollama.deps_checker",
	"ai.ui.menu.runtime_install_offer",
	"ai.ui.menu.models.mlx_repair_offer",
	"ai.engine.local_servers.mlx_bootstrap_diagnosis",
	"ai.engine.api.backend_detector",
	"core.events.timer_scheduler",
	"ai.ui.menu.activation_pause_owner",
	"diagnostics.adapters.event_provenance",
	"platform.input.synthetic_input",
	"platform.input.keycodes",
	"gestures.engine.engine",
	"gestures.engine.actions",
	"platform.input.key_state",
	"ai.engine.local_servers.warmup_controller",
	"ai.engine.api.ollama",
	"ai.engine.api.remote",
	"metrics.ui.wpm.menubar",
	"metrics.ui.wpm.widget",
	"keyboard.engine.runtime.onboarding",
	"core.ui.ui.tooltip",
	"shortcuts.engine.script_control",
	"ai.ui.menu",
	"ai.ui.menu.prediction_lock_registry",
	"ai.ui.menu.profile_label",
	"core.ui.engine.dialog_util",
	"core.process.adapters.shell_runner",
	"core.timing.engine.deferred_work",
	"ai.ui.menu.panels.local_server_panel",
	"ai.ui.menu.unreachable_backend_offer",
	"ai.engine.local_servers.local_servers",
	"ai.engine.ollama.endpoint",
}

-- The local OpenAI-compatible servers of common/ai/data/local_servers.json
local LOCAL_SERVER_ORDER = { "omlx", "lmstudio", "llamacpp", "jan" }
local LOCAL_SERVERS = {
	omlx = { label = "oMLX", base_url = "http://localhost:8000/v1" },
	lmstudio = { label = "LM Studio", base_url = "http://localhost:1234/v1" },
	llamacpp = { label = "llama.cpp / LocalAI", base_url = "http://localhost:8080/v1" },
	jan = { label = "Jan", base_url = "http://localhost:1337/v1" },
}

local function build_fixture(backend, save_results, options)
	-- Bind the real shared row policy before the fixture installs its menu port.
	local native_renderer = require("menu.engine.manifest_menu")
	options = options or {}
	local noop = function() end
	local calls = {
		version_requests = {},
		service_repairs = 0,
		bootstrap = 0,
		requirements = 0,
		notifications = 0,
		updates = 0,
		saves = 0,
		keymap_states = {},
		runtime_models = {},
		display_models = {},
		pause_owners = {},
		resume_timers = {},
		timer_cancel_handles = {},
	}
	local paused = false
	local pause_epoch = 0
	local state = {
		llm_enabled = false,
		llm_backend = backend,
		llm_model = options.model ~= nil and options.model or "candidate-model",
		llm_num_predictions = 1,
		llm_min_words = 1,
		llm_max_words = 16,
		llm_context_length = 2048,
		llm_temperature = 0.1,
		llm_reset_on_nav = true,
		llm_active_profile = "basic",
		llm_profile_shortcuts = {},
		llm_user_profiles = {},
	}
	local last_attempted_enabled = false
	local runtime_enabled = false
	local runtime_backend = options.runtime_backend or backend
	local runtime_model = options.runtime_model or "old-runtime"
	local runtime_display_model = options.runtime_display_model or "old-display"
	local MenuLLM, deps
	local nested_factory_result
	local nested_backend_result
	local timer_cancel_mode = "true"
	local function strict_result(mode, label)
		if mode == "throw" then error(label .. " injected refusal") end
		if mode == "nil" then return nil end
		if mode == "false" then return false end
		return true
	end
	local backend_setter
	backend_setter = function(value)
		calls.backend_setters = (calls.backend_setters or 0) + 1
		local call_index = calls.backend_setters
		runtime_backend = value
		local mode = call_index == 1 and options.backend_setter_mode or nil
		if call_index == 1 and options.backend_direct_successor == true then
			nested_backend_result = backend_setter(
				options.backend_direct_successor_target or "mlx")
		end
		if call_index == 1 and options.backend_reenter == true then
			local nested_state = {}
			for key, item in pairs(state) do nested_state[key] = item end
			nested_state.llm_backend = options.backend_reenter_target or "mlx"
			nested_state.llm_model = nil
			local nested_deps = {}
			for key, item in pairs(deps) do nested_deps[key] = item end
			nested_deps.state = nested_state
			nested_deps.active_tasks = {}
			nested_factory_result = MenuLLM.create(nested_deps)
		end
		return strict_result(mode, "backend setter")
	end

	package.loaded["core.logger.engine.logger"] = {
		debug = noop, info = noop, warn = noop, error = noop, done = noop,
		start = noop, success = noop,
		callback = function(_, _, callback, ...)
			return xpcall(callback, debug.traceback, ...)
		end,
	}
	calls.runtime_notices = {}
	calls.offers = 0
	calls.notices = {}
	package.loaded["core.ui.engine.notifications"] = {
		notify = function(message, body, kind, on_click)
			calls.notices[#calls.notices + 1] = { title = message, body = body, kind = kind, on_click = on_click }
			if message == "notify.llm_enabled" or message == "notify.llm_disabled" then
				calls.notifications = calls.notifications + 1
			elseif message == "ollama.runtime_missing_title"
				or message == "mlx.runtime_missing_title" then
				calls.runtime_notices[#calls.runtime_notices + 1] = body
			end
			return true
		end,
	}
	-- The Ollama download offer: the choice is the button label, as i18n echoes keys.
	-- The unreachable-backend error picks through options.offer_pick(dialog),
	-- which returns the chosen index, or nil to keep the AI off.
	calls.offer_dialogs = {}
	package.loaded["core.ui.engine.dialog_util"] = {
		block_alert = function()
			calls.offers = calls.offers + 1
			return options.ollama_offer_choice or "ollama.native_offer_keep"
		end,
		choose = function(title, message, choices, cancel_label, ok_label)
			local dialog = {
				title = title, message = message, choices = choices,
				cancel = cancel_label, ok = ok_label,
			}
			calls.offer_dialogs[#calls.offer_dialogs + 1] = dialog
			if type(options.offer_pick) ~= "function" then return nil end
			return options.offer_pick(dialog)
		end,
	}
	local locale_file = assert(io.open(helpers.shared("core/i18n/data/locales/en.json"), "r"))
	local profile_strings = assert(require("core.text.engine.json").decode(locale_file:read("*a")))
	assert(locale_file:close())
	local function fixture_caption(key)
		if key:match("^menu%.profiles%.") or key:match("^llm%.profile%.") then return profile_strings[key] or key end
		return key
	end
	-- format keeps its arguments visible: "key|arg1|arg2"
	package.loaded["core.i18n.engine.i18n"] = {
		get = fixture_caption,
		format = function(key, ...)
			local parts = { key }
			local args = table.pack(...)
			for index = 1, args.n do parts[#parts + 1] = tostring(args[index]) end
			return table.concat(parts, "|")
		end,
	}
	-- The local servers answer only once swept, as a real sweep publishes them
	calls.sweeps = 0
	local swept = false
	local function local_verdict(id)
		local models = type(options.local_servers_up) == "table" and options.local_servers_up[id] or nil
		if not swept or models == nil then
			return { status = "down", base_url = LOCAL_SERVERS[id].base_url, models = {} }
		end
		return { status = "up", base_url = LOCAL_SERVERS[id].base_url, models = models }
	end
	package.loaded["ai.engine.local_servers.local_servers"] = {
		ORDER = LOCAL_SERVER_ORDER,
		SERVERS = LOCAL_SERVERS,
		STATUS_UP = "up",
		STATUS_NEEDS_KEY = "needs_key",
		STATUS_DOWN = "down",
		result = local_verdict,
		detected = function()
			local ids = {}
			for _, id in ipairs(LOCAL_SERVER_ORDER) do
				if local_verdict(id).status ~= "down" then ids[#ids + 1] = id end
			end
			return ids
		end,
	}
	-- The engine menu's switch to a server: stores its entry, selects the API backend
	calls.server_switches = {}
	package.loaded["ai.ui.menu.panels.local_server_panel"] = {
		rows = function() return {} end,
		set_agent_context = noop,
		use_server = function(id, model, on_selected)
			calls.server_switches[#calls.server_switches + 1] = { id = id, model = model }
			state.llm_backend = "api"
			runtime_backend = "api"
			if type(on_selected) == "function" then on_selected(true) end
			return true
		end,
	}
	package.loaded["shortcuts.ui.menu.utils"] = {}
	package.loaded["ai.engine"] = {
		api_remote = {
			detect_local_servers = function(on_done)
				calls.sweeps = calls.sweeps + 1
				swept = true
				if type(on_done) == "function" then on_done(true) end
				return true
			end,
		},
		DEFAULT_STATE = {
			llm_enabled = false,
			llm_backend = "ollama",
			llm_ollama_port = 11434,
			llm_ollama_owned_port = 11435,
			llm_model_mlx = "",
			llm_model_ollama = "",
			llm_num_predictions = 1,
			llm_min_words = 1,
			llm_max_words = 16,
			llm_context_length = 2048,
			llm_temperature = 0.1,
			llm_nav_modifiers = {},
			llm_val_modifiers = {},
		},
		set_backend = backend_setter,
		get_backend = function() return runtime_backend end,
		get_current_model = function() return runtime_model end,
		set_llm_model_mlx = function(value)
			calls.model_setters = (calls.model_setters or 0) + 1
			runtime_model = value
			local mode = calls.model_setters == 1 and options.model_setter_mode or nil
			return strict_result(mode, "model setter")
		end,
		set_llm_model_ollama = function(value)
			calls.model_setters = (calls.model_setters or 0) + 1
			runtime_model = value
			local mode = calls.model_setters == 1 and options.model_setter_mode or nil
			return strict_result(mode, "model setter")
		end,
	}

	local models = {
		create_requirement_owner = function() return {} end,
		pause_requirements = function() return true, false end,
		get_presets = function() return {} end,
		get_actual_model_name = function(name) return name end,
		get_model_info = function() return {} end,
		get_model_ram = function() return 0 end,
		check_requirements = function(_, on_ok, on_fail, requirement_opts)
			calls.requirements = calls.requirements + 1
			calls.requirements_ok = on_ok
			calls.requirements_fail = on_fail
			calls.requirements_opts = requirement_opts
			if options.requirements_sync_success then on_ok() end
			if options.requirements_sync_cancel then on_fail(options.requirements_sync_cancel) end
			if options.requirements_throw then error("requirements exploded") end
			if options.requirements_mode == "false" then return false end
			if options.requirements_mode == "nil" then return nil end
			return true
		end,
	}
	package.loaded["ai.ui.menu.models.manager"] = { new = function()
		calls.models_constructed = (calls.models_constructed or 0) + 1
		return models
	end }
	local genuine_profiles_new
	package.loaded["ai.ui.menu.profiles_manager"] = {
		new = function(deps)
			calls.profiles_constructed = (calls.profiles_constructed or 0) + 1
			calls.profile_deps = deps
			if type(options.delete_recovery_gate) == "function" then
				deps.settle_profile_delete_recovery = options.delete_recovery_gate
			end
			if type(options.candidate_recovery_gate) == "function" then
				deps.settle_profile_candidate_recovery = options.candidate_recovery_gate
			end
			if options.profile_constructor_mode ~= nil then
				return strict_result(options.profile_constructor_mode,
					"profile constructor")
			end
			local manager = genuine_profiles_new(deps, models)
			-- The real constructor owns recovery gates; restore only the explicit fault injections afterward.
			if type(options.delete_recovery_gate) == "function" then deps.settle_profile_delete_recovery = options.delete_recovery_gate end
			if type(options.candidate_recovery_gate) == "function" then deps.settle_profile_candidate_recovery = options.candidate_recovery_gate end
			return manager
		end,
	}
	package.loaded["ai.ui.menu.settings_manager"] = {
		new = function()
			calls.settings_constructed = (calls.settings_constructed or 0) + 1
			return {
				scope_idle = function() return options.scope_blocked ~= true end,
				build_nav_modifier_menu = function() return {} end,
				build_val_modifier_menu = function() return {} end,
				set_context_length = noop,
				reset_context_length = noop,
				set_min_words = noop,
				reset_min_words = noop,
				set_max_words = noop,
				reset_max_words = noop,
				set_temperature = function() calls.temperature_sets = (calls.temperature_sets or 0) + 1; return true end,
				reset_temperature = function() calls.temperature_resets = (calls.temperature_resets or 0) + 1; return true end,
				apply_setting_transaction = function(request) calls.temperature_request = request; return true end,
			}
		end,
	}
	-- The genuine panel binds the fixture's callbacks after its manifest port exists.
	package.loaded["ai.ui.menu.panels.temperature_panel"] = nil
	package.loaded["ai.ui.menu.panels.streaming_panel"] = { build = function() return {} end }
	package.loaded["ai.ui.menu.warmup_controller"] = { warmup = noop }
	package.loaded["ai.ui.menu.panels.backend_panel"] = {
		scope_idle = function() return true end,
		is_apple_silicon = function() return false end,
		build = function() return "backend", {} end,
	}
	package.loaded["ai.ui.menu.panels.trigger_panel"] = { build = function() return {} end }
	package.loaded["ai.ui.menu.panels.api_panel"] = {
		build = function() return nil, nil end,
		active_entry_caption_text = function() return nil end,
	}
	-- The menu binds the model selector page's context; the page builds no rows.
	package.loaded["ai.ui.menu.models.selector_page"] = {
		bind = function(ctx) calls.model_selector_page_ctx = ctx end,
		caption = function() return "model" end,
		refresh = function() return false end,
		open = function() return true end,
		-- The page owner selects a server through the engine panel's selection.
		use_local_server = function(id, model, on_selected)
			return package.loaded["ai.ui.menu.panels.local_server_panel"].use_server(id, model, on_selected)
		end,
	}
	if options.real_switcher then
		package.loaded["ai.ui.menu.models.switcher"] = nil
	else
		package.loaded["ai.ui.menu.models.switcher"] = {
			new = function(ctx)
				calls.switchers_constructed = (calls.switchers_constructed or 0) + 1
				calls.switcher_ctx = ctx
				local settle_recovery_debts = function() return true end
				calls.switcher_settlement = settle_recovery_debts
				return {
					scope_idle = function() return true end,
					switch_model = noop,
					disable_model = noop,
					set_llm_profile = noop,
					settle_recovery_debts = settle_recovery_debts,
					apply_recommended_prompt_profile = function()
						return options.recommendation_result
					end,
					get_display_model_name = function(name) return name end,
					get_model_power_level = function()
						calls.power_resolutions = (calls.power_resolutions or 0) + 1
						return 1
					end,
					guarded_check_requirements = noop,
				}
			end,
		}
	end
	package.loaded["ai.engine.api.mlx"] = {}
	package.loaded["ai.ui.menu.startup_controller"] = {
		new = function(ctx)
			calls.startup_ctx = ctx
			return noop, function() return true end
		end,
	}
	package.loaded["ai.ui.menu.trigger_orchestrator"] = {
		new = function()
			return {
				bind_hotkey = noop,
				activate_hotkey = noop,
				apply_llm_profile_shortcut = noop,
				restore_shortcuts = function() return true end,
			}
		end,
	}
	package.loaded["ai.ui.menu.layout"] = {
		row_disabled = function() return false end,
		title_health_dot = function() return nil end,
	}
	local presentation_renderer = assert(require("menu.engine.renderer").new({
		platform = "hs",
		manifest_path = function() return helpers.shared("menu/_generated/menu_manifest.json") end,
		json_decode = require("core.fs.adapters.json_codec").decode,
		i18n = { get = package.loaded["core.i18n.engine.i18n"].get, section = package.loaded["core.i18n.engine.i18n"].get },
		logger = package.loaded["core.logger.engine.logger"],
	}))
	package.loaded["menu.engine.manifest_menu"] = {
		check_row = native_renderer.check_row,
		group_row = presentation_renderer.group_row,
		native_child_rows = native_renderer.native_child_rows,
		template_rows = presentation_renderer.template_rows,
		get_array = presentation_renderer.get_array,
		get_root = presentation_renderer.get_root,
		render_rows = function(rows, slot)
			if slot == "llm_profile" or slot == "llm_backend" or slot == "llm_download_shortcut_frame" then
				return presentation_renderer.render_rows(rows, slot)
			end
			if slot == "llm_generation_settings" then return native_renderer.render_rows(rows, slot) end
			return rows
		end,
		-- The render context is kept so a test can hand it to the real renderer.
		build = function(_key, _category, _handlers, _groups, render_ctx)
			calls.render_ctx = render_ctx
			return {}
		end,
	}
	local profile_constructor = package.loaded["ai.ui.menu.profiles_manager"]
	local core = package.loaded["ai.engine"]
	core.BUILTIN_PROFILES = require("ai.engine.settings.profiles").BUILTIN_PROFILES
	calls.profile_constructor_sync = {}
	core.set_user_profiles = function()
		calls.profile_constructor_sync[#calls.profile_constructor_sync + 1] = "users"
		return true
	end
	core.set_active_profile = function()
		calls.profile_constructor_sync[#calls.profile_constructor_sync + 1] = "active"
		return true
	end
	package.loaded["ai.ui.menu.profiles_manager"] = nil
	genuine_profiles_new = require("ai.ui.menu.profiles_manager").new
	package.loaded["ai.ui.menu.profiles_manager"] = profile_constructor
	-- The menu reaches the MLX runtime only through its selection entry.
	local function mlx_selection_bootstrap(callback)
		calls.bootstrap = calls.bootstrap + 1
		if options.bootstrap_throw then error("bootstrap exploded") end
		if options.bootstrap_double_success then
			callback(true)
			callback(true)
			if options.bootstrap_return ~= nil then return options.bootstrap_return end
			return true
		end
		if options.bootstrap_fail_then_throw then
			callback(false)
			error("bootstrap exploded after callback")
		end
		calls.bootstrap_callback = callback
		if options.bootstrap_return == "nil" then return nil end
		if options.bootstrap_return ~= nil then return options.bootstrap_return end
		return true
	end
	package.loaded["ai.engine.local_servers.mlx_deps_checker"] = {
		install_for_selection = mlx_selection_bootstrap,
		runtime_installed = function() return options.mlx_installed == true end,
		-- A failed selection opens the repair offer with the checker's cause.
		get_failure_cause = function() return nil end,
	}
	calls.ollama_installs = 0
	--- Records one accepted Ollama install, stock or owned.
	--- @param callback function|nil Terminal callback.
	--- @return any receipt
	local function ollama_install(callback)
		calls.ollama_installs = calls.ollama_installs + 1
		calls.bootstrap_callback = callback
		if options.ollama_bootstrap_throw then
			calls.ollama_bootstrap_outcome = "throw"
			error("Ollama installation exploded")
		end
		local receipt = options.ollama_bootstrap_return
		if receipt == "nil" then receipt = nil elseif receipt == nil then receipt = true end
		calls.ollama_bootstrap_outcome = type(receipt)
		calls.ollama_bootstrap_receipt = receipt
		return receipt
	end

	package.loaded["ai.engine.ollama.deps_checker"] = {
		-- An installed Ollama is reused, so enabling offers no download unless
		-- a case sets ollama_installed = false.
		provisioning_idle = function() return options.provisioning_debt ~= true end,
		runtime_available = function() return options.ollama_installed ~= false end,
		is_task_running = function() return false end,
		install_for_selection = ollama_install,
		-- The app's own Ollama is installed through the issued owned choice (issue #104).
		install_native_for_selection = function(_, _, _, _, _, callback)
			return ollama_install(callback)
		end,
		check_and_install_deps = function(callback)
			calls.bootstrap = calls.bootstrap + 1
			calls.bootstrap_callback = callback
			if options.ollama_bootstrap_throw then
				calls.ollama_bootstrap_outcome = "throw"
				error("Ollama bootstrap exploded")
			end
			local receipt = options.ollama_bootstrap_return
			if receipt == "nil" then
				receipt = nil
			elseif receipt == nil then
				receipt = true
			end
			calls.ollama_bootstrap_outcome = type(receipt)
			calls.ollama_bootstrap_receipt = receipt
			return receipt
		end,
	}
	package.loaded["core.events.timer_scheduler"] = {
		after = function(_, callback)
			local handle = { timer = {}, callback = callback, observers = {} }
			calls.resume_timers[#calls.resume_timers + 1] = handle
			return handle, true
		end,
		cancel = function(handle)
			calls.timer_cancel_handles[#calls.timer_cancel_handles + 1] = handle
			if timer_cancel_mode == "throw" then error("resume timer cancellation exploded") end
			if timer_cancel_mode == "false" then return false end
			if timer_cancel_mode == "nil" then return nil end
			handle.timer = nil
			local observers = handle.observers
			handle.observers = {}
			for _, observer in ipairs(observers) do observer() end
			return true
		end,
		onSettled = function(handle, observer)
			if handle.timer == nil then observer(); return true end
			handle.observers[#handle.observers + 1] = observer
			return true
		end,
		-- The AI title dot's health watch repeats; the fixture never fires it.
		every = function(_, callback)
			return { timer = {}, callback = callback, observers = {} }, true
		end,
	}
	package.loaded["ai.ui.menu.activation_pause_owner"] = nil

	local script_control
	if options.real_script_control then
		local admission_fence = nil
		package.loaded["diagnostics.adapters.event_provenance"] = {
			mark = function() return true end,
			is_synthetic = function() return false end,
		}
		package.loaded["platform.input.synthetic_input"] = {
			when_idle = function(callback) callback(); return true end,
			acquire_admission_fence = function()
				if admission_fence ~= nil then return nil end
				admission_fence = {}
				return admission_fence
			end,
			release_admission_fence = function(token)
				if token ~= admission_fence then return false end
				admission_fence = nil
				return true
			end,
			defer_after_callback = function(_, callback) return callback() end,
		}
		package.loaded["platform.input.keycodes"] = {
			F13_KARABINER_RETURN = 106,
			F14_KARABINER_BACKSPACE = 107,
			F15_KARABINER_ESCAPE = 108,
			BACKSPACE = 51,
			RETURN = 36,
			ESCAPE = 53,
		}
		package.loaded["gestures.engine.engine"] = {}
		package.loaded["gestures.engine.actions"] = {
			get_label = function(name) return name end,
			execute_single = function() return true end,
			SG_NAMES = {},
			AX_NAMES = {},
		}
		package.loaded["platform.input.key_state"] = {
			is_right_altgr_held = function() return false end,
			describe_held_modifiers = function() return "(none)" end,
		}
		package.loaded["ai.engine.api.mlx"] = {
			pause_warmup = function() return true end,
			resume_warmup = function() return true end,
		}
		package.loaded["ai.engine.local_servers.warmup_controller"] = {
			pause_warmup = function() return true end,
			resume_warmup = function() return true end,
		}
		package.loaded["ai.engine.api.ollama"] = {
			pause_warmup = function() return true end,
			resume_warmup = function() return true end,
		}
		package.loaded["ai.engine.api.remote"] = {
			pause_warmup = function() return true end,
			resume_warmup = function() return true end,
		}
		package.loaded["metrics.ui.wpm.menubar"] = {
			is_running = function() return false end,
			stop = function() return true end,
			resume_after_pause = function() return true end,
		}
		package.loaded["metrics.ui.wpm.widget"] = {
			is_running = function() return false end,
			stop = function() return true end,
			resume_after_pause = function() return true end,
		}
		package.loaded["keyboard.engine.runtime.onboarding"] = {
			stop = function() return true end,
		}
		package.loaded["core.ui.ui.tooltip"] = {
			hide_forced = function() return true end,
		}
		package.loaded["shortcuts.engine.script_control"] = nil
		script_control = require("shortcuts.engine.script_control")
	else
		script_control = {
			is_paused = function() return paused end,
			get_pause_epoch = function() return pause_epoch end,
			register_pause_owner = function(name, owner)
				calls.pause_owners[name] = owner
				return options.registration_result ~= false
			end,
		}
	end

	package.loaded["ai.engine"].configuration_idle = function() return true end
	package.loaded["core.network.adapters.http_client"] = {
		new = function()
			local active = false
			local observers = {}
			return {
				get = function(url, _, callback)
					calls.version_requests[#calls.version_requests + 1] = url
					active = true
					calls.version_callback = function(result)
						active = false
						callback(result)
						local pending = observers
						observers = {}
						for _, observer in ipairs(pending) do observer() end
					end
					if options.version_deferred ~= true then
						calls.version_callback((options.version_receipts and options.version_receipts[#calls.version_requests])
							or options.version_receipt or {
							ok = options.ollama_installed ~= false,
							status = options.ollama_installed == false and 0 or 200,
							body = '{"version":"fixture-version"}',
						})
					end
					return strict_result(options.version_dispatch_mode, "version dispatch")
				end,
				cancel = function()
					if strict_result(options.version_cancel_mode, "version cancel") ~= true then return false end
					active = false
					return true
				end,
				onSettled = function(observer)
					if active then observers[#observers + 1] = observer else observer() end
					return true
				end,
			}
		end,
	}
	local service = package.loaded["ai.engine.api.ollama"] or {}
	service.startup_idle = function() return options.startup_debt ~= true end
	service.ensure_running = function(context)
		calls.service_repairs = calls.service_repairs + 1
		calls.service_authorized = context.is_authorized
		calls.service_callback = context.on_settled
		if options.service_deferred ~= true then
			context.on_settled(options.service_receipt ~= false)
		end
		return strict_result(options.service_dispatch_mode, "service repair dispatch")
	end
	-- Installing the app's own Ollama first proves no Ollama request is in flight.
	service.migration_idle = function() return options.migration_debt ~= true end
	package.loaded["ai.engine.api.ollama"] = service
	package.loaded["ai.ui.menu.models.manager_ollama"] = package.loaded["ai.ui.menu.models.manager_ollama"]
		or {}
	package.loaded["ai.ui.menu.models.manager_ollama"].migration_idle = function()
		return options.migration_debt ~= true
	end

	package.loaded["ai.ui.menu.runtime_install_offer"] = nil
	calls.temperature_builder = require("ai.ui.menu.panels.temperature_panel").build
	package.loaded["ai.ui.menu"] = nil
	MenuLLM = require("ai.ui.menu")
	deps = {
		state = state,
		keymap = {
			get_llm_enabled = function() return runtime_enabled end,
			-- The live-mode submenu reads the engine's live prompt: never on here
			get_live_prompt = function() return nil end,
			set_live_prompt = function() return false end,
			set_llm_enabled = function(value)
				calls.keymap_states[#calls.keymap_states + 1] = value
				if options.keymap_throw_on == value then error("keymap setter exploded") end
				runtime_enabled = value == true
				return true
			end,
			set_llm_model = function(value)
				calls.runtime_models[#calls.runtime_models + 1] = value
				runtime_model = value
				local mode = #calls.runtime_models == 1
					and options.no_model_setter_mode or nil
				return strict_result(mode, "No Model setter")
			end,
			set_llm_display_model_name = function(value)
				calls.display_models[#calls.display_models + 1] = value
				runtime_display_model = value
			end,
		},
		save_prefs = function()
			calls.saves = calls.saves + 1
			last_attempted_enabled = state.llm_enabled
			return save_results[calls.saves]
		end,
		update_menu = function() calls.updates = calls.updates + 1 end,
		active_tasks = {},
		script_control = script_control,
	}
	calls.set_paused = function(value) paused = value == true end
	calls.set_pause_epoch = function(value) pause_epoch = value end
	calls.set_timer_cancel_mode = function(value) timer_cancel_mode = value end
	calls.get_runtime_enabled = function() return runtime_enabled end
	calls.root_deps = deps
	calls.script_control = script_control
	local handler = MenuLLM.create(deps)
	calls.handler = handler
	calls.runtime_backend = function() return runtime_backend end
	calls.runtime_model = function() return runtime_model end
	calls.runtime_display_model = function() return runtime_display_model end
	calls.nested_factory_result = function() return nested_factory_result end
	calls.nested_backend_result = function() return nested_backend_result end
	if type(handler.build_item) ~= "function" then
		return nil, state, calls
	end
	local item = handler.build_item()
	helpers.assert_nil(item.action, "the IA parent row opens a submenu and must carry no action")
	local toggle = calls.render_ctx and calls.render_ctx.commands
		and calls.render_ctx.commands["llm_toggle"]
	helpers.assert_type(toggle, "function")
	calls.last_attempted_enabled = function() return last_attempted_enabled end
	return toggle, state, calls
end

--- Runs all fixture work before restoring the exact predecessor module cache.
--- @param backend string Backend identity.
--- @param save_results table Ordered persistence receipts.
--- @param options table|nil Fault injection and runtime options.
--- @param callback function Receives action, state and observed calls.
return function(backend, save_results, options, callback)
	local predecessor = {}; for name, value in pairs(package.loaded) do predecessor[name] = value end
	local results = table.pack(xpcall(function()
		return helpers.with_fresh_modules(OWNED_MODULES, function()
			return callback(build_fixture(backend, save_results, options))
		end)
	end, debug.traceback))
	-- Genuine profile loading may require fresh transitive children; restore every exact raw predecessor.
	for name in pairs(package.loaded) do if rawget(predecessor, name) == nil then package.loaded[name] = nil end end
	for name, value in pairs(predecessor) do package.loaded[name] = value end
	if not results[1] then error(results[2], 0) end
	return table.unpack(results, 2, results.n)
end
