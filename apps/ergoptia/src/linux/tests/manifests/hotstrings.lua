--- tests/manifests/hotstrings.lua

--- ==============================================================================
--- MODULE: Linux Hotstring Test Modules
--- DESCRIPTION:
--- The hotstring test modules of the runner's inventory, kept in one list of
--- their own so that adding one does not meet another area's changes.
--- ==============================================================================

return {
	"tests.unit.settings.preferences.test_delimiter_broken_record_add",
	"tests.unit.hotstrings.engine.magic_key.test_magic_key_session",
	"tests.unit.settings.preferences.test_delimiter_entries",
	"tests.unit.settings.preferences.test_delimiter_publication",
	"tests.unit.settings.preferences.test_delimiter_runtime",
	"tests.unit.settings.preferences.test_hotstring_preference_reading",
	"tests.unit.settings.preferences.test_hotstring_preference_writes",
	"tests.unit.settings.preferences.test_legacy_hotstring_refusals",
	"tests.unit.hotstrings.engine.engine.test_engine_wrapper",
	"tests.unit.hotstrings.engine.injector.test_selected_output_admission",
	"tests.unit.hotstrings.engine.injector.test_selected_output_preparation",
	"tests.unit.hotstrings.engine.injector.test_selected_output_delivery",
	"tests.unit.hotstrings.engine.expander.test_game_chat_capture_flow",
	"tests.unit.hotstrings.engine.catalogue.test_language_settings_owner",
	"tests.unit.hotstrings.engine.catalogue.test_scope_inventory",
	"tests.unit.hotstrings.engine.catalogue.test_scope_runtime",
	"tests.unit.hotstrings.engine.catalogue.test_scope_entry_points",
	"tests.unit.hotstrings.engine.catalogue.test_scope_magic_owner",
	"tests.unit.hotstrings.engine.template.test_chord",
	"tests.unit.hotstrings.engine.template.test_counters",
	"tests.unit.hotstrings.engine.template.test_executor_edges",
	"tests.unit.hotstrings.engine.template.test_providers_edges",
	"tests.unit.hotstrings.engine.template.test_providers_system",
	"tests.unit.hotstrings.engine.template.test_runner_seams",
	"tests.unit.hotstrings.engine.template.test_runner_env",
	"tests.unit.hotstrings.engine.dynamic.test_scope_owner",
	"tests.unit.hotstrings.engine.dynamic.test_scope_menu",
	"tests.unit.hotstrings.engine.dynamic.test_user_code_binding",
	"tests.unit.hotstrings.engine.dynamic.typography.test_typography_result",
	"tests.unit.hotstrings.engine.dynamic.typography.test_typography_owner",
	"tests.unit.hotstrings.engine.dynamic.test_prefix_mappings",
	"tests.unit.hotstrings.engine.dynamic.test_manager_init",
	"tests.unit.hotstrings.engine.dynamic.test_manager_trigger",
	"tests.unit.hotstrings.engine.dynamic.test_manager_combo",
	"tests.unit.hotstrings.engine.dynamic.test_manager_preview",
	"tests.unit.hotstrings.engine.dynamic.test_manager_capital_preview",
	"tests.unit.hotstrings.engine.dynamic.test_manager_controls",
	"tests.unit.hotstrings.engine.dynamic.test_manager_save",
	"tests.unit.hotstrings.adapters.test_user_hotstring_destination_identity",
	"tests.unit.hotstrings.ui.test_hotstring_editor_drafts",
	"tests.unit.hotstrings.engine.engine.test_input_reader",
	"tests.unit.hotstrings.engine.expander.test_output_keys",
	"tests.unit.hotstrings.engine.expander.test_programmable_runtime",
	"tests.unit.hotstrings.engine.expander.test_commit_owners",
	"tests.unit.hotstrings.engine.engine.test_engine_shared_path",
	"tests.unit.hotstrings.engine.engine.test_engine_typed_word",
	"tests.unit.hotstrings.engine.injector.test_output_transaction_guards",
	"tests.unit.hotstrings.engine.injector.test_output_transaction_custody",
}
