--- _shared/shortcuts/engine/actions/refused_actions.lua
--- AUTO-GENERATED from _shared/shortcuts/data/actions/actions.toml.
--- DO NOT EDIT BY HAND — run `npm run codegen:action-catalogue` to refresh.

--- ==============================================================================
--- DATA: Actions A Lua Driver Cannot Run
--- DESCRIPTION:
--- The shared actions macOS and Linux each leave to the other systems, with the
--- reason and the place among the ones it offers: the action each follows, or the
--- one it comes before when it opens a section. Read by a picker that lists them
--- greyed (actions/every_action.lua), never at start.
--- ==============================================================================

return {
	hs = {
		{ id = "app_switcher", reason_key = "platform_reason.action_window_switching_is_not_macos", after = "lookup" },
		{ id = "app_window_previous", reason_key = "platform_reason.action_window_switching_is_not_macos", after = "app_previous_screen" },
		{ id = "copy", reason_key = "platform_reason.action_shortcut_is_a_modifier_chord_here", before = "paste_plain" },
		{ id = "paste", reason_key = "platform_reason.action_shortcut_is_a_modifier_chord_here", before = "paste_plain" },
		{ id = "cut", reason_key = "platform_reason.action_shortcut_is_a_modifier_chord_here", after = "paste_plain" },
		{ id = "undo", reason_key = "platform_reason.action_shortcut_is_a_modifier_chord_here", after = "cut" },
		{ id = "redo", reason_key = "platform_reason.action_shortcut_is_a_modifier_chord_here", after = "undo" },
		{ id = "select_all", reason_key = "platform_reason.action_shortcut_is_a_modifier_chord_here", after = "redo" },
		{ id = "find", reason_key = "platform_reason.action_shortcut_is_a_modifier_chord_here", after = "select_all" },
		{ id = "ctrl_backspace", reason_key = "platform_reason.action_word_deletion_modifier_differs", after = "opt_backspace" },
		{ id = "ctrl_delete", reason_key = "platform_reason.action_word_deletion_modifier_differs", after = "opt_delete_fwd" },
		{ id = "win_prev", reason_key = "platform_reason.action_window_switching_is_not_macos", before = "win_app_prev" },
		{ id = "win_next", reason_key = "platform_reason.action_window_switching_is_not_macos", before = "win_app_prev" },
		{ id = "desktop_prev", reason_key = "platform_reason.action_spaces_and_desktops_are_one_thing", after = "app_expose" },
		{ id = "desktop_next", reason_key = "platform_reason.action_spaces_and_desktops_are_one_thing", after = "desktop_prev" },
		{ id = "desktop_prev_wrap", reason_key = "platform_reason.action_spaces_and_desktops_are_one_thing", after = "desktop_next" },
		{ id = "desktop_next_wrap", reason_key = "platform_reason.action_spaces_and_desktops_are_one_thing", after = "desktop_prev_wrap" },
		{ id = "desktop_new", reason_key = "platform_reason.action_spaces_are_edited_in_mission_control", after = "desktop_next_wrap" },
		{ id = "desktop_close", reason_key = "platform_reason.action_spaces_are_edited_in_mission_control", after = "desktop_new" },
		{ id = "task_view", reason_key = "platform_reason.action_window_overview_is_each_systems", after = "desktop_close" },
		{ id = "screen_record", reason_key = "platform_reason.action_recording_starts_from_the_capture_tool", after = "screenshot_fullscreen_save" },
		{ id = "copilot", reason_key = "platform_reason.action_copilot_is_windows", after = "notification_center" },
		{ id = "clear_notifications", reason_key = "platform_reason.action_notifications_are_cleared_from_their_centre", after = "eject_all_disks" },
		{ id = "unblock_file_selection", reason_key = "platform_reason.action_download_mark_is_each_systems", after = "remove_quarantine_selection" },
		{ id = "take_note", reason_key = "platform_reason.action_take_note_uses_notepad", after = "hotstring_palette" },
		{ id = "one_shot_shift", reason_key = "platform_reason.action_same_action_under_another_name", before = "space" },
		{ id = "caps_word", reason_key = "platform_reason.action_same_action_under_another_name", before = "space" },
		{ id = "caps_lock", reason_key = "platform_reason.action_same_action_under_another_name", after = "space" },
		{ id = "open_window_spy", reason_key = "platform_reason.debug_surface_is_each_drivers_own", after = "open_console" },
		{ id = "open_list_vars", reason_key = "platform_reason.debug_surface_is_each_drivers_own", after = "open_window_spy" },
		{ id = "open_key_history", reason_key = "platform_reason.debug_surface_is_each_drivers_own", after = "open_list_vars" },
	},
	linux = {
		{ id = "lookup", reason_key = "platform_reason.action_lookup_is_macos_dictionary", after = "right_click_toggle" },
		{ id = "system_app_switcher", reason_key = "platform_reason.action_application_switching_is_macos", after = "app_switcher" },
		{ id = "app_previous", reason_key = "platform_reason.action_application_switching_is_macos", after = "system_app_switcher" },
		{ id = "app_previous_screen", reason_key = "platform_reason.action_application_switching_is_macos", after = "app_previous" },
		{ id = "alt_tab_windows", reason_key = "platform_reason.action_same_action_under_another_name", after = "app_window_previous" },
		{ id = "cmd_shift_tab", reason_key = "platform_reason.action_application_switching_is_macos", after = "alt_tab_monitor" },
		{ id = "save", reason_key = "platform_reason.action_shortcut_is_a_modifier_chord_here", after = "find" },
		{ id = "opt_backspace", reason_key = "platform_reason.action_word_deletion_modifier_differs", after = "delete" },
		{ id = "opt_delete_fwd", reason_key = "platform_reason.action_word_deletion_modifier_differs", after = "ctrl_backspace" },
		{ id = "cmd_delete_fwd", reason_key = "platform_reason.action_line_deletion_is_macos", after = "delete_line_end" },
		{ id = "win_app_prev", reason_key = "platform_reason.action_app_windows_unreachable_on_wayland", after = "win_next" },
		{ id = "win_app_next", reason_key = "platform_reason.action_app_windows_unreachable_on_wayland", after = "win_app_prev" },
		{ id = "space_prev", reason_key = "platform_reason.action_spaces_and_desktops_are_one_thing", before = "desktop_prev" },
		{ id = "space_next", reason_key = "platform_reason.action_spaces_and_desktops_are_one_thing", before = "desktop_prev" },
		{ id = "space_prev_wrap", reason_key = "platform_reason.action_spaces_and_desktops_are_one_thing", before = "desktop_prev" },
		{ id = "space_next_wrap", reason_key = "platform_reason.action_spaces_and_desktops_are_one_thing", before = "desktop_prev" },
		{ id = "mission_control", reason_key = "platform_reason.action_window_overview_is_each_systems", before = "desktop_prev" },
		{ id = "app_expose", reason_key = "platform_reason.action_window_overview_is_each_systems", before = "desktop_prev" },
		{ id = "desktop_new", reason_key = "platform_reason.action_desktop_count_belongs_to_the_desktop", after = "desktop_next_wrap" },
		{ id = "desktop_close", reason_key = "platform_reason.action_desktop_count_belongs_to_the_desktop", after = "desktop_new" },
		{ id = "task_view", reason_key = "platform_reason.action_window_overview_is_each_systems", after = "desktop_close" },
		{ id = "screen_record", reason_key = "platform_reason.action_recording_starts_from_the_capture_tool", after = "screenshot_fullscreen_save" },
		{ id = "copilot", reason_key = "platform_reason.action_copilot_is_windows", after = "notification_center" },
		{ id = "spotlight", reason_key = "platform_reason.layer_spotlight_is_macos", after = "copilot" },
		{ id = "run_apple_shortcut", reason_key = "platform_reason.action_apple_shortcuts_are_macos", after = "menu_command" },
		{ id = "remove_quarantine_selection", reason_key = "platform_reason.action_download_mark_is_each_systems", before = "make_executable_selection" },
		{ id = "unblock_file_selection", reason_key = "platform_reason.action_download_mark_is_each_systems", before = "make_executable_selection" },
		{ id = "display_mirror_toggle", reason_key = "platform_reason.action_mirroring_is_the_systems_projection_menu", after = "activity_simulation" },
		{ id = "layer_on", reason_key = "platform_reason.action_navigation_layer_switch_is_karabiner", after = "caps_lock" },
		{ id = "layer_off", reason_key = "platform_reason.action_navigation_layer_switch_is_karabiner", after = "layer_on" },
		{ id = "capsword", reason_key = "platform_reason.action_same_action_under_another_name", after = "layer_off" },
		{ id = "sticky_shift", reason_key = "platform_reason.action_same_action_under_another_name", after = "capsword" },
		{ id = "open_console", reason_key = "platform_reason.debug_surface_is_each_drivers_own", after = "script_quit" },
		{ id = "open_window_spy", reason_key = "platform_reason.debug_surface_is_each_drivers_own", after = "script_quit" },
		{ id = "open_list_vars", reason_key = "platform_reason.debug_surface_is_each_drivers_own", after = "script_quit" },
		{ id = "open_key_history", reason_key = "platform_reason.debug_surface_is_each_drivers_own", after = "script_quit" },
	},
}
