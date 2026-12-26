; tests/unit/hotstrings/engine/catalogue/sections/test_names_near_meta.ahk

; ==============================================================================
; MODULE: Section Names That Look Like Settings
; DESCRIPTION:
; [_meta] and its tables describe a file. A section of the user's may hold the
; same letters anywhere in its name: it is a section like any other.
; ==============================================================================

#Requires AutoHotkey v2.0





; ========================
; ========================
; ======= 1/ Names =======
; ========================
; ========================

_NNM_Tables() {
	for Name, Expected in Map("_meta", true, "_META", true, "_meta.sections", true, "_meta.sections.a", true, "", false, "a", false,
		"a_meta.b", false, "my_meta", false, "_metal", false, "_meta-x", false, "x._meta.y", false)
		AssertTrue(TomlIsMetaTable(Name) == Expected, Name)
}
Test("section names: only the tables of [_meta] are settings (section-names-near-meta)", _NNM_Tables)

_NNM_Loaded() {
	Fixture := _PFC_Fixture()
	try {
		Fixture.content := '[["a_meta.b"]]`n"abcd" = "first"`n[_meta]`ndescription = "x"`n[_meta.sections]`nlive = "y"`n'
		Assert(FSWriteDurable(Fixture.file, Fixture.content))
		PersonalFileControls.Refresh()
		Owner := PersonalFileControls.ForPath(Fixture.file)
		AssertEqual("a_meta.b=1", _PIF_Text(Owner.counts), "the menu counts it")
		AssertEqual(1, LoadExtTomlFile(Fixture.file, "a__b", "", Fixture.descriptor, Owner), "the driver types it")
		Index := Map(), Triggers := Map()
		PersonalFileControls.BuildPreview(Index, Triggers)
		AssertTrue(Triggers.Has("abcd"), "and its suggestion shows")
		AssertEqual("a_meta.b=1", StrReplace(_PIF_Text(TomlCountSectionEntries("[[a_meta.b]]`n" . _PSV_Line("x") . "`n[_meta]`n" . _PSV_Line("y"))), "_meta=0 "))
	} finally _PFC_Cleanup(Fixture)
}
Test("section names: a section whose name holds _meta is loaded, counted and suggested (section-names-near-meta)", _NNM_Loaded)
