--- hotstrings/adapters/front_application.lua

--- ==============================================================================
--- MODULE: Front Application Adapter (Hammerspoon)
--- DESCRIPTION:
--- The native calls of « Je tape aussi en » per application
--- (hotstrings/engine/expander/language_filter.lua) and of the dictionary
--- layer (dictionary/engine/dictionary_layer.lua): the application in front,
--- read once from NSWorkspace, and an application watcher that reports each
--- activation. The owners keep the rules; this file only calls hs.*.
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

--- The bundle identifier and the display name of the application in front:
--- the dictionary layer (dictionary/engine/dictionary_layer.lua) matches its
--- own list by the first and the shipped exclusions, like the secure
--- applications, by the second.
--- @return boolean read False when NSWorkspace could not be read.
--- @return string|nil bundle_id Nil for an application without one.
--- @return string|nil name Nil for an application without one.
function M.frontmost_identity()
	return pcall(function()
		local app = hs.application.frontmostApplication()
		if not app then return nil, nil end
		return app:bundleID(), app:name()
	end)
end

--- Starts a watcher that reports the bundle identifier and the display name of
--- each activated application (nil when one cannot be read).
--- @param on_activated function (bundle_id|nil, name|nil) Activation callback.
--- @return table|nil watcher A handle with stop(); nil without hs.application.watcher.
function M.watch(on_activated)
	if not (hs and hs.application and hs.application.watcher) then return nil end
	local watcher = hs.application.watcher.new(function(name, event, app)
		if event ~= hs.application.watcher.activated then return end
		local read, bundle = pcall(function() return app and app:bundleID() or nil end)
		on_activated(read and bundle or nil, type(name) == "string" and name or nil)
	end)
	watcher:start()
	return watcher
end

--- The bundle identifier this runtime runs under, every window it opens included.
--- @return string|nil bundle_id Nil when Hammerspoon does not tell it.
function M.own_bundle_id()
	local info = hs.processInfo
	return type(info) == "table" and info.bundleID or nil
end

return M
