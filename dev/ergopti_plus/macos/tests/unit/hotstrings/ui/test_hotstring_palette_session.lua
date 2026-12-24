--- tests/unit/hotstrings/ui/test_hotstring_palette_session.lua

--- ==============================================================================
--- MODULE: Hotstring Palette Session Test (macOS driver)
--- DESCRIPTION:
--- Holds the macOS host of the hotstring palette to the page contract the
--- three drivers share (_shared/tests/lua/hotstrings/editor/palette_session_contract.lua).
--- ==============================================================================

local helpers = require("tests.helpers")

require("tests.lua.hotstrings.editor.palette_session_contract").register(helpers,
	require("core.fs.engine.paths").shared("tests/corpus/hotstring_palette/share_vectors.json"))
