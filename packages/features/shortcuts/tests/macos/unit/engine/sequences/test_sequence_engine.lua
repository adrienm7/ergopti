--- tests/unit/shortcuts/engine/sequences/test_sequence_engine.lua

--- Runs the shared sequence engine contract through this driver's gate.
require("tests.lua.shortcuts.sequence_engine_contract")(require("tests.helpers"),
	require("shortcuts.engine.sequences.engine"))
