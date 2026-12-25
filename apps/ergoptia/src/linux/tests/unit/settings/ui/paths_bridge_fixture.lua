--- tests/unit/settings/ui/paths_bridge_fixture.lua

--- ==============================================================================
--- MODULE: Paths Editor Bridge Fixture
--- DESCRIPTION:
--- A freshly loaded bridge over recording authorities, and a native page it owns.
--- ==============================================================================

local helpers = require("tests.helpers")
-- Read once with the real logger: a first read inside a case would log into the
-- recording one.
require("updater.engine.version")

--- Runs `body` over a freshly loaded bridge with a recording logger and picker.
--- @param body function Receives (bridge, env).
--- @param stubs table|nil Further package.loaded doubles.
local function with_bridge(body, stubs)
	local env = { logs = {}, picks = {} }
	local logger = {}
	for _, level in ipairs({ "start", "success", "info", "error", "warn", "debug", "done", "trace" }) do
		logger[level] = function(_, message, ...)
			env.logs[#env.logs + 1] = level .. ": " .. string.format(message, ...)
		end
	end
	local all = {
		["core.logger.engine.shim"] = logger,
		["settings.ui.dir_picker"] = { pick = function(shell, config_paths, i18n, current)
			env.picks[#env.picks + 1] = { shell = shell, config_paths = config_paths, i18n = i18n, current = current }
			if env.on_pick then return env.on_pick() end
			return "/picked", nil
		end },
	}
	for name, value in pairs(stubs or {}) do all[name] = value end
	local saved = {}
	for name, value in pairs(all) do
		saved[name] = { package.loaded[name] }
		package.loaded[name] = value
	end
	local ok, err = pcall(function() body(helpers.fresh_module("settings.ui.paths_editor.bridge"), env) end)
	for name, previous in pairs(saved) do package.loaded[name] = previous[1] end
	if not ok then error(err, 0) end
end

--- A state whose every authority records into `calls`.
--- @return table state, table calls
local function fixture()
	local calls = { scripts = {}, hidden = {}, saved = {}, reloads = 0, checks = {}, prepared = {}, repoints = 0 }
	local state = {
		_version = "9.9",
		shell = {},
		i18n = { get = function(key) return "T:" .. key end },
		config_paths = {
			get_config_dir = function() return "/config" end,
			default_config_dir = function() return "/config-default" end,
			get_logs_dir = function() return "/logs" end,
			default_logs_dir = function() return "/logs-default" end,
			normalize_logs_dir = function(path) return path .. "/n" end,
			set_paths = function(config_dir, logs_dir)
				calls.saved[#calls.saved + 1] = { config = config_dir, logs = logs_dir }
				return true
			end,
		},
		webview_manager = {
			eval_js = function(app, script)
				calls.scripts[#calls.scripts + 1] = { app, script }
				return true
			end,
			hide = function(app) calls.hidden[#calls.hidden + 1] = app end,
		},
		logger_sink = {
			prepare_dir = function(dir) calls.prepared[#calls.prepared + 1] = dir; return true end,
			repoint = function() calls.repoints = calls.repoints + 1; return true end,
		},
		folder_volume = { check = function(dir, options)
			calls.checks[#calls.checks + 1] = { dir = dir, notifier = options.notifier }
		end },
		notifier = {},
		on_reload = function() calls.reloads = calls.reloads + 1; return true end,
	}
	return state, calls
end

local function logged(env, line)
	for _, entry in ipairs(env.logs) do
		if entry == line then return true end
	end
	return false
end

local KEYS = {
	"menu.paths.window_title", "paths_editor.heading", "paths_editor.subtitle",
	"paths_editor.label_config_dir", "paths_editor.label_logs_dir", "paths_editor.hint_logs_dir",
	"paths_editor.tag_default", "paths_editor.default_label", "paths_editor.tag_modified",
	"paths_editor.btn_browse", "paths_editor.btn_reset", "paths_editor.btn_cancel", "paths_editor.btn_save",
}

local function strings(prefix)
	local result = {}
	for _, key in ipairs(KEYS) do result[key] = prefix .. key end
	return result
end

--- Sends one message to the bridge.
local function send(bridge, state, payload, context)
	return bridge.on_message(payload, state, context)
end

--- A state whose manager owns one native page at epoch 1.
local function owned()
	local state, calls = fixture()
	local page = { epoch = 1, asked = {} }
	state.webview_manager.current_epoch = function(app)
		page.asked[#page.asked + 1] = app
		return page.epoch
	end
	state.webview_manager.page_current = function(app, epoch)
		calls.probe = { app, epoch }
		return true
	end
	return state, calls, page, { app_name = "paths_editor", epoch = 1 }
end

return {
	with_bridge = with_bridge,
	fixture = fixture,
	logged = logged,
	strings = strings,
	send = send,
	owned = owned,
}
