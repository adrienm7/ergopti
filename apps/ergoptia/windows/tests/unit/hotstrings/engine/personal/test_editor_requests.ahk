; tests/unit/hotstrings/engine/personal/test_editor_requests.ahk

; ==============================================================================
; MODULE: Personal Hotstring Editor Requests Tests
; DESCRIPTION:
; What the shared editor page asks the Windows host for beyond its data: the
; clipboard text of a new hotstring. The real clipboard is written, marked the
; way a password manager marks it, and read back: a marked content is refused
; before it is read and never travels to the page.
; ==============================================================================

#Requires AutoHotkey v2.0

_HER_ClipboardOfNewEntry() {
	Saved := CB_SaveAll()
	try {
		A_Clipboard := 'He said "hi"'
		Js := _HsEdWeb_NewClipboardJs(Map("max_chars", 50))
		AssertEqual('window.newEntryClipboard({ok:true,text:' . JsonStringLiteral('He said "hi"') . '})', Js)
		AssertContains(_HsEdWeb_NewClipboardJs(Map("max_chars", 3)), "too_long")
		AssertContains(_HsEdWeb_NewClipboardJs(Map()), "bad_request")
		A_Clipboard := ""
		AssertContains(_HsEdWeb_NewClipboardJs(Map("max_chars", 50)), "empty")

		AssertTrue(_CB_WriteTransientText("hunter2"), "the marked payload must be published")
		Reason := ""
		AssertEqual("", CB_ReadForDisplay(&Reason), "a concealed content is never read")
		AssertEqual("concealed", Reason)
		Js := _HsEdWeb_NewClipboardJs(Map("max_chars", 50))
		AssertContains(Js, "concealed")
		AssertFalse(InStr(Js, "hunter2"), "a concealed content never travels to the page")
	} finally CB_RestoreAll(Saved)
}
Test("personal editor: a new hotstring gets the clipboard text, never a password manager's (editor-requests)",
	_HER_ClipboardOfNewEntry)
