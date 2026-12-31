; tests/unit/hotstrings/engine/personal/saving/test_saved_text.ahk

; ==============================================================================
; MODULE: The Personal Hotstrings File, As Saved
; DESCRIPTION:
; The exact text the editor leaves in the user's file: what changed is
; rewritten, what the user wrote by hand around it is kept.
; ==============================================================================

#Requires AutoHotkey v2.0





; ==========================
; ==========================
; ======= 1/ Helpers =======
; ==========================
; ==========================

; The model the editor would save after Edit changed the one read from Source.
; Answers the new text, or « ! reason » when the save is refused.
_PSV_Save(Source, Edit) {
	Data := ReadPersonalToml(true, 0, Source)
	try Edit.Call(Data)
	catch as Err
		throw Error("the edit failed: " . Err.Message)
	try return _PersonalTomlPreserveModel(Source, Data, _PersonalTomlCanonicalSectionOrder(Data, &Detail))
	catch as Err
		return "! " . Err.Message
}

; A new row as the editor makes it.
_PSV_Row(Trigger, Output := "y", Extra := Map()) {
	Row := Map("trigger", Trigger, "output", Output, "is_word", false, "auto_expand", false, "is_case_sensitive", false, "final_result", false)
	for Field, Value in Extra
		Row[Field] := Value
	return Row
}

_PSV_Rows(Data, Name) => Data["sections"][Name]["entries"]

_PSV_Section(Data, Name, Description, Rows*) {
	Data["sections"][Name] := Map("description", Description, "entries", Rows)
	Data["sections_order"].Push(Name)
}

; The end of a row: the four flags every row carries, then Extra.
_PSV_Tail(Extra := "") => ", is_word = false, auto_expand = false, is_case_sensitive = false, final_result = false" . Extra . " }"

; The settings the editor always writes: the order of the sections, their names.
_PSV_Meta(Names := 'a = "a"', Order := '"a"') => "[_meta]`nsections_order = [" . Order . "]`n[_meta.sections]`n" . Names . "`n"

; One row « Trigger = Output » with its four flags, then Extra.
_PSV_Line(Trigger, Output := "y", Extra := "") => Chr(34) . Trigger . Chr(34) . ' = { output = "' . Output . '"' . _PSV_Tail(Extra)

_PSV_AssertSaves(Label, Source, Edit, Expected) {
	Saved := _PSV_Save(Source, Edit)
	AssertTrue(Saved == Expected, Label . ": " . StrReplace(Saved, "`n", "``n"))
}

_PSV_Change(Changes, Data) {
	for Field, Value in Changes
		_PSV_Rows(Data, "a")[1][Field] := Value
}

_PSV_Drop(Name, Data) {
	Data["sections"].Delete(Name)
	Data["sections_order"].Pop()
}





; =======================
; =======================
; ======= 2/ Rows =======
; =======================
; =======================

