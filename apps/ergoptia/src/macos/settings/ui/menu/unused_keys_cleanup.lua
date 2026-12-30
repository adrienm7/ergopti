--- settings/ui/menu/unused_keys_cleanup.lua

--- ==============================================================================
--- MODULE: Unused Configuration Keys (macOS)
--- DESCRIPTION:
--- Wires the shared config_unused_keys engine to the macOS readers of
--- hammerspoon/config.toml and the shared cleanup WebView, for the tray row
--- « Nettoyer config.toml » under Configuration.
---
--- FEATURES & RATIONALE:
--- 1. The driver's rule, from its readers. A key is used when a canonical
---    readers of this file takes it: config_overrides ([script]
---    scalars, applied to hs.settings at boot), Preferences.load (the menu
---    state), shortcut assignments and the setup wizard's import of an existing file. Each marks what
---    it reads through the walk it applies, so the cleanup cannot drift from
---    them.
--- 2. Same semantics as Windows: a verified byte-exact backup first, a refusal
---    that leaves the file untouched on any failure, and a report of the backup
---    path.
--- 3. The preference save baseline follows the cleanup, so the next menu change
---    is not refused as an external edit.
--- 4. Warned is offered. After boot, each entry the cleanup would offer is
---    named once in the log, as the Windows loader does at startup.
--- 5. tap_hold.toml follows in the same window, for its one retired key only
---    (tap_hold/engine/retired_integration.lua): old builds wrote it themselves,
---    so its warning must have a remedy that is not a text editor (issue 122).
--- ==============================================================================

local M = {}
local Engine = require("settings.engine.migration.unused_keys")
local ConfigOutdated = require("settings.engine.migration.outdated")





-- =================================
-- =================================
-- ======= 1/ Driver Readers =======
-- =================================
-- =================================

--- Runs every macOS reader of config.toml over a decoded file, marking what
--- each one consumes.
--- @param decoded table Decoded config.toml.
--- @param mark function mark(...segments).
function M.collect(decoded, mark, shapes)
	require("settings.engine.overrides").mark_config_reads(decoded, mark)
	require("settings.engine.preferences.preferences").mark_config_reads(decoded, mark, shapes)
	require("shortcuts.engine.tap_keys").mark_config_reads(decoded, mark)
	require("shortcuts.engine.keyboard_shortcuts").mark_config_reads(decoded, mark)
	require("shortcuts.engine.sequences.config").mark_config_reads(decoded, mark)
	require("onboarding.ui").config_values(decoded, mark)
end

--- Lists the unused keys of a config file under the macOS rule.
--- @param path string Absolute path to config.toml.
--- @param file_adapter table|nil File adapter; the macOS FileSystem by default.
--- @return table scan `{ status, keys }`.
function M.find(path, file_adapter)
	return Engine.find({
		path = path,
		collect = M.collect,
		whole_unread_roots = true,
		file_adapter = file_adapter or require("core.fs.adapters.file_system"),
	})
end

--- Names once each entry of config.toml no macOS reader uses, as the Windows
--- loader does at startup: the WARNING behind every entry « Nettoyer
--- config.toml » offers. An entry its owner already reported keeps the owner's
--- own warning. An unreadable or malformed file names nothing here: its
--- readers already refuse it loudly.
--- @param path string Absolute path to config.toml.
--- @param file_adapter table|nil File adapter; the macOS FileSystem by default.
--- @return number named Entries this call named.
function M.warn_unused(path, file_adapter)
	local scan
	local reported = ConfigOutdated.collect_reports(function() scan = M.find(path, file_adapter) end)
	if scan.status ~= "ok" then return 0 end
	local named = 0
	for _, key in ipairs(scan.keys) do
		if not reported[table.concat(key.path, ".")] then
			ConfigOutdated.report(key.path, "no reader of this build uses it")
			named = named + 1
		end
	end
	return named
end





-- ==============================
-- ==============================
-- ======= 2/ Menu Action =======
-- ==============================
-- ==============================

--- Opens the shared cleanup page with trusted macOS ownership and file ports.
--- @param deps table|nil Test seams: path, tap_hold_path, host, preferences and
---   file_adapter.
--- @return boolean opened
function M.run_from_menu(deps)
	deps = type(deps) == "table" and deps or {}
	local preferences = deps.preferences or require("settings.engine.preferences.preferences")
	local paths = require("settings.ui.menu.paths")
	local path = deps.path or paths.get("ConfigTomlPath")
	local tap_hold_path = deps.tap_hold_path or paths.get("TapHoldConfigPath")
	local file_adapter = deps.file_adapter or require("core.fs.adapters.file_system")
	local host = deps.host or require("settings.ui.cleanup")
	return host.open({
		path = path, collect = M.collect,
		whole_unread_roots = true,
		file_adapter = file_adapter,
		-- Every save reads tap_hold.toml again, so no owner holds its old bytes.
		companions = { {
			path = tap_hold_path,
			collect = require("tap_hold.engine.retired_integration").collect,
			file_adapter = file_adapter,
		} },
		on_removed = function(result)
			if preferences.adopt_cleanup(path, result.previous, result.content) ~= true then
				error("Preference baseline adoption refused after configuration cleanup", 0)
			end
			return true
		end,
	})
end

return M
