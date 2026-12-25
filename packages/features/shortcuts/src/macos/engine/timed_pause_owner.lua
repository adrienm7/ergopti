--- shortcuts/engine/timed_pause_owner.lua

--- ==============================================================================
--- MODULE: Timed Pause Owner (macOS)
--- DESCRIPTION:
--- The one timed pause of the macOS driver: « pause 15 » in the hotstring
--- palette. It binds the shared timed pause
--- (_shared/shortcuts/engine/timed_pause.lua) to the driver's transactional
--- pause (shortcuts/engine/script_control.lua), which settles once the remapper
--- acknowledged it, and to the shared timer scheduler. The menu's pause
--- listener reports every change through M.changed.
--- ==============================================================================

local Logger = require("core.logger.engine.logger")
local TimedPause = require("shortcuts.engine.timed_pause")

local M = {}
local LOG = "timed_pause"
local _script_control, _pause = nil, nil

--- Binds the timed pause to the driver's pause. The shortcut engine hands its
--- script control over when it loads, so this owner never imports the engine
--- whose actions open the palette. A new load of the engine takes the pause over
--- and ends the timer of the previous one.
--- @param script_control table { is_paused, pause_all, resume_all }
function M.install(script_control)
	if type(script_control) ~= "table" then error("the timed pause needs the script control", 2) end
	M._reset()
	_script_control = script_control
end

--- The driver's timed pause, built on first use from the script control.
--- @return table
local function controller()
	if _pause ~= nil then return _pause end
	if _script_control == nil then error("the timed pause is not installed", 3) end
	local script_control = _script_control
	local Scheduler = require("core.events.timer_scheduler")
	_pause = TimedPause.new({
		is_paused = script_control.is_paused,
		pause = function() script_control.pause_all() end,
		resume = function() script_control.resume_all() end,
		schedule = Scheduler.after,
		cancel = Scheduler.cancel,
		on_resumed = function(minutes) Logger.success(LOG, "Timed pause of %d min over: resumed.", minutes) end,
	})
	return _pause
end

--- Pauses now and resumes after the given minutes.
--- @param minutes number
--- @return boolean started
function M.start(minutes)
	Logger.start(LOG, "Pausing for %s min…", tostring(minutes))
	local started = controller().start(minutes)
	if started then Logger.success(LOG, "Paused for %d min.", minutes)
	else Logger.warn(LOG, "The timed pause of %s min was refused.", tostring(minutes)) end
	return started
end

--- Takes one change of the driver's pause, from the menu's pause listener.
--- @param paused boolean
function M.changed(paused)
	if _pause ~= nil then _pause.changed(paused) end
end

--- Test seam: forgets the timed pause and its script control.
function M._reset()
	if _pause ~= nil then _pause.stop() end
	_pause, _script_control = nil, nil
end

return M
