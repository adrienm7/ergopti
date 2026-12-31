; tests/unit/hotstrings/engine/personal/saving/test_rows_left_alone.ahk

; ==============================================================================
; MODULE: What The Personal Editor Does Not Show
; DESCRIPTION:
; Which lines of the user's file are no hotstring of the editor, how a line
; written tightly is rewritten or removed, and what a list that looks like a
; section does to a save.
; ==============================================================================

#Requires AutoHotkey v2.0





; ===================================
; ===================================
; ======= 1/ Lines left alone =======
; ===================================
; ===================================

; The line « x = { … } » with its text and its four flags, then Extra.
_PKO_Row(Extra := "") => _PSV_Line("x", , Extra)

; The reader answers false, never another true or empty value, for such a line.
_PKO_NotShown() {
	Refused(Label, Line) => AssertExact(0, _PersonalTomlTypedEntry(Line, 1), Label)
	Refused("a word alone", "word")
	Refused("a word alone that is no key", "two words")
	Refused("a key of two parts", 'a.x = { output = "y", is_word = false, auto_expand = false, is_case_sensitive = false, final_result = false }')
	for Value in ["3", '"text"', "true", "1.5", "[1, 2]", "[]", ""]
		Refused("a value that is no table: " . Value, "x = " . Value)
	Refused("an action that is no name", _PKO_Row(", action = 3"))
	Refused("no text", "x = { is_word = false, auto_expand = false, is_case_sensitive = false, final_result = false }")
	Refused("a text that is a number", 'x = { output = 3, is_word = false, auto_expand = false, is_case_sensitive = false, final_result = false }')
	Refused("a text never closed", 'x = { output = "y')
	Refused("a priority too high", _PKO_Row(", priority = 101"))
	for Value in ["3", '"b"', '["b", 3]']
		Refused("results that are no list of texts: " . Value, _PKO_Row(", alternatives = " . Value))
	for Value in ["3", '"true"', "1.5", "[true]", "{ Value = true }"] {
		for Field in ["is_word", "auto_expand", "is_case_sensitive", "final_result"]
			Refused(Field . " = " . Value, StrReplace(_PKO_Row(), Field . " = false", Field . " = " . Value))
		for Field in ["is_case_sensitive_strict", "template", "enabled"]
			Refused(Field . " = " . Value, _PKO_Row(", " . Field . " = " . Value))
	}
	for Field in ["is_word", "auto_expand", "is_case_sensitive", "final_result"]
		Refused("without " . Field, StrReplace(_PKO_Row(), ", " . Field . " = false"))
}
Test("personal rows: a line that is no whole hotstring is not shown (personal-rows-left-alone)", _PKO_NotShown)

; TOML allows a member with an empty name: it is one more the editor does not know.
_PKO_EmptyName() {
	Row := _PKO_Row(', "" = 3')
	Entry := _PersonalTomlTypedEntry(Row, 4)
	AssertTrue(Entry is Map, "a member without a name does not hide the row")
	AssertExact("x y 4", Entry["trigger"] . " " . Entry["output"] . " " . Entry["line_index"], "the row is shown as written")
	_PSV_AssertSaves("a member without a name is kept", "[[a]]`n" . Row, _PSV_Change.Bind(Map("output", "z")),
		"[[a]]`n" . _PSV_Line("x", "z", ', "" = 3') . "`n" . _PSV_Meta())
}
Test("personal rows: a member without a name hides nothing (personal-rows-left-alone)", _PKO_EmptyName)





; ==================================
; ==================================
; ======= 2/ Lines rewritten =======
; ==================================
; ==================================

_PKO_Tight() {
	Row := 'x={output="y",is_word=false,auto_expand=false,is_case_sensitive=false,final_result=false}#note'
	_PSV_AssertSaves("a tight row changed", "[[a]]`n" . Row, _PSV_Change.Bind(Map("output", "z")),
		"[[a]]`n" . _PSV_Line("x", "z") . "#note`n" . _PSV_Meta())
	_PSV_AssertSaves("a tight row removed", "[[a]]`n" . Row, (Data) => _PSV_Rows(Data, "a").RemoveAt(1),
		"[[a]]`n#note`n" . _PSV_Meta())
}
Test("personal save: a row written without spaces changes like any other (personal-rows-left-alone)", _PKO_Tight)

_PKO_Pieces() {
	AssertExact(_PSV_Line("x") . "`n", _PersonalTomlRenderEntry(_PSV_Row("x")), "a row alone ends its line")
	Content := "a"
	_PersonalTomlAppendSource(&Content, "", "`n")
	AssertExact("a", Content, "nothing added leaves the text as it was, without a line break")
	_PersonalTomlAppendSource(&Content, "b", "`n")
	AssertExact("a`nb", Content, "a line added starts on its own line")
}
Test("personal save: a line ends once (personal-rows-left-alone)", _PKO_Pieces)

