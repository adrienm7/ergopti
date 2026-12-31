--- tests/unit/metrics/engine/privacy/test_private_window_titles.lua

--- ==============================================================================
--- MODULE: Private Window Titles (Linux)
--- DESCRIPTION:
--- Replays the shared titles of private and ordinary windows.
--- ==============================================================================

local helpers = require("tests.helpers")

require("tests.lua.metrics.private_window_contract").run(helpers,
	helpers.driver_root() .. "/../common/tests/corpus/metrics/private_window_vectors.json")
