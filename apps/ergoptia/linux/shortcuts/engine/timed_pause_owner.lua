--- shortcuts/engine/timed_pause_owner.lua

--- ==============================================================================
--- MODULE: Timed Pause Owner (Linux)
--- DESCRIPTION:
--- The one timed pause of the Linux daemon: « pause 15 » in the hotstring
--- palette and the tray's « Pause for » rows. It binds the shared timed pause
--- (_shared/shortcuts/engine/timed_pause.lua) to the daemon's pause controller
--- (shortcuts/engine/script_actions.lua) and its timer scheduler. The daemon
--- installs it once, right after it built that controller.
--- ==============================================================================

local Logger = require("core.logger.engine.shim")
local TimedPause = require("shortcuts.engine.timed_pause")

local M = {}
local LOG = "timed_pause"
local _pause, _controller = nil, nil

--- Binds the timed pause to the daemon's pause controller. Each daemon boot
--- owns it: a new boot in the same process (a restart, the boot tests) takes it
--- over and ends the previous boot's timer; one controller binds only once.
--- @param controller table { is_paused, toggle_pause }
function M.install(controller)
	if type(controller) ~= "table" then error("the timed pause needs the pause controller", 2) end
	if controller == _controller then error("the timed pause is already installed for this controller", 2) end
	if _pause ~= nil then _pause.stop() end
	_controller = controller
	local Scheduler = require("core.events.timer_scheduler")
	_pause = TimedPause.new({
		is_paused = controller.is_paused,
		pause = function() if not controller.is_paused() then controller.toggle_pause() end end,
		resume = function() if controller.is_paused() then controller.toggle_pause() end end,
		schedule = Scheduler.after,
		cancel = Scheduler.cancel,
		on_resumed = function(minutes)
			Logger.success(LOG, "Timed pause of %d min over: resumed.", minutes)
		end,
	})
end

--- Pauses now and resumes after the given minutes.
--- @param minutes number
--- @return boolean started
function M.start(minutes)
	if _pause == nil then error("the timed pause is not installed", 2) end
	Logger.start(LOG, "Pausing for %s min…", tostring(minutes))
	local started = _pause.start(minutes)
	if started then Logger.success(LOG, "Paused for %d min.", minutes)
	else Logger.warn(LOG, "The timed pause of %s min was refused.", tostring(minutes)) end
	return started
end

--- Takes one change of the daemon's pause, from its pause listener. A change
--- before the install (the boot restoring a pause) has no timed pause to end.
--- @param paused boolean
function M.changed(paused)
	if _pause ~= nil then _pause.changed(paused) end
end

--- Test seam: forgets the installed controller.
function M._reset()
	if _pause ~= nil then _pause.stop() end
	_pause, _controller = nil, nil
end

return M
