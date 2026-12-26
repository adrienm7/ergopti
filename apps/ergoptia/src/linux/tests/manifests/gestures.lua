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
	"tests.unit.gestures.engine.config.test_manager_master_scope",
	"tests.unit.gestures.engine.config.test_manager_ownership",
	"tests.unit.gestures.engine.config.test_manager_stored_config",
	"tests.unit.gestures.engine.config.test_manager_parameter_texts",
	"tests.unit.gestures.engine.config.test_manager_binding_sections",
	"tests.unit.gestures.engine.config.test_manager_action_listing",
	"tests.unit.gestures.engine.config.test_manager_binding_refusals",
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
	"tests.unit.gestures.test_menu_gesture_commands",
	"tests.unit.gestures.engine.engine.test_slot_report_limits",
	"tests.unit.gestures.engine.engine.test_absolute_motion_refusal",
	"tests.unit.gestures.engine.engine.test_incremental_tracker_steps",
	"tests.unit.gestures.engine.engine.test_touchpad_finder_devices",
	"tests.unit.gestures.engine.engine.test_touchpad_finder_native",
	"tests.unit.gestures.adapters.actions.test_window_placement_reads",
	"tests.unit.gestures.adapters.actions.test_pointer_warp_geometry",
	"tests.unit.gestures.engine.actions.test_pointer_spotlight_lifetime",
	"tests.unit.gestures.engine.engine.test_combo_receipt_emitting",
	"tests.unit.gestures.engine.actions.test_click_hold_owner_emitting",
	"tests.unit.gestures.engine.actions.test_neutral_modifiers_emitting",
	"tests.unit.gestures.engine.actions.test_terminal_watch_emitting",
	"tests.unit.gestures.engine.programs.test_program_owner_emitting",
	"tests.unit.gestures.adapters.actions.test_pointer_command_emitting",
	"tests.unit.gestures.test_menu_gesture_rows",
	"tests.unit.gestures.test_desktop_overlap_notice",
	"tests.unit.gestures.test_binding_source_stores",
	"tests.unit.gestures.test_gesture_scope_owner",
}
