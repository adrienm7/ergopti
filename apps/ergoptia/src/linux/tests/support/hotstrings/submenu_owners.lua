--- tests/support/hotstrings/submenu_owners.lua

--- ==============================================================================
--- MODULE: Hotstrings Submenu Owners (Linux suite)
--- DESCRIPTION:
--- Recording stand-ins for every owner and dialog the Hotstrings submenu drives:
--- the configuration, the settings owners, the prompts and the notices. Each
--- records into the case's world and answers what the world says it answers.
--- ==============================================================================

local helpers = require("tests.helpers")

local M = {}

--- Records one call an owner received.
--- @param world table
--- @param name string
--- @param ... any
local function record(world, name, ...)
	world.calls[#world.calls + 1] = { name, count = select("#", ...), ... }
end

--- Every recorded call of one name, each as its argument list.
--- @param world table
--- @param name string
--- @return table
function M.calls(world, name)
	local found = {}
	for _, call in ipairs(world.calls) do
		if call[1] == name then
			local arguments = {}
			for index = 1, call.count do arguments[index] = call[index + 1] end
			found[#found + 1] = arguments
		end
	end
	return found
end

--- What an owner answers: true unless the world states otherwise, raising when
--- the stated answer is the string "raise".
--- @param world table
--- @param name string
--- @return any
local function answer(world, name)
	local stated = world.answers[name]
	if stated == "raise" then error("owner " .. name .. " raised", 0) end
	if stated == "nil" then return nil end
	if stated == nil then return true end
	return stated
end





-- ================================
-- ================================
-- ======= 1/ Configuration =======
-- ================================
-- ================================

--- A configuration over plain records: world.categories, world.groups,
--- world.gates (closed gates), world.unchecked (unchecked sections).
--- @param world table
--- @return table
local function configuration(world)
	local config = {}
	function config.get_groups() return world.groups end
	function config.get_category(id) return world.categories[id] end
	function config.is_group_enabled(id) return world.gates[id] ~= false end
	local function ticked(id, name) return world.unchecked[id .. "." .. name] ~= true end
	config.is_section_checked = ticked
	function config.is_section_enabled(id, name) return world.gates[id] ~= false and ticked(id, name) end
	function config.any_enabled() return world.any end
	function config.active_count(id)
		if world.active[id] ~= nil then return world.active[id] end
		return world.categories[id] and world.categories[id].count or 0
	end
	function config.language_packs() return world.packs end
	function config.resolve(category)
		if world.resolve then return world.resolve(category) end
		return { delay = 0.75, has_override = false }
	end
	function config.get_base_delay() return world.base_delay end
	function config.has_base_delay_override() return world.base_override end
	for _, name in ipairs({ "set_base_delay", "set_override", "clear_override", "toggle_section",
		"set_categories_sections", "set_category_scope_enabled", "set_extension_sections_enabled",
		"enable_group", "disable_group", "enable_all", "disable_all", "reload", "set_personal_metadata" }) do
		config[name] = function(...)
			record(world, name, ...)
			return answer(world, name)
		end
	end
	return config
end

--- The dynamic-hotstrings manager: world.dynamic holds its switch and families.
--- @param world table
--- @return table
function M.dynamic(world)
	local dyn = {}
	local state = world.dynamic
	function dyn.is_enabled() return state.on end
	function dyn.active_count() return state.count end
	function dyn.user_code_is_enabled() return state.user_code end
	function dyn.user_code_count() return state.user_count end
	function dyn.rule_families() return state.families end
	function dyn.is_rule_enabled(_, section) return state.rules[section] end
	function dyn.set_rule_enabled(section, enabled)
		record(world, "set_rule_enabled", section, enabled)
		return answer(world, "set_rule_enabled")
	end
	function dyn.set_enabled(enabled)
		record(world, "dynamic_set_enabled", enabled)
		return answer(world, "dynamic_set_enabled")
	end
	function dyn.set_scope_enabled(enabled, config)
		record(world, "set_scope_enabled", enabled, config)
		return answer(world, "set_scope_enabled")
	end
	return dyn
end





-- ==================================
-- ==================================
-- ======= 2/ Settings owners =======
-- ==================================
-- ==================================

--- The word-reset settings, every setter recorded.
--- @param world table
--- @return table
local function word_reset(world)
	local state = world.word
	local owner = {}
	for _, name in ipairs({ "idle_seconds", "cascade_max_arrows", "click_resets_word", "arrow_resets_word",
		"shortcut_resets_word", "tap_hold_resets_word", "backspace_restore_enabled", "magic_key_space_enabled",
		"typed_sums_enabled",
		"backspace_restore_window_ms", "reminder_mode" }) do
		owner[name] = function() return state[name] end
	end
	for _, name in ipairs({ "set_idle_seconds", "set_cascade_max_arrows", "set_reminder_mode",
		"toggle_click_resets_word", "toggle_arrow_resets_word", "toggle_shortcut_resets_word",
		"toggle_tap_hold_resets_word", "toggle_backspace_restore_enabled",
		"toggle_magic_key_space_enabled", "toggle_typed_sums_enabled", "set_backspace_restore_window_ms" }) do
		owner[name] = function(...)
			record(world, name, ...)
			return answer(world, name)
		end
	end
	return owner
end

--- Doubles of the settings the parameter rows read and write.
--- @param world table
--- @param modules table Filled with name -> double.
local function settings(world, modules)
	modules["hotstrings.engine.word_reset"] = word_reset(world)
	modules["hotstrings.engine.preview_settings"] = {
		get = function(name) return world.preview[name] == true end,
		toggle_with_notice = function(name)
			record(world, "toggle_preview", name)
			local saved = answer(world, "toggle_preview")
			if saved == true then world.preview[name] = not world.preview[name] end
			return saved, world.noticed
		end,
	}
	modules["hotstrings.engine.repeat_key"] = {
		is_enabled = function() return world.repeat_on end,
		toggle_with_notice = function()
			record(world, "toggle_repeat")
			return answer(world, "toggle_repeat"), world.noticed
		end,
	}
	modules["hotstrings.engine.magic_key"] = {
		get = function() return world.magic.key end,
		default = function() return "★" end,
		display = function(char) return "[" .. char .. "]" end,
		is_customised = function() return world.magic.customised end,
		set = function(char)
			record(world, "magic_set", char)
			return world.magic.accepts, world.magic.reason
		end,
		reset = function()
			record(world, "magic_reset")
			return answer(world, "magic_reset") == true
		end,
	}
end

--- The languages, typography and dictionary owners, each recording the ports
--- its shared rows are given.
--- @param world table
--- @param modules table
local function languages(world, modules)
	local function setter(name)
		return function(...)
			record(world, name, ...)
			return answer(world, name)
		end
	end
	local function rows(name)
		return function(ports)
			world.ports[name] = ports
			return { { label = name .. " row", action = function() end } }
		end
	end
	modules["hotstrings.engine.catalogue.language_settings"] = {
		current_app = function() return world.front end,
		current = function() return { languages = {} } end,
		last_entry = function() return "last" end,
		disabled_apps = function() return world.disabled_apps end,
		personal_only_apps = function() return world.personal_only end,
		set_languages = setter("set_languages"),
		set_app_languages = setter("set_app_languages"),
		set_entry_disabled = setter("set_entry_disabled"),
		set_disabled_apps = setter("set_disabled_apps"),
		set_personal_only_apps = setter("set_personal_only_apps"),
	}
	modules["hotstrings.engine.language_menu"] = {
		typed_languages_rows = rows("typed"),
		disabled_entries_rows = rows("entries"),
	}
	modules["hotstrings.engine.dynamic.typography.typography_settings"] = {
		current = function() return { active = false } end,
		languages = function() return { "fr" } end,
		set = setter("typography_set"),
		refresh = setter("typography_refresh"),
	}
	modules["hotstrings.engine.dynamic.typography.rows"] = {
		language_rows = rows("typography_language"),
		feature_rows = function(ports)
			world.ports.typography = ports
			return { ["hotstrings.typography.active"] = function()
				return { label = "typography row", action = function() end }
			end }
		end,
	}
	modules["dictionary.engine.dictionary_settings"] = {
		PATH = require("dictionary.engine.dictionary_settings").PATH,
		current = function() return world.dictionary end,
		set = setter("dictionary_set"),
	}
	-- Everything but the languages list and the next-word models draws for real, a function added later included.
	modules["dictionary.engine.menu_rows"] = setmetatable({ rows = rows("dictionary_languages"),
		model_rows = rows("dictionary_next_word") }, { __index = require("dictionary.engine.menu_rows") })
	modules["dictionary.engine"] = {
		available_languages = function(path, read)
			record(world, "available_languages", path, read)
			return { "fr" }
		end,
		model_sizes = function(path, read)
			record(world, "model_sizes", path, read)
			return { fr = 2400001 }
		end,
	}
	modules["dictionary.engine.dictionary_layer"] = { on_config_changed = setter("layer_changed") }
	modules["dictionary.engine.word_owner"] = { waiting = function() return world.words_waiting end,
		model_stored = function() return false end }
	modules["layouts.engine.emulation.game_keys"] = {
		app_key = function(platform, app) return platform .. ":" .. tostring(app) end,
	}
end





-- =================================
-- =================================
-- ======= 3/ Windows and UI =======
-- =================================
-- =================================

--- Dialogs, notices, editor and the other windows.
--- @param world table
--- @param modules table
local function windows(world, modules)
	modules["menu.ui.builder.dialogs"] = {
		prompt_text_async = function(title, text, initial, on_answer)
			world.prompts[#world.prompts + 1] = { title = title, text = text, initial = initial, answer = on_answer }
			return world.opens
		end,
		show_error = function(message, title) world.errors[#world.errors + 1] = { message, title } end,
		ask_yes_no = function(...)
			world.asks[#world.asks + 1] = { ... }
			if world.on_ask then world.on_ask() end
			return world.consume
		end,
		plain_markup = function(text) return "plain " .. tostring(text) end,
	}
	modules["menu.ui.builder.feature_notice"] = {
		feature = function(label, enabled) world.features[#world.features + 1] = { label, enabled } end,
	}
	modules["core.text.engine.toml_codec.writer"] = { take_case_twin_notice = function() return world.twin end }
	modules["core.ui.ui.native_dialog"] = { plain_markup = function(text) return "plain " .. tostring(text) end }
	modules["core.ui.ui.text_prompt"] = {
		ask_async = function(...)
			world.asked = { ... }
			return "asked"
		end,
	}
	modules["core.ui.ui.tooltip.config"] = {
		llm_delay_category = function() return "llm_prediction" end,
		llm_timeout_default = function() return 4 end,
	}
	modules["core.ui.engine.display_server"] = { is_wayland = function() return world.wayland end }
	modules["platform.input.keycodes.key_names"] = {
		fill = function(key, value, translate) return translate(key) .. " " .. value end,
	}
	modules["apps.ui.menu.exclusion_rows"] = {
		caption = function(count, keys) return keys.none .. " " .. keys.counted .. " " .. count end,
		rows = function(ports)
			world.ports[ports.title] = ports
			return { { label = "add an application", action = function() end } }
		end,
	}
	modules["hotstrings.ui.hotstring_palette"] = {
		open = function() record(world, "palette_open"); return "opened" end,
	}
	modules["dictionary.engine.learned_words_window"] = {
		open = function() record(world, "learned_words_open"); return "opened" end,
	}
	modules["keyboard.engine.gifs.window"] = {
		open = function() record(world, "gif_search_open"); return "opened" end,
	}
	modules["hotstrings.ui.menu.programmatic_hotstrings"] = {
		build = function(ctx) record(world, "programmatic_build", ctx); return { { title = "native script" } } end,
	}
	modules["hotstrings.ui.hotstring_editor.bridge"] = {
		get_pref = function(key) return world.prefs[key] end,
		set_pref = function(key, value)
			record(world, "set_pref", key, value)
			return answer(world, "set_pref")
		end,
		open_import = function(webview) record(world, "open_import", webview); return "imported" end,
	}
	modules["hotstrings.engine.catalogue.scope"] = {
		apply = function(mode, owners)
			record(world, "scope_apply", mode, owners)
			return answer(world, "scope_apply")
		end,
	}
end





-- ===========================
-- ===========================
-- ======= 4/ Assembly =======
-- ===========================
-- ===========================

--- The real delimiter engine, without a delimiter an earlier case added: the
--- catalogue list outlives a reload of the engine.
--- @return table
local function fresh_terminators()
	local engine = helpers.fresh_module("layouts.engine.layers.terminators")
	local custom = {}
	for _, def in ipairs(engine.get_terminator_defs()) do
		if def.custom then custom[#custom + 1] = def.key end
	end
	for _, key in ipairs(custom) do engine.remove_custom_terminator(key) end
	return engine
end

--- Fills the world's state and returns every double by module name. The menu
--- context is world.ctx.
--- @param world table
--- @return table modules
function M.new(world)
	for key, value in pairs({ categories = {}, groups = {}, gates = {}, unchecked = {}, active = {}, packs = {},
		any = true, base_delay = 0.75, base_override = false, answers = {}, ports = {}, prefs = {}, preview = {},
		repeat_on = false, noticed = false, opens = true, consume = true, wayland = false, front = "editor.app",
		disabled_apps = {}, personal_only = {},
		dictionary = { languages = { "fr" }, disabled_apps = {}, next_word = {} },
		magic = { key = "★", customised = false, accepts = true },
		dynamic = { on = true, count = 3, user_code = false, user_count = 0, families = {}, rules = {} },
		word = { idle_seconds = 2, cascade_max_arrows = 3, click_resets_word = true, arrow_resets_word = false,
			shortcut_resets_word = true, tap_hold_resets_word = false, backspace_restore_enabled = true,
			magic_key_space_enabled = false, typed_sums_enabled = false,
			backspace_restore_window_ms = 500, reminder_mode = "strict" } }) do
		world[key] = value
	end
	local modules = {}
	world.config = configuration(world)
	world.ctx = {
		config = world.config,
		on_menu_changed = function() world.changes = world.changes + 1 end,
		on_open_file = function(path) world.opened[#world.opened + 1] = path; return true end,
		webview = { show = function(name) world.shown[#world.shown + 1] = name; return true end },
		tooltip_preview = { name = "preview" },
		on_persist_terminators = function()
			record(world, "persist_terminators")
			return answer(world, "persist_terminators")
		end,
	}
	world.ctx.dyn_hotstrings = M.dynamic(world)
	settings(world, modules)
	languages(world, modules)
	windows(world, modules)
	world.terminators = fresh_terminators()
	modules["layouts.engine.layers.terminators"] = world.terminators
	return modules
end

return M
