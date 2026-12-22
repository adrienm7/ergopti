--- updater/adapters/host_system.lua

--- ==============================================================================
--- MODULE: Updater Host System
--- DESCRIPTION:
--- Reads the macOS version the updater compares with the minimum system each
--- release states in its notes (updater/engine/minimum_system.lua).
---
--- FEATURES & RATIONALE:
--- 1. The one native call of that comparison, kept out of the engine as every
---    operating system read is (os_api_purity_ledger.lua).
--- 2. An unreadable version is said in the log and answered by nil: a release is
---    then offered as before, never withheld on a guess.
--- ==============================================================================

local M = {}

local hs     = hs
local Logger = require("core.logger.engine.logger")

local LOG = "updater"

--- The running macOS version, or nil when the host does not tell it.
--- @return string|nil version E.g. "12.3.1".
function M.version()
	local ok, version = pcall(hs.host.operatingSystemVersion)
	if not ok or type(version) ~= "table" or type(version.major) ~= "number" then
		Logger.warn(LOG, "The macOS version is unreadable: no release is withheld for its minimum system.")
		return nil
	end
	return string.format("%d.%d.%d", version.major, version.minor or 0, version.patch or 0)
end

return M
