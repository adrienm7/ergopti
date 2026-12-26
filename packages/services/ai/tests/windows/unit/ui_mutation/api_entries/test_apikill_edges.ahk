; tests/unit/ai/ui_mutation/api_entries/test_apikill_edges.ahk

; ==============================================================================
; MODULE: API Entries Mutation Tests: remaining edges
; DESCRIPTION:
; A private source whose file cannot be read is refused at once and quietly, and
; an id that matches no entry never passes for the one it looks up.
; ==============================================================================

#Requires AutoHotkey v2.0
#Include ..\..\ui_mutation\api_entries\api_entries_support.ahk





; =====================================
; =====================================
; ======= 1/ Unreadable Sources =======
; =====================================
; =====================================

; Fails the read of one private file; the other one reads as in production.
_APIKILL_UnreadableSnapshot(FileKey, World) {
	Read := LLM_Menu_ApiPrivateSourceOwner.Prototype.GetOwnPropDesc("_Snapshot").Call
	Failed := FileKey == "config" ? World.ConfigPath : World.ApiPath
	Reads := []
	World.Owner.DefineProp("_Snapshot", {Call: (Self, Path) => (Reads.Push(Path), Path == Failed ? false : Read(Self, Path))})
	try {
		Lines := _APIENT_Lines(() => AssertEqual(false, World.Owner.Capture(), "no receipt without the " . FileKey . " file"))
		AssertEqual(FileKey == "config" ? 1 : 2, Reads.Length, "nothing is read after the failed file")
		AssertEqual(0, _APIENT_CountLines(Lines, "Private API source acquisition was refused."),
			"a failed read is refused before anything is decoded")
	} finally World.Owner.DeleteProp("_Snapshot")
	AssertTrue(World.Owner.Capture() is LLM_Menu_ApiPrivateSourceReceipt, "the files were whole")
}
_APIKILL_WithUnreadable(FileKey) {
	_LSP_WithWorld(_APIKILL_UnreadableSnapshot.Bind(FileKey))
}

Test("apikill source: an unreadable config file is refused at once", _APIKILL_WithUnreadable.Bind("config"))
Test("apikill source: an unreadable api file is refused at once", _APIKILL_WithUnreadable.Bind("api"))





; ==============================
; ==============================
; ======= 2/ Id Matching =======
; ==============================
; ==============================

_APIKILL_IdlessEntries() {
	for Id in ["a", "mutated"]
		AssertEqual(0, _LLM_Menu_ApiEntryIdCount([Map()], Id), "an entry without an id is not " . Id)
	AssertEqual("a", _LLM_Menu_ResolveApiEntryId([Map("Id", "a")], "mutated"), "an unknown request takes the first entry")
}
Test("apikill ids: an absent id matches nothing", _APIKILL_IdlessEntries)
