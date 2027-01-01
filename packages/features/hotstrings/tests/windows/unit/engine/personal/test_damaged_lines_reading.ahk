; tests/unit/hotstrings/engine/personal/test_damaged_lines_reading.ahk

; ==============================================================================
; MODULE: How a Damaged Hotstring File Is Read
; DESCRIPTION:
; Which lines of a file are left out when the damage is at its edges or only shows once
; the whole is read, how much is read for it, and what is kept of the last readings: a
; file damaged throughout must not make the start of the driver slow.
; ==============================================================================

#Requires AutoHotkey v2.0

; A file emptied has no damaged line any more: the same damage later is new.
_DLR_Emptied() {
	Body(Told, Logged) {
		Path := "C:\mine\words.toml"
		for Text in [_DLT_Text(), "", _DLT_Text()]
			AssertExact(StrReplace(Text, _DLT_DAMAGED, ""), HotstringReadableSource.TextOf(Path, Text))
		AssertEqual(2, Told.Length, "told again after the file was emptied")
	}
	_DLT_Told(Body)
}
Test("damaged lines: a file damaged again after it was emptied is told again (damaged-lines-emptied)", _DLR_Emptied)

; A notice the system refuses told the user nothing: the next load tries again, and stops
; once it is shown.
_DLR_NoticeRefused() {
	Answers := [false, false, true], Sent := []
	Body(Told, Logged) {
		Send(Message, Options) => (Sent.Push(Message), Answers.RemoveAt(1))
		Loads() {
			for Expected in [1, 2, 3, 3] {
				HotstringReadableSource.TextOf("C:\mine\words.toml", _DLT_Text())
				AssertEqual(Expected, Sent.Length, "load " . A_Index)
			}
		}
		_HUI_With([[NotifierSend, Send]], Loads)
	}
	_DLT_Told(Body)
}
Test("damaged lines: a notice the system refuses is sent again at the next load (damaged-notice-refused)", _DLR_NoticeRefused)
