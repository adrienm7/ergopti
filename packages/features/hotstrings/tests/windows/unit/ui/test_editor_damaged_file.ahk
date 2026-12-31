; tests/unit/hotstrings/ui/test_editor_damaged_file.ahk

; ==============================================================================
; MODULE: Saving From the Editor Opened on a Damaged File
; DESCRIPTION:
; The editor opens on a personal file one line of which is damaged, and no save
; can succeed from it. The user is told so, with the number of the line and never
; its text. A file another program holds keeps its own message.
; ==============================================================================

#Requires AutoHotkey v2.0





; ===========================
; ===========================
; ======= 1/ Messages =======
; ===========================
; ===========================

; Every message of one save of the file Text: the toast of the page, then the notice.
; Before runs on the path between the opening and the save, its answer is kept until the end.
_EDF_Save(Text, Before := 0) {
	Told := []
	Body(Source, Path, Window) {
		Page := [[_HsEdWeb_Eval, (Script) => Told.Push(Script)], [NotifierSend, (Message, Options) => Told.Push("notice " . Message)],
			[t, (Key) => "[" . Key . "]" . (Key == "editor.hotstrings.err_file_line" ? "{1}" : "")], [LoggerSuccess, (*) => Told.Push("saved")],
			[ReloadPersonalHotstrings, (*) => true]]
		Data := ReadPersonalToml(true)
		if !Data["sections"].Has("a")
			Data := _PRS_Model()
		Data["sections"]["a"]["entries"].Push(_PSV_Row("new"))
		Held := IsObject(Before) ? Before.Call(Path) : 0
		_HUI_With(Page, () => _HsEdWeb_Save(Map("sections_order", Data["sections_order"], "sections", Data["sections"])))
		if IsObject(Held)
			Held.Close()
		if !IsObject(Before)
			AssertExact(Text, FSReadUtf8Exact(Path), "the file stays as it was")
	}
	_PRS_WithFile(Text, (Path, Logged) => _PWC_Opened(Path, Body))
	return _HUI_Join(Told, "`n")
}

_EDF_Both(Message) => _HsEdWeb_SaveFailureJs(Message) . "`nnotice " . Message

_EDF_Line(Number) => _EDF_Both("[editor.hotstrings.err_file_line]" . Number)

_EDF_Damaged() {
	; The damaged line is the third of a file that starts with « [[a]] ».
	for Broken in _PBL_Broken()
		AssertExact(_EDF_Line(3), _EDF_Save(_PBL_Text(Broken)), "damaged line " . A_Index)
	Wide := _PSV_Line("n", "y", ", priority = 99999999999999999999")
	AssertExact(_EDF_Line(3), _EDF_Save(_PBL_Text(Wide)), "a priority past 64 bits")
	AssertExact(_EDF_Line(3), _EDF_Save(_PBL_Text(_PSV_Line("x"))), "a hotstring written twice")
}
Test("editor damaged file: the user is told which line to correct (editor-damaged-file)", _EDF_Damaged)

_EDF_Counted() {
	; What stands before the damaged line: a comment, blank lines, a text on several lines.
	Long := "[notes]`nlong = '''one`ntwo`nthree'''`n"
	AssertExact(_EDF_Line(9), _EDF_Save("# mine`n`n" . Long . _PBL_Text("broken line")))
	AssertExact(_EDF_Line(9), _EDF_Save(StrReplace("# mine`n`n" . Long . _PBL_Text("broken line"), "`n", "`r`n")), "a file of Windows")
	AssertExact(_EDF_Line(9), _EDF_Save(StrReplace("# mine`n`n" . Long . _PBL_Text("broken line"), "`n", "`r")), "lines that end in a return")
	AssertExact(_EDF_Line(2), _EDF_Save("[[a]]`nbroken line"), "the last line")
	; The editor joins the two names of a section before it reads the file.
	Names := '[_meta.sections.a]`ndelay = 1`n[_meta.sections]`na = "First"`n'
	AssertExact(_EDF_Line(7), _EDF_Save(Names . _PBL_Text("broken line")), "the line of the file, not of the joined text")
	AssertExact(_EDF_Line(2), _EDF_Save('[_meta.sections.a]`nbroken line`n[_meta.sections]`na = "First"`n' . _PBL_Text("")), "after the joined name")
	AssertExact(_EDF_Line(4), _EDF_Save("[_meta.sections.a]`ndelay = 1`n[_meta.sections]`na = 'never closed`n" . _PBL_Text("")), "the joined name itself")
}
Test("editor damaged file: the number is the one a text editor shows (editor-damaged-file)", _EDF_Counted)

