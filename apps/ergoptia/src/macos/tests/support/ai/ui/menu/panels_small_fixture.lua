--- tests/support/ai/ui/menu/panels_small_fixture.lua

--- ==============================================================================
--- MODULE: Small LLM Panels Fixture
--- DESCRIPTION:
--- Loads the temperature, streaming and trigger panels against the real shared
--- menu renderer and policies, with recording fakes at their ports: engine,
--- preferences, paths, settings manager, app picker, logger and translations.
--- ==============================================================================

local helpers = require("tests.helpers")

local M = {}

local MODULES = {
	"ai.engine",
	"ai.engine.settings.display_policy",
	"ai.engine.policy.trigger_policy",
	"ai.ui.menu.settings_manager",
	"ai.ui.menu.panels.temperature_panel",
	"ai.ui.menu.panels.streaming_panel",
	"ai.ui.menu.panels.trigger_panel",
	"apps.engine.picker",
	"core.i18n.engine.i18n",
	"core.logger.engine.logger",
	"menu.engine.manifest_menu",
	"menu.engine.manifest_reader",
	"menu.engine.renderer",
	"settings.engine.preferences.preferences",
	"settings.engine.paths",
}

local TEXT = {
	["menu.llm.temperature_label"] = "temperature=%s",
	["menu.llm.reset_label"] = "reset=%s",
	["menu.llm.debounce_label"] = "debounce=%s",
	["menu.llm.min_interval_label"] = "interval=%s",
	["menu.llm.disabled_in_label"] = "excluded=%d app%s",
	["menu.settings.never"] = "never",
}

M.CONFIG_PATH = "/cfg/ConfigTomlPath"

local function copy(value)
	if type(value) ~= "table" then return value end
	local out = {}
	for key, child in pairs(value) do out[key] = copy(child) end
	return out
end

--- Builds the menu state every case starts from.
--- @return table state
local function new_state()
	return {
		llm_enabled = true,
		llm_backend = "ollama",
		llm_temperature = 0.7,
		llm_num_predictions = 3,
		llm_auto_raise_temp = false,
		llm_streaming = true,
		llm_streaming_multi = true,
		llm_pred_indent = 2,
		llm_show_info_bar = true,
		llm_debounce = 0.4567,
		llm_min_request_interval = 0.75,
		llm_disabled_apps = { "One" },
		llm_url_bar_filter_enabled = false,
		llm_secure_field_filter_enabled = true,
		llm_instant_on_word_end = false,
		llm_after_hotstring = false,
		llm_inline_autotype = false,
		llm_while_hotstring_tooltip = "wait",
	}
end

--- Builds the mutable facts every fake port reads at call time.
--- @return table world
local function new_world()
	local state = new_state()
	local world = {
		state = state,
		defaults = {
			llm_enabled = false,
			llm_temperature = 0.1,
			llm_num_predictions = 4,
			llm_debounce = 0.35,
			llm_min_request_interval = 0.5,
			llm_streaming = false,
			llm_streaming_multi = false,
			llm_pred_indent = 0,
			llm_show_info_bar = false,
		},
		manifest_defaults = {
			["llm.trigger.url_bar_filter_enabled"] = true,
			["llm.trigger.secure_filter_enabled"] = false,
			["llm.trigger.while_hotstring_tooltip"] = "wait",
		},
		core = { owner = "core-owner", generation = 5, blocked = false },
		canonical = copy(state),
		content = "bytes-1",
		view_content = nil,
		views = 0,
		view_tolerates = {},
		runtime_owner = {},
		runtime_generation = 2,
		runtime = {},
		idle = true,
		paused = false,
		transactions = {},
		transaction_result = "committed",
		guards = {},
		picker = {},
		log = {},
	}
	--- Applies one fact to the menu state and the saved file at once.
	function world.set(key, value)
		state[key] = value
		world.canonical[key] = value
	end
	return world
end

