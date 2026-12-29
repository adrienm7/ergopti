--- tests/unit/shortcuts/engine/sequences/test_sequence_session_effects.lua

--- Runs the shared sequence session contract through this driver's gate.
require("tests.lua.shortcuts.sequence_session_effects_contract")(require("tests.helpers"),
	require("shortcuts.engine.sequences.session"))
