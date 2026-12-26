; tests/unit/ai/servers/managed/test_managed_race_edges.ahk

; ==============================================================================
; MODULE: Managed Ollama Races (Windows)
; DESCRIPTION:
; What the managed runtime keeps and removes when something moves under it: a
; step asked for between a receipt and its callback, a file gone while the
; uninstall reads the folder.
;
; ROOT CAUSE ENCODED:
; A timer that asks for a step at that moment cleared the receipt its callback was
; about to read. The uninstall asked each path again for its attributes, so a log
; or a partial download that vanished meanwhile stopped it with nothing removed.
; ==============================================================================

#Requires AutoHotkey v2.0





; ==============================
; ==============================
; ======= 1/ File Helper =======
; ==============================
; ==============================

_MRE_ReceiptKept() {
	Rig := _NBF_Rig()
	try {
		Rig.Launch(), Rig.Answer()
		Receipt := Map("ok", true)
		Rig.Flow.LastReceipt := Receipt
		Rig.Flow.Files := {HasOwner: (*) => true, Run: (*) => true}
		Rig.Flow._Run("cleanup_partial", Map(), (*) => 0)
		AssertTrue(Rig.Flow.LastReceipt == Receipt, "a helper still busy keeps the receipt its callback will read")
		Rig.Flow.Files := {HasOwner: (*) => false, Run: (*) => true}
		Rig.Flow._Run("cleanup_partial", Map(), (*) => 0)
		AssertEqual(0, Rig.Flow.LastReceipt, "a free one starts without the receipt of the step before")
	} finally Rig.Close()
}
Test("managed races: a step asked for before a callback keeps its receipt (managed-receipt-race)", _MRE_ReceiptKept)





; ============================
; ============================
; ======= 2/ Uninstall =======
; ============================
; ============================

_MRE_VanishedFile() {
	Root := _OllamaUninstallScratchRoot(), Answers := []
	try {
		; Asked again, a path that vanished since the folder was read answers with an error.
		_LTSO_With([[FileGetAttrib, (Self, Path) => Path == Root ? "D" : _NFS_Throw("(2) The system cannot find the file specified.")]],
			() => _LLM_OllamaUninstallRemoveFiles(true, (Ok) => Answers.Push(Ok), Root))
		AssertEqual(1, Answers.Length)
		AssertEqual(true, Answers[1], "the uninstall goes on")
		AssertFalse(DirExist(Root), "and removes the rest")
	} finally {
		if DirExist(Root)
			DirDelete(Root, true)
	}
}
Test("managed races: a file gone while the folder is read does not stop the uninstall (uninstall-vanished-file)", _MRE_VanishedFile)
