--- tests/unit/shortcuts/engine/sequences/test_sequence_release_owner.lua

--- Runs the shared release and listing edges through this driver's gate.
require("tests.lua.shortcuts.sequence_release_owner_contract")(require("tests.helpers"), {
	ReleaseChord = require("shortcuts.engine.sequences.release_chord"),
	Listing = require("shortcuts.engine.sequences.listing"),
}, "macos")
