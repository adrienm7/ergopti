--- tests/unit/gestures/adapters/test_gesture_common_contact_and_step.lua

--- ==============================================================================
--- MODULE: Gesture Contact and Step Limits (macOS)
--- DESCRIPTION:
--- Replays _shared/tests/lua/gesture_contact_and_step_contract.lua,
--- which the Linux lane replays too.
--- ==============================================================================

local helpers = require("tests.helpers")

require("tests.lua.gesture_contact_and_step_contract")(helpers)
