; tests/unit/hotstrings/engine/catalogue/cache/test_language_index.ahk

; ==============================================================================
; MODULE: The List of Shipped Hotstring Files
; DESCRIPTION:
; The shared index names the common categories and each language's own. The
; file that serves a category comes from it, unless an extension or the user
; supplies another. An index that is not whole stops the start.
; ==============================================================================

#Requires AutoHotkey v2.0





; ====================================
; ====================================
; ======= 1/ Reading the index =======
; ====================================
; ====================================

; Languages as « id:locale:file,file » in their order.
_LGI_Packs(Content, Path := "C:\index.toml") {
	Text := ""
	for Pack in _HotstringsLanguagePacksFrom({ path: Path, content: Content })
		Text .= (Text == "" ? "" : " ") . Pack["id"] . ":" . Pack["locale"] . ":" . _HUI_Join(Pack["categories"], ",")
	return Text
}

global _LGI_FRENCH := '[languages.french]`nlocale = "fr"`ncategories_order = ["words", "magic_key"]`n'
global _LGI_ENGLISH := '[languages.english_2]`nlocale = "en"`ncategories_order = ["words"]`n'

_LGI_Languages() {
	global _LGI_FRENCH, _LGI_ENGLISH
	Order := '[languages]`norder = ["english_2", "french"]`n'
	Both := "english_2:en:words french:fr:words,magic_key"
	AssertExact(Both, _LGI_Packs(Order . _LGI_FRENCH . _LGI_ENGLISH), "in the order of the list")
	AssertExact(Both, _LGI_Packs(_LGI_ENGLISH . _LGI_FRENCH . Order), "wherever the list is")
	AssertExact(Both, _LGI_Packs(StrReplace("# top`n`n  " . Order . _LGI_FRENCH . "# other`n[other] # note`norder = []`nlocale = " . Chr(34) . "xx" . Chr(34) . "`n" . _LGI_ENGLISH, "`n", " # note`r`n")))
	AssertExact(Both, _LGI_Packs('title = "x"`r`norder = ["y"]`r`n' . StrReplace(Order . _LGI_FRENCH . _LGI_ENGLISH, "`n", "`r`n")), "lines above the first table")
	AssertExact("french:fr:words,magic_key", _LGI_Packs(StrReplace(Order, '"english_2", ') . _LGI_FRENCH . _LGI_ENGLISH), "a language outside the list is not used")
	AssertExact(Both, _LGI_Packs(StrReplace(Order . _LGI_FRENCH . _LGI_ENGLISH, "`n", " `r`n")), "a blank before the carriage return of each line")
	AssertExact("", _LGI_Packs(_LGI_FRENCH), "no list, no language")
	AssertExact("french:fr:words,magic_key", _LGI_Packs('[languages]`norder=["french"]`n' . StrReplace(_LGI_FRENCH, " = ", "=") . 'other = "x"`n[order]`norder = ["x"]`n'))
	Refused(Id, Content) => AssertExact("Error: Hotstring index declares language '" . Id . "' without a locale or categories: C:\index.toml", _EXP_Answer(() => _LGI_Packs(Content)))
	Refused("french", '[languages]`norder = ["french"]`n')
	Refused("french", '[languages]`norder = ["french"]`n[languages.french]`nlocale = "fr"`n')
	Refused("french", '[languages]`norder = ["french"]`n[languages.french]`nlocale = "fr"`ncategories_order = []`n')
	Refused("french", '[languages]`norder = ["french"]`n[languages.french]`ncategories_order = ["words"]`n')
	Refused("english_2", Order . _LGI_FRENCH)
}
Test("language index: the languages and their files are read in order (language-index)", _LGI_Languages)