; The first character of a file is its mark only when it is one.
_PKO_FirstCharacter() {
	Note := "#" . Chr(0xFEFF) . " mine`n[[a]]`n"
	_PSV_AssertSaves("a mark inside the first comment", Note . _PSV_Line("x"), _PSV_Change.Bind(Map("output", "z")),
		Note . _PSV_Line("x", "z") . "`n" . _PSV_Meta())
}
Test("personal save: the first comment keeps its first character (personal-rows-left-alone)", _PKO_FirstCharacter)

; A model made without a description gives a new file the usual one.
_PKO_NewFile() {
	Bare(Data) {
		Data.Delete("meta_description")
		_PSV_Section(Data, "a", "First", _PSV_Row("x"))
	}
	Usual := t("editor.hotstrings.meta_desc")
	AssertTrue(Usual != "" && Usual != t(""), "the usual description is a text of its own")
	_PSV_AssertSaves("a new file", "", Bare, "[[a]]`n" . _PSV_Line("x") . "`n[_meta]`ndescription = " . TOML_RenderString(Usual) . "`n"
		. SubStr(_PSV_Meta('a = "First"'), 9))
}
Test("personal save: a new file says what it is (personal-rows-left-alone)", _PKO_NewFile)





; ================================================
; ================================================
; ======= 3/ Lists that look like sections =======
; ================================================
; ================================================

_PKO_DropFirst(Data) {
	Data["sections"].Delete(Data["sections_order"].RemoveAt(1))
}

; A list of lists written over several lines has a line that reads as a section.
_PKO_ListAsSection() {
	Numbers := "k = [`n[[1]]`n]`n", Row := "[[a]]`n" . _PSV_Line("x")
	_PSV_AssertSaves("the false section removed", Numbers . Row, _PKO_DropFirst, Numbers . Row . "`n" . _PSV_Meta())
	_PSV_AssertSaves("a false section whose name is no key", 'k = [`n[["p`tq"]]`n]`n' . Row, _PKO_DropFirst,
		"! A TOML key contains a control character")
	; Its rows have no header to go under: writing them would put them in the list's table.
	_PSV_AssertSaves("a row added to it", Numbers . "[1.more]`nz = 1`n", (Data) => _PSV_Rows(Data, "1").Push(_PSV_Row("n")),
		"! personal-projection-mismatch")
	; The order is written again, and the line that read as a section goes with it.
	_PSV_AssertSaves("a list that the save replaces", "[_meta]`nsections_order = [`n[[1]]`n]`n[1.more]`nz = 1`n", (Data) => 0,
		"! personal-projection-mismatch")
}
Test("personal save: a list that looks like a section is never filled (personal-rows-left-alone)", _PKO_ListAsSection)

; The name is judged before anything the file says of the section.
_PKO_NameNoKey() {
	Name := "b`n"
	_PSV_AssertSaves("a name that ends with a line break", '[_meta.sections]`n"b\n" = 3`n[[a]]`n' . _PSV_Line("x"),
		(Data) => _PSV_Section(Data, Name, "New"), "! Invalid TOML key path")
}
Test("personal save: a new section needs a name TOML can write (personal-rows-left-alone)", _PKO_NameNoKey)

; A value damaged by hand, « b = a[ », is no hotstring: the editor lists its neighbors only,
; and removing them leaves the line where it stands.
_PKO_DamagedValue() {
	for Damaged in ["b = a[", '"b" = a[ # note ]', "b = a{"] {
		Head := _PSV_Meta() . "[[a]]`n"
		Source := Head . _PSV_Line("x") . "`n" . Damaged . "`n" . _PSV_Line("z") . "`n"
		AssertEqual(2, _PSV_Rows(ReadPersonalToml(true, 0, Source), "a").Length, "it is not listed: " . Damaged)
		_PSV_AssertSaves(Damaged, Source, (Data) => _PSV_Rows(Data, "a").RemoveAt(1),
			Head . Damaged . "`n" . _PSV_Line("z") . "`n")
		_PSV_AssertSaves(Damaged, Source, (Data) => _PSV_Rows(Data, "a").Length := 0, Head . Damaged . "`n")
		AssertExact("! unowned-personal-section", _PSV_Save(Source, (Data) => _PSV_Drop("a", Data)), "a section goes with its own rows only")
	}
}
Test("personal save: the hotstrings beside a damaged value can be removed (personal-rows-left-alone)", _PKO_DamagedValue)
