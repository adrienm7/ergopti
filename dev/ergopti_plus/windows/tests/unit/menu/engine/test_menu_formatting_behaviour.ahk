; tests/unit/menu/engine/test_menu_formatting_behaviour.ahk

; ==============================================================================
; MODULE: Menu Formatting Helper Behaviour Tests
; DESCRIPTION:
; The counts, section headers, extension-TOML section lists and dynamic
; hotstring counts the tray shows (menu/engine/helpers.ahk).
; ==============================================================================

#Requires AutoHotkey v2.0

_TMFB_FmtCount() {
	global _FmtCountCache
	Saved := _FmtCountCache
	try {
		_FmtCountCache := Map()
		for Input, Expected in Map(0, "0", 7, "7", 999, "999", 1000, "1 000", 12345, "12 345",
				100000, "100 000", 1234567, "1 234 567")
			AssertEqual(Expected, FmtCount(Input), "count " . Input)
		AssertEqual("1 235", FmtCount(1234.6), "a fraction is rounded before grouping")
		AssertEqual("2", FmtCount(1.5))
		_FmtCountCache[5] := "cached"
		AssertEqual("cached", FmtCount(5), "a formatted count is remembered")
	} finally _FmtCountCache := Saved
}
Test("menu formatting: counts are grouped by thousands", _TMFB_FmtCount)

_TMFB_Title() {
	AssertEqual("— Accents —", MenuSectionTitle("Accents"), "the shared header frame")
}
Test("menu formatting: a section title is framed once", _TMFB_Title)

_TMFB_Sort() {
	List := ["b", "A", "c", "a10", "B2"]
	_HS_BubbleSort(List)
	AssertEqual("A", List[1])
	AssertEqual("a10", List[2])
	AssertEqual("b", List[3])
	AssertEqual("B2", List[4], "case is ignored")
	AssertEqual("c", List[5])
	One := ["z"]
	_HS_BubbleSort(One)
	AssertEqual("z", One[1])
	Empty := []
	_HS_BubbleSort(Empty)
	AssertEqual(0, Empty.Length)
}
Test("menu formatting: extension sections are sorted without regard to case", _TMFB_Sort)

_TMFB_Toml() {
	global _ParseExtTomlSectionsCache
	Saved := IsSet(_ParseExtTomlSectionsCache) ? _ParseExtTomlSectionsCache : unset
	Path := A_Temp . "\menu_tmfb_" . A_TickCount . ".toml"
	Content := '
(
[_meta]
name = "ignored"
[_meta.sections]
Second = "Second title"
first = "First title"
ghost = "Ghost title"
[first]
"a b" = "x"
b = "y"
# c = "commented"
not a pair
[[second]]
d = "z"
[zeta]
e = "1"
[Alpha]
f = "1"
)'
	FileAppend(Content, Path, "UTF-8-RAW")
	try {
		_ParseExtTomlSectionsCache := Map()
		Result := _ParseExtTomlSections(Path)
		Seen := ""
		for Row in Result
			Seen .= Row["description"] . "=" . Row["count"] . ";"
		AssertEqual("Second title=1;First title=2;Ghost title=0;alpha=1;zeta=1;", Seen,
			"declared order first, then the undeclared sections sorted, counted per section")
		FileDelete(Path)
		AssertTrue(_ParseExtTomlSections(Path) == Result, "a parsed file is cached")
		Missing := _ParseExtTomlSections(Path . ".none")
		AssertEqual(0, Missing.Length, "a missing file has no section")
		AssertTrue(_ParseExtTomlSectionsCache.Has(Path . ".none"))
	} finally {
		_ParseExtTomlSectionsCache := IsSet(Saved) ? Saved : unset
		if FileExist(Path)
			FileDelete(Path)
	}
}
Test("menu formatting: an extension TOML lists its sections with their entry counts", _TMFB_Toml)

_TMFB_Count(Section, Info, Expected, What := "") {
	global _TomlCountCache, PersonalInformation
	_TomlCountCache := Map()
	PersonalInformation := Map("phone_number", "", "phone_number_clean", "",
		"social_security_number", "", "iban", "")
	for Key, Value in Info
		PersonalInformation[Key] := Value
	AssertEqual(Expected, CountDynamicSection(Section), What)
}

_TMFB_WithPersonal(Body) {
	global _TomlCountCache, PersonalInformation
	SavedCache := _TomlCountCache
	Saved := IsSet(PersonalInformation) ? PersonalInformation : unset
	try Body.Call()
	finally {
		_TomlCountCache := SavedCache
		PersonalInformation := IsSet(Saved) ? Saved : unset
	}
}

; The thresholds of dynamic/hotstrings.ahk: what each value length registers.
_TMFB_Phones() {
	Default := PersonalInfoDefaultInfo()
	for Length, Expected in Map(1, 0, 2, 2, 3, 2, 4, 4, 5, 4, 6, 5, 10, 5)
		_TMFB_Count("phone_prefixes", Map("phone_number", SubStr("0712345678", 1, Length)), Expected,
			"a real number of " . Length . " digits")
	_TMFB_Count("PhonePrefixes", Map("phone_number", Default["phone_number"]), 1,
		"the example number keeps only its magic-key trigger")
	_TMFB_Count("phone_prefixes", Map("phone_number", "0712345678", "phone_number_clean", "07 12 34"), 6,
		"a formatted number adds one trigger")
	_TMFB_Count("phone_prefixes", Map("phone_number", "0712345678", "phone_number_clean", "07 1"), 5,
		"a four-character formatted number is too short")
	_TMFB_Count("phone_prefixes", Map("phone_number", "0712345678",
		"phone_number_clean", Default["phone_number_clean"]), 5, "the example formatted number adds nothing")
}
Test("menu formatting: the phone count follows the registered prefixes",
	(*) => _TMFB_WithPersonal(_TMFB_Phones))

_TMFB_Identifiers() {
	_TMFB_Count("ssn_prefixes", Map("social_security_number", "1 85 0"), 0, "four digits are too few")
	_TMFB_Count("ssn_prefixes", Map("social_security_number", "18505"), 1, "an unspaced value has one trigger")
	_TMFB_Count("SsnPrefixes", Map("social_security_number", "1 85 05 78"), 2, "a spaced value has two")
	_TMFB_Count("iban_prefixes", Map("iban", "FR763"), 0, "five characters are too few")
	_TMFB_Count("iban_prefixes", Map("iban", "FR7630"), 1)
	_TMFB_Count("IbanPrefixes", Map("iban", "FR76 3000"), 2)
	_TMFB_Count("date_fr", Map(), 1)
	_TMFB_Count("date_long_fr", Map(), 1)
	_TMFB_Count("date", Map(), 1)
	_TMFB_Count("unknown_section", Map(), 0)
	_TMFB_Count("text_expansion_personal_information",
		Map("phone_number", "1", "iban", "2", "first_name", ""), 2, "one trigger per filled value")
}
Test("menu formatting: identifier, date and personal-information counts",
	(*) => _TMFB_WithPersonal(_TMFB_Identifiers))

_TMFB_CountCached() {
	global _TomlCountCache, PersonalInformation
	_TomlCountCache := Map()
	PersonalInformation := Map("phone_number", "", "phone_number_clean", "",
		"social_security_number", "18505", "iban", "")
	AssertEqual(1, CountDynamicSection("ssn_prefixes"))
	PersonalInformation["social_security_number"] := ""
	AssertEqual(1, CountDynamicSection("SSN_PREFIXES"), "the count is cached without regard to case")
}
Test("menu formatting: a dynamic count is computed once", (*) => _TMFB_WithPersonal(_TMFB_CountCached))
