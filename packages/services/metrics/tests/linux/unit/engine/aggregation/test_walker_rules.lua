--- tests/unit/metrics/engine/aggregation/test_walker_rules.lua

--- ==============================================================================
--- MODULE: Statistics Walker Rules (Linux)
--- DESCRIPTION:
--- Replays the shared cases of what the walker adds to each statistics table, of
--- the characters it classes and of the fingers it credits.
--- The macOS suite runs the same cases.
--- ==============================================================================

local helpers = require("tests.helpers")

require("tests.lua.metrics.typing.walker_typing_contract").register(helpers)
require("tests.lua.metrics.typing.walker_correction_contract").register(helpers)
require("tests.lua.metrics.typing.utils_contract").register(helpers)
require("tests.lua.metrics.typing.finger_map_contract").register(helpers)
