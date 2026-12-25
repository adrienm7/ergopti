--- tap_hold/engine/catalog_check.lua

--- ==============================================================================
--- MODULE: Tap-Hold Catalogue Check (Linux)
--- DESCRIPTION:
--- Compares a loaded tap-hold configuration with what this driver's engine can
--- run: the keys of the shared catalogue it must know, and the tap actions it
--- has no way to run. The manager asks both before it builds an engine.
--- ==============================================================================

local M = {}

local Engine = require("tap_hold.engine.engine")
local Logger = require("core.logger.engine.shim")
local Outdated = require("settings.engine.migration.outdated")

local LOG = "tap_hold.engine.catalog_check"

--- Raises unless the catalogue's Linux column is exactly the keys the engine
--- has an evdev code for: a listed key the engine cannot remap would be a tray
--- row that does nothing, an unlisted one a key the tray cannot reach.
--- @param catalog table The loader's `catalog`, this driver's column.
function M.require_known_keys(catalog)
	local listed = {}
	for _, entry in ipairs(catalog) do
		if not Engine.KEY_CODES[entry.id] then
			error(string.format("[tap_hold.catalog] lists '%s', which the Linux engine cannot remap", entry.id), 0)
		end
		listed[entry.id] = true
	end
	for key_id in pairs(Engine.KEY_CODES) do
		if not listed[key_id] then
			error(string.format("[tap_hold.catalog] has no Linux entry for the engine's key '%s'", key_id), 0)
		end
	end
end

--- Warns about every tap the configuration asks for that this driver cannot
--- run: the key would otherwise hold as configured and do nothing on a tap,
--- with the only trace a DEBUG line at each press. A tap the user's file
--- names is an outdated entry (a retired action, or one only another driver
--- runs): warned once, naming the file, not at every reload.
--- @param loaded table The loader's configuration.
--- @param supported table The ids a tap can run here: id -> true.
function M.warn_unsupported_taps(loaded, supported)
	for _, entry in ipairs(loaded.catalog) do
		local key_id = entry.id
		local key = loaded.keys[key_id]
		local tap = key and key.enabled ~= false and key.tap_action
		if type(tap) == "string" and tap ~= "" and tap ~= "none" and not supported[tap] then
			if (loaded.user_fields[key_id] or {}).tap_action then
				Outdated.report_in_file(loaded.user_path, { "tap_hold", "keys", key_id, "tap_action" },
					"this driver runs no tap action '" .. tap .. "'; the tap does nothing")
			else
				Logger.warn(LOG, "Tap-hold key '%s': tap action '%s' has no Linux implementation — its tap does nothing.",
					key_id, tap)
			end
		end
	end
end

return M
