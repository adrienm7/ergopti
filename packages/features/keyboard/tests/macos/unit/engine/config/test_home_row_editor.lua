--- tests/unit/keyboard/engine/config/test_home_row_editor.lua

--- ==============================================================================
--- MODULE: Home Row Window Session Test (macos)
--- DESCRIPTION:
--- Runs the shared contract of the home row window on this driver's runtime.
--- ==============================================================================

local Codec = require("core.text.engine.toml_codec")
local FileSystem = require("core.fs.adapters.file_system")
local Paths = require("core.fs.engine.paths")
local Settings = require("tap_hold.engine.home_row_settings")

require("tests.lua.keyboard.home_row_editor_contract").register(require("tests.helpers"), "macos", function()
	return Codec.decode(assert(FileSystem.read(Paths.shared(Settings.DATA_PATH))))
end)
