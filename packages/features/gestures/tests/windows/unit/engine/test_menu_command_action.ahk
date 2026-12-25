; tests/unit/gestures/engine/test_menu_command_action.ahk

; ==============================================================================
; MODULE: menu_command and its menu_item parameter (Windows)
; DESCRIPTION:
; The gesture validator accepts a reference only when the shipped manifest
; holds a runnable row for it, with the mode or value its row type asks for,
; and refuses any other with the kind's own text; the prompt is the kind's
; own; the action is registered beside the catalogue entry.
;
; ROOT CAUSE ENCODED:
; No binding could run a tray row: every menu command needed its own action.
; ==============================================================================

#Requires AutoHotkey v2.0

_TMCA_ValidationBody(*) {
	AssertEqual("menu_item", GestureActionParameterSpec("menu_command"))
	for Value in ["debug_menu/open_logs", "debug_menu/detailed_log:on", "debug_menu/detailed_log:toggle",
			"configuration_menu/reading_spacing=wide"]
		AssertTrue(GestureValidateActionParameter("menu_command", Value), Value)
	for Value in ["", "open_logs", "debug_menu/no_such_row", "debug_menu/detailed_log",
			"debug_menu/open_logs:on", "configuration_menu/reading_spacing=narrow"] {
		ErrorText := ""
		AssertFalse(GestureValidateActionParameter("menu_command", Value, &ErrorText), Value)
		AssertEqual(t("dialog.gestures.param_err_menu_item"), ErrorText, Value . " names the kind's refusal")
	}
	AssertEqual(t("dialog.gestures.param_menu_item"), GestureActionParameterPrompt("menu_command"))
	AssertTrue(GESTURE_ACTIONS.Has("menu_command"), "the action is registered")
}
Test("Gestures: menu_command accepts only references the manifest can run (menu-command)",
	_TMCA_ValidationBody)
