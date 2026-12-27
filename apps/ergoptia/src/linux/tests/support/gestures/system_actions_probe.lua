--- tests/support/gestures/system_actions_probe.lua

--- ==============================================================================
--- MODULE: System Actions Probe
--- DESCRIPTION:
--- A private copy of gestures/engine/system_actions.lua whose log lines and
--- notices are recorded, with a chosen set of installed programs and session.
--- ==============================================================================

local M = {}

local helpers = require("tests.helpers")
local SystemCommands = require("core.process.engine.system_commands")

local LOGGER = "core.logger.engine.shim"
local NOTIFIER = "platform.focus.application_notifier"
local DESKTOP_STATE = "gestures.engine.desktop_state_actions"

--- The localized text of a key.
--- @param key string
--- @return string
function M.text(key) return require("core.i18n.engine.i18n").get(key) end

--- The ports of one handler, recording the commands and combos.
--- @return table seen { deps, commands, combos }
function M.ports()
	local seen = { commands = {}, combos = {} }
	seen.deps = {
		run_background = function(command) seen.commands[#seen.commands + 1] = command end,
		emit_combo = function(combo) seen.combos[#seen.combos + 1] = combo; return true end,
		sleep_ms = function() return true end,
	}
	return seen
end

--- Loads a private system_actions and runs `body(Actions, log)`.
--- @param options table { modules, installed (nil answers yes), wayland, env, no_notifier }
--- @param body function
function M.with_actions(options, body)
	local log = { lines = {}, notices = {} }
	local logger = helpers.make_logger_stub()
	for _, level in ipairs({ "info", "warn", "error" }) do
		logger[level] = function(module, message, ...)
			log.module = module
			log.lines[#log.lines + 1] = level .. " " .. string.format(message, ...)
		end
	end
	local modules = {
		[LOGGER] = logger,
		[NOTIFIER] = { send = function(message, settings)
			log.notices[#log.notices + 1] = { body = message, level = settings.level }
			return true
		end },
	}
	for name, module in pairs(options.modules or {}) do modules[name] = module end
	local saved, loaded_state = {}, package.loaded[DESKTOP_STATE]
	for name, module in pairs(modules) do
		saved[name] = { package.loaded[name] }
		package.loaded[name] = module
	end
	local saved_preload = package.preload[NOTIFIER]
	if options.no_notifier then
		saved[NOTIFIER] = saved[NOTIFIER] or { package.loaded[NOTIFIER] }
		package.loaded[NOTIFIER] = nil
		package.preload[NOTIFIER] = function() error("no notifier in this session") end
	end
	if not modules[DESKTOP_STATE] then package.loaded[DESKTOP_STATE] = nil end
	local real_getenv = os.getenv
	local env = options.env or {}
	os.getenv = function(name)
		if name == "WAYLAND_DISPLAY" then return options.wayland or nil end
		if env[name] ~= nil then return env[name] or nil end
		return real_getenv(name)
	end
	SystemCommands._set_available(function(name, question)
		if question ~= "has" then return nil end
		if options.installed == nil then return true end
		return options.installed[name] == true
	end)
	local ok, err = pcall(function()
		body(helpers.fresh_module("gestures.engine.system_actions"), log)
	end)
	SystemCommands._set_available(nil)
	os.getenv = real_getenv
	package.preload[NOTIFIER] = saved_preload
	for name, entry in pairs(saved) do package.loaded[name] = entry[1] end
	package.loaded[DESKTOP_STATE] = loaded_state
	if not ok then error(err, 0) end
end

return M
