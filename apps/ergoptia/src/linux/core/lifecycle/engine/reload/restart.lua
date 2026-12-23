--- core/lifecycle/engine/reload/restart.lua

--- ==============================================================================
--- MODULE: Reload As A Daemon Restart (Linux)
--- DESCRIPTION:
--- The Reload command as the other drivers run it: the daemon restarts, so
--- every module reads config.toml again. The tray item, SIGHUP, the paths
--- editor, the reload shortcut and the local reload control all reach one
--- owner built here.
---
--- FEATURES & RATIONALE:
--- 1. Cleanup debt refuses first. A window operation or a user program that
---    still owns native cleanup debt postpones the request ("busy" for the
---    local control) before anything is written or restarted.
--- 2. One restart at a time. A request made while a restart is in flight joins
---    it; the successor completes both.
--- 3. No silent fallback. When no restart can be requested the request fails
---    and the daemon keeps running; it never reloads half of itself in process.
--- 4. Measured end to end. The request time is stamped before the restart
---    (core/timing/engine/reload_timing.lua) and the successor reports the whole reload at
---    its boot completion; a refused or abandoned restart retires the stamp.
--- ==============================================================================

local M = {}

local Logger = require("core.logger.engine.shim")

local LOG = "core.lifecycle.engine.reload.restart"

--- Builds the reload owner.
--- @param opts table { gestures = table|nil, restart = function(reason) -> boolean,
---   cancel = function() -> boolean, detail|nil, timing = table|nil,
---   announce = function()|nil }; timing defaults to infra.reload_timing (mark() and
---   clear()); announce shows the « Rechargement… » notice once a restart started.
--- @return function perform `perform(trigger)` -> started, why
--- @return function in_flight `in_flight()` -> whether a restart was requested and owns the process
--- @return function abandon `abandon()` -> cancelled, detail: a Quit that wins over the reload
function M.new(opts)
	assert(type(opts) == "table" and type(opts.restart) == "function", "the reload owner needs its restart")
	local timing = opts.timing or require("core.timing.engine.reload_timing")
	local in_flight, starting = false, false
	local function perform_inner(trigger)
		if in_flight then
			Logger.info(LOG, "Reload requested by %s joins the restart already in flight.", trigger)
			return true
		end
		local gestures = opts.gestures
		if gestures and gestures.stop_window_switches() ~= true then
			Logger.warn(LOG, "Reload postponed while a window operation owns native cleanup debt.")
			return false, "postponed"
		end
		if gestures and gestures.stop_programs() ~= true then
			Logger.warn(LOG, "Reload postponed while a user program owns native cleanup debt.")
			return false, "postponed"
		end
		Logger.info(LOG, "Reload requested by %s — restarting the daemon…", trigger)
		timing.mark()
		local called, started = pcall(opts.restart, "reload")
		if not called or started ~= true then
			timing.clear()
			Logger.error(LOG, "Reload requested by %s failed: no restart could be requested (%s).", trigger,
				tostring(called and "refused" or started))
			return false, "failed"
		end
		in_flight = true
		-- The successor takes seconds to answer: say so at once, as the other
		-- drivers do, or the click looks ignored. A refused notice is logged only.
		if type(opts.announce) == "function" then
			local announced, err = pcall(opts.announce)
			if not announced then
				Logger.warn(LOG, "Reload notification failed: %s.", tostring(err))
			end
		end
		return true
	end
	local function perform(trigger)
		-- Cleanup and restart ports may reenter through callbacks before the
		-- restart receipt exists. Such a request cannot join an unconfirmed one.
		if starting then return false, "postponed" end
		starting = true
		local called, started, reason = pcall(perform_inner, trigger)
		starting = false
		if not called then error(started, 0) end
		return started, reason
	end
	--- Cancels the restart in flight; the daemon then keeps running, or quits on the caller's request.
	local function abandon()
		if starting then return false, "restart admission in progress" end
		if not in_flight then return true end
		assert(type(opts.cancel) == "function", "the reload owner needs its cancel to abandon a restart")
		local cancelled, detail = opts.cancel()
		if cancelled == true then
			in_flight = false
			timing.clear()
			Logger.info(LOG, "The reload in flight was abandoned.")
			return true
		end
		Logger.error(LOG, "The reload in flight could not be abandoned (%s): the quit goes on, but "
			.. "the restart may still start a new daemon after this one exits.", tostring(detail))
		return false, detail
	end
	return perform, function() return in_flight or starting end, abandon
end

return M
