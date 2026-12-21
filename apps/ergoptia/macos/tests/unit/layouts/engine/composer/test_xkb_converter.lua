--- tests/unit/layouts/engine/composer/test_xkb_converter.lua

--- ==============================================================================
--- MODULE: Shared Keylayout to XKB Converter
--- DESCRIPTION:
--- Replays the shared conversion vector against the converter the Linux driver uses
--- to install a registry layout.
--- ==============================================================================

local helpers = require("tests.helpers")
local shared = helpers.shared

require("tests.lua.layouts.xkb_converter_contract").register(helpers, {
	vectors = shared("tests/corpus/keylayout/xkb_conversion_vectors.json"),
	keycodes = shared("layouts/data/mac_keycodes.json"),
	-- The layout's Linux folder, at its manifest path below the repository root.
	data_dir = helpers.driver_root() .. "/../../../"
		.. require("core.text.engine.repo_paths").ids["ergopti.linux.xkb_generation"] .. "/data",
})
