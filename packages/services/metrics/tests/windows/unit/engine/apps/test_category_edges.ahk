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
