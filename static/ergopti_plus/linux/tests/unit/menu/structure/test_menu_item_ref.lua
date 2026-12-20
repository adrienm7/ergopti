--- tests/unit/menu/structure/test_menu_item_ref.lua

--- ==============================================================================
--- MODULE: Menu Item References
--- DESCRIPTION:
--- Replays the shared reference contract on this driver: the vectors, every
--- bindable row of the manifest, and a run through built rows.
--- ==============================================================================

local helpers = require("tests.helpers")

require("tests.lua.menu.menu_item_ref_contract").register(helpers,
	require("core.fs.engine.paths").shared("tests/corpus/menu/menu_item_ref_vectors.json"),
	require("core.fs.engine.paths").shared("menu/data/menu_manifest.json"), "linux")
