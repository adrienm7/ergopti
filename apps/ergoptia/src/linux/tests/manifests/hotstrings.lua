--- tests/manifests/hotstrings.lua

--- ==============================================================================
--- MODULE: Linux Hotstring Test Modules
--- DESCRIPTION:
--- The hotstring test modules of the runner's inventory, kept in one list of
--- their own so that adding one does not meet another area's changes.
--- ==============================================================================

return {
	"tests.unit.hotstrings.ui.test_hotstring_editor_drafts",
	"tests.unit.hotstrings.adapters.test_user_hotstring_destination_identity",
	"tests.unit.hotstrings.engine.engine.test_input_reader",
	"tests.unit.hotstrings.engine.expander.test_output_keys",
	"tests.unit.hotstrings.engine.expander.test_commit_owners",
}
