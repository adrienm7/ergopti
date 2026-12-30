--- tests/unit/shortcuts/engine/sequences/test_sequence_config.lua

--- Runs the shared sequence config contract through this driver's gate.
require("tests.lua.shortcuts.sequence_config_contract")(require("tests.helpers"),
	require("shortcuts.engine.sequences.config"))
