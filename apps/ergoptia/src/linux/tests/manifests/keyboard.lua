--- tests/manifests/keyboard.lua

--- ==============================================================================
--- MODULE: Linux Test Modules, keyboard
--- DESCRIPTION:
--- Test modules added for the Linux keyboard engine, its settings and its menus.
--- ==============================================================================

return {
	"tests.unit.core.ui.editors.test_action_value_prompts",
	"tests.unit.core.ui.editors.test_sequences_editor_refusals",
	"tests.unit.keyboard.test_busy_pair_engine",
	"tests.unit.keyboard.test_decided_key_steps",
	"tests.unit.keyboard.test_pair_chord_settings_read",
	"tests.unit.keyboard.test_pair_editor_commands",
	"tests.unit.keyboard.test_pair_editor_failing_owners",
	"tests.unit.keyboard.test_pair_editor_rows",
	"tests.unit.keyboard.test_pair_editor_sessions",
	"tests.unit.keyboard.test_pair_engine_options",
	"tests.unit.keyboard.test_pair_settings_answers",
	"tests.unit.keyboard.test_pair_settings_instance",
	"tests.unit.keyboard.test_pair_settings_lease",
	"tests.unit.keyboard.test_pair_settings_read",
	"tests.unit.keyboard.test_pair_settings_receipts",
	"tests.unit.keyboard.test_simultaneous_pair_action",
	"tests.unit.keyboard.test_undecided_key_refusals",
	"tests.unit.keyboard.test_waiting_first_key_alone",
}
