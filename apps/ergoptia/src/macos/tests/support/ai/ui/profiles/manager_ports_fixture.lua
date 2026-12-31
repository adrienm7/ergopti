--- tests/support/ai/ui/profiles/manager_ports_fixture.lua

--- ==============================================================================
--- MODULE: Profiles Manager Ports Fixture
--- DESCRIPTION:
--- Loads the real profiles manager, menu renderer, preference restore and
--- application override rule over recording ports with scripted outcomes. Every
--- boundary appends to one ordered journal, so a test reads the exact sequence.
--- ==============================================================================

local helpers = require("tests.helpers")

local M = {}

local MODULES = {
	"ai.ui.menu.profiles_manager", "ai.ui.menu.profile_label", "ai.engine", "ai.ui.prompt_editor",
	"ai.engine.prediction.app_filter", "core.ui.engine.notifications", "core.ui.engine.dialog_util",
	"core.logger.engine.logger", "core.i18n.engine.i18n", "core.events.timer_scheduler",
	"shortcuts.ui.menu.utils", "menu.engine.manifest_menu", "settings.ui.menu.preferences_transaction",
}

local FORMATS = {
	["menu.profiles.profile_label_prefix"] = "Profile: %s",
	["menu.profiles.delete_confirm_title"] = "Delete %s?",
}

--- Consumes the next scripted outcome of one boundary and reports it.
--- @param world table Fixture world.
--- @param name string Boundary name.
--- @return any result
local function outcome(world, name, ...)
	local queue = world.plan[name]
	local mode = queue and table.remove(queue, 1) or "ok"
	if type(mode) == "function" then return mode(...) end
	if mode == "throw" then error(name .. " raised", 0) end
	if mode == "false" then return false end
	if mode == "nil" then return nil end
	return true
end

--- Installs the logger, translations and the real menu renderer.
--- @param world table Fixture world.
local function install_logger_and_menu(world)
	local logger = helpers.make_logger_stub()
	for _, level in ipairs({ "debug", "info", "warn", "error" }) do
		logger[level] = function(module_name, message, ...)
			world.logs[#world.logs + 1] = {
				level = level, module = module_name,
				message = select("#", ...) > 0 and string.format(message, ...) or message,
			}
		end
	end
	package.loaded["core.logger.engine.logger"] = logger
	local i18n = {
		get = function(key) return FORMATS[key] or ("t:" .. key) end,
		section = function(key) return "t:" .. key end,
	}
	package.loaded["core.i18n.engine.i18n"] = i18n
	local renderer = assert(require("menu.engine.renderer").new({
		platform = "hs",
		manifest_path = function() return helpers.shared("menu/_generated/menu_manifest.json") end,
		json_decode = require("core.text.engine.json").decode,
		i18n = i18n,
		logger = helpers.make_logger_stub(),
	}))
	package.loaded["menu.engine.manifest_menu"] = {
		render_rows = function(rows, prefix)
			world.render_prefix = prefix
			return rows
		end,
		template_rows = function(key, ...)
			if world.withheld == key then return nil end
			return renderer.template_rows(key, ...)
		end,
	}
end

