--- settings/engine/config_folder_locality.lua

--- ==============================================================================
--- MODULE: Config Folder Locality Warning
--- DESCRIPTION:
--- Warns, in the log and with a notification, when the configuration folder
--- lives on a network volume.
---
--- FEATURES & RATIONALE:
--- 1. Hammerspoon runs every event tap on one thread. Any file access to the
---    configuration folder made from a tap callback or a timer waits for the
---    network: a field report's typing lag vanished once the folder left a
---    Wi-Fi share (a metadata call costs about 1 ms on loopback SMB, 5 to 30 ms
---    over Wi-Fi, against 0.02 ms locally). The hot paths no longer touch the
---    folder per key, but the journal, the statistics and every save still do.
--- 2. Checked at startup and when the user moves the folder (ConfigPaths
---    set_paths); never per key, since reading the volume table can itself
---    wait on a mount.
--- 3. The notification does not block: it names the folder and the menu row
---    that moves it.
--- ==============================================================================

local M = {}

local Logger         = require("core.logger.engine.logger")
local VolumeLocality = require("core.fs.engine.volume_locality")

local LOG = "config_folder_locality"

--- The production ports: native volume reads, translations and notifications.
--- @return table ports
local function default_ports()
	local Volumes = require("core.fs.adapters.volumes")
	return {
		volumes = Volumes.all_volumes,
		resolve = Volumes.resolve,
		text = function(key) return require("core.i18n.engine.i18n").get(key) end,
		notify = function(title, body)
			return require("core.ui.engine.notifications").notify(title, body, "warning")
		end,
	}
end

--- Classifies the configuration folder and warns when it is on the network.
--- @param dir string Absolute configuration folder.
--- @param ports table|nil { volumes, resolve, text, notify } for tests.
--- @return string locality VolumeLocality.LOCAL, NETWORK or UNKNOWN.
function M.check(dir, ports)
	ports = ports or default_ports()
	local volumes, detail = ports.volumes()
	if volumes == nil then
		Logger.warn(LOG, "Mounted volumes could not be read; the configuration folder's volume is unknown (%s).",
			tostring(detail))
		return VolumeLocality.UNKNOWN
	end
	local locality, mount = VolumeLocality.classify(dir, volumes, ports.resolve)
	if locality ~= VolumeLocality.NETWORK then
		Logger.debug(LOG, "Configuration folder '%s' volume: %s.", tostring(dir), locality)
		return locality
	end
	Logger.warn(LOG, "The configuration folder '%s' is on the network volume '%s'; each file access "
		.. "waits for the network on the thread that serves the keyboard.", tostring(dir), tostring(mount))
	local label = ports.text("menu.global.config_folder")
	local body = ports.text("notify.config_folder_network.body")
		:gsub("{1}", function() return dir end)
		:gsub("{2}", function() return label end)
	local sent, err = ports.notify(ports.text("notify.config_folder_network.title"), body)
	if sent ~= true then
		Logger.warn(LOG, "The network configuration folder notice was not dispatched: %s.", tostring(err))
	end
	return locality
end

return M
