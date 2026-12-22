; tests/unit/hotstrings/engine/catalogue/test_caret_word.ahk

; ==============================================================================
; MODULE: Word at the Caret Tests (Windows)
; DESCRIPTION:
; Replays the corpus the macOS and Linux suites replay
; (_shared/tests/corpus/hotstrings/caret_word_vectors.json), reads the probe
; worker's payload over a scripted text range, and finds the field VS Code writes
; beside a copied line in a real clipboard format.
; ==============================================================================

#Requires AutoHotkey v2.0

_CWT_Vectors() {
	global _SharedDir
	Vectors := JsonParse(FileRead(_SharedDir . "\tests\corpus\hotstrings\caret_word_vectors.json", "UTF-8"))["vectors"]
	AssertTrue(Vectors.Length > 20, "the corpus is read")
	for Vector in Vectors {
		Sides := StrSplit(Vector["text"], "|")
		Word := CaretWord_Find(Map("before", Sides[1], "after", Sides[2],
			"cut_before", Vector.Get("cut_before", false), "cut_after", Vector.Get("cut_after", false)))
		AssertEqual(Vector["word"] is String ? Vector["word"] : "", Word, Vector["id"])
	}
	AssertEqual("", CaretWord_Find(Map("before", "", "after", "", "cut_before", false, "cut_after", false)))
}
Test("word at the caret: the shared vectors", _CWT_Vectors)

; A text range over a string, with the calls the worker makes.
class _CWT_Range {
	__New(Text, First, Last) {
		this.Text := Text, this.First := First, this.Last := Last
	}
	Clone() => _CWT_Range(this.Text, this.First, this.Last)
	GetText(Limit) => SubStr(this.Text, this.First + 1, Limit < 0 ? this.Last - this.First : Min(Limit, this.Last - this.First))
	MoveEndpointByUnit(Endpoint, Unit, Count) {
		Was := Endpoint ? this.Last : this.First
		Now := Max(0, Min(StrLen(this.Text), Was + Count))
		Endpoint ? this.Last := Now : this.First := Now
		return Now - Was
	}
}

_CWT_Read(Text, First, Last, Options := {}) {
	Names := {TextPatternRangeEndpoint: {Start: 0, End: 1}, TextUnit: {Character: 0}, Property: {IsPassword: 1}}
	Element := {IsTextPatternAvailable: !Options.HasOwnProp("NoPattern")}
	Element.DefineProp("GetCurrentPropertyValue", {Call: (*) => Options.HasOwnProp("Password")})
	Element.DefineProp("GetPattern", {Call: (*) => {GetSelection: (*) => Options.HasOwnProp("NoRange") ? [] : [_CWT_Range(Text, First, Last)]}})
	return UIASW_WorkerCaretText(Element, 5, Names)
}

_CWT_Worker() {
	Field := UIASW_ParseCaretText(_CWT_Read("one`ntwo three four", 9, 9))
	AssertFalse(Field["selected"])
	AssertEqual("two t", Field["before"])
	AssertEqual("hree ", Field["after"])
	AssertTrue(Field["cut_before"] && Field["cut_after"], "more text exists on both sides")
	Field := UIASW_ParseCaretText(_CWT_Read("ab", 2, 2))
	AssertEqual("ab", Field["before"])
	AssertEqual("", Field["after"])
	AssertFalse(Field["cut_before"] || Field["cut_after"], "the whole text was read")
	AssertTrue(UIASW_ParseCaretText(_CWT_Read("ab", 0, 1))["selected"])
	AssertFalse(InStr(_CWT_Read("secret", 0, 6), "secret"), "a selected text is not sent")
	for Options in [{Password: true}, {NoPattern: true}, {NoRange: true}]
		AssertEqual("", _CWT_Read("secret", 3, 3, Options))
	for Payload in ["", "caret", "caret`n0`n0`n9`nab", "caret`n2`n0`n1`nab"]
		AssertEqual(0, UIASW_ParseCaretText(Payload), "a malformed payload is refused")
}
Test("word at the caret: the probe worker's text", _CWT_Worker)

; Puts a pickled Chromium record on the real clipboard.
_CWT_PutChromiumData(Text) {
	Format := DllCall("User32\RegisterClipboardFormatW", "Str", "Chromium Web Custom MIME Data Format", "UInt")
	Name := "vscode-editor-data"
	Size := 16 + 2 * StrLen(Name) + 4 + 2 * StrLen(Text) + 2
	Handle := DllCall("Kernel32\GlobalAlloc", "UInt", 0x42, "UPtr", Size, "Ptr")
	Pointer := DllCall("Kernel32\GlobalLock", "Ptr", Handle, "Ptr")
	NumPut("UInt", Size, "UInt", 1, "UInt", StrLen(Name), Pointer)
	StrPut(Name, Pointer + 12, "UTF-16")
	At := 12 + 2 * StrLen(Name)
	NumPut("UInt", StrLen(Text), Pointer + At)
	StrPut(Text, Pointer + At + 4, "UTF-16")
	DllCall("Kernel32\GlobalUnlock", "Ptr", Handle)
	AssertTrue(DllCall("User32\OpenClipboard", "Ptr", A_ScriptHwnd, "Int"))
	DllCall("User32\EmptyClipboard")
	DllCall("User32\SetClipboardData", "UInt", Format, "Ptr", Handle, "Ptr")
	DllCall("User32\CloseClipboard")
}

_CWT_CopyWithoutSelection() {
	Saved := ClipboardAll()
	try {
		_CWT_PutChromiumData('{"version":1,"isFromEmptySelection":true,"mode":"plaintext"}')
		AssertFalse(_HSES_IsSelectionCopy(), "a line copied without a selection")
		_CWT_PutChromiumData('{"version":1,"isFromEmptySelection":false,"mode":"plaintext"}')
		AssertTrue(_HSES_IsSelectionCopy())
		A_Clipboard := '"isFromEmptySelection":true'
		AssertTrue(_HSES_IsSelectionCopy(), "a text that says so is a text")
	} finally A_Clipboard := Saved
}
Test("word at the caret: a line VS Code copied without a selection is no selection", _CWT_CopyWithoutSelection)
