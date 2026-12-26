--- tests/unit/gestures/adapters/test_gesture_common_direction_boundaries.lua

--- ==============================================================================
--- MODULE: Gesture Direction Boundaries (macOS)
--- DESCRIPTION:
--- Replays _shared/tests/lua/gesture_direction_boundaries_contract.lua,
--- which the Linux lane replays too.
--- ==============================================================================

local helpers = require("tests.helpers")

require("tests.lua.gesture_direction_boundaries_contract")(helpers)