; A list handed out may be changed by its reader: the next one is whole.
_LGI_Kept() {
	global _LGI_FRENCH
	Content := '[languages]`norder = ["french"]`n' . _LGI_FRENCH
	Read(Path := "C:\index.toml", Text := Content) => _HotstringsLanguagePacksFrom({ path: Path, content: Text })
	loop 2 {
		First := Read()
		First[1]["categories"].Push("mine"), First[1]["locale"] := "xx", First.Push(5)
		AssertExact("french:fr:words,magic_key", _LGI_Packs(Content), "reading " . A_Index)
	}
	AssertExact("french:FR:words,magic_key", _LGI_Packs(StrReplace(Content, '"fr"', '"FR"')), "a change of case is a change")
	AssertExact("french:fr:words,magic_key", _LGI_Packs(Content))
	AssertExact("Error: Hotstring index declares language 'x' without a locale or categories: C:\b.toml",
		_EXP_Answer(() => Read("C:\b.toml", '[languages]`norder = ["x"]`n')))
	AssertExact("french:fr:words,magic_key", _LGI_Packs(Content, "C:\INDEX.toml"))
	Lists := []
	AssertExact("french:fr:words,magic_key", _HUI_With([[_HotstringsIndexStringArray, _HUI_Note(Lists, "list")]], () => _LGI_Packs(Content)))
	AssertEqual(0, Lists.Length, "the same text is not read twice")
}
Test("language index: a reader cannot change the list of the others (language-index)", _LGI_Kept)

_LGI_Common() {
	global HS_BUNDLED_CATEGORIES
	Saved := HS_BUNDLED_CATEGORIES
	Read(Content) => _HUI_Join(_HotstringsCommonCategoriesFrom({ path: "C:\index.toml", content: Content }), ",")
	try {
		AssertExact("b,a", Read('[other]`ncategories_order = ["x"]`n[menu]`ncategories_order = ["b", "a"] # note`n'))
		AssertExact("b,a", _HUI_Join(HS_BUNDLED_CATEGORIES, ","))
		_HotstringsCommonCategoriesFrom({ path: "", content: '[menu]`ncategories_order = ["b"]`n' }).Push("mine")
		AssertExact("b", _HUI_Join(HS_BUNDLED_CATEGORIES, ","), "a reader cannot change the list of the others")
		AssertExact("c", Read('  [menu]`r`n  categories_order=["c"]`r`n'))
		AssertExact("c", Read('[menu] `r`ncategories_order = ["c"] `r`n'), "a blank before the carriage return")
		for Content in ["", '[menu]`ncategories_order = []`n', '[other]`ncategories_order = ["x"]`n', 'categories_order = ["x"]`n']
			AssertExact("Error: Hotstring index has no common category order: C:\index.toml", _EXP_Answer(Read.Bind(Content)))
	} finally HS_BUNDLED_CATEGORIES := Saved
	for Inner, Expected in Map("", "", '"a"', "a", '"a", "b"', "a|b", ' "a" ,`t"b",', "a|b", '"", "a"', "a", "a,b", "a|b")
		AssertExact(Expected, _HUI_Join(_HotstringsIndexStringArray(Inner)))
}
Test("language index: the common categories are read in order (language-index)", _LGI_Common)





; ==============================================
; ==============================================
; ======= 2/ Files that serve a category =======
; ==============================================
; ==============================================

; Runs Body with an index holding Content, no extension and no file of the user.
_LGI_With(Content, Body) {
	global _HotstringBoundSources, _SharedDir, HS_BUNDLED_CATEGORIES
	Saved := [_HotstringBoundSources, _SharedDir, HS_BUNDLED_CATEGORIES, PersonalFileControls.owners]
	try {
		_HotstringBoundSources := Map(), _SharedDir := "S:", PersonalFileControls.owners := Map()
		return _HUI_With([[_HotstringsIndexSource, () => { path: "S:\index.toml", content: Content }]], Body)
	} finally _HotstringBoundSources := Saved[1], _SharedDir := Saved[2], HS_BUNDLED_CATEGORIES := Saved[3], PersonalFileControls.owners := Saved[4]
}

global _LGI_INDEX := '[menu]`ncategories_order = ["Rolls"]`n[languages]`norder = ["french"]`n' . _LGI_FRENCH

