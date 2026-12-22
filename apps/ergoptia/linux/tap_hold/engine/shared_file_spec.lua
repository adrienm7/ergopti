--- tap_hold/engine/shared_file_spec.lua

--- ==============================================================================
--- MODULE: Shared Tap-Hold File Spec Reader (Linux)
--- DESCRIPTION:
--- Reads _shared/tap_hold/data/shared_file.toml once for the daemon: the layout
--- of the tap_hold.toml the three drivers share, the tap-dance fields, and
--- [thumb_positions], which places each Mac thumb key on the PC key at its
--- position (maintainer decision TCL-004).
--- ==============================================================================

local TomlCodec = require("core.text.engine.toml_codec")
local SharedFile = require("tap_hold.engine.shared_file")

local M = {}
local spec = nil

--- The shared file's spec.
--- @param writer table The TOML writer, whose reader classifies the file.
--- @param paths table The driver's paths. Both come from the loader, which is in
---   the settings' own import cycle.
--- @return table See tap_hold.shared_file.parse_spec.
function M.read(writer, paths)
	if spec == nil then
		local path = paths.shared("tap_hold/data/shared_file.toml")
		local text, status = writer.read_classified(path)
		if status ~= "ok" or type(text) ~= "string" then
			error("the shared tap-hold file spec is unreadable: " .. tostring(path), 0)
		end
		spec = SharedFile.parse_spec(TomlCodec.decode(text))
	end
	return spec
end

return M
