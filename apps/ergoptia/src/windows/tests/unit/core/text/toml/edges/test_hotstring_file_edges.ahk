; tests/unit/core/text/toml/edges/test_hotstring_file_edges.ahk

; ==============================================================================
; MODULE: Edges of the Hotstring Files
; DESCRIPTION:
; Where the settings of a file end, what is said of a hotstring left out, and what
; the caches keep when a read goes wrong.
; ==============================================================================

#Requires AutoHotkey v2.0
#Include %A_LineFile%\..\..\read_write_rules\toml_rule_helpers.ahk
#Include %A_LineFile%\..\..\read_write_rules\test_category_registration.ahk

_THFE_Lines() {
	_TLSB_Rows(HS_ShortEntryAsTable, [["s:junk = 5", "junk = 5"], ["s:", ""], ['s:"a" = { output = "b", is_word = true, final_result = true }', 'a = "b" # c']])
	_TLSB_Rows(HS_EntryLineTemplate, [["i:1", 'x = ["template = 1"]'], ["i:1", "x = [{ output = 1 }] # template = 1"]])
	_TLSB_Rows(HS_EntryLineDisabled, [["i:1", 'x = ["enabled = 1"]']])
	Priority(Raw) {
		Answer := TomlTrySpelledPriority(Raw, &Value)
		return Answer . " " . _TLSB_Show(Value)
	}
	_TLSB_Rows(Priority, [["s:1 i:75", " 75`t"], ["s:1 i:16", "0x10"], ["s:0 s:", "seven"]])
	_TLSB_Rows(_ParseEntryPriority, [["i:30", 'x = { output = "a", "\u0070riority" = 5 }', 30]])
	Entries(Text, Section) => HotstringsSectionEntries("hotstring-file-edges", Text, Section).Length
	Text := 'k = { output = "x" }`n[one]`nl = { output = "y" }`nm = "z"`n'
	About := '[_meta]`nk = { output = "x" }`nl = "y"`n[_meta.sections.one]`nk = { output = "x" }`n[_metab]`nk = { output = "x" }`n'
	_TLSB_Rows(Entries, [["i:0", About, "_meta"], ["i:0", About, "_meta.sections.one"], ["i:1", About, "_metab"], ["i:1", Text, ""], ["i:2", Text, "one"], ["i:0", Text, "mutated"]])
}
Test("hotstring files: each line is an entry of its own table (hotstring-file-edges)", _THFE_Lines)

_THFE_Settings(Folder) {
	Read(Text) {
		Path := Folder . "\meta_" . Random(1, 999999999) . ".toml"
		FileAppend(Text, Path, "UTF-8-RAW")
		Config := ParseTomlGroupConfig("rules", Path), Shown := "delay " . Config.Delay
		if Config.HasOwnProp("Glyph")
			Shown .= " glyph <" . Config.Glyph . ">"
		for Name, Section in Config.Sections
			Shown .= " " . Name . " " . Section.Delay
		return Shown
	}
	_TLSB_Rows(Read, [["s:delay 1", "[_meta]`ndelay = 1`n[one]`ndelay = 5`n"],
		["s:delay 1 a 2", "[_meta]`ndelay = 1`n[[one]]`ndelay = 5`n[_meta.sections.a]`ndelay = 2`n[[two]]`ndelay = 6`n"],
		["s:delay  mutated 2", "[_meta.sections.mutated]`ndelay = 2`n[two]`ndelay = 6`n"],
		["s:delay  glyph <>", '[_meta]`nglyph = "\u0000"`n']])
}
Test("hotstring files: a setting counts only below its own header (hotstring-file-edges)", () => _TLEF_Isolated(_THFE_Settings))

; Forgetting one file leaves the settings of a category whose file cannot be told.
_THFE_Evicted(Folder) {
	global HotstringGroupConfig
	Path := Folder . "\a.toml", Known := Map("aa", 1, "bb", 2)
	Resolve(Category) {
		if Category == "bb"
			throw Error("no index")
		return Path
	}
	HotstringGroupConfig := Known
	HotstringsBundledTomlPath.DefineProp("Call", { Call: (Self, Category) => Resolve(Category) })
	try _ParseTomlGroupConfig_InvalidatePath(Path)
	finally HotstringsBundledTomlPath.DeleteProp("Call")
	AssertEqual("{bb=i:2}", _TLSB_Show(Known))
}
Test("hotstring files: only the settings of the file that changed are read again (hotstring-file-edges)", () => _TLEF_Isolated(_THFE_Evicted))