_LGI_Routes() {
	global _LGI_INDEX
	Root := "S:\hotstrings\data\catalogue\"
	Body() {
		global _HotstringBoundSources
		AssertExact(Root . "generated_hotstrings.tsv", _HotstringsCacheTsvPath())
		for Name, Expected in Map("Rolls", "rolls.toml", "french_words", "french\words.toml", "FrenchWords", "french\words.toml", "french_magic_key", "french\magic_key.toml",
			"FrenchMagicKey", "french\magic_key.toml", "french", "french.toml", "words", "words.toml", "a_B", "a_b.toml") {
			AssertExact(Root . Expected, HotstringsBundledTomlPath(Name), Name)
			AssertExact(Root . Expected, _HotstringsCacheTomlPath(Name), Name)
		}
		for Name, Known in Map("french_words", 1, "french_magic_key", 1, "French_words", 0, "words", 0, "french", 0, "rolls", 0)
			AssertTrue(HotstringsIsLanguageGroup(Name) == Known, Name)
		AssertExact("Rolls,french_words,french_magic_key", _HUI_Join(HotstringsBundledCategories(), ","))
		AssertExact("Rolls", _HUI_Join(HotstringsCommonCategories(), ","))
		AssertExact("french", HotstringsLanguagePacks()[1]["id"])
		Paths := _HotstringsCacheSourcePaths(_HotstringsIndexSource()), Text := ""
		for Name, Path in Paths
			Text .= Name . "=" . SubStr(Path, StrLen(Root) + 1) . " "
		AssertExact("french_magic_key=french\magic_key.toml french_words=french\words.toml rolls=rolls.toml ", Text)
		; Files an extension supplies.
		_HotstringBoundSources := Map("rolls", Map("path", "E:\all.toml", "sections", Map("ct", "E:\ct.toml")), "frenchwords", Map("path", "", "sections", Map("a", "E:\a.toml")))
		for Row in [["Rolls", "", "E:\all.toml"], ["R_olls", "ct", "E:\all.toml"], ["french_words", "", ""], ["French_words", "A", "E:\a.toml"], ["french_words", "b", ""], ["other", "a", ""]]
			AssertExact(Row[3], HotstringsBoundTomlPath(Row[1], Row[2]), Row[1] . "." . Row[2])
		AssertExact("E:\all.toml", HotstringsBundledTomlPath("rolls"))
		AssertExact(Root . "french\words.toml", HotstringsBundledTomlPath("french_words"), "a section's file does not serve the others")
		AssertExact(Root . "rolls.toml", _HotstringsCacheTomlPath("rolls"), "the cache keeps the shipped files")
		AssertExact("E:\a.toml 1", HotstringsBoundSections("French_Words")["a"] . " " . HotstringsBoundSections("french_words").Count)
		AssertEqual(0, HotstringsBoundSections("other").Count)
		_HotstringBoundSources["frenchwords"]["sections"]["mutated"] := "E:\m.toml"
		AssertExact("", HotstringsBoundTomlPath("french_words"), "a category asked without a section names no section's file")
		PersonalFileControls.owners := Map("rolls", { path: "U:\mine.toml" })
		AssertExact("U:\mine.toml", HotstringsBundledTomlPath("rolls"), "the user's own file comes first")
		for Wrong in [0, "x"] {
			_HotstringBoundSources := Wrong
			AssertExact("", HotstringsBoundTomlPath("rolls"))
			AssertTrue(HotstringsBoundSections("rolls") is Map && !HotstringsBoundSections("rolls").Count)
		}
	}
	_LGI_With(_LGI_INDEX, Body)
	Twice := '[menu]`ncategories_order = ["french_words"]`n[languages]`norder = ["french"]`n' . _LGI_FRENCH
	AssertExact("Error: Hotstring source categories overlap.", _LGI_With(Twice, () => _EXP_Answer(() => _HotstringsCacheSourcePaths(_HotstringsIndexSource()))))
	AssertExact("c:\a\b.toml", _HotstringsCachePathKey("C:/A\b.TOML"))
}
Test("language index: a category is served by one file (language-index)", _LGI_Routes)

