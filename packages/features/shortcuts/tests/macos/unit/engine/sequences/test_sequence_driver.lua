--- tests/unit/shortcuts/engine/sequences/test_sequence_driver.lua

--- Runs the shared sequence driver contract through this driver's gate.
require("tests.lua.shortcuts.sequence_driver_contract")(require("tests.helpers"), {
	Driver = require("shortcuts.engine.sequences.driver"),
	Display = require("shortcuts.engine.sequences.display"),
})
