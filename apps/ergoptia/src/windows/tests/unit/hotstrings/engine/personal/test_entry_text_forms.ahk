; tests/unit/hotstrings/engine/personal/test_entry_text_forms.ahk

; ==============================================================================
; MODULE: Hotstring Entry Text Forms (Windows)
; DESCRIPTION:
; Replays _shared/tests/corpus/hotstrings/entry_text_forms_vectors.json, which
; the macOS and Linux suites replay through their reader
; (_shared/tests/lua/hotstrings/entry_text_forms_contract.lua): a hand-written
; file registers the same hotstrings whichever of the four TOML forms its texts
; use, and a priority that counts for nothing drops neither its entry nor the
; ones around it. Each file must register exactly what the same entries written
; with one-line basic texts register, so the comparison holds for the text typed,
; the trigger, the flags, the results of a template and the priority.
;
; ROOT CAUSE ENCODED:
; The line readers only knew "…": an entry written with '…', """…""" or '''…'''
; was skipped without a word, and one with a priority no digit run spells too.
; ==============================================================================

#Requires AutoHotkey v2.0





; ================================
; ================================
; ======= 1/ Shared corpus =======
; ================================
; ================================

_ETF_Corpus() {
	global _SharedDir
	return JsonParse(FileRead(_SharedDir . "\tests\corpus\hotstrings\entry_text_forms_vectors.json", "UTF-8"))
}

; A text whose ¨ stand for double quotes, which AutoHotkey strings make hard to read.
_ETF_Quoted(Text) => StrReplace(Text, "¨", '"')

; Runs Body on a file holding Text, then forgets the file.
_ETF_WithFile(Text, Body) {
	static Sequence := 0
	Sequence += 1
	Path := A_Temp . "\ergopti_text_forms_" . DllCall("GetCurrentProcessId", "UInt") . "_" . Sequence . ".toml"
	FileAppend(Text, Path, "UTF-8-RAW")
	try return Body.Call(Path)
	finally {
		_ParseTomlGroupConfig_InvalidatePath(Path)
		FileDelete(Path)
	}
}

; What the live registry holds for a trigger: one line per mapping.
_ETF_Describe(Trigger) {
	Out := ""
	for Spec in HSE_MappingsForTail(SubStr(Trigger, -1)) {
		if !(Spec.Trigger == Trigger)
			continue
		Out .= Spec.Trigger . "|" . Spec.Replacement . "|" . Spec.OnlyText . "|" . Spec.IsWord . "|" . Spec.Auto
			. "|" . Spec.FinalResult . "|" . Spec.Priority . "|"
			. (Spec.HasOwnProp("PreviewOutput") ? Spec.PreviewOutput : "") . "|"
		if Spec.HasOwnProp("Template") && IsObject(Spec.Template)
			for Text in Spec.Template["texts"]
				Out .= Text . "¦"
		Out .= "`n"
	}
	return Out
}

; Loads Text as a hotstring file into an empty registry.
; @returns {Object} { Loaded, Specs }: the count and the description of each trigger.
_ETF_Load(Text, Entries) {
	global _HotstringRegistrar
	Registrar := _HotstringRegistrar
	_HotstringRegistrar := 0
	HSE_RegistryClear()
	try {
		Loaded := _ETF_WithFile(Text, (Path) => LoadExtTomlFile(Path, "test"))
		Specs := []
		for Entry in Entries
			Specs.Push(_ETF_Describe(Entry["trigger"]))
		return { Loaded: Loaded, Specs: Specs }
	} finally {
		HSE_RegistryClear()
		_HotstringRegistrar := Registrar
	}
}

; The entries of a case as one-line basic texts. The flags and the short form
; are read from the case, whose plain rows are the reference.
_ETF_Reference(Vector) {
	Text := "[[s]]`n"
	for Entry in Vector["entries"] {
		Quoted := (Value) => '"' . TOML_EscapeBasicStringContents(Value) . '"'
		Text .= Quoted(Entry["trigger"]) . " = "
		if _ETF_IsShort(Vector["toml"], Entry["trigger"]) {
			Text .= Quoted(Entry["output"]) . "`n"
			continue
		}
		Text .= "{ output = " . Quoted(Entry["output"])
			. ", is_word = true, auto_expand = false, is_case_sensitive = false, final_result = false"
		if Entry.Has("alternatives") {
			List := ""
			for Item in Entry["alternatives"]
				List .= (List == "" ? "" : ", ") . Quoted(Item)
			Text .= ', template = true, pick = "choose", alternatives = [' . List . "]"
		}
		if Entry.Has("priority") && (Entry["priority"] is Integer)
			Text .= ", priority = " . Entry["priority"]
		Text .= " }`n"
	}
	return Text
}

