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
--- 3. A rename that could not happen is told too: the launcher leaves its
---    reason when the bundle keeps its former name (a folder this account
---    cannot write, a translocated copy, a foreign app under the new name), and
---    the notice says how to finish it, so the app never stays on the former
---    name with only a launcher log line to show for it.
--- 4. A renamed embedded engine is told the same way: the launcher sets its own
---    flag when the engine folder differs from the one the previous start ran
---    (EmbeddedEngineRename.swift), since macOS lists the grants under the name
---    it knew.
--- 5. One message per update: when an earlier keyboard component is on disk,
---    the message that offers its update (keyboard/engine/runtime/
---    component_update.lua) announces the permission too, so this one is only
---    cleared. The permission's own steps open either way.
--- ==============================================================================

local M = {}

local Logger = require("core.logger.engine.logger")
local Identifiers = require("core.text._generated.identifiers")
local LOG = "onboarding.former_identity_notice"

--- The Storage key the launcher sets (FormerIdentityMigration.noticeSettingKey, in Storage's namespace).
M.SETTING_KEY = Identifiers.macos_notifications.former_identity_notice_setting

--- The Storage key holding why the bundle kept its former name (FormerIdentityMigration.renameFailureSettingKey).
M.RENAME_FAILURE_KEY = Identifiers.macos_notifications.former_bundle_rename_failure_setting

--- The Storage key the launcher sets when the embedded engine was renamed (EmbeddedEngineRename.noticeSettingKey).
M.ENGINE_RENAME_KEY = Identifiers.macos_notifications.engine_rename_notice_setting





-- ==========================
-- ==========================
-- ======= 1/ Run =============
-- ==========================
-- ==========================

--- Shows the notice once when the launcher asked for it.
--- @param deps table { get = fn(key), clear = fn(key), notify = fn(title, body, kind), text = fn(key), covered = fn() -> boolean|nil }
--- @return boolean told True when the notice, or the component's message, tells it this boot.
function M.run(deps)
	if deps.get(M.SETTING_KEY) ~= true then return false end
	-- Cleared first: a notice that throws must not come back at every boot.
	deps.clear(M.SETTING_KEY)
	if deps.covered and deps.covered() then return true end
	local ok, sent, err = pcall(deps.notify, deps.text("startup.former_identity_regrant"), nil, "info")
	if not ok or sent ~= true then
		Logger.error(LOG, "The renamed app's permission notice could not be shown: %s.", tostring(ok and err or sent))
		return false
	end
	Logger.info(LOG, "The renamed app's permission notice was shown once.")
	return true
end

--- Shows the renamed engine's permission notice once when the launcher asked for it.
--- @param deps table { get, clear, notify, text } as for run.
--- @return boolean shown True when the notice was shown this boot.
function M.run_engine_rename(deps)
	if deps.get(M.ENGINE_RENAME_KEY) ~= true then return false end
	-- Cleared first: a notice that throws must not come back at every boot.
	deps.clear(M.ENGINE_RENAME_KEY)
	if deps.covered and deps.covered() then return true end
	local ok, sent, err = pcall(deps.notify, deps.text("startup.engine_renamed_regrant"), nil, "info")
	if not ok or sent ~= true then
		Logger.error(LOG, "The renamed engine's permission notice could not be shown: %s.", tostring(ok and err or sent))
		return false
	end
	Logger.info(LOG, "The renamed engine's permission notice was shown once.")
	return true
end

--- Tells the user once that the app could not rename itself, and how to finish it.
--- @param deps table { get, clear, notify, format = fn(key, ...), bundle_path = fn() -> string|nil }.
--- @return boolean shown True when the notice was shown this boot.
function M.run_rename_failure(deps)
	local reason = deps.get(M.RENAME_FAILURE_KEY)
	if reason == nil then return false end
	deps.clear(M.RENAME_FAILURE_KEY)
	local path = deps.bundle_path() or Identifiers.macos_former.bundle
	Logger.error(LOG, "The app kept its former name %s: %s.", tostring(path), tostring(reason))
	local ok, sent, err = pcall(deps.notify,
		deps.format("startup.former_bundle_rename_failed", path, Identifiers.app.bundle, tostring(reason)), nil, "warning")
	if not ok or sent ~= true then
		Logger.error(LOG, "The rename failure notice could not be shown: %s.", tostring(ok and err or sent))
		return false
	end
	Logger.info(LOG, "The rename failure notice was shown once.")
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
		covered = function() return require("diagnostics.adapters.runtime_owner_ports").earlier_component_present() end,
		format = function(key, ...) return i18n.format(key, ...) end,
		bundle_path = function() return (require("onboarding.adapters.accessibility_permission").grant_app_path()) end,
	}
end

return M