_LGI_Source() {
	global _SharedDir
	Folder := _LCT_TempDir(), Saved := _SharedDir
	try {
		_SharedDir := RTrim(Folder, "\")
		Path := _SharedDir . "\hotstrings\data\catalogue\_index.toml"
		AssertExact("Error: Hotstring index is unreadable: " . Path, _EXP_Answer(_HotstringsIndexSource))
		DirCreate(Folder . "hotstrings\data\catalogue"), FileAppend("[menu]`n", Path, "UTF-8-RAW")
		_ParseTomlGroupConfig_InvalidatePath(Path)
		Source := _HotstringsIndexSource()
		AssertExact(Path . " [menu]`n", Source.path . " " . Source.content)
	} finally {
		_SharedDir := Saved
		DirDelete(Folder, true)
	}
}
Test("language index: a missing index stops the start (language-index)", _LGI_Source)





; ==========================================
; ==========================================
; ======= 3/ Menu names and switches =======
; ==========================================
; ==========================================

_LGI_Switches() {
	global HS_LANGUAGE_GATE_KEYS
	Saved := HS_LANGUAGE_GATE_KEYS, HS_LANGUAGE_GATE_KEYS := Map()
	Fakes := [[MenuManifest_LoadHotstringGroups, () => { standard: ["Rolls", "Sfb"], ergopti: ["Magic"] }],
		[_MG_LoadSubCategories, () => Map("Rolls", "rolls", "Sfb", "sfbs", "Magic", "magickey")],
		[HotstringsLanguageCategories, () => [Map("categories", [Map("v1", "FrenchWords", "v2", "french_words"), Map("v1", "FrenchMagic", "v2", "french_magic")])]],
		[ManifestDefaultFor, (Key) => "default of " . Key]]
	try {
		Gates := Map("Sfb", 0, "FrenchMagic", 1)
		_HUI_With(Fakes, () => HotstringsSeedLanguageCategoryGates(Gates))
		Show(Values) {
			Text := ""
			for Name, Value in Values
				Text .= Name . "=" . Value . "; "
			return Text
		}
		AssertExact("FrenchMagic=1; FrenchWords=default of category_enabled.french_words; Magic=default of category_enabled.magickey; Rolls=default of category_enabled.rolls; Sfb=0; ",
			Show(Gates), "a switch already there is kept")
		AssertExact("FrenchMagic=french_magic; FrenchWords=french_words; Magic=magickey; Rolls=rolls; Sfb=sfbs; ", Show(HS_LANGUAGE_GATE_KEYS))
		AssertExact("Error: HotstringsSeedLanguageCategoryGates requires the category gate Map.", _EXP_Answer(HotstringsSeedLanguageCategoryGates.Bind(5)))
	} finally HS_LANGUAGE_GATE_KEYS := Saved
	Packs := [Map("id", "french", "locale", "fr", "categories", ["words", "names"])]
	AssertExact("Error: Language category 'french_names' has no hotstring_category_keys entry in the menu manifest.",
		_EXP_Answer(() => _HotstringsLanguageCategoriesFrom(Packs, Map("FrenchWords", "french_words", "Names", "names"))))
	AssertTrue(HotstringsLanguageCategories() == HotstringsLanguageCategories(), "the languages are put together once")
	AssertExact("English", HotstringsLanguageName("en"))
	for Unknown in ["EN", "xx", ""]
		AssertExact("Error: Hotstring language pack names unknown locale '" . Unknown . "'.", _EXP_Answer(HotstringsLanguageName.Bind(Unknown)))
	Shipped := ""
	for Pack in HotstringsLanguageCategories()
		for Category in Pack["categories"]
			Shipped .= Pack["id"] . " " . Pack["locale"] . " " . Category["v1"] . " " . Category["v2"] . "; "
	AssertContains(Shipped, "french fr FrenchAutocorrection french_autocorrection; ")
	AssertContains(Shipped, "english en EnglishAutocorrection english_autocorrection; ")
}
Test("language index: each category has its switch and each language its name (language-index)", _LGI_Switches)
