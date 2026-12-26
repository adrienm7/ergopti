; tests/unit/layouts/engine/keylayout/test_catalogue_edges_behaviour.ahk

; ==============================================================================
; MODULE: Catalogue Edge Behaviour
; DESCRIPTION:
; What a caller is told when the shipped index is unusable, when an id or an
; uninstall is refused, and when a copy goes but its record cannot follow.
; ==============================================================================

#Requires AutoHotkey v2.0





_CEB_UnusableShippedIndex(Dir) {
	global _StaticDir
	Saved := _StaticDir
	try {
		_StaticDir := Dir . "static"
		Answer := "unset"
		Lines := _CRB_Logged(() => (Answer := LayoutCatalogue_BundledIndex()))
		AssertEqual(0, Answer, "no index stands for an unusable one")
		AssertTrue(_CRB_HasLine(Lines, "shipped with the driver is unusable"), "the reason is logged")
	} finally _StaticDir := Saved
}
Test("layout catalogue edges: a missing shipped index is reported, not raised", () => _CRB_WithDir(_CEB_UnusableShippedIndex))

_CEB_Refusals(Dir) {
	Calls := []
	LayoutCatalogue_InstallLocal(0, Dir, "<keyboard/>", _CRB_Recorder(Calls))
	AssertContains(Calls[1][3], "is not a layout id")
	Unknown := LayoutCatalogue_Uninstall("absent", Dir)
	AssertContains(Unknown["detail"], "'absent' was not installed here")
	Outcome := []
	_LayoutCatalogueOnInstallIndex("a", Dir, 0, 0, "", _CRB_Recorder(Outcome), Map("index", 0, "error", 0))
	AssertEqual("", Outcome[1][4], "an unexplained failure claims no network kind")
}
Test("layout catalogue edges: a refusal names what was refused", () => _CRB_WithDir(_CEB_Refusals))

_CEB_UnrecordedRemoval(Dir) {
	global LAYOUT_REGISTRY_PARTIAL_SUFFIX
	LayoutCatalogue_WriteInstalled(Dir, Map("a", _CRB_Entry("a")))
	_CRB_Write(Dir . "a.keylayout", "x")
	; The record cannot be replaced while its sibling name is a folder.
	DirCreate(Dir . "installed.json" . LAYOUT_REGISTRY_PARTIAL_SUFFIX)
	Result := LayoutCatalogue_Uninstall("a", Dir)
	AssertFalse(Result["ok"], "a removal that is not recorded is a failure")
	AssertEqual("record_failed", Result["code"])
	AssertContains(Result["detail"], "installed.json")
	AssertFalse(FileExist(Dir . "a.keylayout"))
	AssertEqual(0, LayoutCatalogue_Busy(), "the slot is free again")
}
Test("layout catalogue edges: a copy removed without its record is reported", () => _CRB_WithDir(_CEB_UnrecordedRemoval))
