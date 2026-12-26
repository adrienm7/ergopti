--- tests/manifests/shortcuts_contracts.lua

--- ==============================================================================
--- MODULE: Linux Test Modules, shortcuts contracts
--- DESCRIPTION:
--- Test modules added for the Linux shortcuts and the shared shortcut rules.
--- ==============================================================================

return {
	"tests.unit.shortcuts.keep_awake.test_keep_awake_library_contract",
	"tests.unit.shortcuts.keep_awake.test_keep_awake_matcher_contract",
	"tests.unit.shortcuts.keep_awake.test_keep_awake_matcher_search_contract",
	"tests.unit.shortcuts.keep_awake.test_keep_awake_presets_contract",
	"tests.unit.shortcuts.keep_awake.test_keep_awake_session_contract",
	"tests.unit.shortcuts.keep_awake.test_keep_awake_text_target_contract",
	"tests.unit.shortcuts.keep_awake.test_keep_awake_window_contract",
	"tests.unit.shortcuts.keyboard.test_accented_shortcuts_writes",
	"tests.unit.shortcuts.keyboard.test_config_load_owner",
	"tests.unit.shortcuts.keyboard.test_star_key_source_custody",
	"tests.unit.shortcuts.keyboard.test_tap_keys_claims",
	"tests.unit.shortcuts.keyboard.test_tap_keys_custody",
	"tests.unit.shortcuts.keyboard.test_tap_keys_sources",
	"tests.unit.shortcuts.lifecycle.test_keep_awake_mode",
	"tests.unit.shortcuts.lifecycle.test_personal_source_refusals",
	"tests.unit.shortcuts.lifecycle.test_scope_native_refusals",
	"tests.unit.shortcuts.lifecycle.test_scope_published_rows",
	"tests.unit.shortcuts.lifecycle.test_script_chords_refusals",
	"tests.unit.shortcuts.lifecycle.test_sequences_start_ports",
	"tests.unit.shortcuts.lifecycle.test_timed_pause_owner_reports",
	"tests.unit.shortcuts.manager.test_caps_word_endings",
	"tests.unit.shortcuts.manager.test_caps_word_session",
	"tests.unit.shortcuts.manager.test_case_and_wrap_actions",
	"tests.unit.shortcuts.manager.test_collision_inventory",
	"tests.unit.shortcuts.manager.test_configuration_owner",
	"tests.unit.shortcuts.manager.test_line_actions",
	"tests.unit.shortcuts.manager.test_master_switches",
	"tests.unit.shortcuts.manager.test_one_shot_actions",
	"tests.unit.shortcuts.manager.test_send_actions",
	"tests.unit.shortcuts.manager.test_text_destination",
	"tests.unit.shortcuts.manager.test_wrap_catalogue",
	"tests.unit.shortcuts.sequences.test_sequence_check",
	"tests.unit.shortcuts.sequences.test_sequence_config",
	"tests.unit.shortcuts.sequences.test_sequence_display",
	"tests.unit.shortcuts.sequences.test_sequence_driver",
	"tests.unit.shortcuts.sequences.test_sequence_editor_refusals",
	"tests.unit.shortcuts.sequences.test_sequence_engine",
	"tests.unit.shortcuts.sequences.test_sequence_grammar",
	"tests.unit.shortcuts.sequences.test_sequence_release_owner",
	"tests.unit.shortcuts.sequences.test_sequence_session_effects",
	"tests.unit.shortcuts.sequences.test_sequences_adapter_keys",
	"tests.unit.shortcuts.slots.test_physical_admission",
	"tests.unit.shortcuts.slots.test_slot_identity",
	"tests.unit.shortcuts.slots.test_slot_owners",
}
