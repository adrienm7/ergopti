--- modules/updater/install_origin.lua

--- ==============================================================================
--- MODULE: Installation Origin Update Policy (Linux)
--- DESCRIPTION:
--- The one answer to « may this installation replace itself, and if not, what
--- does the user read? » for each installation kind
--- modules/updater/installer.resolve() returns. The About menu, the update
--- check window and the Versions window all show this reason.
---
--- FEATURES & RATIONALE:
--- 1. Only the self-update is refused. A system package, an AppImage and a
---    Flatpak each restart through their own launcher (installer.resolve names
---    it), so a Reload never asks this module.
--- 2. Each origin names its own updater: an AppImage greyed as « installé par
---    un paquet système » sent the user to a package manager that never
---    installed it (field report of 2026-11-25).
--- 3. An AppImage replaces its own file from the release's AppImage asset
---    (maintainer decision of 2026-11-26, modules/updater/appimage_update.lua),
---    so it is refused only for a reason of the moment: the folder or file is
---    not writable by the user, or the offered release (older than that
---    decision) publishes no AppImage checksum. That refusal is announced as
---    before, with the page to download the new AppImage from. A package or a
---    Flatpak has a manager that announces its releases.
--- ==============================================================================

local M = {}

-- The locale key that names why each installation kind never replaces itself.
-- A kind absent here (standalone, unmanaged, and an AppImage, whose refusal is
-- one of the moment) is not refused for its origin.
local UPDATE_BLOCKED_KEYS = {
	package  = "changelog_window.install_blocked_package",
	flatpak  = "changelog_window.install_blocked_flatpak",
}

--- Why an installation of this kind cannot replace itself, as a locale key.
--- @param kind string|nil An installation kind installer.resolve() returned.
--- @param refusal string|nil For an AppImage, the manager's installation_refusal().
--- @return string|nil key nil when nothing forbids it.
function M.update_blocked_key(kind, refusal)
	if kind == "appimage" then
		return refusal ~= nil and require("modules.updater.appimage_update").REFUSAL_KEYS[refusal] or nil
	end
	return UPDATE_BLOCKED_KEYS[kind]
end

--- Whether the background checks run for this kind: a package or a Flatpak
--- leaves them to its own manager.
--- @param kind string|nil An installation kind installer.resolve() returned.
--- @return boolean
function M.checks_for_releases(kind)
	return UPDATE_BLOCKED_KEYS[kind] == nil
end

--- The notification body announcing a release a background check found. An
--- installation that cannot replace itself adds its own way to update and the
--- release page to download it from.
--- @param release table { tag, check_only? } The updater's cached release.
--- @param kind string|nil The running installation's kind.
--- @param get function Locale lookup, key -> string.
--- @param releases_page string The repository's releases page URL.
--- @param refusal string|nil For an AppImage, the manager's installation_refusal().
--- @return string body
function M.release_notice(release, kind, get, releases_page, refusal)
	local body = require("updater.engine.check_notice").release_body(release, get)
	local key = M.update_blocked_key(kind, refusal)
	if key == nil then return body end
	if type(releases_page) ~= "string" or releases_page == "" then
		error("an announcement for a refused installation needs the releases page", 2)
	end
	return body .. " " .. get(key) .. " " .. releases_page .. "/tag/" .. release.tag
end

return M
