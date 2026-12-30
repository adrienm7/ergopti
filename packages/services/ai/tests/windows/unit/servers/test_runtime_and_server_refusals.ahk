; packages/services/ai/tests/windows/unit/servers/test_runtime_and_server_refusals.ahk

; ==============================================================================
; MODULE: Runtime And Local Server Refusals (Windows)
; DESCRIPTION:
; Three small refusals around the local servers: a receipt that cannot be read while a
; runtime is stopped, a link met while Ergopti's Ollama is removed, and the row named
; when several rows of one address repeat a fingerprint.
;
; ROOT CAUSE ENCODED:
; A link taken for a plain file lets a recursive delete leave the folder Ergopti owns,
; and a message that names another row on each system sends the reader to the wrong one.
; ==============================================================================

#Requires AutoHotkey v2.0





_LWRF_UnreadableReceipt() {
	W := _LORR_Started((W) => W.Observation := OSError("unreadable"))
	try {
		Record := W.Owner.Record
		AssertEqual(false, W.Owner._CaptureRetirementReceipt(Record, W.Task), "an unreadable receipt captures nothing")
		AssertEqual("retirement receipt: OSError: unreadable", _LORO_Join(W.Errors, "|"), "which is reported once")
		AssertEqual("", Record["ready_file_identity"], "no file is named to clean up")
		AssertEqual("", Record["ready_image_sha256"])
		AssertEqual(true, W.Owner.Stop(), "and the runtime still stops")
	} finally W.Close()
}
Test("owned runtime receipts: an unreadable receipt captures no cleanup authority", _LWRF_UnreadableReceipt)

; A link whose archive attribute was cleared has no other attribute than its own.
_LWRF_LinkAttributes() {
	for Attributes in ["L", "DL", "AL", "RASHDL"]
		AssertEqual(true, _LLM_OllamaUninstallIsLink(Attributes) ? true : false, Attributes . " is a link")
	for Attributes in ["", "A", "D", "RASHNDOCT"]
		AssertEqual(false, _LLM_OllamaUninstallIsLink(Attributes) ? true : false, "<" . Attributes . "> is no link")
}
Test("managed Ollama uninstall: a link is known whatever its other attributes", _LWRF_LinkAttributes)

_LWRF_CapitalFirst() {
	; Capitals come before small letters, as on the other systems.
	for Ids in [["a", "B", "c"], ["c", "B", "a"], ["B", "a", "c"]] {
		Errors := _LSFO_Parse(Ids)["errors"]
		AssertEqual(2, Errors.Length, "order " . A_Index)
		AssertEqual("a.fingerprint repeats the one of B", Errors[1], "order " . A_Index)
		AssertEqual("c.fingerprint repeats the one of B", Errors[2], "order " . A_Index)
	}
}
Test("local server fingerprint: the row named first follows the character codes", _LWRF_CapitalFirst)
