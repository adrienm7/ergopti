; tests/unit/hotstrings/engine/personal/test_damaged_lines_told.ahk

; ==============================================================================
; MODULE: A Damaged Line of a File of the User's Own
; DESCRIPTION:
; A damaged line costs that line alone in every hotstring file of the user's: the
; personal file, an additional file, an extension and the file it gives a shipped
; category. One notice names the file and the line, never its text, and is not
; repeated while the same lines stay damaged. An additional file with one such
; line used to lose every hotstring, and no line was ever named.
; ==============================================================================

#Requires AutoHotkey v2.0





; ==================================
; ==================================
; ======= 1/ The user's file =======
; ==================================
; ==================================

global _DLT_DAMAGED := '"secretword" = { output = "\uD800" }'

_DLT_Row(Trigger) => '"' . Trigger . '" = { output = "b" }'

; A section whose damaged line, the third, stands between two hotstrings.
_DLT_Text(Section := "near", Damaged := unset) {
	global _DLT_DAMAGED
	return "[[" . Section . "]]`n" . _DLT_Row("zzfirst") . "`n" . (Damaged ?? _DLT_DAMAGED) . "`n" . _DLT_Row("zzlast") . "`n"
}

; Runs Body(Told, Logged) with every notice and logged error kept, and what was
; already told forgotten.
_DLT_Told(Body) {
	Told := [], Logged := [], Before := HotstringReadableSource.told
	HotstringReadableSource.told := Map()
	Fakes := [[NotifierSend, (Message, Options) => (Told.Push(Options["level"] . " " . Message), true)],
		[t, (Key) => Key . "|{1}" . (InStr(Key, "lines_left_out") ? "|{2}" : "")],
		[LoggerError, (Tag, Message, Values*) => Logged.Push(Format(Message, Values*))]]
	try return _HUI_With(Fakes, () => Body.Call(Told, Logged))
	finally HotstringReadableSource.told := Before
}

_DLT_Notice(File, Lines) => "warning dialog.hotstrings.lines_left_out|" . File . "|" . Lines

; The triggers of the registry, sorted, those of the test only.
_DLT_Triggers() {
	global HSE_RegistryByGroup
	Text := ""
	for Group, Specs in HSE_RegistryByGroup
		for Spec in Specs
			if InStr(Spec.Trigger, "zz") == 1 || Spec.Trigger == "secretword"
				Text .= Spec.Trigger . "`n"
	return StrReplace(RTrim(Sort(Text, "U"), "`n"), "`n", " ")
}

_DLT_Loaded(Body) {
	HSE_RegistryClear()
	try {
		Body.Call()
		return _DLT_Triggers()
	} finally HSE_RegistryClear()
}





; ==============================
; ==============================
; ======= 2/ Which lines =======
; ==============================
; ==============================

_DLT_Lines() {
	Lines(Text) => _HUI_Join(HotstringReadableSource.Read(Text).lines, ",")
	for Broken in _PBL_Broken()
		AssertExact("3", Lines(_DLT_Text(, Broken)), "damaged line " . A_Index)
	for Broken in ['"zz" =', "= = =", '"zz" = by the way', '"zz" = { outp', "foo [", '"zzfirst" = "again"', "[[near"]
		AssertExact("3", Lines(_DLT_Text(, Broken)), Broken)
	AssertExact("", Lines(""), "an empty file")
	AssertExact("", Lines(_DLT_Text(, "# a note")), "a healthy file")
	AssertExact("", Lines(_DLT_Text(, _PSV_Line("n", "y", ", priority = 99999999999999999999"))), "a wide priority keeps its hotstring")
	AssertExact("", Lines('[_meta.sections]`nnear = "Near"`n[_meta.sections.near]`ndelay = 1`n' . _DLT_Text(, "# a note")),
		"the names the editor itself writes beside a setting are no damage")
	for Name in ["Équipe d'été", "with spaces", ".probe", "a..b", 'quote"section', "Équipe"]
		for Shape in ["[[{}]]", "[{}]", "[[{}]] # a note"] {
			Header := StrReplace(Shape, "{}", Name)
			if Name == 'quote"section' && InStr(Shape, "#")
				continue ; no reader of this driver finds the end of that header
			AssertExact("", Lines(Header . "`n" . _DLT_Row("zz1") . "`n"), "a name taken as it is written: " . Header)
			AssertExact("3", Lines(Header . "`n" . _DLT_Row("zz1") . "`nbroken`n"), "a line under it: " . Header)
		}
	AssertExact("3,5,6", Lines("[[near]]`n" . _DLT_Row("zz1") . "`nbroken`n" . _DLT_Row("zz2") . "`n= =`n" . '"zz3" = {'), "each of several")
	AssertExact("3", Lines(StrReplace(_DLT_Text(), "`n", "`r`n")), "a file of Windows")
	AssertExact("3", Lines(StrReplace(_DLT_Text(), "`n", "`r")), "lines that end in a return")
	AssertExact("3", Lines(Chr(0xFEFF) . _DLT_Text()), "a mark of the encoding")
	Text(Source) => HotstringReadableSource.Read(Source).text
	AssertExact(_DLT_Text(, ""), Text(StrReplace(_DLT_Text(), "`n", "`r`n")), "what reads ends its lines one way")
	AssertExact(Chr(0xFEFF) . _DLT_Text(, ""), Text(Chr(0xFEFF) . _DLT_Text()), "the mark stays where it was")
	AssertExact("4", Lines('[notes]`nlong = """one`ntwo"""`nbroken`n' . _DLT_Text(, "# a note")), "after a text on two lines")
	AssertExact("2", Lines('[notes]`nlong = """never closed`n' . _DLT_Text(, "# a note")), "a text that never closes keeps the next lines")
}
Test("damaged lines: each is known by the number a text editor shows (damaged-lines-told)", _DLT_Lines)

