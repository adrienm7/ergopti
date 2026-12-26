--- tests/manifests/gestures.lua

--- ==============================================================================
--- MODULE: Linux Gesture Action Test Modules
--- DESCRIPTION:
--- The gesture tests added since this area has a list of its own.
--- ==============================================================================

return {
	"tests.unit.gestures.engine.actions.test_session_media_commands",
	"tests.unit.gestures.engine.actions.test_brightness_receipts",
	"tests.unit.gestures.engine.actions.test_pointer_and_zone_actions",
	"tests.unit.gestures.engine.actions.test_desktop_state_answers",
	"tests.unit.gestures.engine.actions.test_system_action_handlers",
	"tests.unit.gestures.engine.actions.test_system_file_actions",
	"tests.unit.gestures.engine.engine.test_combo_custody_emitting",
	"tests.unit.gestures.engine.engine.test_combo_keymap_emitting",
	"tests.unit.gestures.adapters.actions.test_workspace_switcher_answers",
	"tests.unit.gestures.adapters.actions.test_workspace_switcher_reader",
	"tests.unit.gestures.engine.engine.test_running_capture",
	"tests.unit.gestures.engine.engine.test_running_owners",
	"tests.unit.gestures.engine.engine.test_reading_start",
	"tests.unit.gestures.engine.engine.test_reading_dispatch",
	"tests.unit.gestures.engine.engine.test_running_system",
	"tests.unit.gestures.engine.engine.test_running_commands",
	"tests.unit.gestures.engine.engine.test_running_surfaces",
	"tests.unit.gestures.adapters.actions.test_pointer_command_emitting",
	"tests.unit.gestures.engine.actions.test_click_hold_owner_emitting",
	"tests.unit.gestures.engine.actions.test_neutral_modifiers_emitting",
	"tests.unit.gestures.engine.actions.test_terminal_watch_emitting",
	"tests.unit.gestures.engine.engine.test_combo_receipt_emitting",
	"tests.unit.gestures.engine.programs.test_program_owner_emitting",
}