_THFE_LeftOut(Folder) {
	global _ExtensionsDir
	Path := Folder . "\pack.toml"
	FileAppend('[two]`n"b" = "\u0000"`n[one]`n"a" = { output = "\u0000" }`n"c" = { output = "x", conflicts = ["de"] } }`n', Path, "UTF-8-RAW")
	Said(Load, Tag := "TomlLoader") {
		Text := ""
		for Line in _TFRB_Logged(Tag, Load)
			if InStr(Line, "left out")
				Text .= Line . "`n"
		return Text
	}
	; In a file of the user's own the damaged lines are told by their numbers, once, and
	; the loader meets none of them.
	Told := HotstringReadableSource.told
	HotstringReadableSource.told := Map()
	NotifierSend.DefineProp("Call", { Call: (*) => true })
	try {
		AssertEqual("Line(s) 2, 4, 5 of a hotstring file cannot be read and are left out; the others load.`n",
			Said(() => LoadExtTomlFile(Path, "pack"), "PersonalHotstrings"))
		AssertEqual("", Said(() => LoadExtTomlFile(Path, "pack")))
	} finally {
		NotifierSend.DeleteProp("Call")
		HotstringReadableSource.told := Told
	}
	Extensions := _ExtensionsDir
	_ExtensionsDir := Folder
	try _THFE_LeftOutOfShipped(Path, Said)
	finally _ExtensionsDir := Extensions
}

; A file the program ships is read as it is: the loader names each section.
_THFE_LeftOutOfShipped(Path, Said) {
	global _HotstringBoundSources
	Rest := "); the others load.`n", Left := "]: one hotstring is left out ("
	AssertEqual("Section [two" . Left . "a text TOML refuses" . Rest . "Section [one" . Left . "a text TOML refuses" . Rest, Said(() => LoadExtTomlFile(Path, "pack")))
	_HotstringBoundSources := Map("rulescat", Map("path", Path, "sections", Map()))
	Where := HotstringCategoryLogName("rulescat") . ".one"
	AssertEqual("Section [" . Where . Left . "a text TOML refuses" . Rest . "Section [" . Where . Left . "a line TOML refuses" . Rest,
		Said(() => LoadHotstringsSection("rulescat", "one", { Enabled: true })))
}
Test("hotstring files: a hotstring left out is said, without its text (hotstring-file-edges)", () => _TLCR_WithCatalogue(_THFE_LeftOut))

_THFE_Admission(Folder) {
	global _GENERATED_HOTSTRINGS, _HotstringsCommonOverrideAdmitted
	_GENERATED_HOTSTRINGS["personal.one"] := (*) => 0
	AssertEqual(0, _HotstringsSectionAdmit("Personal", "one", Map()).Cached, "the user's file is read, never a compiled copy")
	Held := IsSet(_HotstringsCommonOverrideAdmitted) ? _HotstringsCommonOverrideAdmitted : unset
	_HotstringsCommonOverrideAdmitted := false
	try AssertEqual(0, HotstringsCategoryCachedRows("autocorrection", Map("unsaid", Map(), "words", 5)).Rows.Length, "a section without settings asks for nothing")
	finally _HotstringsCommonOverrideAdmitted := IsSet(Held) ? Held : unset
}
Test("category registration: only an enabled section waits for the migration (hotstring-file-edges)", () => _TLCR_WithCatalogue(_THFE_Admission))

; Nothing may come between the end of a read and what the caches learn of it.
_THFE_Uninterrupted(Folder) {
	Critical("Off")
	Seen := []
	Current(Self, Owner) {
		Seen.Push(A_IsCritical ? 1 : 0)
		return true
	}
	Good := Folder . "\good.toml", Bad := Folder . "\bad"
	FileAppend("[one]`n", Good, "UTF-8-RAW")
	DirCreate(Bad)
	_TomlLoaderCacheReadCurrent.DefineProp("Call", { Call: Current })
	try {
		ReadTomlFile(Good)
		ReadTomlFile(Bad)
	} finally _TomlLoaderCacheReadCurrent.DeleteProp("Call")
	AssertEqual("[i:1|i:1]", _TLSB_Show(Seen))
	AssertEqual(0, A_IsCritical, "and the thread may be interrupted again")
}
Test("hotstring files: a read is published without interruption (hotstring-file-edges)", () => _TLEF_Isolated(_THFE_Uninterrupted))
