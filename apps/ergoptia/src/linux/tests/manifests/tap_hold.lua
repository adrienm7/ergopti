--- tests/manifests/tap_hold.lua

--- ==============================================================================
--- MODULE: Linux Test Modules, tap-hold
--- DESCRIPTION:
--- Test modules added for the Linux tap-holds.
--- ==============================================================================

return {
	"tests.unit.keyboard.tap_hold.engine.test_engine_armed_modifiers",
	"tests.unit.keyboard.tap_hold.engine.test_engine_dance_holds",
	"tests.unit.keyboard.tap_hold.engine.test_engine_key_table",
	"tests.unit.keyboard.tap_hold.engine.test_engine_pairs_and_time",
	"tests.unit.keyboard.tap_hold.engine.test_engine_roll_origins",
	"tests.unit.keyboard.tap_hold.engine.test_engine_small_rules",
	"tests.unit.keyboard.tap_hold.engine.test_engine_two_keyboards",
	"tests.unit.keyboard.tap_hold.test_keyboards_apart_reading",
	"tests.unit.keyboard.tap_hold.test_loader_reports",
	"tests.unit.keyboard.tap_hold.manager.test_manager_captures",
	"tests.unit.keyboard.tap_hold.manager.test_manager_contracts",
	"tests.unit.keyboard.tap_hold.manager.test_manager_dry_run",
	"tests.unit.keyboard.tap_hold.manager.test_manager_publication",
	"tests.unit.keyboard.tap_hold.manager.test_manager_queries",
	"tests.unit.keyboard.tap_hold.manager.test_manager_tap_actions",
	"tests.unit.keyboard.tap_hold.test_shared_contracts",
	"tests.unit.keyboard.tap_hold.test_writer_outcomes",
	"tests.unit.keyboard.tap_hold.test_writer_refusals",
	"tests.unit.keyboard.tap_hold.test_writer_settings_and_import",
	"tests.unit.settings.scope.test_tap_hold_scope_owner",
	"tests.unit.keyboard.tap_hold.writer.test_writer_import_and_migration",
	"tests.unit.keyboard.tap_hold.engine.test_engine_apart_neighbors",
	"tests.unit.keyboard.tap_hold.engine.test_engine_configuration",
	"tests.unit.keyboard.tap_hold.engine.test_engine_held_twice",
	"tests.unit.keyboard.tap_hold.engine.test_engine_layer_counts",
	"tests.unit.keyboard.tap_hold.engine.test_engine_replaced_engines",
	"tests.unit.keyboard.tap_hold.engine.test_engine_roll_steps",
	"tests.unit.keyboard.tap_hold.engine.test_engine_typed_text",
	"tests.unit.keyboard.tap_hold.manager.test_manager_construction",
	"tests.unit.keyboard.tap_hold.manager.test_manager_copy_retry",
	"tests.unit.keyboard.tap_hold.manager.test_manager_layer_provenance",
	"tests.unit.keyboard.tap_hold.manager.test_manager_roll_guards",
	"tests.unit.keyboard.tap_hold.manager.test_manager_tap_admission",
	"tests.unit.keyboard.tap_hold.engine.test_engine_dance_layers",
	"tests.unit.keyboard.tap_hold.writer.test_writer_file_text",
	"tests.unit.keyboard.tap_hold.writer.test_writer_scope_text",
	"tests.unit.keyboard.tap_hold.manager.test_manager_answers",
	"tests.unit.keyboard.tap_hold.manager.test_manager_candidates",
	"tests.unit.keyboard.tap_hold.manager.test_manager_capture_refusals",
	"tests.unit.keyboard.tap_hold.manager.test_manager_inventory_refusals",
	"tests.unit.keyboard.tap_hold.manager.test_manager_pending_copy",
	"tests.unit.keyboard.tap_hold.manager.test_manager_start",
	"tests.unit.keyboard.tap_hold.loader.test_loader_sources",
	"tests.unit.keyboard.tap_hold.engine.test_engine_shared_presses",
}
