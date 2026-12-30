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
--- 2. One entry per timer - a search never replaces the timer of another one,
---    of the other feature or begun while macOS creates its own timer.
--- 3. No state at load - the caller creates the owner and gives it its logger.
--- ==============================================================================

local M = {}
M.__index = M

--- Creates an owner that holds no timer.
--- @param logger table The driver logger.
--- @param log_tag string Log tag of the action that owns the timers.
--- @return table timers
function M.new(logger, log_tag)
	return setmetatable({ _logger = logger, _log_tag = log_tag, _entries = {} }, M)
end

--- Tells whether the current search has a timer in a slot.
--- @param slot string `capture` or `restore`.
--- @return boolean held
function M:holds(slot)
	for entry in pairs(self._entries) do
		if entry.slot == slot and entry.is_current() then return true end
	end
	return false
end

--- Stops one exact timer without clearing a refused cleanup capability.
--- @param self table The owner of the entry.
--- @param entry table One held entry.
--- @return boolean settled
local function settle(self, entry)
	local handle = entry.handle
	local ok_method, stop_method = pcall(function() return handle.stop end)
	if not ok_method or type(stop_method) ~= "function" then
		self._logger.error(self._log_tag, "search_web %s timer has no readable stop method.", entry.slot)
		return false
	end
	local ok_stop, stop_result = xpcall(function()
		return stop_method(handle)
	end, debug.traceback)
	if not ok_stop or stop_result == nil or stop_result == false then
		self._logger.error(self._log_tag, "search_web %s timer stop refused; exact handle retained: %s.",
			entry.slot, tostring(stop_result))
		return false
	end
	self._entries[entry] = nil
	return true
end

--- Stops the timers one feature has in a slot.
--- @param slot string `capture` or `restore`.
--- @param parent string Feature whose timers are concerned.
--- @return boolean settled
function M:stop(slot, parent)
	local owed = {}
	for entry in pairs(self._entries) do
		if entry.slot == slot and entry.parent == parent then owed[#owed + 1] = entry end
	end
	local settled = true
	for _, entry in ipairs(owed) do
		-- A pause inside one stop may already have settled the next
		if self._entries[entry] and not settle(self, entry) then settled = false end
	end
	return settled
end

--- Arms a timer in place of the ones its feature had in the slot.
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
	local entry = { slot = slot, parent = parent, is_current = request.is_current }
	local callback_ran = false
	local ok_timer, timer_or_error = pcall(hs.timer.doAfter, request.delay, function()
		callback_ran = true
		-- False too for a timer that fires while it is created: it is not held yet
		if not self._entries[entry] then return end
		-- Delivery is exact terminal proof for this one-shot even after the
		-- logical search generation has been revoked. Retire the native entry
		-- before applying the business fence so a later PAUSE retry does not
		-- signal an already-terminal handle again.
		self._entries[entry] = nil
		if not request.is_current() then return end
		local ok_callback, callback_error = xpcall(request.callback, debug.traceback)
		if not ok_callback then
			self._logger.error(self._log_tag, "search_web %s callback failed: %s.",
				request.label, tostring(callback_error))
			request.on_raised()
		end
	end)
	if not ok_timer then return false, timer_or_error end
	if timer_or_error == nil or timer_or_error == false then
		return false, "hs.timer.doAfter returned no handle"
	end
	entry.handle = timer_or_error
	self._entries[entry] = true
	if callback_ran then
		settle(self, entry)
		return false, "timer fired during installation"
	end
	if slot == "capture" and not request.is_current() then
		settle(self, entry)
		return false, "search capture superseded during timer acquisition"
	end
	return true
end

return M
