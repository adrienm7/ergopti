; tests/unit/core/text/toml/read_write_rules/test_long_and_broken_entries.ahk

; ==============================================================================
; MODULE: Hotstring Files With Long or Broken Lines
; DESCRIPTION:
; A hotstring that types a whole page loads like any other, and a line the user
; damaged costs that hotstring alone. The regular expressions once kept one level
; of memory for each character: past some thousands the load raised an error, and
; the other hotstrings of the file were lost with it, as with a forbidden escape.
; ==============================================================================

#Requires AutoHotkey v2.0
#Include %A_LineFile%\..\toml_rule_helpers.ahk
#Include %A_LineFile%\..\test_category_registration.ahk





; ================================
; ================================
; ======= 1/ Long lines ==========
; ================================
; ================================

_TLBE_Repeated(Text, Count) => StrReplace(Format("{:" . Count . "}", ""), " ", Text)

; What is written in the file, between its quotes included, and what it types.
_TLBE_Written(Count) {
	Page := _TLBE_Repeated("x", Count), Quotes := _TLBE_Repeated('"', Count)
	return [['"' . Page . '"', Page], ['"' . _TLBE_Repeated('\"', Count) . '"', Quotes], ["'''" . Quotes . "'''", Quotes]]
}

; Loads a file as the driver does and gives trigger -> output of the exact entries.
_TLBE_Load(Folder, Text, Reader) {
	global _HotstringBoundSources, HSE_RegistryByGroup
	Path := Folder . "\pack_" . Random(1, 999999999) . ".toml"
	FileAppend(Text, Path, "UTF-8-RAW")
	HSE_RegistryClear()
	if Reader == "section" {
		_HotstringBoundSources := Map("rulescat", Map("path", Path, "sections", Map()))
		LoadHotstringsSection("rulescat", "one", { Enabled: true })
	} else
		LoadExtTomlFile(Path, "pack")
	Loaded := Map(), Loaded.CaseSense := "On"
	for Group, Specs in HSE_RegistryByGroup
		for Spec in Specs
			Loaded[Spec.Trigger] := Spec.Replacement
	HSE_RegistryClear()
	AssertTrue(FileRead(Path, "UTF-8") == Text, "the file of the user is left as it was")
	return Loaded
}

_TLBE_Long(Folder) {
	for Count in [2000, 3000, 10000, 200000]
		for Kind, Pair in _TLBE_Written(Count)
			for Shape in ["{} = {}", "{} = { output = {}, is_case_sensitive = true }"] {
				Line := StrReplace(StrReplace(Shape, "{}", "page", , , 1), "{}", Pair[1])
				Text := "[one]`naa = " . '"1"' . "`n" . Line . "`nzz = " . '"2"' . "`n"
				Why := Count . " characters, text " . Kind . ", " . SubStr(Shape, 1, 8)
				for Reader in ["section", "pack"] {
					; A pack reads its short and full entries; a text between three quotes is written on one line first.
					Loaded := _TLBE_Load(Folder, Text, Reader)
					AssertExact("1 2", Loaded.Get("aa", "lost") . " " . Loaded.Get("zz", "lost"), Reader . ", the others: " . Why)
					AssertTrue(Loaded.Get("page", "lost") == Pair[2], Reader . ", the long one: " . Why)
				}
			}
}
Test("hotstring files: a hotstring of any length loads, and the others with it (long-entries)", () => _TLCR_WithCatalogue(_TLBE_Long))

_TLBE_LongPreview(Folder) {
	for Pair in _TLBE_Written(10000) {
		Path := Folder . "\preview_" . A_Index . ".toml", Index := Map(), Triggers := Map()
		FileAppend('[one]`npage = { output = ' . Pair[1] . ', is_case_sensitive = true }`nzz = "2"`n', Path, "UTF-8-RAW")
		AssertEqual(2, _RegisterExtPackTriggers(Path, "pack", Index, Triggers), "both have a preview: text " . A_Index)
	}
}
Test("hotstring files: a long hotstring keeps the preview of the others (long-entries)", () => _TLCR_WithCatalogue(_TLBE_LongPreview))

_TLBE_LongDescription(Folder) {
	Path := Folder . "\described.toml"
	Long := _TLBE_Repeated('\"', 20000)
	FileAppend('[_meta]`ncolor = "' . Long . '"`n[_meta.sections.one]`ndescription = "' . Long . '"`ncolor = "' . Long . '"`n[one]`n', Path, "UTF-8-RAW")
	Config := ParseTomlGroupConfig("rules", Path), Plain := _TLBE_Repeated('"', 20000)
	AssertTrue(Config.Color == Plain && Config.Sections["one"].Description == Plain && Config.Sections["one"].Color == Plain, "read whole")
}
Test("hotstring files: a long description is read (long-entries)", () => _TLCR_WithCatalogue(_TLBE_LongDescription))

