--- platform/input/hook_restart.lua

--- ==============================================================================
--- MODULE: Keyboard Hook Restart (Linux)
--- DESCRIPTION:
--- Starts the keyboard hook again for hook_supervisor.lua: the output channel,
--- the start, the published capture, then the text around the caret forgotten.
---
--- FEATURES & RATIONALE:
--- 1. One verdict. A capture that could not be published, or that raised, stops
---    the hook it started: the hook left behind is never one that runs while its
---    restart counts as failed, which on the last attempt ended the daemon.
--- 2. A hook that runs with its capture published is started: what the text
---    engines say when they forget the text is logged and takes nothing back.
--- ==============================================================================

local M = {}

local Logger = require("core.logger.engine.shim")

local LOG = "input.hook_restart"

--- Builds the restart the supervisor calls.
--- @param ports table {
---   hook = table                      the keyboard hook (start, isRunning, emergency_stop),
---   start_options = table             the options of the first start, reused,
---   reopen_output = function|nil      reopens the output channel, true once open; nil without the grab,
---   output_broker = function          the broker of the channel now open,
---   publish = function                publishes the capture, true once published }
--- @return function restart() -> boolean started, string|nil reason
function M.of(ports)
	local hook, options = ports.hook, ports.start_options
	return function()
		if ports.reopen_output and ports.reopen_output() ~= true then
			return false, "the uinput output channel could not be reopened"
		end
		options.outputBroker = ports.output_broker()
		if hook.start(options) ~= true or not hook.isRunning() then return false, "start refused" end
		local called, published = pcall(ports.publish)
		if not called or published ~= true then
			hook.emergency_stop("capture publication refused after a restart")
			return false, called and "capture publication refused" or "capture publication raised: " .. tostring(published)
		end
		-- Keys typed while the hook was down reached the desktop unseen.
		local forgotten, why = pcall(options.onDesync)
		if not forgotten then
			Logger.error(LOG, "The text before the restart could not be forgotten: %s.", tostring(why))
		end
		return true
	end
end

return M
