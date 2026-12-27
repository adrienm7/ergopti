; tests/unit/hotstrings/ui/test_config_window_called_off.ahk

; ==============================================================================
; MODULE: Hotstring Settings Window Called Off
; DESCRIPTION:
; The settings window called off while it opens: before its window exists, or
; when its page is about to be prepared. The opening stops there without a
; window and without an error. The window and the browser are the doubles of
; test_editor_openings.ahk.
; ==============================================================================

#Requires AutoHotkey v2.0

; Called off by its session alone: there is no window to name yet.
_CWC_BeforeItsWindow() {
	for StopAt in ["texts", "categories", "groups"] {
		Moment := StopAt, Stopped := ""
		Desk := _EDO_Desk(Moment, () => Stopped := _HCWWeb_Reset(_HCWWeb_SessionEpoch))
		_CWM_With(Desk, Body)
		Body(Desk, Editor) {
			AssertTrue(Editor.Open.Call() == true, "called off is no failure")
			AssertTrue(Stopped == true, "called off at the " . Moment)
			AssertEqual(0, Desk.Windows.Length, "no window is shown afterwards: " . Desk.Text())
			AssertEqual("00000", Editor.Held.Call())
		}
	}
}
Test("settings window: called off before its window exists, it shows none (settings-window-called-off)", _CWC_BeforeItsWindow)

; The user closes it as its folder is mapped, and the words cannot be read.
_CWC_WordsUnreadable() {
	Fails(*) {
		throw Error("no words")
	}
	_CWM_With(_EDO_Desk("mapping", () => _HCWWeb_Close()), Body, [ReadingPrefs_SeedScript, Fails])
	Body(Desk, Editor) {
		AssertExact("1", _EXP_Answer(() => Editor.Open.Call()), "a closed window has no error to tell")
		AssertTrue(InStr(Desk.Text(), "destroyed") > 0)
		AssertEqual("00000", Editor.Held.Call())
	}
}
Test("settings window: closed before its words are read, it cannot fail on them (settings-window-called-off)", _CWC_WordsUnreadable)
