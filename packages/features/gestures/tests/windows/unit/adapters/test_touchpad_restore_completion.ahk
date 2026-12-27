; tests/unit/gestures/adapters/test_touchpad_restore_completion.ahk

; ==============================================================================
; MODULE: Touchpad Restore Without a Completion
; DESCRIPTION:
; A restore asked without a completion hands none to the device restart, whose
; contract is a callback or 0. Every port is a recorder: no registry, file or
; device is touched.
; ==============================================================================

#Requires AutoHotkey v2.0

_TRN_Restart(Given, OnDone) {
	Given.Push(OnDone)
	return true
}

_TRN_NoCompletion() {
	Given := []
	Outcome := TouchpadRegistryRestore(, Map("backup_path", A_Temp . "\no-touchpad-backup.txt",
		"exists", (*) => false, "write", (*) => true, "delete_value", (*) => true,
		"delete_file", (*) => true, "restart", _TRN_Restart.Bind(Given)))
	AssertEqual("factory_defaults", Outcome)
	AssertEqual(1, Given.Length, "the device is restarted once")
	AssertTrue(Given[1] is Integer && Given[1] = 0, "and is handed no completion")
}
Test("touchpad registry: a restore without completion passes none on (touchpad-ports)", _TRN_NoCompletion)
