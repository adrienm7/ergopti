--- tests/manifests/keyboard.lua

--- ==============================================================================
--- MODULE: Linux Test Modules, keyboard
--- DESCRIPTION:
--- Test modules added for the Linux keyboard engine, its settings and its menus.
--- ==============================================================================

return {
	"tests.unit.core.ui.editors.test_action_value_prompts",
	"tests.unit.core.ui.editors.test_sequences_editor_refusals",
	"tests.unit.keyboard.test_pair_editor_commands",
	"tests.unit.keyboard.test_pair_editor_failing_owners",
	"tests.unit.keyboard.test_pair_editor_rows",
	"tests.unit.keyboard.test_pair_editor_sessions",
	"tests.unit.keyboard.test_simultaneous_pair_action",
}
