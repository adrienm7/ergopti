--- updater/engine/relocation_leftover.lua

--- ==============================================================================
--- MODULE: Relocation Leftover Notice
--- DESCRIPTION:
--- Tells the user once that the copy of the app the start left in
--- /Applications can be deleted by an administrator. The launcher moved the
--- app to ~/Applications (UserOwnedLocationRelocation.swift) and trashes the
--- old copy itself when the account can; when only an administrator can, it
--- exports that copy's path once (field report 2026-12-20: Spotlight showed two
--- apps).
---
--- FEATURES & RATIONALE:
--- 1. Once: the launcher exports the path only the first time it meets that
---    copy at that build, so this module shows what it receives.
--- 2. Folder, not path: the notice names the folder that holds the copy; the
---    path itself stays in the log.
--- ==============================================================================

local M = {}

local Logger = require("core.logger.engine.logger")

local LOG = "relocation_leftover"

--- The launcher's child variable (kLeftoverCopyEnvironment, UserOwnedLocationRelocation.swift),
--- both named by identifiers.json macos_host.
M.ENVIRONMENT = require("core.text._generated.identifiers").macos_host.leftover_copy_env

--- Shows the notice when the launcher exported a leftover copy.
--- @param deps table { getenv(name) -> string|nil, notify(title, body, kind) -> boolean, err, i18n }.
--- @return boolean shown
function M.announce(deps)
	assert(type(deps) == "table" and type(deps.getenv) == "function" and type(deps.notify) == "function"
		and type(deps.i18n) == "table", "relocation_leftover.announce(): getenv, notify and i18n are required")
	local path = deps.getenv(M.ENVIRONMENT)
	if path == nil or path == "" then return false end
	if path:sub(1, 1) ~= "/" or not path:match("%.app$") then
		Logger.error(LOG, "The launcher exported an invalid leftover copy path: %s.", path)
		return false
	end
	local folder = require("core.fs.engine.native_path").dirname(path)
	if folder == "" then folder = "/" end
	local shown, err = deps.notify(deps.i18n.get("updater.relocation_leftover_title"),
		deps.i18n.format("updater.relocation_leftover_body", folder), "warn")
	if shown ~= true then
		Logger.error(LOG, "The notice about the copy left in %s could not be shown: %s.", path, tostring(err))
		return false
	end
	Logger.info(LOG, "Told the user that an administrator can delete the copy left in %s.", path)
	return true
end

return M
