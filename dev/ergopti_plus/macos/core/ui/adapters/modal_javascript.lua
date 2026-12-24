--- core/ui/adapters/modal_javascript.lua

--- ==============================================================================
--- MODULE: Modal JavaScript (macOS)
--- DESCRIPTION:
--- Runs one JavaScript for Automation script in Hammerspoon's process, for a
--- dialog that AppKit must build itself (an NSAlert whose OK follows its
--- field). The engine composes the script; only this port touches hs.osascript.
---
--- FEATURES & RATIONALE:
--- 1. Modal: the call goes through Logger.run_modal, so the logger knows the
---    main thread is parked behind a dialog and no watchdog reads the wait as
---    a hang.
--- 2. Raw answer: the port returns hs.osascript.javascript's (ok, result)
---    unchanged; the caller owns the meaning of a failure and its message.
--- ==============================================================================

local Logger = require("core.logger.engine.logger")

local M = {}

--- Runs a JavaScript for Automation script modally, in process.
--- @param script string The complete script.
--- @return boolean ok Whether the script ran.
--- @return any result The script's last value.
function M.run(script)
	assert(type(script) == "string" and script ~= "", "modal_javascript.run: the script must be a non-empty string")
	return Logger.run_modal(hs.osascript.javascript, script)
end

return M
