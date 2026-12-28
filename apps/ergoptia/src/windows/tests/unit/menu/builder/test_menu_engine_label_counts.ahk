; tests/unit/menu/builder/test_menu_engine_label_counts.ahk

; ==============================================================================
; MODULE: Entry Counts in the Labels of Hotstring Sections
; DESCRIPTION:
; A hotstring section's row names how many entries its file holds, for the
; neutral categories, the dynamic ones and the language categories alike; a
; section with no entry, or a path that is no hotstring section, keeps its
; plain label.
; ==============================================================================

#Requires AutoHotkey v2.0

_TMELC_Counted(Fixture) {
	global PersonalInformation, _TomlCountCache
	SavedPersonal := IsSet(PersonalInformation) ? PersonalInformation : unset
	SavedCounts := _TomlCountCache
	try {
		PersonalInformation := Map("phone_number", "0612345678", "phone_number_clean", "0612345678",
			"social_security_number", "", "iban", "")
		_TomlCountCache := Map()
		_TMELC_CountedBody()
	} finally {
		PersonalInformation := IsSet(SavedPersonal) ? SavedPersonal : unset
		_TomlCountCache := SavedCounts
	}
}

_TMELC_CountedBody() {
	for Spec in [["hotstrings.autocorrection.brands_consumer", "autocorrection", "brands_consumer"],
			["hotstrings.magic_key.text_expansion_brands", "magickey", "text_expansion_brands"],
			["hotstrings.french_autocorrection.circumflex", "french_autocorrection", "circumflex"]] {
		N := CountTomlSection(Spec[2], Spec[3])
		Assert(N > 0, Spec[1] . " must hold entries for this test")
		AssertEqual("Probe (" . N . ")", _ApplyMenuLabelDynamicSubstitutions("Probe", Spec[1]),
			Spec[1] . " names its count")
	}
	Counted := 0
	for Entry in ManifestFeaturesForSection("hotstrings.dynamic") {
		Parts := StrSplit(Entry["path"], ".")
		if Parts.Length != 3
			continue
		N := CountDynamicSection(Parts[3])
		Wanted := N > 0 ? "Probe (" . N . ")" : "Probe"
		AssertEqual(Wanted, _ApplyMenuLabelDynamicSubstitutions("Probe", Entry["path"]), Entry["path"])
		Counted += N > 0
	}
	Assert(Counted > 0, "a dynamic section names its count")
}
Test("menu labels: a hotstring section names how many entries it holds", _TMER_Live.Bind(_TMELC_Counted))

_TMELC_Plain() {
	for Path in ["hotstrings.autocorrection.no_such_section", "hotstrings.magic_key.no_such_section",
			"hotstrings.french_autocorrection.no_such_section", "hotstrings.no_such_group.circumflex",
			"layout.emulate_top_row", "hotstrings.autocorrection"]
		AssertEqual("Probe", _ApplyMenuLabelDynamicSubstitutions("Probe", Path), Path . " keeps its plain label")
}
Test("menu labels: a section with no entry keeps its plain label", _TMELC_Plain)
