--- gestures/adapters/search_timers.lua

--- ==============================================================================
--- MODULE: Web Search Timers
--- DESCRIPTION:
--- Owns the native one-shot timers of the search_web action: the capture that
--- waits for the copy, and the retry that gives the clipboard back.
---
--- FEATURES & RATIONALE:
--- 1. Refused stops stay owed - a timer macOS would not stop keeps its handle,
---    so that a later pause asks again instead of forgetting it.
--- 2. No state at load - the caller creates the owner and gives it its logger.
--- ==============================================================================

local M = {}
M.__index = M

--- Creates an owner that holds no timer.
--- @param logger table The driver logger.
--- @param log_tag string Log tag of the action that owns the timers.
--- @return table timers
function M.new(logger, log_tag)
	return setmetatable({ _logger = logger, _log_tag = log_tag, _slots = {} }, M)
end

--- Tells whether a slot holds a timer.
--- @param slot string `capture` or `restore`.
--- @return boolean held
function M:holds(slot)
	return self._slots[slot] ~= nil
end

--- Stops one exact timer without clearing a refused cleanup capability.
--- @param slot string `capture` or `restore`.
--- @param parent string|nil Feature whose timer is concerned, any when nil.
--- @return boolean settled
function M:stop(slot, parent)
	local entry = self._slots[slot]
	if entry == nil then return true end
	if parent ~= nil and entry.parent ~= parent then return true end
	local handle = entry.handle
	local ok_method, stop_method = pcall(function() return handle.stop end)
	if not ok_method or type(stop_method) ~= "function" then
		self._logger.error(self._log_tag, "search_web %s timer has no readable stop method.", slot)
		return false
	end
	local ok_stop, stop_result = xpcall(function()
		return stop_method(handle)
	end, debug.traceback)
	if not ok_stop or stop_result == nil or stop_result == false then
		self._logger.error(self._log_tag, "search_web %s timer stop refused; exact handle retained: %s.",
			slot, tostring(stop_result))
		return false
	end
	if self._slots[slot] == entry then self._slots[slot] = nil end
	return true
end

--- Arms the timer of a slot in place of the one its feature had there.
--- @param request table `slot`, `parent`, `delay` in seconds, `label` for the log,
--- `is_current` (whether the search still wants it), `callback`, and `on_raised`,
--- called when the callback raised.
--- @return boolean armed
--- @return string|nil detail Why it is not armed.
function M:arm(request)
	local slot, parent = request.slot, request.parent
	if self:stop(slot, parent) ~= true then
		return false, "predecessor timer cleanup pending"
	end
	local entry = { parent = parent }
	local callback_ran = false
	local ok_timer, timer_or_error = pcall(hs.timer.doAfter, request.delay, function()
		callback_ran = true
		-- False too for a timer that fires while it is created: it holds no slot yet
		if self._slots[slot] ~= entry then return end
		-- Delivery is exact terminal proof for this one-shot even after the
		-- logical search generation has been revoked. Retire the native slot
		-- before applying the business fence so a later PAUSE retry does not
		-- signal an already-terminal handle again.
		self._slots[slot] = nil
		if not request.is_current() then return end
		local ok_callback, callback_error = xpcall(request.callback, debug.traceback)
		if not ok_callback then
			self._logger.error(self._log_tag, "search_web %s callback failed: %s.",
				request.label, tostring(callback_error))
			request.on_raised()
		end
	end)
	local acquired = ok_timer and timer_or_error ~= nil and timer_or_error ~= false
	if acquired then
		entry.handle = timer_or_error
		self._slots[slot] = entry
	end
	if not acquired or callback_ran then
		self:stop(slot, parent)
		return false, ok_timer and (callback_ran and "timer fired during installation"
			or "hs.timer.doAfter returned no handle") or timer_or_error
	end
	if slot == "capture" and not request.is_current() then
		self:stop(slot, parent)
		return false, "search capture superseded during timer acquisition"
	end
	return true
end

return M
