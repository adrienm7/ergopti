--- tests/unit/layouts/engine/composer/test_xkb_converter.lua

--- ==============================================================================
--- MODULE: Shared Keylayout to XKB Converter
--- DESCRIPTION:
--- Replays the shared conversion vector against the converter this driver uses
--- to install a registry layout.
--- ==============================================================================

local helpers = require("tests.helpers")
local shared = require("core.fs.engine.paths").shared

require("tests.lua.layouts.xkb_converter_contract").register(helpers, {
	vectors = shared("tests/corpus/keylayout/xkb_conversion_vectors.json"),
	keycodes = shared("layouts/data/mac_keycodes.json"),
	data_dir = helpers.driver_root() .. "/../../../" .. require("core.text.engine.repo_paths").ids["ergopti.linux.xkb_generation"] .. "/data",
})
