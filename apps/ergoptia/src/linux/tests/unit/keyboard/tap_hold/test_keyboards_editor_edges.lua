--- tests/unit/keyboard/tap_hold/test_keyboards_editor_edges.lua

--- ==============================================================================
--- MODULE: Keyboards Editor Edges (Linux registration)
--- DESCRIPTION:
--- Runs the shared contract keyboards_editor_edges_contract in this suite.
--- ==============================================================================

require("tests.lua.keyboard.keyboards_editor_edges_contract").register(require("tests.helpers"), "linux")
