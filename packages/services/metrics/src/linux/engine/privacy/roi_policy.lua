--- metrics/engine/privacy/roi_policy.lua

--- ==============================================================================
--- MODULE: Trigger ROI Text Admission
--- DESCRIPTION:
--- New candidate and last-use text need an open vault, which seals them, or both
--- the requested and the effective cipher states known off: the version 1 option
--- does not seal them. Input uses the collector's admitted RAM preference;
--- persistence may re-read the canonical owner before acquiring new source.
--- ==============================================================================

local M = {}
local KEY = require("settings.engine.keys").KEY
local Cipher = require("metrics.engine.privacy.text_cipher")
local Preferences = require("metrics.engine.preferences")

--- Admits text under an open vault, or for a known-off preference and cipher.
--- @param requested boolean|nil Collector's admitted requested state.
--- @return boolean
function M.text_enabled(requested)
	local asked, vault = pcall(Cipher.vault_state)
	if not asked then return false end
	if vault ~= "absent" then return vault == "unlocked" end
	if requested ~= false then return false end
	local called, enabled = pcall(Cipher.is_enabled)
	return called and enabled == false
end

--- Rechecks the canonical preference outside the input callback.
--- @return boolean
function M.current()
	local called, requested = pcall(Preferences.get, KEY.METRICS_ENCRYPT, true)
	return called and M.text_enabled(requested)
end

return M
