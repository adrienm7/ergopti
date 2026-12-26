; tests/unit/hotstrings/engine/personal/saving/test_section_settings.ahk

; ==============================================================================
; MODULE: A Section's Name And Its Settings
; DESCRIPTION:
; The editor names a section, the settings window gives it a delay, a color or a
; rank. Both write the same file and neither may stop the other.
;
; ROOT CAUSE ENCODED:
; The editor wrote « words = "Name" » and the window then added the table
; [_meta.sections.words]. The same key as a text and as a table is no TOML: from
; then on every save of the editor was refused.
; ==============================================================================

#Requires AutoHotkey v2.0





; ===========================
; ===========================
; ======= 1/ Together =======
; ===========================
; ===========================

_PSS_Together() {
	Body(Path, Logged) {
		AssertTrue(WritePersonalToml(_PRS_Model()) == true)
		AssertTrue(_HCW_PatchTomlMeta(Path, "a", "delay", 0.5) == true)
		Data := ReadPersonalToml(true)
		AssertEqual("a=First: x>y/@2", _PFR_Text(Data), "the section keeps its name")
		AssertEqual(0.5, ParseTomlGroupConfig("__personal__", Path).Sections["a"].Delay)
		Data["sections"]["a"]["entries"][1]["output"] := "z"
		Data["sections"]["a"]["description"] := "Mine"
		AssertTrue(WritePersonalToml(Data) == true, _PRS_Take(Logged))
		AssertEqual("a=Mine: x>z/@2", _PFR_Text(ReadPersonalToml(true)))
		_ParseTomlGroupConfig_InvalidatePath(Path)
		AssertEqual(0.5, ParseTomlGroupConfig("__personal__", Path).Sections["a"].Delay, "and the editor keeps the delay")
		AssertEqual("", _PRS_Take(Logged))
	}
	_PRS_WithFile("", Body)
}
Test("section settings: a named section takes a delay and can still be saved (section-name-and-settings)", _PSS_Together)

; The settings of a file count wherever they are written.
_PSS_AnyPlace() {
	Settings := '[_meta]`npriority = 7`n[_meta.sections.a]`ndelay = 0.5`ncolor = "#123456"`n[other]`npriority = 9`n', Rows := "[[a]]`n" . _PSV_Line("x") . "`n[[b]]`npriority = 3`n"
	for Text in [Settings . Rows, Rows . Settings, "[[c]]`n" . Settings . Rows, StrReplace(Rows . Settings, "`n", "`r`n")] {
		Read(Path, Logged) {
			_ParseTomlGroupConfig_InvalidatePath(Path)
			return ParseTomlGroupConfig("__personal__", Path)
		}
		Config := _PRS_WithFile(Text, Read)
		AssertEqual("7 0.5 #123456 1", Config.Priority . " " . Config.Sections["a"].Delay . " " . Config.Sections["a"].Color . " " . Config.Sections.Count, "place " . A_Index)
	}
}
Test("section settings: they count before and after the hotstrings (section-name-and-settings)", _PSS_AnyPlace)

; Files the fault has already reached are put right by the next save.
_PSS_Repaired() {
	Row := "[[a]]`n" . _PSV_Line("x") . "`n"
	Damaged := '[_meta]`nsections_order = ["a"]`n[_meta.sections]`na = "First"`nb = "Second"`n' . Row . "`n[_meta.sections.a]`ndelay = 0.500"
	_PSV_AssertSaves("a damaged file", Damaged, (Data) => 0, '[_meta]`nsections_order = ["a"]`n[_meta.sections]`nb = "Second"`n' . Row
		. '`n[_meta.sections.a]`ndescription = "First"`ndelay = 0.500')
}
Test("section settings: a file damaged that way is put right by the next save (section-name-and-settings)", _PSS_Repaired)

_PSS_Joined() {
	Same(Expected, Text) => AssertTrue(_PersonalTomlJoinNames(Text) == Expected, _PersonalTomlJoinNames(Text))
	Names := "[_meta.sections]`n", Table := "[_meta.sections.a]`n"
	for Text in ["", "a", Names . 'a = "A"', Table . "delay = 1", Names . 'b = "B"`n' . Table, '[other]`na = "A"`n' . Table, Names . "[[a]]`na = 3`n" . Table, Names . '# a = "A"`n' . Table]
		Same(Text, Text)
	Same(Names . Table . 'description = "A"`ndelay = 1', Names . 'a = "A"`n' . Table . "delay = 1")
	Same(Names . "`n" . Table . 'description = "A" # note`r`ndelay = 1`r`n', Names . 'a = "A" # note`r`n`n' . Table . "delay = 1`r`n")
	Same(StrReplace(Names . Table . 'description = "A"`ndelay = 1', "`n", "`r`n"), StrReplace(Names . 'a = "A"`n' . Table . "delay = 1", "`n", "`r`n"))
	Same(Names . "  " . Table . 'description = "A"`n', Names . 'a = "A"`n  ' . Table)
	Same(Table . 'description = "A"`n' . SubStr(Names, 1, -1), Table . Names . 'a = "A"')
	Same(Names . Table . 'description = "Kept"', Names . 'a = "A"`n' . Table . 'description = "Kept"')
	Same(Names . "[_meta.sections.my-words] # x`ndescription = 'W'`n" . Table . "description = 'A'`n", Names . "my-words = 'W'`n" . Chr(34) . "a" . Chr(34) . "='A'`n[_meta.sections.my-words] # x`n" . Table)
}
Test("section settings: a name goes into the table of its section (section-name-and-settings)", _PSS_Joined)
