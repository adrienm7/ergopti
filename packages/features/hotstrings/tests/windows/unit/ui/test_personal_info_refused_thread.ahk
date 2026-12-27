; tests/unit/hotstrings/ui/test_personal_info_refused_thread.ahk

; ==============================================================================
; MODULE: Thread State After a Refused Personal Information Editor
; DESCRIPTION:
; The browser may leave the thread uninterrupted when it refuses the editor. The
; opening that reports the refusal gives the thread back as it found it at that
; moment. The window and the browser are the doubles of test_editor_openings.ahk.
; ==============================================================================

#Requires AutoHotkey v2.0

_PRT_State() {
	for State in ["On", "Off"] {
		Chosen := State
		_PIO_With(_EDO_Desk("browser", () => Critical(Chosen)), Body, "no browser")
		Body(Desk, Editor) {
			Critical("Off")
			try {
				Opened := Editor.Open.Call()
				Held := A_IsCritical != 0
			} finally Critical("Off")
			AssertTrue(Opened == false, "the refusal is told")
			AssertEqual(Chosen == "On", Held, "left " . Chosen . " by the browser")
		}
	}
}
Test("personal information openings: a refusal gives the thread back as it was (personal-info-refused-thread)", _PRT_State)
