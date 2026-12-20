--- _shared/core/process/engine/lifecycle_callbacks.lua

--- ==============================================================================
--- MODULE: Process Lifecycle Callbacks
--- DESCRIPTION:
--- The registration rule of the ProcessLifecycle port's callback lists
--- (onFocusChange, onAppLaunch, onAppQuit, onAppActivate): a function joins
--- its list, anything else is refused with one warning and changes nothing.
---
--- FEATURES & RATIONALE:
--- 1. One rule on both Lua drivers: the macOS and Linux adapters each spelled
---    it once per event kind. The adapters keep their lists and their native
---    watchers; only the admission is shared.
--- 2. The adapter passes its own logger and tag, so the warning reads as it
---    did in each adapter.
--- ==============================================================================

local M = {}

--- Appends a callback to one of an adapter's lists, or refuses a non-function.
--- @param list table The adapter's callback list for one event kind.
--- @param callback any The value a consumer registered.
--- @param logger table The adapter's logger (its warn method is used).
--- @param tag string The adapter's log tag.
--- @param method string The public registration method, named in the warning.
--- @return boolean True when the callback joined the list.
function M.add(list, callback, logger, tag, method)
	if type(callback) ~= "function" then
		logger.warn(tag, "%s(): argument is not a function — ignored.", method)
		return false
	end
	list[#list + 1] = callback
	return true
end

return M
