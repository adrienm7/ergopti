; tests/unit/hotstrings/engine/personal/test_editor_requests.ahk

; ==============================================================================
; MODULE: Personal Hotstring Editor Requests Tests
; DESCRIPTION:
; What the shared editor page asks the Windows host for beyond its data: the
; clipboard text of a new hotstring, and an export saved where the user chooses.
; The real clipboard is written, marked the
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
		AssertContains(_HsEdWeb_NewClipboardJs(Map()), "invalid_request")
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

_HER_Export() {
	Path := A_Temp . "\hotstring_export_" . A_ScriptHwnd . "_" . A_TickCount . ".json"
	Proposed := []
	Pick(Answer) => (Name) => (Proposed.Push(Name), Answer)
	File := Map("name", '..\Tra:vail?.json', "content", '{"é★": 1}`n')
	try {
		Js := _HsEdWeb_ExportFileJs(File, Pick(Path))
		AssertEqual("window.exportResult({ok:true,path:" . JsonStringLiteral(Path) . "})", Js)
		AssertEqual('{"é★": 1}`n', FileRead(Path, "UTF-8"), "the page's text is written as it is")
		AssertEqual("__Tra_vail_.json", Proposed[1], "the proposed name never names a folder")
	} finally {
		if FileExist(Path)
			FileDelete(Path)
	}
	AssertContains(_HsEdWeb_ExportFileJs(File, Pick("")), "cancelled")
	Asked := Proposed.Length
	AssertContains(_HsEdWeb_ExportFileJs(Map("name", "a.json"), Pick(Path)), "invalid_request")
	AssertEqual(Asked, Proposed.Length, "no dialog opens for a refused request")
	AssertContains(_HsEdWeb_ExportFileJs(File, Pick(A_Temp . "\no-such-folder-" . A_TickCount . "\a.json")),
		"save_failed")
}
Test("personal editor: an export is written where the user chose, or says why not (editor-requests)", _HER_Export)

_HER_Store() {
	AssertTrue(RegExMatch(_HsEdWeb_StorePath(), "\.editor\.json$"), "no engine loads a JSON file beside the TOML")
	Path := A_Temp . "\hotstring_store_" . A_ScriptHwnd . "_" . A_TickCount . ".json"
	try {
		AssertEqual('window.editorStore({ok:true,content:""})', _HsEdWeb_StoreReadJs(Path), "a file that does not exist yet")
		Text := '{"é": "★"}`n'
		AssertTrue(_HsEdWeb_StoreWrite(Map("content", Text), Path))
		AssertTrue(_HsEdWeb_StoreWrite(Map("content", Text . Text), Path), "a second write replaces the first")
		AssertEqual("window.editorStore({ok:true,content:" . JsonStringLiteral(Text . Text) . "})", _HsEdWeb_StoreReadJs(Path))
		AssertFalse(_HsEdWeb_StoreWrite(Map("content", ""), Path), "an empty text never replaces the file")
		AssertFalse(_HsEdWeb_StoreWrite(Map(), Path))
		AssertEqual(Text . Text, FileRead(Path, "UTF-8"))
	} finally {
		if FileExist(Path)
			FileDelete(Path)
	}
	AssertContains(_HsEdWeb_StoreReadJs(A_Temp), "unreadable", "a path that cannot be read is not an empty file")
}
Test("personal editor: drafts and versions live in their own file (editor-requests)", _HER_Store)
