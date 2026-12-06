--- hotstrings/adapters/front_application.lua

--- ==============================================================================
--- MODULE: Front Application Adapter (Hammerspoon)
--- DESCRIPTION:
--- The native calls of « Je tape aussi en » per application
--- (hotstrings/engine/expander/language_filter.lua): the bundle identifier in
--- front, read once from NSWorkspace, and an application watcher that reports
--- each activation. The filter keeps the rule; this file only calls hs.*.
--- ==============================================================================

local M = {}




-- =====================================
-- =====================================
-- ======= 1/ Front Application =======
-- =====================================
-- =====================================

--- The bundle identifier of the application in front.
--- @return boolean read False when NSWorkspace could not be read.
--- @return string|nil bundle_id Nil for an application without one.
function M.frontmost_bundle_id()
	return pcall(function()
		local app = hs.application.frontmostApplication()
		return app and app:bundleID() or nil
	end)
end

--- Starts a watcher that reports the bundle identifier of each activated
--- application (nil when it cannot be read).
--- @param on_activated function (bundle_id|nil) Activation callback.
--- @return table|nil watcher A handle with stop(); nil without hs.application.watcher.
function M.watch(on_activated)
	if not (hs and hs.application and hs.application.watcher) then return nil end
	local watcher = hs.application.watcher.new(function(_, event, app)
		if event ~= hs.application.watcher.activated then return end
		local read, bundle = pcall(function() return app and app:bundleID() or nil end)
		on_activated(read and bundle or nil)
	end)
	watcher:start()
	return watcher
end

return M