--- Fakes the logger and translations, then loads the real renderer.
--- @param world table
local function install_renderer(world)
	local logger = helpers.make_logger_stub()
	for _, level in ipairs({ "warn", "error" }) do
		logger[level] = function(module, format, ...)
			world.log[#world.log + 1] = level .. " " .. tostring(module) .. ": " .. string.format(format, ...)
		end
	end
	package.loaded["core.logger.engine.logger"] = logger
	local function translate(key) return TEXT[key] or key end
	package.loaded["core.i18n.engine.i18n"] = { get = translate, section = translate }
	world.menu = require("menu.engine.manifest_menu")
	world.menu.invalidate_cache()
end

--- Fakes the manifest reader and the prediction engine.
--- @param world table
local function install_engine(world)
	-- A scripted engine fact wins over the menu state, false included.
	local function reported(field, key)
		if world.core[field] ~= nil then return world.core[field] end
		return world.state[key]
	end
	package.loaded["menu.engine.manifest_reader"] = {
		default_for = function(path)
			local value = world.manifest_defaults[path]
			assert(value ~= nil, "unexpected default path " .. tostring(path))
			return value
		end,
		find_entry_by_path = function(path)
			assert(path == "llm.display.pred_indent", "unexpected entry path " .. tostring(path))
			return { type = "number", choice_values = { -7, -6, -5, -4, -3, -2, -1, 0, 1, 2, 3, 4, 5, 6, 7 } }
		end,
	}
	package.loaded["ai.engine"] = {
		DEFAULT_STATE = world.defaults,
		streaming_snapshot = function()
			return {
				owner = world.core.owner,
				generation = world.core.generation,
				blocked = world.core.blocked,
				backend = world.core.backend or world.state.llm_backend,
				enabled = reported("enabled", "llm_enabled"),
				streaming = reported("streaming", "llm_streaming"),
			}
		end,
	}
end

--- Fakes the config file, the publication guard and the app picker.
--- @param world table
local function install_files(world)
	package.loaded["settings.engine.paths"] = {
		get = function(key) return "/cfg/" .. key end,
	}
	local function source(content)
		return { content = content }
	end
	package.loaded["settings.engine.preferences.preferences"] = {
		current_view = function(path, tolerate)
			assert(path == M.CONFIG_PATH, "unexpected view path " .. tostring(path))
			world.views = world.views + 1
			world.view_tolerates[#world.view_tolerates + 1] = tolerate == true
			local canonical = copy(world.canonical)
			local content = world.content
			if world.on_view then canonical, content = world.on_view(world.views, canonical, content) end
			return canonical, source(world.view_content or content)
		end,
		source_snapshot = function(path)
			assert(path == M.CONFIG_PATH, "unexpected snapshot path " .. tostring(path))
			return source(world.content)
		end,
		source_matches = function(expected, current)
			return expected ~= nil and current ~= nil and expected.content == current.content
		end,
	}
	package.loaded["ai.ui.menu.settings_manager"] = {
		publication_guard = function(preferences, path, expected)
			assert(preferences == package.loaded["settings.engine.preferences.preferences"])
			local guard = function() return true end
			world.guards[guard] = { path = path, content = expected.content }
			return guard
		end,
	}
	package.loaded["apps.engine.picker"] = {
		build_menu = function(apps, on_change, placeholder)
			world.picker = { apps = apps, on_change = on_change, placeholder = placeholder }
			return { { label = "picker-row" } }
		end,
	}
end

--- Fakes the settings manager that owns every runtime value.
--- @param world table
local function install_settings(world)
	local settings = {
		calls = {},
		scope_idle = function() return world.idle end,
		setting_snapshot = function(key)
			local override = world.runtime[key]
			if override == false then return nil end
			local snapshot = {
				owner = world.runtime_owner,
				generation = world.runtime_generation,
				value = world.state[key],
			}
			for field, value in pairs(override or {}) do snapshot[field] = value end
			return snapshot
		end,
		apply_setting_transaction = function(options)
			world.transactions[#world.transactions + 1] = options
			return world.transaction_result
		end,
	}
	for _, name in ipairs({ "set_temperature", "reset_temperature", "set_debounce",
			"reset_debounce", "set_min_request_interval", "reset_min_request_interval" }) do
		settings[name] = function() settings.calls[#settings.calls + 1] = name end
	end
	-- Every render-time owner is the manager itself unless a case says otherwise.
	world.runtime_owner = settings
	world.settings = settings
end

--- Runs one scenario with freshly loaded panels.
--- @param callback function Receives the world.
function M.run(callback)
	helpers.with_stub_scope(MODULES, function()
		local world = new_world()
		install_renderer(world)
		install_engine(world)
		install_files(world)
		install_settings(world)
		local settings = world.settings
		--- Builds the context a panel receives from the root menu.
		function world.ctx(overrides)
			local ctx = {
				state = world.state,
				is_disabled = false,
				is_paused = function() return world.paused end,
				settings_mgr = settings,
			}
			for key, value in pairs(overrides or {}) do ctx[key] = value end
			return ctx
		end
		--- Loads one production panel lazily, after its ports are in place.
		function world.panel(name)
			return require("ai.ui.menu.panels." .. name .. "_panel")
		end
		callback(world)
	end)
end

--- Returns the first row whose title starts with the prefix, and its index.
function M.row(rows, prefix)
	for index, row in ipairs(rows) do
		if type(row.title) == "string" and row.title:sub(1, #prefix) == prefix then return row, index end
	end
end

--- Returns every row title in order.
function M.titles(rows)
	local out = {}
	for index, row in ipairs(rows) do out[index] = row.title end
	return out
end

return M
