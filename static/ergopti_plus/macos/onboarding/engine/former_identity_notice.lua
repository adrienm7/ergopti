--- onboarding/engine/former_identity_notice.lua

--- ==============================================================================
--- MODULE: Former Identity Notice
--- DESCRIPTION:
--- Tells the user, once, that macOS asks again for the permissions of an app
--- renamed to Ergoptia: the former bundle name and identifiers
--- (identifiers.json macos_former) are not the new ones.
---
--- FEATURES & RATIONALE:
--- 1. One flag, one notice: the launcher copies the former preferences on the
---    first start of the new identity and sets the flag
---    (FormerIdentityMigration.swift); the boot shows the notice and clears the
---    flag, so a reload never shows it again.
--- 2. Why it is needed: macOS keeps Accessibility, Input Monitoring, Screen
---    Recording and the login item against the designated requirement, which
---    names the bundle identifier, so the new identity starts without them.
--- ==============================================================================

local M = {}

local Logger = require("core.logger.engine.logger")
local Identifiers = require("core.text.engine.identifiers")
local LOG = "onboarding.former_identity_notice"

--- The Storage key the launcher sets (FormerIdentityMigration.noticeSettingKey, in Storage's namespace).
M.SETTING_KEY = Identifiers.macos_notifications.former_identity_notice_setting





-- ==========================
-- ==========================
-- ======= 1/ Run =============
-- ==========================
-- ==========================

--- Shows the notice once when the launcher asked for it.
--- @param deps table { get = fn(key), clear = fn(key), notify = fn(title, body, kind), text = fn(key) }
--- @return boolean shown True when the notice was shown this boot.
function M.run(deps)
	if deps.get(M.SETTING_KEY) ~= true then return false end
	-- Cleared first: a notice that throws must not come back at every boot.
	deps.clear(M.SETTING_KEY)
	local ok, sent, err = pcall(deps.notify, deps.text("startup.former_identity_regrant"), nil, "info")
	if not ok or sent ~= true then
		Logger.error(LOG, "The renamed app's permission notice could not be shown: %s.", tostring(ok and err or sent))
		return false
	end
	Logger.info(LOG, "The renamed app's permission notice was shown once.")
	return true
end

--- The production ports.
--- @return table deps
function M.production_deps()
	local i18n = require("core.i18n.engine.i18n")
	return {
		get = function(key) return require("core.fs.adapters.storage").get(key) end,
		clear = function(key) require("core.fs.adapters.storage").delete(key) end,
		notify = function(title, body, kind) return require("core.ui.engine.notifications").notify(title, body, kind) end,
		text = function(key) return i18n.get(key) end,
	}
end

return M
