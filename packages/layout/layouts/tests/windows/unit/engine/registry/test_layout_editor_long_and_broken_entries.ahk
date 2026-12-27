; packages/layout/layouts/tests/windows/unit/engine/registry/test_layout_editor_long_and_broken_entries.ahk

; ==============================================================================
; MODULE: The Studio With Long or Damaged Hotstrings
; DESCRIPTION:
; The Studio shows what the driver loads: a long hotstring of an adopted file is
; in, and one that TOML refuses is out, as in the loader. It once stopped the
; Studio from reading any hotstring.
; ==============================================================================

#Requires AutoHotkey v2.0





; ================================
; ================================
; ======= 1/ Adopted files =======
; ================================
; ================================

_LELB_Read(Content) {
	global _ReadPersonalTomlCache, HSE_CascadeMaxArrows
	Saved := [_ReadPersonalTomlCache, PersonalFileControls.owners, HSE_CascadeMaxArrows]
	HSE_CascadeMaxArrows := 4
	_ReadPersonalTomlCache := Map("sections_order", [], "sections", Map())
	PersonalFileControls.owners := Map("ext:pack", { parsedContent: Content, counts: Map("one", 3),
		Enabled: (Self, Section) => true, Resolve: (Self, Section) => { Priority: 7 } })
	Shown := ""
	try {
		for Entry in LayoutEditorWindow_ReadHotstrings([])["personal"]
			Shown .= Entry["trigger"] . "=" . (StrLen(Entry["output"]) > 9 ? StrLen(Entry["output"]) : Entry["output"]) . " "
	} finally _ReadPersonalTomlCache := Saved[1], PersonalFileControls.owners := Saved[2], HSE_CascadeMaxArrows := Saved[3]
	return Shown
}

_LELB_File(Line) => '[one]`naa = "1"`n' . Line . '`nzz = { output = "2" }`n'

_LELB_Long() {
	Long := StrReplace(Format("{:10000}", ""), " ", '\"')
	AssertExact("aa=1 page=10000 zz=2 ", _LELB_Read(_LELB_File('page = "' . Long . '"')))
	AssertExact("aa=1 page=10000 zz=2 ", _LELB_Read(_LELB_File('page = { output = "' . Long . '" }')))
}
Test("layout editor: a long hotstring is shown with the others (studio-long-entries)", _LELB_Long)

_LELB_Broken() {
	for Line in ['x = "\uD800"', '"\u0000" = "a"', 'x = { output = "\uD800" }', '"\uD800" = { output = "a" }']
		AssertExact("aa=1 zz=2 ", _LELB_Read(_LELB_File(Line)), "beside « " . Line . " »")
}
Test("layout editor: a damaged hotstring hides no other (studio-long-entries)", _LELB_Broken)
