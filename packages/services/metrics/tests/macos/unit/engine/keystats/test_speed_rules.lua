--- tests/unit/metrics/engine/keystats/test_speed_rules.lua

--- ==============================================================================
--- MODULE: Typing Speed And Row Time Rules (macOS)
--- DESCRIPTION:
--- Replays the shared cases of the typing speed, of its readout and of the time
--- each stored row carries.
--- The Linux suite runs the same cases.
--- ==============================================================================

local helpers = require("tests.helpers")
local Paths = require("core.fs.engine.paths")

require("tests.lua.metrics.typing.wpm_contract").register(helpers, { shared = Paths.shared })
require("tests.lua.metrics.typing.wpm_widget_canon_contract").register(helpers)
require("tests.lua.metrics.typing.wpm_widget_geometry_contract").register(helpers)
require("tests.lua.metrics.typing.row_time_contract").register(helpers)