_DLT_ReadableText() {
	global _DLT_DAMAGED
	Text := _DLT_Text()
	AssertExact(StrReplace(Text, _DLT_DAMAGED, ""), HotstringReadableSource.Read(Text).text, "the others keep their place")
	Healthy := StrReplace(_DLT_Text(, "# a note"), "`n", "`r`n")
	AssertExact(Healthy, HotstringReadableSource.Read(Healthy).text, "a healthy file is given byte for byte")
}
Test("damaged lines: the readable lines keep their numbers (damaged-lines-told)", _DLT_ReadableText)





; =============================
; =============================
; ======= 3/ Every file =======
; =============================
; =============================

_DLT_Additional() {
	Body(Told, Logged) {
		_PFI_With(Map("work.toml", _DLT_Text()), "", Loads)
		Loads(Folder) {
			AssertExact("zzfirst zzlast", _DLT_Loaded(() => PersonalFileControls.Register()), "the readable lines work")
			AssertExact(_DLT_Notice("work.toml", "3"), _HUI_Join(Told, " / "))
			AssertTrue(!InStr(_HUI_Join(Logged), "secretword"), "the text of the line stays out of the log")
			AssertExact(_DLT_Text(), FSReadUtf8Exact(Folder . "work.toml"), "the file is left as it is")
			Owner := PersonalFileControls.owners[PersonalFileDescribe(["work.toml"])["id"]]
			AssertEqual(2, Owner.ActiveCount(), "the menu counts what fires")
			Index := Map(), Triggers := Map()
			PersonalFileControls.BuildPreview(Index, Triggers)
			AssertTrue(Triggers.Has("zzfirst") && Triggers.Has("zzlast"), "and both have a preview")
			AssertTrue(Owner.MetadataAvailable("near", "delay") == false, "a setting cannot be written over the damaged line")
			PersonalFileControls.Register()
			AssertEqual(1, Told.Length, "the same line is told once")
		}
	}
	_DLT_Told(Body)
}
Test("damaged lines: an additional personal file keeps its other hotstrings (damaged-lines-told)", _DLT_Additional)

; TOML refuses these names bare; the personal file, macOS and Linux read them.
_DLT_BareName(Name) {
	Text := "[_meta]`ndelay = 1`n[[" . Name . "]] # mine`n" . _DLT_Row("zzfirst") . "`nbroken`n" . _DLT_Row("zzlast") . "`n"
	Body(Told, Logged) {
		Loads(Folder) {
			AssertExact("zzfirst zzlast", _DLT_Loaded(() => PersonalFileControls.Register()), "both work under " . Name)
			AssertExact(_DLT_Notice("work.toml", "5"), _HUI_Join(Told, " / "), "and only the damaged line is told")
			Owner := PersonalFileControls.owners[PersonalFileDescribe(["work.toml"])["id"]]
			AssertExact(StrLower(Name), _HUI_Join([Owner.sectionNames*]), "the section keeps its name")
			AssertEqual(2, Owner.ActiveCount())
			AssertEqual(1, Owner.Resolve(StrLower(Name)).Delay, "with the settings of the file")
			Index := Map(), Triggers := Map()
			PersonalFileControls.BuildPreview(Index, Triggers)
			AssertTrue(Triggers.Has("zzfirst") && Triggers.Has("zzlast"), "and the previews")
			AssertExact(Text, FSReadUtf8Exact(Folder . "work.toml"))
		}
		_PFI_With(Map("work.toml", Text), "", Loads)
	}
	_DLT_Told(Body)
}

