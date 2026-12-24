--- settings/engine/folder_volume.lua

--- ==============================================================================
--- MODULE: Configuration Folder On A Network Volume (Linux)
--- DESCRIPTION:
--- Warns the user when the configuration folder is on a network filesystem:
--- one warning line in the log and one desktop notice naming the folder and
--- the menu row that moves it.
---
--- FEATURES & RATIONALE:
--- 1. The daemon reads the keyboard and the configuration folder on one
---    thread. The tick no longer touches the folder while keys arrive
---    (core/events/input_activity.lua), but a reload, a settings write or a
---    template counter still waits for the network; the user can move the
---    folder once told why typing may stall.
--- 2. Checked at every start and when the user picks another folder (the paths
---    editor and the onboarding restart the daemon after a save, and warn
---    themselves when no restart follows).
--- 3. Never blocks: the notice is a transient desktop notification, not a
---    dialog, and a folder whose filesystem cannot be identified is logged as
---    such, never reported as remote.
--- ==============================================================================

local M = {}

local Logger = require("core.logger.engine.shim")
local NetworkVolume = require("core.fs.engine.network_volume")

local LOG = "settings.engine.folder_volume"




-- =====================================
-- =====================================
-- ======= 1/ Check ====================
-- =====================================
-- =====================================

--- Classifies the folder and warns when it is on a network filesystem.
--- @param path string Absolute configuration folder.
--- @param deps table|nil { inspect = fn(path) -> verdict|nil, reason (network_volume.inspect
---   by default), i18n = { get = fn(key) -> string } (core i18n by default),
---   notifier = { send = fn(body, opts) } | nil (no notice without one) }.
--- @return boolean|nil network true when warned, false on a local filesystem, nil when undecided.
function M.check(path, deps)
	deps = deps or {}
	local inspect = deps.inspect or NetworkVolume.inspect
	local verdict, reason = inspect(path)
	if verdict == nil then
		Logger.warn(LOG, "The configuration folder's filesystem could not be identified (%s); it is not checked for a network share.",
			tostring(reason))
		return nil
	end
	if not verdict.network then
		Logger.debug(LOG, "The configuration folder is on a local filesystem.")
		return false
	end
	Logger.warn(LOG, "The configuration folder is on a network filesystem (%s): every file access waits for the network, "
		.. "which can delay keys; move it with the paths menu.", tostring(verdict.kind))
	local notifier = deps.notifier
	if not notifier or type(notifier.send) ~= "function" then return true end
	local i18n = deps.i18n or require("core.i18n.engine.i18n")
	-- The row's label without its trailing ellipsis: the notice quotes it.
	local label = (i18n.get("menu.global.config_folder"):gsub("…$", ""))
	local body = i18n.get("notify.config_folder_network.body")
		:gsub("{1}", function() return path end)
		:gsub("{2}", function() return label end)
	local sent, failure = pcall(notifier.send, body, { title = i18n.get("notify.config_folder_network.title"), level = "warning" })
	if not sent then
		Logger.error(LOG, "The network folder notice could not be posted (%s); the log keeps the warning.", tostring(failure))
	end
	return true
end


--- Checks the configuration folder in use. A network share makes every file
--- access wait for the network: said at each start, which also follows a folder
--- change (the paths editor and the onboarding restart the daemon).
--- @param notifier table|nil { send = fn(body, opts) }.
function M.check_at_start(notifier)
	M.check(require("settings.engine.paths").get_config_dir(), { notifier = notifier })
end

return M
