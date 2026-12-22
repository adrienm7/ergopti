--- platform/focus/atspi_switch.lua

--- ==============================================================================
--- MODULE: Session Accessibility Switch (Linux)
--- DESCRIPTION:
--- Turns the desktop session's accessibility switch back off, once the focus
--- watch (atspi_focus_watch.lua) that turned it on has stopped.
--- ==============================================================================

local M = {}

-- The command that turns the session's accessibility switch back off. The
-- worker turns it on when it finds it off ("enabled_now"); every application
-- then publishes its accessibility tree for the rest of the session, which
-- costs memory and CPU for nothing once Ergopti has stopped.
local A11Y_RESTORE_ARGS = { "call", "--session", "--timeout", "2", "--dest", "org.a11y.Bus",
	"--object-path", "/org/a11y/bus", "--method", "org.freedesktop.DBus.Properties.Set",
	"org.a11y.Status", "IsEnabled", "<false>" }

--- Turns the session's accessibility switch back off through gdbus.
--- @return boolean restored
--- @return string|nil reason Why it could not be restored.
function M.restore()
	local ShellRunner = require("core.process.adapters.shell_runner")
	if not ShellRunner.has_command("gdbus", true) then return false, "gdbus is not installed" end
	local words = { require("core.process.engine.system_commands").path("gdbus") }
	for _, argument in ipairs(A11Y_RESTORE_ARGS) do words[#words + 1] = ShellRunner.quote(argument) end
	if ShellRunner.run(table.concat(words, " ") .. " >/dev/null 2>&1") ~= true then
		return false, "the accessibility bus refused the change"
	end
	return true
end

return M
