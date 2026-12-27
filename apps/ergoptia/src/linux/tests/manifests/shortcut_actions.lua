--- tests/manifests/shortcut_actions.lua

--- ==============================================================================
--- MODULE: Linux Test Modules Of The Shortcut Actions
--- DESCRIPTION:
--- The action catalogue, its picker and the daemon owners behind the actions.
--- ==============================================================================

return {
	"tests.unit.shortcuts.actions.test_catalogue_projection",
	"tests.unit.shortcuts.actions.test_every_action_picker",
	"tests.unit.shortcuts.actions.test_action_labels",
	"tests.unit.shortcuts.actions.test_picker_sections_and_identities",
	"tests.unit.shortcuts.actions.test_parameter_validation_kinds",
	"tests.unit.shortcuts.actions.test_refused_actions_table",
	"tests.unit.shortcuts.actions.test_daemon_action_gates",
	"tests.unit.shortcuts.actions.test_take_note_refusals",
	"tests.unit.shortcuts.actions.test_chatgpt_outcomes",
	"tests.unit.shortcuts.actions.test_script_actions_refusals",
	"tests.unit.shortcuts.actions.test_action_input_boundaries",
}
