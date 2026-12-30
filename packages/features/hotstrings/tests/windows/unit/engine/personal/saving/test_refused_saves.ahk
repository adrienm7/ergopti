; tests/unit/hotstrings/engine/personal/saving/test_refused_saves.ahk

; ==============================================================================
; MODULE: Personal Hotstrings The Driver Refuses To Save
; DESCRIPTION:
; A model that is not whole never reaches the user's file: the reason is
; logged, the file keeps its text, and the next good save goes through.
; ==============================================================================

#Requires AutoHotkey v2.0





; ===========================
; ===========================
; ======= 1/ The keys =======
; ===========================
; ===========================

_PRS_Keys() {
	for Name, Aliases in Map("Escape", ["esc", "ESCAPE"], "BackSpace", ["bs", "backspace"], "Delete", ["del", "delete"], "Enter", ["return", "enter"],
		"Left", ["left"], "Right", ["right"], "Up", ["up"], "Down", ["down"], "Home", ["home"], "End", ["end"], "Tab", ["tab"],
		"PgUp", ["pgup"], "PgDn", ["pgdn"], "Insert", ["ins", "insert"], "Space", ["space"])
		for Alias in Aliases
			AssertTrue(NormaliseOutput("a{" . Alias . "}b") == "a{" . Name . "}b", NormaliseOutput("a{" . Alias . "}b"))
	for Text, Expected in Map("", "", "{", "{", "a{b", "a{b", "{}", "{}", "{Foo 2}{esc}", "{Foo 2}{Escape}", "{}{esc}", "{}{Escape}", "}{tab}{", "}{Tab}{",
		"`r`n`r`n", "{Enter}{Enter}", "`r`t", "{Enter}{Tab}")
		AssertTrue(NormaliseOutput(Text) == Expected, NormaliseOutput(Text))
	for Text, Expected in Map("`r`n`n`r`t", "{enter}{enter}{enter}{tab}", "{esc}{Left}", "{esc}{Left}")
		AssertTrue(NormaliseOutput(Text, true) == Expected, "in a template: " . NormaliseOutput(Text, true))
	Quote := Chr(34)
	AssertTrue(EscapeTomlValue("`r`n`r`n`t" . Quote . "\") == "{Enter}{Enter}{Tab}\" . Quote . "\\")
}
Test("personal save: the keys of a text are named one way (personal-save-refused)", _PRS_Keys)

_PRS_Places() {
	global ScriptInformation
	Saved := ScriptInformation
	try {
		ScriptInformation := Map("PersonalTomlPath", "A:\words.toml", "PersonalInfoTomlPath", "A:\me.toml")
		AssertEqual("A:\words.toml A:\me.toml", PersonalTomlPath() . " " . PersonalInfoTomlPath())
		ScriptInformation := Map()
		AssertEqual(A_ScriptDir . "\..\hotstrings\personal_hotstrings.toml", PersonalTomlPath())
		AssertEqual(A_ScriptDir . "\..\hotstrings\personal_info.toml", PersonalInfoTomlPath())
	} finally ScriptInformation := Saved
}
Test("personal files: where they are (personal-save-refused)", _PRS_Places)





; ==============================
; ==============================
; ======= 2/ Whole model =======
; ==============================
; ==============================

_PRS_Model(Row := unset) {
	Row := IsSet(Row) ? Row : _PSV_Row("x")
	return Map("sections_order", ["a"], "sections", Map("a", Map("description", "First", "entries", [Row])))
}

; The reason a model is refused, « ok » and its order when it is accepted.
_PRS_Verdict(Data) {
	Order := _PersonalTomlCanonicalSectionOrder(Data, &OrderDetail)
	if !(Order is Array)
		return OrderDetail
	if !_PersonalTomlModelFieldsAreValid(Data, Order, &FieldDetail)
		return FieldDetail
	if !_PersonalTomlPrioritiesAreValid(Data, Order, &RankDetail)
		return RankDetail
	return "ok " . _JoinParts(Order) . OrderDetail . FieldDetail . RankDetail
}

_PRS_Sections() {
	Section := Map("description", "", "entries", [])
	Of(Sections, Order) => _PRS_Verdict(Map("sections", Sections, "sections_order", Order))
	Refused(Expected, Actual) => AssertTrue(Expected == Actual, Actual)
	Refused("candidate data is not a Map", _PRS_Verdict("x"))
	Refused("candidate sections is not a Map", _PRS_Verdict(Map()))
	Refused("candidate sections is not a Map", Of([], []))
	Refused("candidate sections_order is not an Array", _PRS_Verdict(Map("sections", Map())))
	Refused("candidate sections_order is not an Array", Of(Map(), "a"))
	for Key in [3, "A", "a b", "", "é", "a-b"]
		Refused("candidate sections contains an invalid identifier; expected lowercase letters, digits, and underscores", Of(Map(Key, Section), []))
	Refused("candidate section 'a' is not a Map", Of(Map("a", 3), []))
	for Name in [3, "", " `t"]
		Refused("candidate sections_order contains a non-string or empty name", Of(Map("a", Section), ["a", Name]))
	Refused("candidate sections_order references missing section 'B'", Of(Map("a", Section), ["a", "B"]))
	Refused("ok b_1 a c", Of(Map("a", Section, "b_1", Section, "c", Section), [" B_1", "a", "A", "b_1"]))
	Refused("ok ", Of(Map(), []))
}
Test("personal save: the sections must be whole (personal-save-refused)", _PRS_Sections)

_PRS_Rows() {
	Refused(Expected, Data) => AssertTrue(Expected == _PRS_Verdict(Data), _PRS_Verdict(Data))
	Of(Field, Value?) {
		Row := _PSV_Row("x")
		if IsSet(Value)
			Row[Field] := Value
		else
			Row.Delete(Field)
		Data := _PRS_Model(_PSV_Row("w"))
		Data["sections"]["a"]["entries"].Push(Row)
		return Data
	}
	Where := "section 'a' entry 2 has a "
	for Field in ["trigger", "output"] {
		Refused(Where . "missing or non-string " . Field, Of(Field)), Refused(Where . "missing or non-string " . Field, Of(Field, 3))
	}
	for Field in ["is_word", "auto_expand", "is_case_sensitive", "final_result"] {
		Refused(Where . "non-Boolean " . Field, Of(Field))
		for Value in ["true", 2, -1, 1.0]
			Refused(Where . "non-Boolean " . Field, Of(Field, Value))
		Refused("ok a", Of(Field, 1))
	}
	for Field in ["template", "enabled", "is_case_sensitive_strict"] {
		for Value in ["true", 2, -1, 1.0]
			Refused(Where . "non-Boolean " . Field, Of(Field, Value))
		Refused("ok a", Of(Field, 1)), Refused("ok a", Of(Field, 0))
	}
	Broken := "invalid-personal-row: section 'a' entry 2 has "
	Refused(Broken . "results that are not a list of texts", Of("alternatives", "z")), Refused(Broken . "results that are not a list of texts", Of("pick", 3))
	Bad := Of("action", 3)
	HS_EntryActionFields(Bad["sections"]["a"]["entries"][2], &Reason)
	AssertTrue(Reason != "", "an action is a name")
	Refused(Broken . "refused action fields (" . Reason . ")", Bad)
	Refused("ok a", Of("action", "volume_up"))
	for Value in [-1, 101, "5", 5.0]
		Refused("section 'a' entry 2 has a priority outside the integer 0..100 domain", Of("priority", Value))
	for Value in [0, 100, ""]
		Refused("ok a", Of("priority", Value))
}
Test("personal save: every row must be whole (personal-save-refused)", _PRS_Rows)

_PRS_Described() {
	Refused(Expected, Data) => AssertTrue(Expected == _PRS_Verdict(Data), _PRS_Verdict(Data))
	Of(Changes) {
		Data := _PRS_Model()
		for Field, Value in Changes
			Data["sections"]["a"][Field] := Value
		return Data
	}
	Refused("section 'a' has a missing or non-string description", Of(Map("description", 3)))
	Refused("section 'a' has a missing or non-string description", Map("sections_order", ["a"], "sections", Map("a", Map("entries", []))))
	Refused("section 'a' entries is not an Array", Map("sections_order", ["a"], "sections", Map("a", Map("description", ""))))
	Refused("section 'a' entries is not an Array", Of(Map("entries", Map())))
	Refused("section 'a' entry 1 is not a Map", Of(Map("entries", ["x"])))
	Data := _PRS_Model()
	Data["meta_description"] := 3
	Refused("candidate meta_description is not a String", Data)
	Data["meta_description"] := ""
	Refused("ok a", Data)
}
Test("personal save: every section says what it is (personal-save-refused)", _PRS_Described)





; ==================================
; ==================================
; ======= 3/ The user's file =======
; ==================================
; ==================================

; Runs Body(Path, Logged) on a personal file of its own holding Text ("" for none).
_PRS_WithFile(Text, Body) {
	global ScriptInformation, _ReadPersonalTomlCache, _TomlUnreadableFiles
	Folder := _LCT_TempDir(), Path := Folder . "\words.toml", Logged := []
	Saved := ScriptInformation, Cache := _ReadPersonalTomlCache, Unreadable := _TomlUnreadableFiles
	Log(Tag, Message, Values*) => Logged.Push(Tag . ": " . StrReplace(Format(Message, Values*), Path, "FILE"))
	try {
		ScriptInformation := Saved.Clone(), ScriptInformation["PersonalTomlPath"] := Path
		_ReadPersonalTomlCache := false, _TomlUnreadableFiles := Map()
		if (Text != "")
			FileAppend(Text, Path, "UTF-8-RAW")
		; The settings of « personal » are kept by name: those of the file before go
		_PersonalTomlInvalidateCaches(Path)
		return _HUI_With([[LoggerError, Log], [LoggerWarn, Log]], () => Body.Call(Path, Logged))
	} finally {
		_PersonalTomlInvalidateCaches(Path)
		ScriptInformation := Saved, _ReadPersonalTomlCache := Cache, _TomlUnreadableFiles := Unreadable
		DirDelete(Folder, true)
	}
}

; What the driver logged since the last look.
_PRS_Take(Logged) {
	Text := ""
	while Logged.Length
		Text .= (Text == "" ? "" : " | ") . Logged.RemoveAt(1)
	return Text
}

_PRS_Files() {
	Source := "[[a]]`n" . _PSV_Line("x") . "`n"
	Body(Path, Logged) {
		global _TomlUnreadableFiles
		Refused(Expected, Args*) {
			AssertTrue(WritePersonalToml(Args*) == false)
			Said := _PRS_Take(Logged)
			AssertTrue(Said == Expected, Said)
			AssertTrue(FSReadUtf8Exact(Path) == Source, "the file is untouched")
		}
		Good := _PRS_Model(), Broken := _PRS_Model(_PSV_Row(3)), Ranked := _PRS_Model(_PSV_Row("x", "y", Map("priority", 101)))
		Refused("PersonalToml: Refusing to write 'FILE': candidate data is not a Map.", "x")
		Refused("PersonalToml: Refusing to write 'FILE': section 'a' entry 1 has a missing or non-string trigger.", Broken)
		Refused("PersonalToml: Refusing to write 'FILE': section 'a' entry 1 has a priority outside the integer 0..100 domain.", Ranked)
		Other := _PersonalTomlWriteLeaseTryAcquire(Path)
		Refused("PersonalToml: Refusing to write 'FILE': another personal TOML transaction is already in progress.", Good)
		_PersonalTomlWriteLeaseRelease(Other)
		Refused("PersonalToml: Refusing to write 'FILE' through a stale logical owner.", Good, , , , , Other)
		_TomlUnreadableFiles[Path] := true
		Refused("PersonalToml: Refusing to write 'FILE': it could not be read, so the model in memory is empty rather than the user's hotstrings. Reopen the editor once the file is readable.", Good)
		_TomlUnreadableFiles := Map()
		Refused("PersonalToml: Refusing to replace 'FILE': duplicate-personal-trigger. Foreign source data remain intact.",
			Map("sections_order", ["a"], "sections", Map("a", Map("description", "", "entries", [_PSV_Row("x"), _PSV_Row("x")]))))
		Refused("PersonalToml: Authorization before publishing 'FILE' was refused. The previous contents are intact.", Good, (Stage, Text) => FSWriteDurable(Stage, Text), , , () => 0)
		Mine := _PersonalTomlWriteLeaseTryAcquire(Path)
		AssertTrue(WritePersonalToml(Good, , , , , Mine) == true, "a save its owner makes")
		AssertTrue(_PersonalTomlWriteLeaseOwns(Mine, Path), "keeps the owner's hold on the file")
		_PersonalTomlWriteLeaseRelease(Mine)
		Critical("On")
		Kept := WritePersonalToml(Good)
		Held := A_IsCritical, Critical("Off")
		AssertTrue(Kept == true && Held > 0, "the caller stays uninterrupted")
		AssertTrue(_PersonalTomlWriteLeaseRelease(_PersonalTomlWriteLeaseTryAcquire(Path)), "the file is free again")
		AssertEqual("", _PRS_Take(Logged))
	}
	_PRS_WithFile(Source, Body)
}
Test("personal save: a refusal says why and leaves the file as it was (personal-save-refused)", _PRS_Files)

_PRS_Reading() {
	global _ReadPersonalTomlCache, _TomlUnreadableFiles
	Body(Path, Logged) {
		global _ReadPersonalTomlCache, _TomlUnreadableFiles
		Read(Args*) => _PFR_Text(ReadPersonalToml(Args*))
		AssertEqual("a=a: x>y/@2", Read())
		FileOpen(Path, "w", "UTF-8-RAW").Write("[[b]]")
		AssertEqual("a=a: x>y/@2", Read(), "the file is read once")
		AssertEqual("b=b:", Read(true), "a refresh reads it again")
		AssertEqual("b=b:", Read())
		FileOpen(Path, "w", "UTF-8-RAW").Write("[[c]]")
		Source := Map("old", 1), Critical("On")
		Text := Read(false, Source), Held := A_IsCritical, Critical("Off")
		AssertEqual("c=c: 1", Text . " " . (Held > 0), "the editor always reads the file itself")
		AssertEqual("1|1|[[c]]|" . Path . "|4", _HUI_Join([Source["admitted"], Source["present"], Source["content"], Source["path"], Source.Count]))
		FileDelete(Path), _TomlUnreadableFiles[Path] := true
		AssertEqual("", Read(false, Source))
		AssertEqual("1|0||0", _HUI_Join([Source["admitted"], Source["present"], Source["content"], _TomlUnreadableFiles.Count]), "no file is an empty model that can be saved")
		AssertEqual("[editor.hotstrings.meta_desc]", ReadPersonalToml()["meta_description"] == t("editor.hotstrings.meta_desc") ? "[editor.hotstrings.meta_desc]" : "other")
		_ReadPersonalTomlCache := false
		AssertEqual("", Read(true))
		AssertTrue(_ReadPersonalTomlCache is Map && _TomlUnreadableFiles.Count == 0, "a file not written yet is remembered as empty")
		Kept := _ReadPersonalTomlCache
		AssertEqual("d=d:", Read(true, 0, "[[d]]"))
		AssertTrue(_ReadPersonalTomlCache == Kept, "a text being checked is not the user's file")
		AssertEqual("", _PRS_Take(Logged))
	}
	_PRS_WithFile("[[a]]`n" . _PSV_Line("x"), Body)
}
Test("personal file: it is read once, and again when the editor opens (personal-save-refused)", _PRS_Reading)

_PRS_Unreadable() {
	Body(Path, Logged) {
		global _TomlUnreadableFiles, _ReadPersonalTomlCache
		Lock := FileOpen(Path, "rw-rwd")
		try {
			AssertEqual("", _PFR_Text(ReadPersonalToml(true)))
			AssertTrue(InStr(_PRS_Take(Logged), "PersonalToml: Cannot read 'FILE': ") == 1)
			AssertTrue(_TomlUnreadableFiles.Has(Path) && _ReadPersonalTomlCache == false, "nothing is remembered from it")
			_TomlUnreadableFiles := Map(), Source := Map()
			ReadPersonalToml(false, Source)
			AssertTrue(_TomlUnreadableFiles.Has(Path) && Source["admitted"] == false && Source["present"] == false)
			_TomlUnreadableFiles := Map()
			_PRS_Take(Logged)
			AssertTrue(WritePersonalToml(_PRS_Model()) == false, "and nothing is written over it")
			AssertEqual("", _PRS_Take(Logged), "not even tried")
		} finally Lock.Close()
		AssertEqual("a=a:", _PFR_Text(ReadPersonalToml(true)))
	}
	_PRS_WithFile("[[a]]", Body)
}
Test("personal file: a file another program holds is never taken for an empty one (personal-save-refused)", _PRS_Unreadable)

_PRS_BadMetadata() {
	Body(Path, Logged) {
		AssertEqual("a=a:", _PFR_Text(ReadPersonalToml(true)))
		Said := _PRS_Take(Logged)
		AssertTrue(InStr(Said, "PersonalHotstrings: Line(s) 2 of a hotstring file cannot be read") == 1
			&& InStr(Said, " | PersonalToml: Metadata source in 'FILE' is not admitted: ") > 1 && InStr(Said, "Editor publication will refuse malformed source."), Said)
		ReadPersonalToml(true, 0, "x = 1`nx = 2")
		AssertEqual("", _PRS_Take(Logged), "a text being checked says nothing")
	}
	_PRS_WithFile("x = 1`nx = 2`n[[a]]", Body)
}
Test("personal file: a damaged file is named in the log (personal-save-refused)", _PRS_BadMetadata)
