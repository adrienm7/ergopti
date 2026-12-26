--- tests/unit/platform/input/keycodes/test_evdev_behaviour_contract.lua

--- ==============================================================================
--- MODULE: evdev Keycode Loader Behaviour Contract (macOS)
--- DESCRIPTION:
--- Runs the shared contract _shared/tests/lua/platform/keycodes_evdev_behaviour_contract.lua
--- on this driver.
--- ==============================================================================

local helpers = require("tests.helpers")

require("tests.lua.platform.keycodes_evdev_behaviour_contract")(helpers)
