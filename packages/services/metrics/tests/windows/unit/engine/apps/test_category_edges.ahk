; tests/unit/metrics/engine/apps/test_category_edges.ahk

; ==============================================================================
; MODULE: App Category Edge Tests
; DESCRIPTION:
; Which statistics the store belongs to when nobody names them, and the order of
; applications whose names differ only by their capitals.
; ==============================================================================

#Requires AutoHotkey v2.0

#Include %A_ScriptDir%/support/metrics/category_home.ahk

_KCE_OwnFolder(Home) {
	AssertTrue(KL_AppCat_InitWithIo(Home.Root))
	AssertEqual(Home.Root, KLAppCat.metrics_root, "the statistics are those beside the store")
}
Test("App category edges: a store opened alone belongs to its own folder (category-edges)",
	CategoryHome_Run.Bind(_KCE_OwnFolder))

; A name that moved at each writing would change the file without any edit.
_KCE_SameNames() {
	for Given in ["b.exe B.exe", "B.exe b.exe"] {
		Text := "a.exe"
		for Name in KL_SortArray(StrSplit(Given . " a.exe", " "))
			Text .= A_Index > 1 ? " " . Name : ""
		AssertTrue(Text == "a.exe " . Given, "found: " . Text)
	}
}
Test("App category edges: names that differ only by their capitals keep their order (category-edges)", _KCE_SameNames)

; Plays Interrupt once, just after the page agreed to an edit and the store was found free:
; what another thread does when it comes in before the edit takes the store.
_KCE_EditWith(Home, Interrupt) {
	AssertTrue(KL_AppCat_Init(Home.Root))
	Snapshot := KL_AppCat_EditorSnapshot("mine.exe", Home.Root), Before := FileRead(Home.Path, "UTF-8")
	Held := {Value: KLAppCat.write_owner, Agreed: false, Played: false}
	Look(This) {
		Seen := Held.Value
		if Held.Agreed && !Held.Played {
			Held.Played := true
			Interrupt.Call()
		}
		return Seen
	}
	KLAppCat.DefineProp("write_owner", {Get: Look, Set: (This, Value) => Held.Value := Value})
	try Done := KL_AppCat_CommitEdit(Snapshot, "productive", 1, () => Held.Agreed := true, () => true)
	finally KLAppCat.DefineProp("write_owner", {Value: Held.Value})
	AssertTrue(Held.Played, "the other thread came in")
	AssertTrue(Done is Integer && Done == 0, "the edit is refused")
	AssertTrue(FileRead(Home.Path, "UTF-8") == Before, "the file is as it was")
	AssertFalse(KLAppCat.categories.Has("mine.exe"))
	AssertEqual(0, CategoryHome_Logged(Home, "did not commit"), "a store taken by another one is no failure")
}

_KCE_StoreTaken(Home) {
	Other := 0
	_KCE_EditWith(Home, () => Other := _KL_AppCat_AcquireWrite())
	AssertTrue(IsObject(Other) && KLAppCat.write_owner == Other, "the other writer keeps the store")
}
Test("App category edges: an edit gives way to a writer that took the store first (category-edges)",
	CategoryHome_Run.Bind(_KCE_StoreTaken))

_KCE_StoreReadAgain(Home) {
	_KCE_EditWith(Home, () => AssertTrue(KL_AppCat_Reload()))
	AssertFalse(IsObject(KLAppCat.write_owner), "the store is free again")
}
Test("App category edges: an edit made on what was read before a reload is refused (category-edges)",
	CategoryHome_Run.Bind(_KCE_StoreReadAgain))

_KCE_PageRefusal(Home) {
	AssertTrue(KL_AppCat_Init(Home.Root))
	Snapshot := KL_AppCat_EditorSnapshot("mine.exe", Home.Root), Asked := 0
	AssertFalse(KL_AppCat_CommitEdit(Snapshot, "productive", 1, () => ++Asked > 1, () => true))
	AssertEqual(1, Asked, "a page that refused is not asked again")
	AssertFalse(KLAppCat.categories.Has("mine.exe"))
	AssertTrue(KL_AppCat_CommitEdit(Snapshot, "productive", 1, () => true, () => true), "the same edit, agreed to")
	AssertEqual("productive", KL_AppCat_Get("mine.exe"))
}
Test("App category edges: one refusal of the page ends an edit (category-edges)",
	CategoryHome_Run.Bind(_KCE_PageRefusal))
