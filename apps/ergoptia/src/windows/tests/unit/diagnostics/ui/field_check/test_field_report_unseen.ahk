; tests/unit/diagnostics/ui/field_check/test_field_report_unseen.ahk

; ==============================================================================
; MODULE: Field Report Without Its Window Tests
; DESCRIPTION:
; A field report whose window opens too late, or not again: its result is shown in a
; dialog. A step that types keeps the keyboard focus.
; ==============================================================================

#Requires AutoHotkey v2.0

; Starts a run of one step; Deps change what the window and the session answer.
_FRUN_Start(Box, Step, Window) {
	Run := Map("request_id", "app-7", "dir", "D:\k", "steps", [Step], "not_run", [])
	Session := _FRC_Fake(Run), Deps := _FRC_Deps(Session, Box)
	Deps["window"] := (Progress) => (Box.Progress := Progress, Window.Call(Session))
	AssertTrue(FieldReport_Command(Deps))
	return Session
}
_FRUN_End(Session) {
	Session.Observer["finished"].Call(Map("request_id", "app-7", "interrupted", false), "D:\k")
}

_FRUN_Late() {
	Box := _FRC_Box()
	try _FRUN_Start(Box, Map("id", "s", "check", "boot_cost"), (Session) => (_FRUN_End(Session), true))
	finally _FieldReport_SetBusy(false)
	AssertEqual(1, Box.Shown.Length)
	AssertContains(Box.Shown[1], "s")
}
Test("field report: a run that ends before its window opened is told in a dialog (field-report-late)",
	_LEX_Isolated.Bind(_FRUN_Late))

_FRUN_Again() {
	for Opens in [true, false] {
		Box := _FRC_Box(), Answers := [true, Opens]
		try {
			Session := _FRUN_Start(Box, Map("id", "s", "check", "boot_cost"), (*) => Answers.RemoveAt(1))
			Box.Progress._Reopen()
			_FRUN_End(Session)
		} finally _FieldReport_SetBusy(false)
		AssertEqual(Opens ? 0 : 1, Box.Shown.Length, "the window is back: " . Opens)
	}
}
Test("field report: a window that does not open again leaves its place to a dialog (field-report-again)",
	_LEX_Isolated.Bind(_FRUN_Again))

_FRUN_Typing() {
	for Check, Raised in Map("send_probe", 0, "hook_probe", 0, "boot_cost", 1) {
		Box := _FRC_Box(), Fronts := []
		Box.DefineProp("Front", { Get: (*) => (Fronts.Push(1), true) })
		Step := Map("id", "s", "check", Check)
		try {
			Session := _FRUN_Start(Box, Step, (*) => true)
			Box.Progress.Window := { Push: (*) => true }
			Session.Observer["step_started"].Call(1, Step)
		} finally _FieldReport_SetBusy(false)
		AssertEqual(Raised, Fronts.Length, Check)
	}
}
Test("field report: its window is not raised over a check that types (field-report-typing)",
	_LEX_Isolated.Bind(_FRUN_Typing))
