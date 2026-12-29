; tests/unit/layouts/layout_manager/test_export_input_and_packs_behaviour.ahk

; ==============================================================================
; MODULE: Export Input And Pack Refresh Behavior Tests
; DESCRIPTION:
; The private file an export step reads (layout_manager/editor_window.ahk) and
; the answer of a live pack change (layout_manager/init.ahk).
; ==============================================================================

#Requires AutoHotkey v2.0

#Include ..\engine\keylayout\custody_behaviour_support.ahk





; Wine cannot keep a folder's private access list, so the private write is
; stood in for and what it is asked to keep is checked.
_LEI_Input() {
	Asked := []
	Stand(Real, Parent, Folder, Leaf, Content) {
		Asked.Push([Parent, Folder, Leaf, Content])
		return "kept path " . Asked.Length
	}
	Text := '{"step":"export"}'
	_RGC_Hooked(FSWritePrivateRetained, Stand,
		() => AssertEqual("kept path 1", _LayEdWin_WriteExportInput(Text), "the step reads the file that was kept"))
	AssertEqual(1, Asked.Length)
	AssertEqual(A_Temp, Asked[1][1], "under the temporary folder")
	AssertTrue(RegExMatch(Asked[1][2], "D)^ergopti_lua_export_\d+_\d+$") > 0, "one folder per step: " . Asked[1][2])
	AssertEqual("input.json", Asked[1][3])
	AssertEqual(Text, Asked[1][4])
}
Test("layout editor export: the step's input is a private file of its own", _LEI_Input)

_LEI_BoundPacks() {
	global _HotstringBoundSources
	Had := IsSet(_HotstringBoundSources), Saved := Had ? _HotstringBoundSources : 0
	_HotstringBoundSources := Map("magickey", Map("path", "bound.toml", "sections", Map(), "extension", "bound"))
	try {
		Applied := _LayMgrWeb_ApplyPacks([])
		AssertTrue(Applied is Integer && Applied == 0, "packs that change a bundled category need a boot")
	} finally _HotstringBoundSources := Had ? Saved : unset
}
Test("layout manager: a pack change a boot alone can apply is answered as not applied", _LEI_BoundPacks)
