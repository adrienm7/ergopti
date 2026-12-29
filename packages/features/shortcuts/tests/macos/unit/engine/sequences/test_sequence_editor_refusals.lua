--- tests/unit/shortcuts/engine/sequences/test_sequence_editor_refusals.lua

--- Runs the shared sequence editor edges through this driver's gate.
require("tests.lua.shortcuts.sequence_editor_refusals_contract")(require("tests.helpers"),
	require("shortcuts.engine.sequences.editor"))
