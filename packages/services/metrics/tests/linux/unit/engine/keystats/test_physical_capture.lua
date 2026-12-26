--- tests/unit/metrics/engine/keystats/test_physical_capture.lua

--- ==============================================================================
--- MODULE: Physical Capture Permission
--- DESCRIPTION:
--- Replays the shared cases of what lets a physical key press be kept: the
--- receipt channels, the subscriptions, the accepted context and the history.
--- ==============================================================================

local helpers = require("tests.helpers")

require("tests.lua.metrics.typing.physical_capture_contract").register(helpers)
