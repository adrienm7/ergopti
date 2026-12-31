--- tests/support/onboarding_bridge_mutation_fixture.lua

--- ==============================================================================
--- MODULE: Onboarding Bridge Mutation Fixture
--- DESCRIPTION:
--- A fresh wizard bridge per case with a recording logger, fake persistence
--- authorities that append to one ordered call ledger, and exact module and
--- function swaps that are restored whatever the case does.
--- ==============================================================================

local M = {}

local BRIDGE = "onboarding.ui.bridge"
local LOGGER = "core.logger.engine.shim"

--- Loads a bridge that owns no state from an earlier case.
--- @return table bridge
--- @return table log Lines as "variant|message", in order.
function M.bridge()
	local log = {}
	local recorder = setmetatable({}, { __index = function(_, variant)
		return function(owner, message, ...)
			assert(owner == "bridge.onboarding", "unexpected log owner " .. tostring(owner))
			log[#log + 1] = variant .. "|" .. string.format(message, ...)
		end
	end })
	local saved_logger, saved_bridge = package.loaded[LOGGER], package.loaded[BRIDGE]
	package.loaded[LOGGER], package.loaded[BRIDGE] = recorder, nil
	local ok, bridge = pcall(require, BRIDGE)
	package.loaded[LOGGER], package.loaded[BRIDGE] = saved_logger, saved_bridge
	assert(ok, bridge)
	return bridge, log
end

--- Runs a body with package.loaded entries replaced, then restores them.
--- @param modules table name -> replacement.
--- @param body function
function M.with_modules(modules, body)
	local previous = {}
	for name, value in pairs(modules) do
		previous[name] = { package.loaded[name] }
		package.loaded[name] = value
	end
	local ok, detail = xpcall(body, debug.traceback)
	for name, saved in pairs(previous) do package.loaded[name] = saved[1] end
	if not ok then error(detail, 0) end
end

--- Runs a body with one field of a shared table replaced, then restores it.
function M.with_field(owner, field, value, body)
	local previous = owner[field]
	owner[field] = value
	local ok, detail = xpcall(body, debug.traceback)
	owner[field] = previous
	if not ok then error(detail, 0) end
end

--- The page call the bridge must evaluate for one window function.
function M.script(name, payload)
	local encoded = require("core.text.engine.json").encode(payload)
	return "if(window." .. name .. ") window." .. name .. "(" .. encoded .. ")"
end

--- Fake daemon state whose authorities record every side effect in one ledger.
--- @return table state
--- @return table seen ledger, values, pushes, errors, translate
function M.state()
	local seen = { ledger = {}, pushes = {}, errors = {}, values = { locale = "en", config_dir = "/virtual/default" } }
	local ledger, values = seen.ledger, seen.values
	local function note(line) ledger[#ledger + 1] = line end
	local state = {}
	state.i18n = {
		get_locale = function() return values.locale end,
		list_locales = function() return { "en", "fr" } end,
		get = function(key) return "running:" .. key end,
		set_locale = function(value) note("set_locale " .. value); values.locale = value; return true end,
		persist_locale = function(value) note("persist_locale " .. value); values.locale = value; return true end,
	}
	state.config_paths = {
		default_config_dir = function() return "/virtual/default" end,
		get_config_dir = function() return values.config_dir end,
		set_config_dir = function(value) note("set_config_dir " .. value); values.config_dir = value; return true end,
		config = function(relative) return values.config_dir .. "/" .. relative end,
		metrics_path = function() return "/virtual/data/metrics.sqlite" end,
	}
	state.manifest = { sparse_operation = function(path, value)
		return { section = path:match("^(.*)%."), key = path:match("[^%.]+$"), value = value,
			origin = "state" }
	end }
	state.writer = { batch_write = function(path, rows, files, source)
		note("batch_write " .. path)
		seen.write = { path = path, rows = rows, files = files, source = source }
		return true
	end }
	state.file_system = { read_with_status = function() return nil, "absent" end }
	state.prepare_destination = function(path) note("prepare " .. path); return true end
	state.storage = {
		set = function(_, value) note("storage.set " .. tostring(value)); return true end,
		has = function() return false end,
		delete = function() return true end,
	}
	state.webview_manager = {
		eval_js = function(app, code) seen.pushes[#seen.pushes + 1] = { app = app, code = code }; return true end,
		hide = function(app) note("hide " .. app) end,
		set_title = function() return true end,
	}
	state.restart = function(reason) note("restart " .. reason); return true end
	state.notify_restart_required = function() note("notify_restart_required") end
	state.folder_volume = { check = function(dir, opts) note("volume " .. dir); seen.volume = opts end }
	state.notifier = {}
	state.notify_error = function(key, translate)
		seen.errors[#seen.errors + 1] = key
		seen.translate = translate
	end
	return state, seen
end

--- A valid Finish message answering one plain setting.
--- @param overrides table|nil Fields replaced in the answers.
function M.finish_message(overrides)
	local answers = { locale = "fr", import_now = true, widgets_now = false, config_dir = "/virtual/target",
		operations = { { path = "gestures.enabled", value = true } } }
	for key, value in pairs(overrides or {}) do answers[key] = value end
	return { action = "finish", answers = answers }
end

M.TARGET = "/virtual/target"
M.DONE = { done = true, restarted = true }
M.REFUSED = { done = false }

--- The side effects of one committed default Finish, then any later ones.
function M.committed_ledger(extra)
	local ledger = { "persist_locale fr", "set_config_dir " .. M.TARGET, "prepare " .. M.TARGET .. "/config.toml",
		"batch_write " .. M.TARGET .. "/config.toml", "storage.set true", "hide onboarding",
		"restart the setup wizard" }
	for _, line in ipairs(extra or {}) do ledger[#ledger + 1] = line end
	return ledger
end

M.FR = '{"onboarding.window_title":"Réglages","greeting":"Salut"}'
M.FR_STRINGS = { ["onboarding.window_title"] = "Réglages", greeting = "Salut" }

--- Serves the locale files from a table of texts; every other read is genuine.
function M.with_locales(texts, body)
	local reader = require("core.fs.engine.regular_file_reader")
	local genuine = reader.read_source
	M.with_field(reader, "read_source", function(path)
		local code = path:match("data/locales/(.-)%.json$")
		if code then return texts[code] end
		return genuine(path)
	end, body)
end

return M