_DLT_BareNames() {
	for Name in ["Équipe d'été", "with spaces", ".probe", "a..b"]
		_DLT_BareName(Name)
}
Test("damaged lines: an additional file takes a section name as it is written (damaged-lines-told)", _DLT_BareNames)

_DLT_Personal() {
	Body(Told, Logged) {
		Load(Path, *) {
			AssertExact("zzfirst zzlast", _DLT_Loaded(() => LoadHotstringsSection("personal", "near", { Enabled: true })))
			AssertExact(_DLT_Notice("words.toml", "3"), _HUI_Join(Told, " / "))
			Write(Text) {
				FileDelete(Path), FileAppend(Text, Path, "UTF-8-RAW"), _PersonalTomlInvalidateCaches(Path)
				LoadHotstringsSection("personal", "near", { Enabled: true })
			}
			Write(_DLT_Text(, "# repaired"))
			AssertEqual(1, Told.Length, "a repaired file says nothing")
			Write(_DLT_Text())
			AssertEqual(2, Told.Length, "damaged again, it is told again")
		}
		_PRS_WithFile(_DLT_Text(), Load)
	}
	_DLT_Told(Body)
}
Test("damaged lines: the personal file names its damaged line once (damaged-lines-told)", _DLT_Personal)

_DLT_PersonalOff() {
	Body(Told, Logged) {
		_PRS_WithFile(_DLT_Text(), (*) => ReadPersonalToml())
		AssertExact(_DLT_Notice("words.toml", "3"), _HUI_Join(Told, " / "))
	}
	_DLT_Told(Body)
}
Test("damaged lines: the personal file is told even with every section off (damaged-lines-told)", _DLT_PersonalOff)

_DLT_Extension(Folder) {
	global _HotstringBoundSources
	Body(Told, Logged) {
		Path := Folder . "\mine.toml"
		FileAppend(_DLT_Text(), Path, "UTF-8-RAW")
		AssertExact("zzfirst zzlast", _DLT_Loaded(() => LoadExtTomlFile(Path, "ext:alpha:mine", "near")))
		AssertExact(_DLT_Notice("mine.toml", "3"), _HUI_Join(Told, " / "), "a file of an extension")
		Bound := Folder . "\bound.toml"
		FileAppend(_DLT_Text("one"), Bound, "UTF-8-RAW")
		_HotstringBoundSources := Map("rulescat", Map("path", Bound, "sections", Map()))
		AssertExact("zzfirst zzlast", _DLT_Loaded(() => LoadHotstringsSection("rulescat", "one", { Enabled: true })))
		AssertExact(_DLT_Notice("bound.toml", "3"), Told[2], "the file it gives a shipped category")
	}
	_DLT_Told(Body)
}
Test("damaged lines: an extension keeps its other hotstrings and names the line (damaged-lines-told)",
	() => _TLCR_WithCatalogue(_DLT_Extension))

_DLT_Shipped(Folder) {
	global _SharedDir
	Body(Told, Logged) {
		Saved := _SharedDir, _SharedDir := Folder
		try {
			Path := Folder . "\shipped.toml"
			FileAppend(_DLT_Text(), Path, "UTF-8-RAW")
			AssertExact(_DLT_Text(), HotstringsReadableText(Path), "read as it is")
			AssertEqual(0, Told.Length, "the user is not sent to a file of the program")
		} finally _SharedDir := Saved
	}
	_DLT_Told(Body)
}
Test("damaged lines: a file the program ships is told to nobody (damaged-lines-told)", () => _TLCR_WithCatalogue(_DLT_Shipped))

; A NUL ends a text for most functions of AutoHotkey: every hotstring after it used
; to be lost, without a word.
_DLT_Nul() {
	None := Chr(0), Text := _DLT_Text(, _DLT_Row("secretword" . None))
	Readable := HotstringReadableSource.Read(Text)
	AssertExact("3", _HUI_Join(Readable.lines, ","))
	AssertExact(_DLT_Text(, ""), Readable.text, "the others keep their place")
	AssertExact(false, Readable.exact)
	AssertExact("3,4", _HUI_Join(HotstringReadableSource.Read(_DLT_Text(, _DLT_Row("a" . None) . "`nbroken")).lines, ","), "beside a line TOML refuses")
	Commented := HotstringReadableSource.Read(_DLT_Text(, "# c" . None))
	AssertExact("", _HUI_Join(Commented.lines, ","), "a comment is nobody's hotstring")
	AssertExact(false, Commented.exact, "and yet the text read is not the file's")
	Body(Told, Logged) {
		Load(Path, *) {
			AssertExact("zzfirst zzlast", _DLT_Loaded(() => LoadHotstringsSection("personal", "near", { Enabled: true })))
			AssertExact(_DLT_Notice("words.toml", "3"), _HUI_Join(Told, " / "))
			AssertEqual(2, CountTomlSection("personal", "near"), "the menu counts what fires")
		}
		_PRS_WithFile(Text, Load)
	}
	_DLT_Told(Body)
}
Test("damaged lines: the hotstrings after a NUL load, and its line is told (damaged-lines-told)", _DLT_Nul)

