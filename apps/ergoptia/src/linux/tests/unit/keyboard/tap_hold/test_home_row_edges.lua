--- tests/unit/keyboard/tap_hold/test_home_row_edges.lua

--- ==============================================================================
--- MODULE: Home Row Window Edges (Linux registration)
--- DESCRIPTION:
--- Runs the shared contract home_row_window_edges_contract in this suite.
--- ==============================================================================

require("tests.lua.keyboard.home_row_window_edges_contract").register(require("tests.helpers"), "linux")
