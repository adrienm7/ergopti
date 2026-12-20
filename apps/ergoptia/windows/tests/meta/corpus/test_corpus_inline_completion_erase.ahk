; tests/meta/corpus/test_corpus_inline_completion_erase.ahk

; ==============================================================================
; MODULE: Inline Completion Erase Vectors (Windows)
; DESCRIPTION:
; Replays _shared/tests/corpus/hotstrings/inline_completion_erase_vectors.json,
; the Backspace count of a field that may hold a browser's inline completion,
; through HSE_InlineCompletionBackspaces. The macOS expander replays the same
; file, so an address bar loses the whole trigger on both drivers.
; ==============================================================================

#Requires AutoHotkey v2.0





; =========================
; =========================
; ======= 1/ Replay =======
; =========================
; =========================

; The text a browser field keeps after Backspaces: the first clears a selection.
_CICE_Left(Typed, Selected, Backspaces) {
	Text := Typed
	loop Backspaces {
		if Selected != ""
			Selected := ""
		else if Text != ""
			Text := SubStr(Text, 1, StrLen(Text) - _TextTailCodeUnits(Text, 1))
	}
	return Text
}

_CICE_VectorsEraseTheWholeTrigger() {
	Corpus := JsonParse(FileRead(A_ScriptDir
		. "\..\..\_shared\tests\corpus\hotstrings\inline_completion_erase_vectors.json", "UTF-8"))
	AssertTrue(Corpus["vectors"].Length >= 5, "the corpus lists its vectors")
	for Vector in Corpus["vectors"] {
		Backspaces := HSE_InlineCompletionBackspaces(Vector["erase"], _TextCodepointLength(Vector["selected"]))
		AssertEqual(Vector["backspaces"], Backspaces, Vector["name"])
		AssertEqual(Vector["left"], _CICE_Left(Vector["typed"], Vector["selected"], Backspaces),
			Vector["name"] . ": what is left")
	}
}
Test("hotstrings: the inline completion vectors erase the whole trigger (inline-completion-erase)",
	_CICE_VectorsEraseTheWholeTrigger)

_CICE_HostsAskedAsDecided() {
	for Row in [["chrome.exe", "Chrome_WidgetWin_1", 3, true], ["MSEdge.exe", "Chrome_WidgetWin_1", 1, true],
			["firefox.exe", "MozillaWindowClass", 2, true], ["brave.exe", "Chrome_WidgetWin_1", 4, true],
			["chrome.exe", "Chrome_RenderWidgetHostHWND", 3, false], ["chrome.exe", "Chrome_WidgetWin_1", 0, false],
			["notepad.exe", "Edit", 3, false], ["Code.exe", "Chrome_WidgetWin_1", 3, false]]
		AssertEqual(Row[4], HSE_InlineCompletionHostAsks(Row[1], Row[2], Row[3]),
			Row[1] . " / " . Row[2] . " / " . Row[3])
}
Test("hotstrings: only a browser's own field is asked for its inline completion (inline-completion-erase)",
	_CICE_HostsAskedAsDecided)
