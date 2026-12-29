--- tests/unit/shortcuts/engine/sequences/test_sequence_grammar.lua

--- Runs the shared sequence grammar contract through this driver's gate.
require("tests.lua.shortcuts.sequence_grammar_contract")(require("tests.helpers"),
	require("shortcuts.engine.sequences.grammar"))