_DLT_NulEdited() {
	Text := "[[near]]`n" . _PSV_Line("zzfirst", "b") . "`n" . _PSV_Line("cut" . Chr(0), "b") . "`n" . _PSV_Line("zzlast", "b") . "`n"
	Body(Told, Logged) {
		Edit(Path, *) {
			Model := ReadPersonalToml(), Rows := ""
			for Row in Model["sections"]["near"]["entries"]
				Rows .= Row["trigger"] . " "
			AssertExact("zzfirst zzlast ", Rows, "the editor lists them")
			AssertExact(false, WritePersonalToml(Model), "and saves nothing over the damaged line")
			AssertTrue(FileRead(Path, "UTF-8") == Text, "the file is left as it is")
		}
		_PRS_WithFile(Text, Edit)
	}
	_DLT_Told(Body)
}
Test("damaged lines: the editor lists what follows a NUL and saves nothing over it (damaged-lines-told)", _DLT_NulEdited)

_DLT_LongList() {
	Text := "[[near]]`n"
	loop 25
		Text .= "broken`n"
	Body(Told, Logged) {
		HotstringReadableSource.Tell("C:\x\many.toml", HotstringReadableSource.Read(Text).lines)
		AssertExact(_DLT_Notice("many.toml", "2, 3, 4, 5, 6, 7, 8, 9, 10, 11, 12, 13, 14, 15, 16, 17, 18, 19, 20, 21, …"), Told[1])
	}
	_DLT_Told(Body)
}
Test("damaged lines: a file damaged throughout is told by its first lines (damaged-lines-told)", _DLT_LongList)

_DLT_Texts() {
	AssertContains(t("dialog.hotstrings.lines_left_out"), "{1}")
	AssertContains(t("dialog.hotstrings.lines_left_out"), "{2}")
}
Test("damaged lines: the text has a place for the file and the lines (damaged-lines-told)", _DLT_Texts)

; A file no line can be saved from.
_DLT_NothingReads() {
	Text := _DLT_Text(, "# a note")
	Body(Told, Logged) {
		_PFI_With(Map("work.toml", Text), "", Loads)
		Loads(Folder) {
			Refused := (*) => { text: Text, lines: [], document: 0, records: [], physical: [], exact: false }
			Warned := []
			_HUI_With([[HotstringReadableSource.Read, Refused],
				[LoggerWarn, (Tag, Message, Values*) => Warned.Push(Format(Message, Values*))]],
				() => AssertExact("", _DLT_Loaded(() => PersonalFileControls.Register()), "nothing of it fires"))
			AssertFalse(PersonalFileControls.owners.Has(PersonalFileDescribe(["work.toml"])["id"]), "no setting can be written in it")
			AssertContains(_HUI_Join(Warned), "work.toml' is not loaded (malformed-source)", "the log says why")
			AssertExact(Text, FSReadUtf8Exact(Folder . "work.toml"), "the file is left as it is")
			AssertExact("zzfirst zzlast", _DLT_Loaded(() => PersonalFileControls.Register()), "it works again once it reads")
		}
	}
	_DLT_Told(Body)
}
Test("damaged lines: an additional file nothing can be read from is left alone and said so", _DLT_NothingReads)

; The two readings around a damaged line each hold the same trigger: only the whole
; file shows it twice, and the second one is left out like any other damaged line.
_DLT_RepeatedAcrossDamage() {
	global _DLT_DAMAGED
	Read := HotstringReadableSource.Read("[[near]]`n" . _DLT_Row("zzfirst") . "`n" . _DLT_DAMAGED . "`n" . _DLT_Row("zzfirst") . "`n" . _DLT_Row("zzlast") . "`n")
	AssertEqual("3 4", ArrayJoin(Read.lines, " "), "the damaged line and the repeated one")
	AssertTrue(IsObject(Read.document), "what is left reads")
	AssertContains(Read.text, "zzlast")
}
Test("damaged lines: a trigger repeated after a damaged line costs that line alone", _DLT_RepeatedAcrossDamage)
