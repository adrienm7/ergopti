--- updater/engine/host_system.lua

--- ==============================================================================
--- MODULE: Updater Host System (Linux)
--- DESCRIPTION:
--- Reads the WebKitGTK version the updater compares with the minimum system each
--- release states in its notes (updater/engine/minimum_system.lua).
--- ==============================================================================

local M = {}

local MinimumSystem = require("updater.engine.minimum_system")
local Parser        = require("updater.engine.release_parser")

local _version = nil

--- The running WebKitGTK version; it cannot change under this process, so one
--- successful read serves every release of every list.
--- @return string|nil version Nil without WebKitGTK: nothing is then withheld.
function M.version()
	_version = _version or require("core.ui.engine.gui_stack").webkit_version()
	return _version
end

--- Why a system cannot run a release, from the minimum its notes state.
--- @param chunk string Raw release object JSON.
--- @param version string|nil The WebKitGTK version, as version() reads it.
--- @return table|nil refusal updater.engine.minimum_system refusal(), or nil.
function M.refusal(chunk, version)
	return MinimumSystem.refusal(Parser.parse_notes(chunk), MinimumSystem.WEBKITGTK, version)
end

return M
