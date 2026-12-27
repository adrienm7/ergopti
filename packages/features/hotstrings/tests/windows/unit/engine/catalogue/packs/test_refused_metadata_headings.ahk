; tests/unit/hotstrings/engine/catalogue/packs/test_refused_metadata_headings.ahk

; ==============================================================================
; MODULE: Refused Headings of a Personal File
; DESCRIPTION:
; A personal file sets the delay or the color of a section under a heading of
; [_meta.sections]. A heading TOML refuses names no section: the settings read
; from the file hold only the sections it really declares.
; ==============================================================================

#Requires AutoHotkey v2.0

_RMH_RefusedHeading() {
	Good := '[_meta.sections.code]`ncolor = "#112233"`n'
	Sections(Text) => PersonalFileAdoptedOwner.Prototype.ReadMetadata.Call({ path: "refused_heading_probe.toml" }, Text).Sections
	AssertExact("#112233", Sections(Good)["code"].Color)
	for Name in ["a" . Chr(9) . "b", "a" . Chr(1) . "b"] {
		Read := Sections(Good . '[_meta.sections."' . Name . '"]`ncolor = "#445566"`n')
		AssertEqual(1, Read.Count, "a control character in a name, case " . A_Index)
		AssertTrue(Read.Has("code"), "the other section keeps its settings")
	}
}
Test("personal files: a heading TOML refuses declares no section (refused-metadata-headings)", _RMH_RefusedHeading)
