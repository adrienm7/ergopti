; tests/unit/hotstrings/engine/catalogue/files/test_override_replaced_settings.ahk

; ==============================================================================
; MODULE: Settings Replaced While Their File Is Saved
; DESCRIPTION:
; The driver may read its settings again while a save moves the new file into
; place. The file is then written, but the settings in use are no longer the ones
; it holds: the save says so and shows them to nobody.
; ==============================================================================

#Requires AutoHotkey v2.0

_ORS_ReplacedDuringMove() {
	Body(Path, Logged) {
		Shown := [], Mine := _HotstringsOverrides
		Write(Stage, Text) => (_ORL_Write(Stage, Text), 1)
		Move(Stage, Target) {
			global _HotstringsOverrides
			FileMove(Stage, Target, true)
			_HotstringsOverrides := Map()
			return 1
		}
		Mine["rolls"].Priority := 8
		AssertTrue(_SaveOverrides(Mine, Write, Move, , , (*) => (Shown.Push("shown"), 1)) == false)
		AssertExact("ERROR HotstringsConfig: Override file 'FILE' was replaced but live publication was refused. Reload is required.",
			_PRS_Take(Logged))
		AssertEqual(0, Shown.Length, "settings no longer in use are shown to nobody")
		AssertContains(FileRead(Path, "UTF-8"), "priority = 8", "the file itself is written")
	}
	_ORL_With("[rolls]`npriority = 3`n", Body)
}
Test("override save: settings replaced meanwhile are not reported as shown (override-replaced-settings)", _ORS_ReplacedDuringMove)
