--- tests/unit/keyboard/engine/config/test_home_row_edges.lua

--- ==============================================================================
--- MODULE: Home Row Window Edges (macOS registration)
--- DESCRIPTION:
--- Runs the shared contract home_row_window_edges_contract in this suite.
--- ==============================================================================

require("tests.lua.keyboard.home_row_window_edges_contract").register(require("tests.helpers"), "macos")
