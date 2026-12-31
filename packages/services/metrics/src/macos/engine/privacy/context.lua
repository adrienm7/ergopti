--- metrics/engine/privacy/context.lua

--- Applies the same privacy policy to live and retained keystats contexts.
local M = {}
local SYSTEM_AUTH_BUNDLE_IDS = {
	["com.apple.SecurityAgent"] = true,
	["com.apple.CoreAuthUI"] = true,
}

--- Whether an application is one of the system's own password dialogs.
--- @param bundle_id string|nil
--- @return boolean
function M.is_system_auth(bundle_id)
	return SYSTEM_AUTH_BUNDLE_IDS[bundle_id or ""] == true
end

--- The names the rows give the system's password dialogs: that of their file,
--- which is the end of their identity.
--- @return table names
function M.system_auth_names()
	local names = {}
	for bundle_id in pairs(SYSTEM_AUTH_BUNDLE_IDS) do names[#names + 1] = bundle_id:match("[^.]+$") end
	return names
end

--- The mark of a private window in the user's language, beside the shared ones.
--- @return table|nil keywords
function M.private_keywords()
	local localized = require("core.i18n.engine.i18n").get("keystats.category_private")
	return localized ~= "keystats.category_private" and { localized } or nil
end

--- Whether nothing may be kept of an application, its time included: one of the
--- system's password dialogs, or one the user excluded.
--- @param state table Filter configuration.
--- @param bundle_id string|nil
--- @param path string|nil
--- @return boolean
function M.refuses_application(state, bundle_id, path)
	if state.system_auth_filter_enabled and M.is_system_auth(bundle_id) then return true end
	for _, disabled in ipairs(state.disabled_apps or {}) do
		if (disabled.bundleID and disabled.bundleID == bundle_id)
			or (disabled.appPath and disabled.appPath == path) then
			return true
		end
	end
	return false
end

--- Evaluates an observed context without querying native state or mutating it.
---@param state table Keystats context and filter configuration.
---@return boolean allowed
function M.allows_logging(state)
	if state.foreground_refresh_pending then return false end
	if state.private_filter_enabled and state.is_private_window then return false end
	if state.secure_field_filter_enabled and state.is_secure_field then return false end
	return not M.refuses_application(state, state.active_app_bundle, state.active_app_path)
end

return M
