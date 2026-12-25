; tests/unit/diagnostics/ui/test_report_shortcut.ahk

; ==============================================================================
; MODULE: Bug Report Shortcut Tests
; DESCRIPTION:
; Ctrl+Shift+R reports a bug from the application's own windows only: the same
; chord is a browser's reload, and a held key must not open one form per repeat.
; ==============================================================================

#Requires AutoHotkey v2.0

_TRS_HotkeyIsBoundToOurWindows() {
	Calls := []
	ReportShortcut_Init((Args*) => Calls.Push(["hotkey", Args*]), (Args*) => Calls.Push(["criterion", Args*]))
	AssertEqual(3, Calls.Length)
	AssertEqual("ahk_pid " . PLC_CurrentProcessIdStrict(), Calls[1][2], "the criterion names this process first")
	AssertEqual("^+r", Calls[2][2])
	AssertEqual(1, Calls[3].Length, "later hotkeys are global again")
}
Test("report shortcut: the hotkey lives only in our own windows (report-shortcut-scope)",
	_TRS_HotkeyIsBoundToOurWindows)

_TRS_CriterionIsClosedOnRefusal() {
	Calls := []
	AssertThrows(() => ReportShortcut_Init(_TRS_Refuse, (Args*) => Calls.Push(Args)))
	AssertEqual(2, Calls.Length, "a refused hotkey must not leave its criterion to the next one")
	AssertEqual(0, Calls[2].Length)
}
_TRS_Refuse(*) {
	throw Error("refused")
}
Test("report shortcut: a refused hotkey closes its criterion (report-shortcut-criterion)",
	_TRS_CriterionIsClosedOnRefusal)

_TRS_Count(Counts, *) {
	Counts["n"] += 1
}

_TRS_EmulationHandsOverOurChord() {
	for Vector in [["^+r", true, true], ["^+R", true, true], ["^+r", false, false], ["^r", true, false],
			["{Blind}r", true, false]] {
		Counts := Map("n", 0)
		Claimed := ReportShortcut_Claims(Vector[1], _TRS_Answer.Bind(Vector[2]), _TRS_Count.Bind(Counts))
		AssertEqual(Vector[3], Claimed, Vector[1] . " with own window " . Vector[2])
		AssertEqual(Vector[3] ? 1 : 0, Counts["n"])
	}
}
_TRS_Answer(Value, *) {
	return Value
}
Test("report shortcut: the layout emulation hands our chord over (report-shortcut-emulation)",
	_TRS_EmulationHandsOverOurChord)

; The tick of a press after every report this run started, in any test order: the
; shortcut keeps the last one for the whole process.
_TRS_FreshPress() {
	static Presses := 0
	Presses += 1
	return A_TickCount + Presses * 1000000
}

_TRS_OneReportPerPress() {
	Counts := Map("n", 0)
	Now := _TRS_FreshPress()
	AssertTrue(_ReportShortcut_Start(Now, 2000, _TRS_Count.Bind(Counts)))
	AssertFalse(_ReportShortcut_Start(Now + 500, 2000, _TRS_Count.Bind(Counts)), "a held key opens no second form")
	AssertTrue(_ReportShortcut_Start(Now + 2500, 2000, _TRS_Count.Bind(Counts)))
	AssertEqual(2, Counts["n"])
}
Test("report shortcut: one report per press (report-shortcut-repeat)", _TRS_OneReportPerPress)
