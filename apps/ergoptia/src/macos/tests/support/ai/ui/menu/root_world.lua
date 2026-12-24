--- tests/support/ai/ui/menu/root_world.lua

--- ==============================================================================
--- MODULE: AI Menu Root World
--- DESCRIPTION:
--- Runs the real ai/ui/menu/init.lua over recording collaborators. Every
--- collaborator function is a port: it records its exact arguments, then
--- answers what the case put in `answers`. The menu renderer, its manifest, the
--- row policy, the title dot, the configuration guard, the pause owner and the
--- enable admission are the real ones.
--- ==============================================================================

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





-- ==================================
-- ==================================
-- ======= 1/ Recording Ports =======
-- ==================================
-- ==================================

--- Creates the call recorder of one world.
--- @return table recorder { trace, answers, port, calls, count, last, NIL }.
local function new_recorder()
	local recorder = { trace = {}, answers = {}, NIL = {} }

	--- Builds one recorded function.
	--- @param name string Port name, the key of its answer.
	--- @param default any Answer when the case sets none; a function is called.
	--- @return function port
	function recorder.port(name, default)
		return function(...)
			recorder.trace[#recorder.trace + 1] = { name = name, args = table.pack(...) }
			local answer = recorder.answers[name]
			if answer == nil then answer = default end
			if answer == recorder.NIL then return nil end
			if type(answer) == "function" then return answer(...) end
			return answer
		end
	end

	--- The packed arguments of every call of one port, in order.
	function recorder.calls(name)
		local found = {}
		for _, entry in ipairs(recorder.trace) do
			if entry.name == name then found[#found + 1] = entry.args end
		end
		return found
	end

	function recorder.count(name) return #recorder.calls(name) end

	--- The packed arguments of the last call of one port.
	function recorder.last(name)
		local found = recorder.calls(name)
		return assert(found[#found], name .. " was never called")
	end

	--- The order in which the named ports were called.
	--- @param names string[]
	--- @return string[]
	function recorder.order(names)
		local wanted, found = {}, {}
		for _, name in ipairs(names) do wanted[name] = true end
		for _, entry in ipairs(recorder.trace) do
			if wanted[entry.name] then found[#found + 1] = entry.name end
		end
		return found
	end

	return recorder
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
-- ======= 2/ Faked Collaborators =======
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

--- The menu's own owners: managers, panels, controllers.
local function install_menu_owners(world, port)
	local function owner(name, members)
		package.loaded["ai.ui.menu." .. name] = members
		return members
	end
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
local function install_services(world, port)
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





-- ===============================
-- ===============================
-- ======= 3/ World Runner =======
-- ===============================
-- ===============================

-- The renderer and the reader of the defaults each parse the whole manifest: one
-- real instance of each serves every world of a test file, for neither holds state
local shared_renderer, shared_defaults

--- Builds the real renderer once, over the echoing catalogue.
--- @return table renderer
local function renderer()
	if shared_renderer == nil then
		package.loaded["menu.engine.manifest_menu"] = nil
		package.loaded["menu.engine.renderer"] = nil
		shared_renderer = require("menu.engine.manifest_menu")
	end
	return shared_renderer
end

--- Loads the real reader of the manifest's defaults once.
--- @return table reader
local function defaults_reader()
	shared_defaults = shared_defaults or require("menu.engine.manifest_reader")
	return shared_defaults
end

--- Copies the real renderer for one world, keeping what the AI submenu hands to
--- it: the rows of a greyed submenu are dropped there, never drawn.
--- @param world table Receives hand_off = { groups, context, lists }.
--- @return table port
local function renderer_port(world)
	local port = {}
	for name, member in pairs(renderer()) do port[name] = member end
	local draw = port.build
	port.build = function(key, category, handlers, groups, context, lists)
		if key == "llm_menu" then
			world.hand_off = { category = category, groups = groups, context = context, lists = lists }
		end
		return draw(key, category, handlers, groups, context, lists)
	end
	return port
end

--- Adds the driver-facing helpers of a loaded world.
local function add_operations(world)
	--- Creates the menu; the handler is kept on the world.
	function world.create()
		world.handler = world.menu.create(world.deps)
		local scopes = world.calls("scope.new")
		if #scopes > 0 then
			-- Whether a settings scope finds every AI owner idle
			world.idle = scopes[#scopes][1].idle
			world.startup = world.last("startup.new")[1]
		end
		return world.handler
	end

	--- Builds the AI row, as one menu open does.
	function world.build()
		world.item = world.handler.build_item()
		return world.item
	end

	--- The rendered row whose title starts with the given text.
	--- @param title string
	--- @param rows table|nil Rows to search; the AI submenu when nil.
	function world.row(title, rows)
		for _, row in ipairs(rows or world.item.submenu) do
			if type(row.title) == "string" and row.title:sub(1, #title) == title then return row end
		end
		return nil
	end

	--- Clicks the AI switch of a fresh build, greyed or not.
	function world.toggle()
		world.build()
		return world.hand_off.context.commands.llm_toggle()
	end

	--- Commits a pause of the driver through the menu's registered owner.
	--- @return boolean settled What the owner answered.
	function world.pause()
		local settled = world.pause_owner.pause()
		world.paused, world.epoch = true, world.epoch + 1
		return settled
	end

	--- Commits the resume, then runs the work staged behind it.
	function world.resume()
		local staged = world.pause_owner.resume()
		world.paused = false
		if world.resume_timer then
			local run = world.resume_timer
			world.resume_timer = nil
			run()
		end
		return staged
	end

	--- The texts the menu logged at one level.
	function world.logged(level)
		local found = {}
		for _, entry in ipairs(world.log) do
			if entry.level == level and entry.source == "menu_llm" then found[#found + 1] = entry.text end
		end
		return found
	end

	--- Whether one exact line was logged at one level.
	function world.has_log(level, text)
		for _, entry in ipairs(world.log) do
			if entry.level == level and entry.source == "menu_llm" and entry.text == text then return true end
		end
		return false
	end

	--- Forgets the calls and the lines seen so far; the answers stay.
	function world.forget()
		for index = #world.trace, 1, -1 do world.trace[index] = nil end
		for index = #world.log, 1, -1 do world.log[index] = nil end
	end
end

--- The persisted state and the owners the driver hands to the menu.
local function install_deps(world, port, options)
	world.state = {
		llm_enabled = false, llm_backend = "ollama", llm_model = "gemma", llm_num_predictions = 3,
		llm_min_words = 2, llm_max_words = 24, llm_context_length = 4096, llm_reset_on_nav = true,
		llm_nav_modifiers = { "ctrl" }, llm_val_modifiers = { "alt" },
	}
	for key, value in pairs(options.state or {}) do
		if value == world.NIL then value = nil end
		world.state[key] = value
	end
	world.paused, world.epoch = false, 0
	world.script_control = {
		is_paused = port("control.is_paused", function() return world.paused end),
		get_pause_epoch = port("control.get_pause_epoch", function() return world.epoch end),
		register_pause_owner = port("control.register_pause_owner", function(_, owner)
			world.pause_owner = owner
			return true
		end),
	}
	world.keymap = {}
	for _, name in ipairs({ "set_llm_num_predictions", "set_llm_max_words", "set_llm_min_words", "set_llm_streaming",
		"set_llm_streaming_multi", "set_llm_display_model_name", "test_prediction" }) do
		world.keymap[name] = port("keymap." .. name, "keymap." .. name)
	end
	world.keymap.set_llm_model = port("keymap.set_llm_model", function(value) world.runtime.model = value; return true end)
	world.keymap.get_live_prompt = port("keymap.get_live_prompt", function() return world.live_prompt end)
	world.keymap.set_live_prompt = port("keymap.set_live_prompt", function(value) world.live_prompt = value; return true end)
	world.deps = {
		state = world.state, keymap = world.keymap, script_control = world.script_control,
		save_prefs = port("save_prefs", true), update_menu = port("update_menu"),
		apply_preference_scope = port("apply_preference_scope", true),
	}
end

--- Loads the real menu module over a fresh world and restores the module cache.
--- @param options table|nil {
---   state = table|nil,       -- persisted keys over the defaults (world.NIL removes one),
---   answers = table|nil,     -- port answers set before the module loads,
---   prepare = function|nil,  -- receives the world before the module loads,
---   create = false|nil,      -- false leaves the menu uncreated,
--- }
--- @param callback function Receives the world.
return function(options, callback)
	options = options or {}
	local predecessor = {}
	for name, value in pairs(package.loaded) do predecessor[name] = value end
	local previous_get = hs.http.asyncGet
	local ok, failure = xpcall(function()
		for name in pairs(package.loaded) do
			if helpers.in_module_family(name, "ai.ui.menu") or name == "menu.ui.title_status" then
				package.loaded[name] = nil
			end
		end
		local world = new_recorder()
		local port = world.port
		world.log = {}
		world.runtime = { backend = "previous-backend", model = "previous-model" }
		install_services(world, port)
		package.loaded["menu.engine.manifest_menu"] = renderer_port(world)
		package.loaded["menu.engine.manifest_reader"] = defaults_reader()
		helpers.provide_timings()
		install_engine(world, port)
		install_menu_owners(world, port)
		install_deps(world, port, options)
		for name, answer in pairs(options.answers or {}) do world.answers[name] = answer end
		hs.http.asyncGet = port("http.get")
		add_operations(world)
		if options.prepare then options.prepare(world) end
		world.menu = require("ai.ui.menu")
		if options.create ~= false then world.create() end
		callback(world)
	end, debug.traceback)
	hs.http.asyncGet = previous_get
	for name in pairs(package.loaded) do
		if predecessor[name] == nil then package.loaded[name] = nil end
	end
	for name, value in pairs(predecessor) do package.loaded[name] = value end
	if not ok then error(failure, 0) end
end
