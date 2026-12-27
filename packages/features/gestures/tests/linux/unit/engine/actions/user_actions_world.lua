--- tests/unit/gestures/engine/actions/user_actions_world.lua

--- ==============================================================================
--- MODULE: Recording world of the user actions (Linux)
--- DESCRIPTION:
--- Loads a fresh gestures.engine.user_actions whose logger, translations,
--- notifier, clipboard, typing, files and processes are all recorded, so a case
--- reads what the user and the log received.
--- ==============================================================================

local helpers = require("tests.helpers")

local M = {}

-- The modules each case loads fresh, and the owners it replaces.
local OWNED = {
	"gestures.engine.user_actions", "core.logger.engine.shim", "core.i18n.engine.i18n",
	"core.process.adapters.shell_runner", "platform.focus.application_notifier",
	"clipboard.adapters.clipboard", "core.fs.adapters.file_system", "shortcuts.engine.manager",
}

--- @param world table
--- @return table shell A recording shell runner.
local function fake_shell(world)
	return {
		quote = require("core.text.engine.utils_core").shell_quote,
		has_command = function(binary) return world.installed[binary] == true end,
		run = function(line) world.shell[#world.shell + 1] = line; return world.shell_ok end,
		run_async = function(executable, args, options, callback)
			local handle = { executable = executable, args = args, callback = callback, listeners = {} }
			function handle.on_settled(listener) handle.listeners[#handle.listeners + 1] = listener; return true end
			function handle.settle() for _, listener in ipairs(handle.listeners) do listener() end end
			function handle.cancel() handle.cancelled = true; return true end
			world.async[#world.async + 1] = handle
			return handle
		end,
	}
end

--- Replaces every owner with one that records into world.
--- @param world table
local function install(world)
	local logger = helpers.make_logger_stub()
	for _, level in ipairs({ "warn", "error", "info" }) do
		logger[level] = function(_, fmt, ...)
			world.logs[#world.logs + 1] = level .. " " .. string.format(tostring(fmt), ...)
		end
	end
	package.loaded["core.logger.engine.shim"] = logger
	package.loaded["core.i18n.engine.i18n"] = { get = function(key) return key .. world.template end }
	package.loaded["platform.focus.application_notifier"] = { send = function(text, options)
		world.notices[#world.notices + 1] = text
		world.options = options
		return world.shown
	end }
	package.loaded["clipboard.adapters.clipboard"] = { write = function(text)
		world.clipboard[#world.clipboard + 1] = text
		return world.copied
	end }
	world.destination = { current = function() return world.current end }
	package.loaded["shortcuts.engine.manager"] = {
		capture_text_destination = function() return world.destination end,
		insert_text = function(text) world.typed[#world.typed + 1] = text; return world.inserted end,
	}
	package.loaded["core.fs.adapters.file_system"] = { exists = function(path) return world.present[path] == true end }
	package.loaded["core.process.adapters.shell_runner"] = fake_shell(world)
end

--- Runs body with every owner of the user actions recorded.
--- @param body function fn(User, world)
function M.with(body)
	local saved, getenv = {}, os.getenv
	for index, name in ipairs(OWNED) do saved[index] = package.loaded[name] end
	local ok, err = pcall(function()
		local world = { logs = {}, notices = {}, async = {}, shell = {}, clipboard = {}, typed = {},
			installed = {}, present = {}, shell_ok = true, shown = true, copied = true, inserted = true,
			current = true, template = "|{1}|{2}" }
		install(world)
		package.loaded["gestures.engine.user_actions"] = nil
		os.getenv = function(name)
			if name == "TERMINAL" then return world.terminal end
			return getenv(name)
		end
		body(require("gestures.engine.user_actions"), world)
	end)
	os.getenv = getenv
	for index, name in ipairs(OWNED) do package.loaded[name] = saved[index] end
	if not ok then error(err, 0) end
end

--- @param world table
--- @param text string
--- @return boolean True when a log line holds the text.
function M.logged(world, text)
	return table.concat(world.logs, "\n"):find(text, 1, true) ~= nil
end

return M