; A byte order mark stands before the first line and is no part of it.
_EDF_Marked() {
	Names := '[_meta.sections]`na = "First"`n[_meta.sections.a]`ndelay = 1`n'
	AssertExact(0, PersonalTomlContentFault(Names . _PBL_Text("# a note")), "control: without the mark")
	AssertExact(0, PersonalTomlContentFault(Chr(0xFEFF) . Names . _PBL_Text("# a note")), "the names under the first line are joined")
	Fault := PersonalTomlContentFault(Chr(0xFEFF) . Names . _PBL_Text("broken line"))
	AssertExact(7, Fault.Line, "and the damaged line keeps its number")
	AssertExact(Chr(0xFEFF) . '[_meta.sections]`n[_meta.sections.a]`ndescription = "First"`ndelay = 1`n', _PersonalTomlJoinNames(Chr(0xFEFF) . Names),
		"the mark stays where it was")
}
Test("editor damaged file: a file with a byte order mark is read whole (editor-damaged-file)", _EDF_Marked)

_EDF_NoNumber() {
	; Valid TOML, yet the same hotstring in two parts of one section belongs to neither.
	Twice := "[[a]]`n" . _PSV_Line("x") . "`n[[a]]`n" . _PSV_Line("x") . "`n"
	AssertExact(_EDF_Both("[editor.hotstrings.err_file_invalid]"), _EDF_Save(Twice))
}
Test("editor damaged file: without a known line the file is said not valid (editor-damaged-file)", _EDF_NoNumber)

_EDF_Held() {
	Good := '# mine`n[_meta.sections]`na = "First"`n[_meta.sections.a]`ndelay = 1`n' . _PBL_Text("# a note")
	Busy := _EDF_Both("[editor.hotstrings.err_write]")
	AssertExact(Busy, _EDF_Save(Good, (Path) => FileOpen(Path, "r-rwd")), "nobody else may read it")
	AssertExact(Busy, _EDF_Save(Good, (Path) => FileOpen(Path, "r-wd")), "nobody else may write it")
	AssertExact(0, PersonalTomlContentFault(Good), "a file that can be saved has no fault")
	AssertExact(0, PersonalTomlContentFault(""), "nor has an empty one")
	AssertContains(_EDF_Save(Good, (Path) => 0), "saved", "once released it is saved")
}
Test("editor damaged file: a file another program holds keeps its message (editor-damaged-file)", _EDF_Held)

_EDF_Texts() {
	for Key, Number in Map("editor.hotstrings.err_file_line", 1, "editor.hotstrings.err_file_invalid", 0) {
		Text := t(Key)
		AssertTrue(Text != Key, "the text exists")
		AssertEqual(Number, InStr(Text, "{1}") ? 1 : 0, "the place of the number")
		AssertContains(Text, "personal_hotstrings.toml")
	}
}
Test("editor damaged file: both messages name the file (editor-damaged-file)", _EDF_Texts)

_EDF_NoOrder() {
	Good := _PBL_Text("# a note")
	Refuse(This, Data, &Detail) {
		Detail := "candidate sections_order is not an Array"
		return false
	}
	Fault := _EXP_WithPorts(Map(_PersonalTomlCanonicalSectionOrder, Refuse), () => PersonalTomlContentFault(Good))
	AssertTrue(IsObject(Fault), "a file whose sections have no order cannot be saved")
	AssertExact(0, Fault.Line, "and no line of it is at fault")
}
Test("editor damaged file: sections without an order are a fault of no line (editor-damaged-file)", _EDF_NoOrder)