; Whether the case writes a trigger in the short form (trigger = text).
_ETF_IsShort(Toml, Trigger) {
	static Quote := "[\x22\x27]"
	loop parse Toml, "`n", "`r"
		if RegExMatch(A_LoopField, "^" . Quote . "?\Q" . Trigger . "\E" . Quote . "?\s*=\s*" . Quote)
			return true
	return false
}

_ETF_Replay(Vector) {
	Entries := Vector["entries"]
	Wanted := _ETF_Load(_ETF_Reference(Vector), Entries)
	AssertEqual(Entries.Length, Wanted.Loaded, "the reference file loads whole")
	Found := _ETF_Load(Vector["toml"], Entries)
	AssertEqual(Entries.Length, Found.Loaded, "the entries registered")
	for Index, Entry in Entries {
		AssertTrue(Wanted.Specs[Index] != "", "the reference registers " . Entry["trigger"])
		AssertExact(Wanted.Specs[Index], Found.Specs[Index], Entry["trigger"])
	}
	; The menu's count and the personal section loader read the same lines.
	Counts := _ETF_WithFile(Vector["toml"], (Path) => _TomlWarmFileCounts(Path).Clone())
	Total := 0
	for Section, Count in Counts
		Total += Count
	AssertEqual(Entries.Length, Total, "the menu counts them")
}

_ETF_Register() {
	Cases := _ETF_Corpus()["cases"]
	for Vector in Cases
		Test("toml entry text forms: " . Vector["id"], _ETF_Replay.Bind(Vector))
	Test("toml entry text forms: the corpus holds its cases", () => AssertTrue(Cases.Length >= 30, "got " . Cases.Length))
}
_ETF_Register()





; ================================
; ================================
; ======= 2/ Other readers =======
; ================================
; ================================

global _ETF_FLAGS := "is_word = true, auto_expand = true, is_case_sensitive = true, final_result = true"

; A file with every form, and what each entry types.
_ETF_Mixed() {
	global _ETF_FLAGS
	return "[_meta]`ndescription = 'My file'`ncolor = '#aabbcc'`nsections_order = ['s']`n`n"
		. "[_meta.sections.s]`ndescription = '''The \section'''`n`n[[s]]`n"
		. "'one' = { output = 'C:\new', " . _ETF_FLAGS . " }`n"
		. _ETF_Quoted("¨two¨ = { output = ¨¨¨`nfirst`nsecond¨¨¨, ") . _ETF_FLAGS . " }`n"
		. _ETF_Quoted("¨six¨ = { output = '''it's''', ") . _ETF_FLAGS . " }`n"
}

_ETF_SectionLoader() {
	Rows := _ETF_WithFile(_ETF_Mixed(), (Path) => HotstringsSectionEntries(Path, HotstringsFileText(Path), "s"))
	AssertEqual(3, Rows.Length, "the personal section loader finds the three entries")
	Outputs := ["C:\new", "first`nsecond", "it's"]
	for Index, Row in Rows
		AssertExact(Outputs[Index], UnescapeTomlString(Row.Match[2]), "row " . Index)
}
Test("toml entry text forms: the personal section loader reads them", _ETF_SectionLoader)

