--- core/events/wake_watcher.lua

--- ==============================================================================
--- MODULE: Wake Watcher Adapter (Hammerspoon)
--- DESCRIPTION:
--- Calls one callback when the Mac wakes from sleep, through
--- hs.caffeinate.watcher, so a module can re-evaluate wall-clock work (the
--- automatic update checks) without depending on the hs API.
---
--- FEATURES & RATIONALE:
--- 1. Named events only: systemDidWake unless the caller names others (a lock, a
---    sleep); the rest are ignored here.
--- 2. Visible failures: construction, start and stop failures are logged and
---    reported as false, and a throwing callback is logged with its traceback
---    instead of vanishing inside the native watcher.
--- 3. Exact callback authority: stop revokes delivery before native teardown,
---    and a retired watcher cannot deliver into a later activation.
--- ==============================================================================

local M = {}

local hs     = hs
local Logger = require("core.logger.engine.logger")
local ErrorDescription = require("diagnostics.engine.reports.error_description")

local LOG = "core.events.wake_watcher"

--- Creates a stopped watcher.
--- @param on_wake function Zero-arity callback run at each event.
--- @param events table|nil Names of hs.caffeinate.watcher constants; the wake alone when omitted.
--- @return table watcher { start = function(): boolean, stop = function(): boolean }
function M.new(on_wake, events)
	if type(on_wake) ~= "function" then error("a wake watcher needs a callback", 2) end
	local watcher = {}
	local native = nil
	local active = false

	--- Starts watching; a second start is a no-op.
	--- @return boolean started
	function watcher.start()
		if native then return active end
		local candidate
		local ok, candidate_or_err = xpcall(function()
			local wanted = {}
			for _, name in ipairs(events or { "systemDidWake" }) do
				local event = hs.caffeinate.watcher[name]
				if event == nil then error("unknown power event " .. tostring(name)) end
				wanted[event] = true
			end
			return hs.caffeinate.watcher.new(function(event)
				if not wanted[event] or not active or native ~= candidate then return end
				local called, err = xpcall(on_wake, debug.traceback)
				if not called then Logger.error(LOG, "Wake callback raised: %s.", ErrorDescription.describe(err)) end
			end)
		end, debug.traceback)
		if not ok or candidate_or_err == nil then
			Logger.error(LOG, "The wake watcher could not be created: %s.", ErrorDescription.describe(candidate_or_err))
			return false
		end
		candidate = candidate_or_err
		-- Native start may fail after activation. Retain the exact handle before
		-- calling it so a failed rollback remains available to stop().
		native = candidate_or_err
		local started, result_or_err = xpcall(function() return candidate_or_err:start() end, debug.traceback)
		if not started or result_or_err ~= candidate_or_err then
			Logger.error(LOG, "The wake watcher could not start: %s.", ErrorDescription.describe(result_or_err))
			watcher.stop()
			return false
		end
		active = true
		return true
	end

	--- Stops watching; the exact native watcher is kept when stop fails.
	--- @return boolean stopped
	function watcher.stop()
		-- Revoke callbacks before a native failure can leave the watcher running.
		active = false
		if native == nil then return true end
		local candidate = native
		local ok, result = xpcall(function() return candidate:stop() end, debug.traceback)
		if not ok or result ~= candidate then
			Logger.error(LOG, "The wake watcher could not stop: %s.", ErrorDescription.describe(result))
			return false
		end
		if native == candidate then native = nil end
		return true
	end

	return watcher
end

return M
