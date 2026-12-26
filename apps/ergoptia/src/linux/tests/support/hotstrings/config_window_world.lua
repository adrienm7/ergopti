--- tests/support/hotstrings/config_window_world.lua

--- ==============================================================================
--- MODULE: Hotstring Settings Window World
--- DESCRIPTION:
--- A settings-page bridge over a recording WebKit manager and a configuration
--- whose answers each case chooses, so a test can read what reached the page and
--- what reached persistence.
--- ==============================================================================

local helpers = require("tests.helpers")
local Json = require("core.text.engine.json")
local Seams = require("tests.support.hotstrings.seams")

local M = {}

M.APP = "hotstrings_config_window"
M.MANAGER = "core.ui.ui.webview_manager"
M.LANGUAGE = "hotstrings.engine.catalogue.language_settings"
M.I18N = "core.i18n.engine.i18n"

--- A configuration with the categories given, recording every write.
--- @param categories table id -> loader metadata.
--- @param world table Receives the writes.
--- @return table config
function M.config(categories, world)
	local config = {
		resolved = {}, declared = {}, overrides = {},
		get_categories = function() return categories end,
		get_global_default_delay_ms = function() return 750 end,
		get_neutral_color = function() return "#6e6e73" end,
		set_override = function(category, section, field, value)
			world.writes[#world.writes + 1] = { category = category, section = section, field = field, value = value }
			return true
		end,
		clear_override = function(category, section)
			world.cleared[#world.cleared + 1] = category .. "/" .. tostring(section)
			return true
		end,
	}
	local function lookup(map)
		return function(id, section) return map[section and (id .. "/" .. section) or id] end
	end
	config.resolve = lookup(config.resolved)
	config.get_toml_defaults = lookup(config.declared)
	config.get_user_override = lookup(config.overrides)
	return config
end

--- The id of a personal file, as the catalogue spells it.
--- @param file string
--- @return string
function M.personal_id(file)
	return require("hotstrings.engine.catalogue.personal_files").describe({ file }).id
end

--- A file binding whose liveness the case drives.
--- @param path string
--- @return table binding
function M.binding(path)
	local binding = { path = path, live = true, asked = 0 }
	binding.current = function()
		binding.asked = binding.asked + 1
		if binding.on_current then binding.on_current() end
		return binding.live
	end
	return binding
end

--- The state the last script pushed into the page, decoded.
--- @param world table
--- @return table payload
function M.payload(world)
	local script = world.pushes[#world.pushes].script
	return Json.decode(script:match("^if%(window%.setData%)setData%((.*)%)$"))
end

--- Runs `body` with a fresh bridge, a recording manager and an empty language
--- list; the modules are restored afterwards.
--- @param categories table id -> loader metadata.
--- @param body function body(world)
--- @param stubs table|nil Further modules to replace.
function M.run(categories, body, stubs)
	local world = { writes = {}, cleared = {}, pushes = {}, notices = {}, epoch = 5, ack = true }
	world.manager = {
		current_epoch = function(app) if app == M.APP then return world.epoch end end,
		eval_js = function(app, script)
			world.pushes[#world.pushes + 1] = { app = app, script = script }
			return world.ack
		end,
	}
	world.language = { list = {}, set = {}, saved = {}, accept = true }
	local modules = {
		[M.MANAGER] = world.manager,
		[M.LANGUAGE] = {
			current = function() return { disabled = world.language.list, disabled_set = world.language.set } end,
			set_entry_disabled = function(key, disabled)
				world.language.saved[#world.language.saved + 1] = { key, disabled }
				return world.language.accept
			end,
		},
	}
	for name, stub in pairs(stubs or {}) do modules[name] = stub end
	Seams.with_modules(modules, function()
		world.bridge = helpers.load_module("hotstrings.ui.hotstrings_config_window.bridge")
		world.config = M.config(categories, world)
		world.state = { config = world.config, notify_error = function(key) world.notices[#world.notices + 1] = key end }
		--- The trusted context of the page now on screen.
		function world.context()
			return { app_name = M.APP, epoch = world.epoch }
		end
		function world.send(payload, context)
			return world.bridge.on_message(payload, world.state, context)
		end
		body(world)
	end)
end

return M
