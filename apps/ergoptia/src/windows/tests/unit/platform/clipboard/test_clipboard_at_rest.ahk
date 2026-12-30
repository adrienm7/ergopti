; tests/unit/platform/clipboard/test_clipboard_at_rest.ahk

; ==============================================================================
; MODULE: Clipboard At Rest
; DESCRIPTION:
; The state a driver that just started finds: nothing owned, owed or observed, so
; it may exit at once. Its private formats are registered with Windows at the
; first private text, asked for again after a refusal, and only once after that.
; The child (fixtures/platform_child_clipboard_at_rest.ahk) uses the clipboard of
; the session, so its name here keeps other clipboard tests from running beside it.
; ==============================================================================

#Requires AutoHotkey v2.0

#Include %A_LineFile%\..\..\..\..\support\platform_child.ahk

_CAR_AFreshDriverOwnsNothing() {
	Marks := "ExcludeClipboardContentFromMonitorProcessing"
	PlatformChildExpect("clipboard_at_rest.ahk", "rest",
		"paste 0, driver paste 0, debt 0, may exit 1",
		"unobserved change 0",
		"token 1, ended 1",
		"Clipboard: The transient text publication failed: " . RTrim(OSError(0, , Marks).Message, ".") . ".",
		"refused 0 1 1",
		"made 1 3 4",
		"again 1 0 4")
}
Test("clipboard at rest: a fresh driver owns nothing and registers its private formats once (clipboard-at-rest)",
	_CAR_AFreshDriverOwnsNothing)
