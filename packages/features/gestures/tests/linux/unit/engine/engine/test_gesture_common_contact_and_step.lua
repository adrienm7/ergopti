--- tests/unit/gestures/engine/engine/test_gesture_common_contact_and_step.lua

--- ==============================================================================
--- MODULE: Gesture Contact and Step Limits (Linux)
--- DESCRIPTION:
--- Replays _shared/tests/lua/gesture_contact_and_step_contract.lua,
--- which the macOS lane replays too.
--- ==============================================================================

local helpers = require("tests.helpers")

require("tests.lua.gesture_contact_and_step_contract")(helpers)