--- Installs the recording prediction engine.
--- @param world table Fixture world.
--- @param options table Scenario options.
local function install_engine(world, options)
	local note = world.note
	local function find_profile(id)
		for _, profile in ipairs(world.engine.BUILTIN_PROFILES) do
			if profile.id == id then return profile end
		end
		return nil
	end
	world.engine = {
		BUILTIN_PROFILES = options.builtins or {
			{ id = "basic", label = "Basic {n}" },
			{ id = "advanced", label = "Advanced{s}", system_single = "S", system_multi = "M",
				system_multi_template = "T", batch = true, description = "Deep" },
			{ id = "raw", label = "Raw" },
		},
		DEFAULT_STATE = { llm_num_predictions = 1 },
		find_profile = find_profile,
		set_user_profiles = function(profiles)
			world.published = profiles
			note("set_user_profiles", tostring(#profiles))
			return outcome(world, "set_user_profiles", profiles)
		end,
		set_active_profile = function(id)
			note("set_active_profile", tostring(id))
			return outcome(world, "set_active_profile", id)
		end,
	}
	package.loaded["ai.engine"] = world.engine
end

--- Installs the focus, notification, dialog, shortcut and editor ports.
--- @param world table Fixture world.
--- @param options table Scenario options.
local function install_ui_ports(world, options)
	local note = world.note
	package.loaded["ai.engine.prediction.app_filter"] = { focused_app_id = function() return world.focused end }
	package.loaded["core.ui.engine.notifications"] = {
		notify = function(title, body, kind)
			world.notified[#world.notified + 1] = { title, body, kind }
			return true
		end,
	}
	package.loaded["core.ui.engine.dialog_util"] = {
		block_alert = function(...)
			world.dialogs[#world.dialogs + 1] = { ... }
			if options.dialog_throws then error("dialog refused") end
			return world.choice or "t:button.delete"
		end,
	}
	package.loaded["shortcuts.ui.menu.utils"] = {
		prompt_shortcut = function(spec)
			world.shortcut_prompts[#world.shortcut_prompts + 1] = spec
			return "prompted"
		end,
	}
	package.loaded["ai.ui.prompt_editor"] = {
		scope_idle = function() return world.editor.busy ~= true end,
		open = function(profile, save)
			world.editor[#world.editor + 1] = { profile = profile, save = save }
			note("editor_open", profile and profile.id or "new")
			return outcome(world, "editor_open", profile, save)
		end,
	}
end

--- Installs the timer scheduler, which records every handle.
--- @param world table Fixture world.
local function install_timer(world)
	package.loaded["core.events.timer_scheduler"] = {
		after = function(delay, callback)
			local handle = { timer = {}, delay = delay, callback = callback }
			world.timers[#world.timers + 1] = handle
			local mode = world.plan.timer_after and table.remove(world.plan.timer_after, 1)
			if mode then return mode(handle) end
			return handle, true
		end,
		onSettled = function(handle, settled)
			handle.settled = settled
			return outcome(world, "timer_observe", handle)
		end,
		cancel = function(handle)
			handle.cancelled = (handle.cancelled or 0) + 1
			return outcome(world, "timer_cancel", handle)
		end,
	}
end

--- Builds the shortcut registrar port, with its deferred deletion lease.
--- @param world table Fixture world.
--- @return function apply
local function shortcut_port(world)
	local note = world.note
	return function(pid, mods, key, apply_options)
		note("shortcut", pid, tostring(mods and table.concat(mods, "+")), tostring(key))
		if not (apply_options and apply_options.defer) then return "applied" end
		local mode = world.plan.shortcut_lease and table.remove(world.plan.shortcut_lease, 1)
		if mode then return mode() end
		local lease = {}
		for _, method in ipairs({ "publish", "commit", "restore", "finish_rollback" }) do
			lease[method] = function()
				note("lease_" .. method)
				return outcome(world, "lease_" .. method)
			end
		end
		world.leases[#world.leases + 1] = lease
		return lease
	end
end

--- Builds the shared state and the recording dependency ports.
--- @param world table Fixture world.
--- @param options table Scenario options.
local function install_deps(world, options)
	local note = world.note
	world.state = options.state or {
		llm_active_profile = "basic", llm_num_predictions = 2, llm_user_profiles = {},
		llm_profile_shortcuts = {}, llm_model = "model-a", llm_app_profile_overrides = "",
	}
	local paused = options.paused or false
	world.deps = {
		state = world.state,
		script_control = { is_paused = function() return paused end },
		save_prefs = function()
			note("save_prefs")
			return outcome(world, "save_prefs")
		end,
		update_menu = function()
			note("update_menu")
			return outcome(world, "update_menu")
		end,
		set_llm_profile = function(pid, opts)
			world.selected = { pid = pid, opts = opts }
			note("set_llm_profile", pid)
			local queue = world.plan.set_llm_profile
			local mode = queue and table.remove(queue, 1) or "ok"
			if type(mode) == "function" then return mode(pid, opts) end
			if mode == "throw" then error("selection raised", 0) end
			if mode == "false" then return false end
			world.state.llm_active_profile = pid
			return true
		end,
		apply_llm_profile_shortcut = shortcut_port(world),
		apply_setting_transaction = function(spec)
			world.setting = spec
			note("apply_setting")
			return outcome(world, "apply_setting")
		end,
		apply_recommended_prompt_profile = function(arg)
			world.recommended = arg
			note("recommend")
			return outcome(world, "recommend")
		end,
	}
	if options.deps then options.deps(world.deps) end
end

--- Adds the menu and log readers a scenario uses.
--- @param world table Fixture world.
local function add_world_helpers(world)
	--- Fires one retained editor timer and then settles its native handle.
	function world.fire(index)
		local handle = world.timers[index or #world.timers]
		local result = handle.callback()
		if handle.settled then handle.settled() end
		return result
	end
	--- Builds the submenu again, as each menu opening does.
	function world.menu() return world.manager.get_menu_item().menu end
	--- Finds one rendered row by its exact label.
	function world.row(rows, label)
		for _, row in ipairs(rows) do
			if row.label == label then return row end
		end
		return nil
	end
	--- Finds one child of a custom profile row.
	function world.child(profile_label, label)
		local parent = assert(world.row(world.menu(), profile_label), "no row " .. profile_label)
		return assert(world.row(parent.items, label), "no child " .. label)
	end
	--- Returns the logged messages of one level.
	function world.messages(level)
		local out = {}
		for _, line in ipairs(world.logs) do
			if line.level == level then out[#out + 1] = line.message end
		end
		return out
	end
end

--- Builds a stored state around the given user profiles.
--- @param profiles table|nil User profiles.
--- @param extra table|nil Fields that replace the defaults.
--- @return table state
function M.user_state(profiles, extra)
	local state = { llm_active_profile = "basic", llm_num_predictions = 2, llm_user_profiles = profiles,
		llm_profile_shortcuts = {}, llm_model = "model-a", llm_app_profile_overrides = "" }
	for key, value in pairs(extra or {}) do state[key] = value end
	return state
end

--- Runs one scenario over a fresh manager world.
--- @param options table|nil Initial state and port options.
--- @param scenario function Receives the world.
function M.run(options, scenario)
	options = options or {}
	helpers.with_fresh_modules(MODULES, function()
		local world = {
			plan = {}, journal = {}, logs = {}, timers = {}, editor = {}, notified = {},
			dialogs = {}, shortcut_prompts = {}, leases = {}, focused = "com.apple.TextEdit",
		}
		local function note(...) world.journal[#world.journal + 1] = table.concat({ ... }, ":") end
		world.note = note
		install_logger_and_menu(world)
		install_engine(world, options)
		install_ui_ports(world, options)
		install_timer(world)
		install_deps(world, options)
		world.models = options.no_models and nil or {
			get_model_info = function(name)
				world.info_asked = name
				return world.info or {}
			end,
		}
		world.manager_module = require("ai.ui.menu.profiles_manager")
		if options.boot then options.boot(world) end
		if not options.no_new then
			world.manager = world.manager_module.new(world.deps, world.models)
		end
		world.boot_journal = world.journal
		world.journal = {}
		add_world_helpers(world)
		scenario(world)
	end)
end

return M
