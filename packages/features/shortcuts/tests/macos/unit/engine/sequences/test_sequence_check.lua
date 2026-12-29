--- tests/unit/shortcuts/engine/sequences/test_sequence_check.lua

--- Runs the shared sequence check contract through this driver's gate.
require("tests.lua.shortcuts.sequence_check_contract")(require("tests.helpers"),
	require("shortcuts.engine.sequences.engine"))
