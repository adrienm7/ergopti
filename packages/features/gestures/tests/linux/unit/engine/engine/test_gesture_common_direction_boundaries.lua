--- tests/unit/gestures/engine/engine/test_gesture_common_direction_boundaries.lua

--- ==============================================================================
--- MODULE: Gesture Direction Boundaries (Linux)
--- DESCRIPTION:
--- Replays _shared/tests/lua/gesture_direction_boundaries_contract.lua,
--- which the macOS lane replays too.
--- ==============================================================================

local helpers = require("tests.helpers")

require("tests.lua.gesture_direction_boundaries_contract")(helpers)