; The menu counted a short entry of the main personal file, and nothing typed it.
_ETF_SectionLoaderShortForm() {
	Text := _ETF_Quoted("[_meta]`ndescription = ¨no entry¨`n[[s]]`n¨bbq¨ = 'it is ¨it¨' # note`ncc-q = ¨two¨`n")
	Rows := _ETF_WithFile(Text, (Path) => HotstringsSectionEntries(Path, HotstringsFileText(Path), "s"))
	AssertEqual(2, Rows.Length, "both short entries are loaded")
	AssertExact("bbq", UnescapeTomlString(Rows[1].Match[1]), "the trigger")
	AssertExact('it is "it"', UnescapeTomlString(Rows[1].Match[2]), "the text")
	; A whole word, expanded by an end character, any case, never chained.
	AssertExact("true,,,true,", Rows[1].Match[3] . "," . Rows[1].Match[4] . "," . Rows[1].Match[5] . ","
		. Rows[1].Match[6] . "," . Rows[1].Match[7], "its flags")
	AssertExact("cc-q", UnescapeTomlString(Rows[2].Match[1]), "a bare trigger")
}
Test("toml entry text forms: the personal section loader reads the short form", _ETF_SectionLoaderShortForm)

_ETF_Metadata() {
	Config := _ETF_WithFile(_ETF_Mixed(), (Path) => ParseTomlGroupConfig("textforms", Path))
	AssertExact("#aabbcc", Config.Color, "the file's colour")
	AssertExact("The \section", Config.Sections["s"].Description, "the section's description")
	Order := _ETF_WithFile(_ETF_Mixed(), (Path) => ReadTomlSectionsOrder("textforms", Path))
	AssertExact("s", Order.Length ? Order[1] : "", "the order of the sections")
	Shown := _ETF_WithFile(_ETF_Mixed(), (Path) => _HCW_GetSections({ Path: Path, IsPersonal: true, IsExtension: false }))
	AssertEqual(1, Shown.Length, "the settings window lists the section")
	AssertExact("The \section", Shown[1].Title, "with its description")
}
Test("toml entry text forms: the metadata reads literal texts", _ETF_Metadata)

_ETF_AdoptedFile() {
	Text := PersonalFileControls.ParseContent(Chr(0xFEFF) . _ETF_Mixed())
	Rows := _LayEdWin_PersonalFileRows({ parsedContent: Text }, "s")
	AssertEqual(3, Rows.Length, "an additional personal file shows its entries")
	AssertExact("first`nsecond", UnescapeTomlString(Rows[2].Match[2]), "the text on several lines")
}
Test("toml entry text forms: an additional personal file reads them", _ETF_AdoptedFile)

_ETF_BundledRows() {
	Rows := _ETF_WithFile(_ETF_Mixed(), (Path) => _HotstringsCacheBuildRows(Map("textforms", Path)))
	AssertTrue(Rows.Has("textforms.s"), "the section is cached")
	AssertEqual(3, Rows["textforms.s"].Length, "the cache of the shipped files reads the three entries")
	AssertExact("one", Rows["textforms.s"][1][2], "its trigger")
	AssertExact("C:\new", Rows["textforms.s"][1][3], "its text")
}
Test("toml entry text forms: the cache of the shipped files reads them", _ETF_BundledRows)

; The rewritten text is for the readers of hotstrings only: a writer that starts
; from the file's content must find the user's own spelling.
_ETF_FileTextStaysExact() {
	_ETF_WithFile(_ETF_Mixed(), Check)
	Check(Path) {
		Rewritten := HotstringsFileText(Path)
		AssertTrue(!(Rewritten == _ETF_Mixed()), "the readers get one-line texts")
		AssertExact(_ETF_Mixed(), ReadTomlFile(Path), "a writer gets the file as it is")
	}
}
Test("toml entry text forms: the file's own text is never rewritten", _ETF_FileTextStaysExact)

; A text no other form needs comes back as it is, and a broken line spoils no other.
_ETF_LeftAsWritten() {
	for Text in ["", _ETF_Quoted("[[Équipe d'été]] # l'été`n¨a¨ = ¨it's¨`n"), "# it's '''`n[_meta]`ndelay = 1`n",
			"a = O'Brien`n", _ETF_Quoted("¨a¨ = ¨x = 'y' and \¨¨`n")]
		AssertExact(Text, TOML_OneLineTexts(Text), "unchanged")
	Broken := _ETF_Quoted("¨a¨ = 'open`n'b = ¨x¨`n¨c¨ = '''never closed`n")
	AssertExact(Broken . '"d" = "kept"' . "`n", TOML_OneLineTexts(Broken . "'d' = 'kept'`n"), "only the closed texts")
	; A line keeps the number it has in the file, which the editor addresses it by.
	AssertExact('"a" = "x\ny\n" # z' . _ETF_Quoted("`n`n`n`n¨b¨ = ¨c¨`n"),
		TOML_OneLineTexts(_ETF_Quoted("¨a¨ = '''`nx`ny`n''' # z`n'b' = 'c'`n")), "a text on several lines leaves blank lines")
	AssertExact("'''a''' = 'b'`n", TOML_OneLineTexts("'''a''' = 'b'`n"), "a key is never triple-quoted")
}
Test("toml entry text forms: what needs no rewriting stays as written", _ETF_LeftAsWritten)