_PSV_Fields() {
	Head := "[[a]]`n", X := _PSV_Line("x"), Q := Chr(34)
	Saves(Label, Row, Changes, Expected) => _PSV_AssertSaves(Label, Head . Row, _PSV_Change.Bind(Changes), Head . Expected . "`n" . _PSV_Meta())
	Saves("nothing changed", "x   = {output='y', is_word=false,auto_expand=false, is_case_sensitive=false, final_result=false}", Map(),
		"x   = {output='y', is_word=false,auto_expand=false, is_case_sensitive=false, final_result=false}")
	Saves("another text", X, Map("output", "z"), _PSV_Line("x", "z"))
	for Index, Field in ["is_word", "auto_expand", "is_case_sensitive", "final_result"]
		Saves(Field, X, Map(Field, true), StrReplace(X, Field . " = false", Field . " = true"))
	Saves("every option", X, Map("is_case_sensitive_strict", true, "template", true, "alternatives", ["b`tc"], "pick", "random", "priority", 4, "enabled", false),
		_PSV_Line("x", , ', is_case_sensitive_strict = true, template = true, alternatives = ["b{tab}c"], pick = "random", priority = 4, enabled = false'))
	Full := _PSV_Line("x", , ', is_case_sensitive_strict = true, template = true, alternatives = ["b"], pick = "random", priority = 0, enabled = false, note = [1, 2]')
	Pick := (Data) => _PSV_Rows(Data, "a")[1].Delete("pick")
	_PSV_AssertSaves("the draw removed", Head . Full, (Data) => (Pick(Data), _PSV_Rows(Data, "a")[1].Delete("alternatives")),
		Head . StrReplace(Full, ', alternatives = ["b"], pick = "random"') . "`n" . _PSV_Meta())
	Full := StrReplace(Full, ', pick = "random"')
	Saves("every option removed", Full . " # keep me", Map("is_case_sensitive_strict", false, "template", false, "alternatives", [], "priority", "", "enabled", true),
		_PSV_Line("x", , ", note = [1, 2]") . " # keep me")
	Saves("a written option that changes nothing", _PSV_Line("x", , ", template = false"), Map("output", "z"), _PSV_Line("x", "z", ", template = false"))
	Saves("keys to press", X, Map("output", "a`nb{esc}`tc" . Q . "\"), _PSV_Line("x", "a{Enter}b{Escape}{Tab}c\" . Q . "\\"))
	Saves("keys of a template", X, Map("output", "a`nb`tc{esc}", "template", true), _PSV_Line("x", "a{enter}b{tab}c{esc}", ", template = true"))
	Saves("keys the editor does not know", _PSV_Line("x", , ", out = 1, word = 2"), Map("output", "z"), _PSV_Line("x", "z", ", out = 1, word = 2"))
	Saves("spaces and a note", X . "   # note", Map("output", "z"), _PSV_Line("x", "z") . "   # note")
}
Test("personal save: a row keeps what the editor does not change (personal-save-text)", _PSV_Fields)

_PSV_Actions() {
	Head := "[[a]]`n"
	Saves(Label, Row, Changes, Expected) => _PSV_AssertSaves(Label, Head . Row, _PSV_Change.Bind(Changes), Expected == "" ? "! invalid-personal-row" : Head . Expected . "`n" . _PSV_Meta())
	Saves("a row that runs an action", _PSV_Line("x"), Map("action", "volume_up"), _PSV_Line("x", , ', action = "volume_up"'))
	Saves("a changed one", 'x = { action = "volume_up", erase_trigger = false }', Map("is_word", true),
		StrReplace(_PSV_Line("x", "", ', action = "volume_up", erase_trigger = false'), "is_word = false", "is_word = true"))
	Saves("one that erases again", 'x = { action = "volume_up", erase_trigger = false }', Map("erase_trigger", true), _PSV_Line("x", "", ', action = "volume_up"'))
	Saves("an unknown action", _PSV_Line("x"), Map("action", "nope nope"), "")
	Flow := _PSV_Line("x", , ', action = "run_workflow", workflow = "wf_1"')
	Saves("a row that starts a workflow", _PSV_Line("x"), Map("action", "run_workflow", "workflow", "wf_1"), Flow)
	Saves("the same one", Flow, Map("is_word", true), StrReplace(Flow, "is_word = false", "is_word = true"))
	Typed(Data) {
		for Field in ["action", "workflow"]
			_PSV_Rows(Data, "a")[1].Delete(Field)
	}
	_PSV_AssertSaves("one that types its text again", Head . Flow, Typed, Head . _PSV_Line("x") . "`n" . _PSV_Meta())
}
Test("personal save: a row that runs an action (personal-save-text)", _PSV_Actions)

_PSV_RowList() {
	Head := "[[a]]`n", X := _PSV_Line("x"), W := _PSV_Line("w")
	Saves(Label, Source, Edit, Expected) => _PSV_AssertSaves(Label, Head . Source, Edit, SubStr(Expected, 1, 1) == "!" ? Expected : Head . Expected . "`n" . _PSV_Meta())
	Add(Trigger) => (Data) => _PSV_Rows(Data, "a").Push(_PSV_Row(Trigger, "o"))
	Saves("a new row", X, Add("n"), X . "`n" . _PSV_Line("n", "o"))
	Saves("a new row in capitals", X, Add("X"), X . "`n" . _PSV_Line("X", "o"))
	Saves("the same trigger twice", X, Add("x"), "! duplicate-personal-trigger")
	Saves("moved rows", X . "`n" . W, _PSV_Swap, W . "`n" . X)
	Saves("no row left", X . "`n" . W . " # note`n# alone`n", (Data) => Data["sections"]["a"]["entries"] := [], " # note`n# alone")
	; A line the editor does not show stays where it is, and the rows stay around it.
	Saves("beside a line it does not know", X . "`nk = 3`n" . W, (Data) => (_PSV_Change(Map("output", "z"), Data), Add("n").Call(Data)),
		_PSV_Line("x", "z") . "`nk = 3`n" . W . "`n" . _PSV_Line("n", "o"))
	Saves("a row removed there", X . "`nk = 3`n" . W, (Data) => _PSV_Rows(Data, "a").RemoveAt(1), "k = 3`n" . W)
	Saves("rows moved there", X . "`nk = 3`n" . W, _PSV_Swap, "! unowned-personal-order")
	Saves("a new row put first there", X . "`nk = 3", (Data) => _PSV_Rows(Data, "a").InsertAt(1, _PSV_Row("n")), "! unowned-personal-order")
}
Test("personal save: new, moved and removed rows (personal-save-text)", _PSV_RowList)

_PSV_Swap(Data) {
	Rows := _PSV_Rows(Data, "a")
	Rows.Push(Rows.RemoveAt(1))
}





; ===========================
; ===========================
; ======= 3/ Sections =======
; ===========================
; ===========================

_PSV_Sections() {
	Mark := Chr(0xFEFF), X := _PSV_Line("x"), W := _PSV_Line("w"), Z := _PSV_Line("x", "z"), Head := "[[a]]`n", Edited := _PSV_Change.Bind(Map("output", "z"))
	First(Data) => _PSV_Section(Data, "a", "First", _PSV_Row("x"))
	Meta := _PSV_Meta(), Both := _PSV_Meta('a = "a"`nb = "b"', '"a", "b"')
	_PSV_AssertSaves("an empty file", "", First, Head . X . "`n[_meta]`ndescription = " . TOML_RenderString(t("editor.hotstrings.meta_desc")) . "`n"
		. SubStr(_PSV_Meta('a = "First"'), 9))
	_PSV_AssertSaves("a described empty file", "", (Data) => (First(Data), Data["meta_description"] := "Mine"), Head . X . '`n[_meta]`ndescription = "Mine"`n' . SubStr(_PSV_Meta('a = "First"'), 9))
	_PSV_AssertSaves("a file with only its mark", Mark, First, Mark . Head . X . "`n" . _PSV_Meta('a = "First"'))
	_PSV_AssertSaves("a marked file", Mark . Head . X, Edited, Mark . Head . Z . "`n" . Meta)
	_PSV_AssertSaves("Windows line ends", "[[a]]`r`n" . X . "`r`n", Edited, "[[a]]`r`n" . Z . "`r`n" . StrReplace(Meta, "`n", "`r`n"))
	_PSV_AssertSaves("a new section", Head . X, (Data) => _PSV_Section(Data, "b", "Second", _PSV_Row("n"), _PSV_Row("m")),
		Head . X . "`n[[b]]`n" . _PSV_Line("n") . "`n" . _PSV_Line("m") . "`n" . _PSV_Meta('a = "a"`nb = "Second"', '"a", "b"'))
	_PSV_AssertSaves("a section removed", Head . X . "`n[[b]] # gone`n" . X . " # and this`n# free`n[other]`nk = 1`n", _PSV_Drop.Bind("b"),
		Head . X . "`n # gone`n # and this`n# free`n[other]`nk = 1`n" . Meta)
	_PSV_AssertSaves("a section written twice becomes one", Head . X . "`n[[b]]`n[[a]] # again`n" . W . "`n[[a]]`n", Edited, Head . Z . "`n" . W . "`n[[b]]`n # again`n" . Both)
	for Edit in [Edited, (Data) => _PSV_Rows(Data, "a").RemoveAt(1)]
		_PSV_AssertSaves("the same trigger in both", Head . X . "`n[[a]]`n" . Z, Edit, "! duplicate-personal-trigger")
	Named := '[_meta]`nsections_order = ["a"]`n[_meta.sections]`na = "a"`n' . Head
	_PSV_AssertSaves("no line end after the last row", Named . X . "`n" . W, Edited, Named . Z . "`n" . W)
	_PSV_AssertSaves("a section in capitals", "[[Abc]]`n" . X, (Data) => _PSV_Rows(Data, "abc")[1]["output"] := "z", "[[Abc]]`n" . Z . "`n" . _PSV_Meta('abc = "abc"', '"abc"'))
	_PSV_AssertSaves("two spellings of a section", Head . X . "`n[[A]]`n" . W, Edited, "! ambiguous-personal-section-owner")
	_PSV_AssertSaves("a line that is no TOML", Head . X . "`nbroken line`n", Edited, "! unclassified-personal-source")
}
Test("personal save: sections added, removed and merged (personal-save-text)", _PSV_Sections)

; What the editor never shows is never lost with a section it removes.
_PSV_HiddenData() {
	X := _PSV_Line("x"), Head := "[[a]]`n", Drop := _PSV_Drop.Bind("a"), Child := "`n[a.more]`nk = 3`n"
	_PSV_AssertSaves("an unknown line", Head . "k = 3`n", Drop, "! unowned-personal-section")
	_PSV_AssertSaves("a table of the section", Head . X . Child, Drop, "! unowned-personal-section")
	_PSV_AssertSaves("the same table, section kept", Head . X . Child, (Data) => _PSV_Rows(Data, "a").Push(_PSV_Row("n")), Head . X . "`n" . _PSV_Line("n") . Child . _PSV_Meta())
	_PSV_AssertSaves("a table of a section in capitals", "[[Abc]]`n" . X . "`n[Abc.more]`nk = 3`n", _PSV_Drop.Bind("abc"), "! unowned-personal-section")
	for Header in ["[b.more]", "[A.more]", "[b]", "[A]"]
		_PSV_AssertSaves("a table of another one", Head . X . "`n" . Header . "`nk = 3`n", Drop, Header . "`nk = 3`n[_meta]`nsections_order = []`n")
}
Test("personal save: data the editor does not show is never lost (personal-save-text)", _PSV_HiddenData)

_PSV_Names() {
	Tail := "[[a]]`n" . _PSV_Line("x"), Order := '`n[_meta]`nsections_order = ["a"]`n'
	Saves(Label, Meta, Name, Expected) => _PSV_AssertSaves(Label, Meta . Tail, (Data) => Data["sections"]["a"]["description"] := Name, SubStr(Expected, 1, 1) == "!" ? Expected : Expected . Tail . Order)
	Own := '[_meta.sections.a]`ncolor = "#123456"`n'
	Saves("a new name", '[_meta.sections]`na = "Old"`n', 'New "one"', '[_meta.sections]`na = "New \"one\""`n')
	Saves("beside the section's own settings", Own . 'description = "Old"`n', "New", Own . 'description = "New"`n')
	Saves("a section with settings and no name", Own, "New", '[_meta.sections.a]`ndescription = "New"`ncolor = "#123456"`n')
	for Hidden in ["{ color = 3 }", "3", '["x"]'] {
		Saves("a name the editor cannot read", "[_meta.sections]`na = " . Hidden . "`n", "New", "! unowned-personal-description")
		Saves("left alone", "[_meta.sections]`na = " . Hidden . "`n", "a", "[_meta.sections]`na = " . Hidden . "`n")
	}
	Saves("a name beside the settings of the section", '[_meta.sections]`na = { description = "Old", color = 3 }`n', "New",
		'[_meta.sections]`na = { description = "New", color = 3 }`n')
	Saves("another section has a name", '[_meta.sections]`nb = "B"`n' . Own, "New", '[_meta.sections]`nb = "B"`n[_meta.sections.a]`ndescription = "New"`ncolor = "#123456"`n')
	Saves("all the names on one line", "[_meta]`nsections = { a = 3 }`n", "New", "! unowned-personal-description")
	for Meta in ["[_meta]`nsections = 3`n", "_meta = 3`n"]
		Saves("no place for the settings", Meta, "New", "! Configuration update collides with a retained scalar or array")
	for Meta in ["[_META]`nx = 1`n", "[[_meta]]`n[_meta.Sections]`nb = 'B'`n", "[_meta]`nSections_Order = []`n", "[_meta.Sections]`nb = 'B'`n", "[_meta.sections]`nA = 'B'`n", "[_META.x]`ny = 1`n"]
		Saves("another spelling of a setting", Meta, "a", "! ambiguous-personal-metadata")
}
Test("personal save: the names of the sections (personal-save-text)", _PSV_Names)

; Whatever goes wrong while a row is written, the text is read back before the
; file is touched, and a row it does not give refuses the save.
_PSV_ReadBack() {
	X := _PSV_Line("x"), Wrong := [_PSV_Line("w"), _PSV_Line("x", "z"), X . "`n" . _PSV_Line("w"), "# nothing", _PSV_Line("x", "y{Enter}")]
	for Field in ["is_word", "auto_expand", "is_case_sensitive", "final_result"]
		Wrong.Push(StrReplace(X, Field . " = false", Field . " = true"))
	for Extra in ["is_case_sensitive_strict = true", "template = true", "priority = 4", 'alternatives = ["b"]', 'pick = "random"']
		Wrong.Push(_PSV_Line("x", , ", " . Extra))
	Saved(Line) => _HUI_With([[_PersonalTomlRenderEntry, (Entry, Original, Eol) => Line . Eol]], () => _PSV_Save("[[a]]`n" . X, (Data) => 0))
	AssertTrue(Saved(X) == "[[a]]`n" . X . "`n" . _PSV_Meta(), Saved(X))
	for Line in Wrong
		AssertTrue(Saved(Line) == "! personal-projection-mismatch", Line . " gives " . Saved(Line))
}
Test("personal save: a text that does not read back as it was asked is never written (personal-save-text)", _PSV_ReadBack)

; The file is the user's: a writer that adds a byte order mark must not add one to it.
_PST_NoMarkAdded() {
	Mark := Chr(0xFEFF), Source := '[[a]]`n"x" = { output = "y" }`n'
	Marked(This, Args*) {
		Patched := (Func.Prototype.Call)(TOML_BuildConfigDocumentCandidate, Args*).Clone()
		Patched["content"] := Mark . LTrim(Patched["content"], Mark)
		return Patched
	}
	Saved(Text) {
		Data := ReadPersonalToml(true, 0, Text)
		return _EXP_WithPorts(Map(TOML_BuildConfigDocumentCandidate, Marked),
			() => _PersonalTomlPreserveModel(Text, Data, _PersonalTomlCanonicalSectionOrder(Data, &Detail)))
	}
	AssertTrue(SubStr(Saved(Source), 1, 1) != Mark, "a file without a mark gets none")
	AssertTrue(SubStr(Saved(Mark . Source), 1, 1) == Mark, "a file that had one keeps it")
}
Test("saved text: a save adds no byte order mark", _PST_NoMarkAdded)
