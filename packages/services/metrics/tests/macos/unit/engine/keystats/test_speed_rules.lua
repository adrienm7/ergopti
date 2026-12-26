--- tests/unit/metrics/engine/keystats/test_speed_rules.lua

--- ==============================================================================
--- MODULE: Row Time Rules (macOS)
--- DESCRIPTION:
--- Replays the shared cases of the time each stored row carries.
--- The Linux suite runs the same cases.
--- ==============================================================================

local helpers = require("tests.helpers")

require("tests.lua.metrics.typing.row_time_contract").register(helpers)
