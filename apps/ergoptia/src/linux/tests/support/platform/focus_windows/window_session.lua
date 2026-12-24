--- tests/support/platform/focus_windows/window_session.lua

--- ==============================================================================
--- MODULE: Desktop Session for window_info (Linux tests)
--- DESCRIPTION:
--- A private window_info on a scripted desktop: its display server, the programs
--- installed, what each command prints, the X server's answers and the log.
--- ==============================================================================

local Session = require("tests.support.platform.focus_windows.session")

local M = {}

M.TAG = "platform.focus.window_info"

--- An x11_focus with no window and no transport trouble, over the case's answers.
--- @param answers table|nil Functions that replace the defaults; nil for no transport.
--- @return table
local function x11_focus(answers)
	local focus = {
		has_transport = function() return answers ~= nil end,
		query = function() return nil end,
		window_class = function() error("no class was to be asked", 0) end,
		clients = function() return {} end,
	}
	for name, answer in pairs(answers or {}) do focus[name] = answer end
	return focus
end

--- Opens a session.
--- @param spec table { kind = "x11"|"wayland"|"unknown", desktop, x11 = table|nil,
---   commands = { [part of a command] = string|table|boolean, ran by the shell }, programs = { [name] = true } }
--- @return table session { window, ran = commands in order, probed = { [name] = count }, lines }
function M.open(spec)
	local session = { ran = {}, probed = {} }
	local logger, lines = Session.logger()
	session.lines = lines
	local display = Session.load("core.ui.engine.display_server")
	display._set_for_test(spec.kind, spec.desktop or "")
	local shell = Session.load("core.process.adapters.shell_runner")
	shell._set_runner(function(command)
		session.ran[#session.ran + 1] = command
		for part, answer in pairs(spec.commands or {}) do
			if command:find(part, 1, true) then
				if type(answer) == "function" then return answer() end
				return answer
			end
		end
		return ""
	end)
	shell.has_command = function(name)
		session.probed[name] = (session.probed[name] or 0) + 1
		return (spec.programs or {})[name] == true
	end
	session.x11 = x11_focus(spec.x11)
	session.window = Session.load(M.TAG, {
		["core.logger.engine.shim"] = logger, ["core.ui.engine.display_server"] = display,
		["core.process.adapters.shell_runner"] = shell, ["platform.focus.x11_focus"] = session.x11,
	})
	return session
end

--- A window's public information.
--- @param app string
--- @param title string
--- @return table
function M.info(app, title)
	return { appId = app, windowTitle = title, bundleId = "", executablePath = "" }
end

return M
