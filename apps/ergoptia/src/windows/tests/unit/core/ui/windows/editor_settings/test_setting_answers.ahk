; tests/unit/core/ui/windows/editor_settings/test_setting_answers.ahk

; ==============================================================================
; MODULE: Setting Answer Tests
; DESCRIPTION:
; What the steps after a saved setting answer: a window that is none is not
; closed, a published value is told, and the repeat key needs no preview engine.
; ==============================================================================

#Requires AutoHotkey v2.0
#Include %A_LineFile%\..\..\..\..\..\..\support\core\report_child.ahk

_ESAN_WindowsClosed() {
	Closed := 0
	Lines := []
	LoggerSetTestSink((Line) => Lines.Push(Line))
	try {
		AssertTrue(_EditorDestroyAfterCommit(0, "probe editor") == true, "no window, nothing to close")
		AssertTrue(_EditorDestroyAfterCommit({ Destroy: (This) => Closed += 1 }, "probe editor") == true)
		AssertEqual(0, Lines.Length)
		AssertTrue(_EditorDestroyAfterCommit(5, "probe editor") == false, "any other number is no window")
	} finally LoggerClearTestSink()
	AssertEqual(1, Closed)
	AssertContains(Lines[1], "Could not destroy the probe editor")
}
Test("editor settings: only a real window is closed after a save (editor-setting-answers)", _ESAN_WindowsClosed)

_ESAN_Published() {
	global Features, HSE_RepeatEnabled, HSE_ClickResetsWord
	Saved := [Features, HSE_RepeatEnabled, HSE_ClickResetsWord]
	try {
		Features := Map("hotstrings", Map())
		AssertTrue(_EditorPublishRepeatKey(false) == true)
		AssertTrue(HSE_RepeatEnabled == false && Features["hotstrings"]["repeat_key_enabled"] == false)
		AssertTrue(_EditorPublishWordReset("click_resets_word", false) == true)
		AssertTrue(HSE_ClickResetsWord == false && Features["hotstrings"]["click_resets_word"] == false)
	} finally Features := Saved[1], HSE_RepeatEnabled := Saved[2], HSE_ClickResetsWord := Saved[3]
}
Test("editor settings: a published value is answered for (editor-setting-answers)", _ESAN_Published)

Test("editor settings: the repeat key flips without a preview engine (editor-setting-answers)",
	(*) => AssertChildReport(["repeat key off", "1 0 | menu"],
		TestReportOfChild("fixtures\core\ui\repeat_key_alone_body.ahk")))
