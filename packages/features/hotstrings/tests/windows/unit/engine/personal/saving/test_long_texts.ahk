; packages/features/hotstrings/tests/windows/unit/engine/personal/saving/test_long_texts.ahk

; ==============================================================================
; MODULE: Personal Files With Long Texts
; DESCRIPTION:
; A long text of the user, full of quotes and backslashes, is read like any
; other. The regular expressions once kept one level of memory for each of its
; characters, so one such hotstring made the reader raise an error, and with it
; every other hotstring of the file was lost, as the editor that shows them.
; ==============================================================================

#Requires AutoHotkey v2.0





; ===============================
; ===============================
; ======= 1/ The readers  =======
; ===============================
; ===============================

; As long as a page of code pasted in one hotstring.
global _LTX_PAIRS := 20000

_LTX_Repeated(Text) => StrReplace(Format("{:" . _LTX_PAIRS . "}", ""), " ", Text)

_LTX_Entry(Trigger, Output) => '"' . Trigger . '" = { output = "' . Output . '", is_word = true, auto_expand = false, is_case_sensitive = false, final_result = false }`n'

_LTX_Hotstrings() {
	Long := _LTX_Repeated('\"')
	Result := ReadPersonalToml(true, 0, "[[a]]`n" . _LTX_Entry("one", "1") . _LTX_Entry("page", Long) . _LTX_Entry("two", "2"))
	Entries := Result["sections"]["a"]["entries"]
	AssertEqual(3, Entries.Length, "the hotstrings around the long one are read too")
	AssertExact("1", Entries[1]["output"])
	AssertTrue(Entries[2]["output"] == _LTX_Repeated('"'), "the long one is whole")
	AssertExact("2", Entries[3]["output"])
}
Test("personal long texts: a long hotstring full of quotes hides no other (personal-long-texts)", _LTX_Hotstrings)

_LTX_LongTrigger() {
	Result := ReadPersonalToml(true, 0, "[[a]]`n" . _LTX_Entry(_LTX_Repeated("\\"), "1") . _LTX_Entry("two", "2"))
	Entries := Result["sections"]["a"]["entries"]
	AssertEqual(2, Entries.Length)
	AssertTrue(Entries[1]["trigger"] == _LTX_Repeated("\"), "the trigger is whole")
}
Test("personal long texts: a long trigger is read (personal-long-texts)", _LTX_LongTrigger)

_LTX_Descriptions() {
	for Text in ["é", '\"'] {
		Long := _LTX_Repeated(Text), Plain := StrReplace(Long, '\"', '"')
		Result := ReadPersonalToml(true, 0, '[_meta.sections]`na = "' . Long . '"`nb = "short"`n[[a]]`n[[b]]`n')
		AssertTrue(Result["sections"]["a"]["description"] == Plain, "the description is whole: " . Text)
		AssertExact("short", Result["sections"]["b"]["description"], "and the next one is read")
	}
}
Test("personal long texts: a long description is shown (personal-long-texts)", _LTX_Descriptions)





; =================================
; =================================
; ======= 2/ The settings =========
; =================================
; =================================

_LTX_SettingsWindow() {
	Path := A_Temp . "\long_texts_" . A_TickCount . "_" . Random(100000, 999999) . ".toml"
	Long := _LTX_Repeated('\"'), Plain := _LTX_Repeated('"')
	Text := '[_meta.sections]`na = "' . Long . '"`nb = { fr = "' . Long . '", en = "' . Long . '" }`nd = { de = "' . Long . '" }`n[_meta.sections.c]`ndescription = "' . Long . '"`n[[a]]`n[[b]]`n[[c]]`n[[d]]`n'
	FileAppend(Text, Path, "UTF-8-RAW")
	try {
		Sections := _HCW_GetSections({ Path: Path, IsPersonal: true, IsExtension: false }, (File) => FileRead(File, "UTF-8"))
		AssertEqual(4, Sections.Length)
		for Section in Sections
			AssertTrue(Section.Title == Plain, "the settings window shows the whole description of « " . Section.Name . " »")
	} finally FileDelete(Path)
}
Test("personal long texts: the settings window lists sections of a long description (personal-long-texts)", _LTX_SettingsWindow)





; =====================================
; =====================================
; ======= 3/ A damaged escape =========
; =====================================
; =====================================

; TOML forbids half a character. The others are read, no save loses the line, and
; the file of the user keeps its bytes until it can be read whole.
_LTX_Damaged() {
	Text := '[_meta.sections]`na = "\uD800"`n[[a]]`n' . _LTX_Entry("one", "1") . _LTX_Entry("x", "\uD800") . _LTX_Entry("two", "2")
	Body(Path, Logged) {
		Entries := ReadPersonalToml(true)["sections"]["a"]["entries"]
		AssertExact("one two", Entries[1]["trigger"] . " " . Entries[2]["trigger"], "the others are read")
		Data := ReadPersonalToml(true), Data["sections"]["a"]["entries"].Push(_PSV_Row("new"))
		AssertEqual(PERSONAL_TOML_COMMIT_FAILED, PersonalTomlCommitAndReload(Data, , , , , (*) => 0), "no save writes over the line")
		AssertExact(Text, FSReadUtf8Exact(Path), "the file is neither emptied nor written again")
		_HCW_GetSections({ Path: Path, IsPersonal: true, IsExtension: false }, (File) => FileRead(File, "UTF-8"))
	}
	_PRS_WithFile(Text, Body)
}
Test("personal long texts: a damaged escape costs no other hotstring and no byte of the file (personal-long-texts)", _LTX_Damaged)