_TLBE_LongValues() {
	Quoted := '"' . _TLBE_Repeated('\"', 200000) . '"', Plain := _TLBE_Repeated('"', 200000)
	AssertTrue(TOML_DecodeKey(Quoted) == Plain, "a key")
	AssertTrue(TOML_ParseKeyPath(Quoted, true)[1] == Plain, "a path")
	AssertTrue(TOML_ParseInlineTable("{a = " . Quoted . "}", TOML_CoerceValue)["a"] == Plain, "a member")
	AssertExact("string", TOML_LiteralKind(Quoted))
	AssertExact("string", TOML_LiteralKind("'''" . Plain . "'''"), "between three quotes")
	AssertTrue(TOML_ArrayRecoveryHeader("[a." . Quoted . "]") == true, "a header")
}
Test("toml: a key and a text of any length are read (long-entries)", _TLBE_LongValues)





; =================================
; =================================
; ======= 2/ Broken lines =========
; =================================
; =================================

_TLBE_BrokenLines() => [
	'x = { output = "\uD800" }', 'x = { output = "\u0000", is_word = true }', '"\uD800" = { output = "a" }',
	'x = "\uD800"', '"\u0000" = "a"', 'x = { output = "a", output = "b", conflicts = ["de"] }',
	'x = { output = "a"', 'x = { output = "a", conflicts = ["de" }', "???", 'x = { output = "a", enabled = true, enabled = false }'
]

_TLBE_Broken(Folder) {
	for Line in _TLBE_BrokenLines()
		for Reader in ["section", "pack"] {
			Loaded := _TLBE_Load(Folder, '[one]`naa = "1"`n' . Line . '`nzz = "2"`n[two]`nyy = "3"`n', Reader)
			AssertExact("1 2", Loaded.Get("aa", "lost") . " " . Loaded.Get("zz", "lost"), Reader . ", around « " . Line . " »")
			if Reader == "pack"
				AssertExact("3", Loaded.Get("yy", "lost"), "and the next section, after « " . Line . " »")
		}
}
Test("hotstring files: a damaged line costs no other hotstring (broken-entries)", () => _TLCR_WithCatalogue(_TLBE_Broken))

_TLBE_BrokenPreview(Folder) {
	for Line in _TLBE_BrokenLines() {
		Path := Folder . "\broken_" . A_Index . ".toml", Index := Map(), Triggers := Map()
		FileAppend('[one]`naa = "1"`n' . Line . '`nzz = "2"`n', Path, "UTF-8-RAW")
		_RegisterExtPackTriggers(Path, "pack", Index, Triggers)
		AssertTrue(Triggers.Has("aa") && Triggers.Has("zz"), "the others keep their preview beside « " . Line . " »")
	}
}
Test("hotstring files: a damaged line hides no other preview (broken-entries)", () => _TLCR_WithCatalogue(_TLBE_BrokenPreview))

; The log says that one is missing, and never what the user wrote.
_TLBE_Told(Folder) {
	Said(Line) => _TFRB_Logged("PersonalHotstrings", () => _TLBE_Load(Folder, "[one]`n" . Line . "`n", "section"))
	for Line in ['x = { output = "secret\uD800" }', 'x = { output = "secret", output = "b", conflicts = ["de"] }'] {
		Told := 0
		for Entry in Said(Line) {
			AssertFalse(InStr(Entry, "secret"), "the text stays private")
			Told += InStr(Entry, "Line(s) 2 of a hotstring file cannot be read") > 0
		}
		AssertEqual(1, Told, "said once: " . Line)
	}
}
Test("hotstring files: a hotstring left out is logged without its text (broken-entries)", () => _TLCR_WithCatalogue(_TLBE_Told))

_TLBE_BrokenDescription(Folder) {
	Path := Folder . "\described.toml"
	FileAppend('[_meta]`ncolor = "\uD800"`npriority = 7`n[_meta.sections.one]`ndescription = "\uD800"`ncolor = "\uD800"`npriority = 8`n', Path, "UTF-8-RAW")
	Config := ParseTomlGroupConfig("rules", Path)
	AssertExact("7|8||", Config.Priority . "|" . Config.Sections["one"].Priority . "|" . Config.Color . "|" . Config.Sections["one"].Description, "the other settings stay")
}
Test("hotstring files: a damaged description costs no other setting (broken-entries)", () => _TLCR_WithCatalogue(_TLBE_BrokenDescription))
