; tests/unit/hotstrings/engine/catalogue/files/test_override_save_thread.ahk

; ==============================================================================
; MODULE: Thread State Around a Save of the Override File
; DESCRIPTION:
; A save lets the other threads run while it writes, and gives its caller's
; uninterrupted state back. It gives back only what it took: a caller that could
; be interrupted keeps the state its own writer chose.
; ==============================================================================

#Requires AutoHotkey v2.0

_OST_State() {
	Chosen(State, Stage, Text) {
		Critical(State)
		return FSWriteDurable(Stage, Text)
	}
	Body(Path, Logged) {
		for Row in [["Off", "On", true], ["Off", "Off", false], ["On", "Off", true]] {
			Critical(Row[1])
			try {
				Saved := _SaveOverrides(_HotstringsOverrides, Chosen.Bind(Row[2]))
				Held := A_IsCritical != 0
			} finally Critical("Off")
			Told := "caller " . Row[1] . ", writer " . Row[2]
			AssertTrue(Saved == true, Told)
			AssertEqual(Row[3], Held, Told)
		}
	}
	_ORL_With("[rolls]`npriority = 3`n", Body)
}
Test("override save: the caller's thread gets back only what the save took (override-save-thread)", _OST_State)
