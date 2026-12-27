; tests/unit/core/text/toml/read_write_rules/test_long_names.ahk

; ==============================================================================
; MODULE: Long Names in the User's Files
; DESCRIPTION:
; The names of config.toml and the descriptions the menu shows may have any
; length. One of some thousands of characters once raised « PCRE execution
; error », and a forbidden escape an error of its own: the settings after it
; were not read, and the menu could not list the file.
; ==============================================================================

#Requires AutoHotkey v2.0





; ==============================
; ==============================
; ======= 1/ config.toml =======
; ==============================
; ==============================

_TLNM_Repeated(Text, Count) => StrReplace(Format("{:" . Count . "}", ""), " ", Text)

_TLNM_Keys() {
	for Count in [2000, 3000, 10000, 200000]
		for Written, Name in Map("x", "x", '\"', '"', "\\", "\") {
			Parts := TomlConfigSectionParts('a."' . _TLNM_Repeated(Written, Count) . '".b')
			AssertTrue(Parts.Length == 3 && Parts[2] == _TLNM_Repeated(Name, Count) && Parts[3] == "b", Count . " times " . Written)
		}
}
Test("config names: a name of any length is read (long-names)", _TLNM_Keys)

_TLNM_BrokenKey() {
	for Header in ['a."\uD800"', '"\u0000".b']
		AssertTrue(TomlConfigSectionParts(Header) == false, "a malformed name is told as one: " . Header)
}
Test("config names: a forbidden escape is a malformed name, not an error (long-names)", _TLNM_BrokenKey)





; ===========================
; ===========================
; ======= 2/ The menu =======
; ===========================
; ===========================

_TLNM_Menu() {
	global _ParseExtTomlSectionsCache
	Saved := IsSet(_ParseExtTomlSectionsCache) ? _ParseExtTomlSectionsCache : Map()
	Folder := A_Temp . "\long_names_" . A_TickCount . "_" . Random(100000, 999999)
	DirCreate(Folder)
	; A file of its own each time: what the driver reads is kept by path.
	Read(Description) {
		static Files := 0
		Path := Folder . "\" . ++Files . ".toml"
		FileAppend('[_meta.sections]`na = "' . Description . '"`nb = "short"`n[[a]]`nx = "1"`n[[b]]`ny = "2"`n', Path, "UTF-8-RAW")
		return _ParseExtTomlSections(Path)
	}
	_ParseExtTomlSectionsCache := Map()
	try {
		for Count in [2000, 3000, 10000, 200000]
			for Written, Shown in Map("x", "x", '\"', '"') {
				Sections := Read(_TLNM_Repeated(Written, Count))
				AssertEqual(2, Sections.Length, "both sections are listed")
				AssertTrue(Sections[1]["description"] == _TLNM_Repeated(Shown, Count), Count . " times " . Written)
				AssertExact("short", Sections[2]["description"])
			}
		Sections := Read("\uD800")
		AssertEqual(2, Sections.Length, "a damaged description hides no section")
		AssertExact("a short", Sections[1]["description"] . " " . Sections[2]["description"], "its name stands for it")
	} finally {
		_ParseExtTomlSectionsCache := Saved
		DirDelete(Folder, true)
	}
}
Test("menu: a long or damaged description hides no section of a file (long-names)", _TLNM_Menu)
