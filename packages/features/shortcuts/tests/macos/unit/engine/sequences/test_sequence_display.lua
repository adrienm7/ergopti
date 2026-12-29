--- tests/unit/shortcuts/engine/sequences/test_sequence_display.lua

--- Runs the shared sequence display contract through this driver's gate.
require("tests.lua.shortcuts.sequence_display_contract")(require("tests.helpers"),
	require("shortcuts.engine.sequences.display"))
