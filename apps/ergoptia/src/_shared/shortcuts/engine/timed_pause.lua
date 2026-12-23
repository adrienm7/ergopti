--- _shared/shortcuts/engine/timed_pause.lua

--- ==============================================================================
--- MODULE: Timed Pause (Shared)
--- DESCRIPTION:
--- Pauses the driver for a number of minutes, then resumes it, for the macOS
--- and Linux drivers: « pause 15 » in the hotstring palette. The driver owns its pause and its timers; this module
--- owns when the pause ends.
---
--- FEATURES & RATIONALE:
--- 1. A pause the user ends by hand stays ended: the driver reports every
---    change of its pause (changed), and a resume the timer did not make
---    cancels the timer, so a later manual pause is never undone by it.
--- 2. The pause may settle later than the request (macOS commits it after the
---    remapper acknowledged it): the timer resumes only a pause it saw begin.
--- 3. A new timed pause replaces the running one: the last request decides
---    when the driver resumes. An already paused driver keeps its pause, which
---    then ends after the minutes asked.
--- ==============================================================================

local M = {}

local Timings = require("core.timing.engine.timings")

-- The bounds of a timed pause, in whole minutes.
local MIN_MINUTES = Timings.count("ui", "timed_pause_min_minutes")
M.MAX_MINUTES = Timings.count("ui", "timed_pause_max_minutes")

--- Whether a timed pause may last so many minutes.
--- @param minutes any
--- @return boolean
function M.admits(minutes)
	return type(minutes) == "number" and minutes == math.floor(minutes)
		and minutes >= MIN_MINUTES and minutes <= M.MAX_MINUTES
end

local REQUIRED_PORTS = { "is_paused", "pause", "resume", "schedule", "cancel", "on_resumed" }

--- Creates the timed pause of one driver.
--- @param ports table { is_paused() -> boolean, pause(), resume(),
---   schedule(seconds, fn) -> handle, cancel(handle), on_resumed(minutes) }
--- @return table controller { start(minutes) -> boolean, changed(paused), stop(), pending() -> boolean }
function M.new(ports)
	if type(ports) ~= "table" then error("The timed pause needs its ports.", 2) end
	for _, name in ipairs(REQUIRED_PORTS) do
		if type(ports[name]) ~= "function" then error("The timed pause needs its " .. name .. " port.", 2) end
	end
	local controller = {}
	-- The running timer, and whether the pause in force is the one it ends
	-- (false while the pause it asked for has not settled yet).
	local timer, owned = nil, false

	--- Cancels the running timer, if any.
	function controller.stop()
		if timer ~= nil then ports.cancel(timer) end
		timer, owned = nil, false
	end

	--- Whether a timed pause is running.
	--- @return boolean
	function controller.pending()
		return timer ~= nil
	end

	--- Takes one change of the driver's pause, whoever made it.
	--- @param paused boolean The pause now in force.
	function controller.changed(paused)
		if timer == nil then return end
		if paused then owned = true
		else controller.stop() end
	end

	--- Pauses now, if not paused, and resumes after the given minutes.
	--- @param minutes number A whole number of minutes within the bounds.
	--- @return boolean started
	function controller.start(minutes)
		if not M.admits(minutes) then
			return false
		end
		controller.stop()
		local handle
		handle = ports.schedule(minutes * 60, function()
			if timer ~= handle then return end
			local ours = owned
			timer, owned = nil, false
			if not ours or not ports.is_paused() then return end
			ports.resume()
			ports.on_resumed(minutes)
		end)
		timer = handle
		if ports.is_paused() then owned = true
		else ports.pause() end
		return true
	end

	return controller
end

return M
