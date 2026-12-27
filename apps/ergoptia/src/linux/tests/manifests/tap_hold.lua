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
	"tests.unit.keyboard.tap_hold.test_tap_hold_menu_rows",
	"tests.unit.keyboard.tap_hold.test_tap_hold_menu_edits",
	"tests.unit.keyboard.tap_hold.test_tap_hold_menu_timings",
	"tests.unit.keyboard.tap_hold.test_tap_hold_menu_capability",
	"tests.unit.keyboard.tap_hold.test_delay_prompts_values",
	"tests.unit.keyboard.tap_hold.test_dance_rows_picker",
	"tests.unit.keyboard.tap_hold.test_tap_hold_menu_edges",
	"tests.unit.keyboard.tap_hold.test_tap_hold_menu_guard_port",
	"tests.unit.keyboard.tap_hold.test_tap_hold_menu_window_ports",
}
