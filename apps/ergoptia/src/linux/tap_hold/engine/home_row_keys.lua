--- tap_hold/engine/home_row_keys.lua

--- ==============================================================================
--- MODULE: Home Row Modifiers of the Configuration (Linux)
--- DESCRIPTION:
--- Reads the `[home_row]` table of tap_hold.toml for the Linux loader and names
--- its keys by their evdev codes, as the keyboard hook's stage takes them
--- (platform/input/home_row_stage.lua).
--- ==============================================================================

local Codec = require("core.text.engine.toml_codec")
local Json = require("core.text.engine.json")
local Outdated = require("settings.engine.migration.outdated")
local Settings = require("tap_hold.engine.home_row_settings")
local Shapes = require("tap_hold.engine.shapes")

local M = {}

--- Adds the home row to a loaded configuration: `home_row`, the settings, and
--- `home_row_machine`, what the stage runs, nil when nothing is on.
--- @param loaded table The loader's result, whose `user_path` names the file.
--- @param user table|nil Decoded tap_hold.toml.
--- @param shapes table|nil The decoder's own record of arrays.
--- @param read_shared function read_shared(path) -> text.
--- @return table loaded
function M.attach(loaded, user, shapes, read_shared)
	local board = Codec.decode(read_shared(Settings.DATA_PATH))
	local settings = Settings.read(user, board, "linux",
		function(value) return Shapes.is_table(value, shapes) end,
		function(path, detail) Outdated.report_in_file(loaded.user_path, path, detail) end)
	loaded.home_row = settings
	if not settings.enabled and not settings.layer_one_shots then return loaded end
	-- The evdev code of each physical key.
	local keys = Json.decode(read_shared("layouts/data/keycodes/physical_keys.json")).keys
	loaded.home_row_machine = Settings.machine(settings, board, function(code)
		return keys[code] and keys[code].evdev or nil
	end, loaded.lone_tap_max_ms)
	return loaded
end

return M