_ETF_Lists() {
	Read(Text) => TOML_OneLineTexts(_ETF_Quoted(Text))
	AssertExact(_ETF_Quoted("¨a¨ = { alternatives = [   ¨b¨,    ¨c¨  ] } # z`n`n`n`n¨d¨ = ¨e¨`n"),
		Read("¨a¨ = { alternatives = [ # x`n ¨b¨, # y ]`n  'c'`n ] } # z`n'd' = 'e'`n"), "a list on several lines leaves blank lines")
	for Text in ["¨a¨ = { alternatives = [ ¨b¨`n¨c¨ = ¨d¨`n", "¨a¨ = { alternatives = [ ¨b¨", "¨a¨ = { alternatives = [ ¨b¨`n[[s]]`n¨c¨ = [ ¨d¨ ]`n",
			"¨a¨ = { alternatives = [ ¨b¨ ] }`n", "¨a¨ = { alternatives = ¨b¨ ] }`n¨c¨ = ¨d¨`n", "¨[alternatives¨ = ¨x¨`n¨c¨ = ¨d¨`n"]
		AssertExact(_ETF_Quoted(Text), Read(Text), "one that never closes takes no other line, row " . A_Index)
}
Test("toml entry text forms: a list over several lines is one line for the readers", _ETF_Lists)

; The editor's own reader decoded a whole TOML value of one line, not a text on
; several. An edit of one entry leaves the others byte for byte.
_ETF_Editor() {
	global ScriptInformation, _ReadPersonalTomlCache
	OldPath := ScriptInformation["PersonalTomlPath"], OldCache := _ReadPersonalTomlCache
	Written := "[[s]]`n'one' = { output = 'C:\new', " . _ETF_FLAGS . " }`n"
		. _ETF_Quoted("¨two¨ = { output = '''`n[[no]]`n¨no¨ = { output = ¨x¨, ") . _ETF_FLAGS . " }''', " . _ETF_FLAGS . " }`n"
		. _ETF_Quoted("¨list¨ = { output = ¨a¨, template = true, pick = ¨choose¨, alternatives = [`n`t¨b¨, # mine`n], ") . _ETF_FLAGS . " }`n"
		. _ETF_Quoted("¨six¨ = { output = '''it's''', ") . _ETF_FLAGS . " }`n"
	_ETF_WithFile(Written, Check)
	Check(Path) {
		try {
			ScriptInformation["PersonalTomlPath"] := Path
			_ReadPersonalTomlCache := false
			Data := ReadPersonalToml(true)
			Entries := Data["sections"]["s"]["entries"]
			AssertEqual(4, Entries.Length, "the editor shows the four")
			AssertEqual(1, Data["sections"].Count, "a line of a text opens no section")
			AssertExact("one", Entries[1]["trigger"])
			AssertExact("C:\new", Entries[1]["output"])
			AssertExact(_ETF_Quoted("[[no]]`n¨no¨ = { output = ¨x¨, ") . _ETF_FLAGS . " }", Entries[2]["output"])
			AssertExact("b", Entries[3]["alternatives"][1], "a list on several lines")
			AssertExact("it's", Entries[4]["output"])
			Entries[4]["output"] := "changed"
			AssertTrue(WritePersonalToml(Data), "the editor saves")
			AssertContains(FSReadUtf8Exact(Path), SubStr(Written, 1, InStr(Written, '"six"') - 1))
		} finally {
			_PersonalTomlInvalidateCaches(Path)
			ScriptInformation["PersonalTomlPath"] := OldPath
			_ReadPersonalTomlCache := OldCache
		}
	}
}
Test("toml entry text forms: the personal editor shows them and saves around them", _ETF_Editor)
