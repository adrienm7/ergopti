; tests/unit/shortcuts/engine/workflows/test_editor_host_unread_import.ahk

; ==============================================================================
; MODULE: User Workflows Editor Unread Import (Windows)
; DESCRIPTION:
; An import of a file that could not be read gives the decoder no text: the
; decode tally of the JSON engine counts none, and the page is told the file is
; no document.
; ==============================================================================

#Requires AutoHotkey v2.0




; ============================================
; ============================================
; ======= 1/ Decode cost =====================
; ============================================
; ============================================

; Imports the picked file and answers the code units the decoder was given.
; Critical keeps a timer's own decoding out of the count.
_R1I_DecodedUnits(T) {
	Previous := Critical("On")
	try {
		Before := JsonDecodeTally()["document_units"]
		T.Host.Import()
		return JsonDecodeTally()["document_units"] - Before
	} finally Critical(Previous)
}

_R1I_Unread() {
	T := _A5H_Host(0, Map("path", "C:\import.json", "text", 0))
	AssertEqual(0, _R1I_DecodedUnits(T), "nothing of an unread file is decoded")
	_A5H_AssertRefusal(_A5H_Only(T, "onImported"), "not_object", "/")
	; The same count sees the text of a file that was read.
	T := _A5H_Host(0, Map("path", "C:\import.json", "text", "[1]"))
	AssertEqual(3, _R1I_DecodedUnits(T))
}
Test("workflows editor: an unread import gives the decoder no text (r1-import)", _R1I_Unread)
