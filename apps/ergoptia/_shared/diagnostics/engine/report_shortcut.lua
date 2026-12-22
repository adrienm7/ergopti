--- _shared/diagnostics/engine/report_shortcut.lua

--- ==============================================================================
--- MODULE: Bug Report Shortcut (Shared)
--- DESCRIPTION:
--- Ctrl+Shift+R (Cmd+Shift+R on macOS) in one of the application's own windows
--- opens « Signaler un bug », the Debug menu's row. Each driver decides that one
--- of its own windows is in front; this module runs the report once per press.
---
--- FEATURES & RATIONALE:
--- 1. Only our own windows. The same chord reloads a page without its cache in
---    every browser, so it is never a system-wide shortcut: a driver listens to
---    its own window (Linux), while its own application is in front (macOS), or
---    under a hotkey criterion on its own process (Windows, report_shortcut.ahk).
--- 2. One report per press. A held key repeats and every report opens a form:
---    a repetition within [ui] bug_report_shortcut_repeat_ms is ignored.
--- ==============================================================================

local M = {}

local Logger = require("core.logger.engine.shim")

local LOG = "diagnostics.report_shortcut"

--- Builds the handler of one driver.
--- @param ports table { now = function() milliseconds on a monotonic clock,
---   repeat_ms = number, report = function() opens the bug report }.
--- @return function press () -> boolean started False for a repetition.
function M.new(ports)
	assert(type(ports) == "table" and type(ports.now) == "function" and type(ports.report) == "function"
		and type(ports.repeat_ms) == "number" and ports.repeat_ms > 0, "the bug report shortcut needs its ports")
	local last = nil
	return function()
		local now = ports.now()
		if last ~= nil and now - last < ports.repeat_ms then return false end
		last = now
		Logger.info(LOG, "Bug report requested by the shortcut of the application's own windows.")
		local called, err = pcall(ports.report)
		if not called then Logger.error(LOG, "The bug report could not start: %s.", tostring(err)) end
		return called
	end
end

return M
