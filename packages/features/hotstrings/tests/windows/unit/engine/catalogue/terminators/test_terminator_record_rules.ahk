; tests/unit/hotstrings/engine/catalogue/terminators/test_terminator_record_rules.ahk

; ==============================================================================
; MODULE: Rules of the User's Own Delimiters
; DESCRIPTION:
; Which delimiters a configuration may hold, what each refused one is refused
; for, and what an edit from the menu changes, keeps or refuses.
; ==============================================================================

#Requires AutoHotkey v2.0





; ===============================
; ===============================
; ======= 1/ What is read =======
; ===============================
; ===============================

; One admitted record, as TOML members, with Changes applied to them ("" leaves one out).
_HTRR_Row(Changes := Map()) {
	Members := Map("key", '"mine"', "char", '"¤"', "label", '"Mine"', "consume", "true")
	for Name, Value in Changes
		Members[Name] := Value
	Text := ""
	for Name in ["key", "char", "label", "consume"]
		if Members[Name] != ""
			Text .= (Text == "" ? "" : ", ") . Name . " = " . Members[Name]
	return "{ " . Text . " }"
}

_HTRR_Resolve(Body) {
	return HotstringsTerminatorRecordsResolve(TOML_ParseDocument(Body . "`n"))
}

; Checks that Call throws an error of Kind that says Words.
_HTRR_Refuses(Kind, Words, Call, Message) {
	try Call.Call()
	catch as Err {
		AssertEqual(Kind, Type(Err), Message)
		AssertContains(Err.Message, Words, Message)
		return
	}
	AssertTrue(false, Message)
}

_HTRR_RecordReasons() {
	for Row in [["invalid_record", "5"], ["invalid_key", _HTRR_Row(Map("key", ""))], ["invalid_key", _HTRR_Row(Map("key", "7"))],
			["invalid_key", _HTRR_Row(Map("key", '""'))], ["key_collision", _HTRR_Row(Map("key", '"space"'))],
			["invalid_character", _HTRR_Row(Map("char", ""))], ["invalid_character", _HTRR_Row(Map("char", "4"))],
			["invalid_label", _HTRR_Row(Map("label", ""))], ["invalid_label", _HTRR_Row(Map("label", '""'))],
			["invalid_label", _HTRR_Row(Map("label", "8"))], ["invalid_consume", _HTRR_Row(Map("consume", ""))],
			["invalid_consume", _HTRR_Row(Map("consume", "1"))], ["character_collision", _HTRR_Row(Map("char", '"."'))]] {
		Resolved := _HTRR_Resolve("hotstrings.terminators = [" . _HTRR_Row(Map("key", '"first"', "char", '"§"')) . ", " . Row[2] . "]")
		AssertEqual(1, Resolved.Records.Length, "only the first is read beside " . Row[2])
		AssertEqual(1, Resolved.Rejected.Length)
		AssertTrue(Resolved.Rejected[1]["reason"] == Row[1], Row[2] . " is refused as " . Resolved.Rejected[1]["reason"])
		AssertEqual(2, Resolved.Rejected[1]["index"], "the second of the list")
	}
}
Test("delimiter rules: each refused delimiter names its place and its reason (terminator-record-rules)", _HTRR_RecordReasons)

_HTRR_NamespaceReasons() {
	global HSE_Terminators
	for Row in [["invalid_namespace", "hotstrings = 5"], ["invalid_list", "hotstrings.terminators = 5"],
			["invalid_states", "hotstrings.terminator_states = 5"], ["invalid_consume_states", "hotstrings.terminator_consume = 5"]] {
		Resolved := _HTRR_Resolve(Row[2])
		AssertEqual(1, Resolved.Rejected.Length, Row[2])
		AssertTrue(Resolved.Rejected[1]["reason"] == Row[1], Row[2] . " is refused as " . Resolved.Rejected[1]["reason"])
		AssertEqual(0, Resolved.Rejected[1]["index"], "no delimiter in particular")
		AssertEqual(0, Resolved.Records.Length)
		AssertTrue(Resolved.Builtin["space"].Enabled, "the shipped delimiters keep their state")
		AssertFalse(Resolved.Builtin["slash"].Enabled)
		AssertTrue(Resolved.Builtin["star"].Consume)
		for Definition in HSE_Terminators.all()
			AssertEqual(Definition["chars"].Length > 0, Resolved.Builtin.Has(Definition["key"]), "a line of the menu is no delimiter")
		AssertEqual(0, Resolved.Stored["enabled"].Count)
		AssertEqual(0, Resolved.Stored["consume"].Count)
	}
	Gap := HotstringsTerminatorRecordsResolve(Map("hotstrings", Map("terminators", [, Map("key", "a")])))
	AssertExact("invalid_list", Gap.Rejected[1]["reason"], "a list with a hole in it")
	_HTRR_Refuses("TypeError", "typed configuration document", () => HotstringsTerminatorRecordsResolve("text"),
		"a text is not a document")
}
Test("delimiter rules: an unreadable list leaves the shipped delimiters alone (terminator-record-rules)", _HTRR_NamespaceReasons)

_HTRR_StatesOfRecords() {
	List := "hotstrings.terminators = [" . _HTRR_Row() . "]`n"
	Off := _HTRR_Resolve(List . "hotstrings.terminator_states.mine = false")
	AssertTrue(Off.Records[1].Enabled == false, "turned off")
	AssertEqual(0, Off.Rejected.Length)
	On := _HTRR_Resolve(List . "hotstrings.terminator_states.mine = true")
	AssertTrue(On.Records[1].Enabled == true, "turned on")
	Wrong := _HTRR_Resolve(List . 'hotstrings.terminator_states.mine = "off"')
	AssertTrue(Wrong.Records[1].Enabled == true, "an unreadable state leaves it on")
	AssertTrue(Wrong.Rejected[1]["reason"] == "invalid_state")
	AssertEqual(1, Wrong.Rejected[1]["index"])
	Upper := _HTRR_Resolve("hotstrings.terminators = [" . _HTRR_Row() . ", "
		. _HTRR_Row(Map("key", '"MINE"', "char", '"§"')) . "]`nhotstrings.terminator_states.MINE = false")
	AssertTrue(Upper.Records[1].Enabled, "a state belongs to its key, capitals included")
	AssertFalse(Upper.Records[2].Enabled)
}
Test("delimiter rules: a delimiter is on unless its own state says off (terminator-record-rules)", _HTRR_StatesOfRecords)

_HTRR_OneCharacter() {
	for Value in [Chr(0xD7FF), Chr(0xE000), Chr(1), Chr(0xD800) . Chr(0xDC00), Chr(0xDBFF) . Chr(0xDFFF)]
		AssertTrue(HotstringsTerminatorRecordCharacter(Value) == true, "one character: " . Ord(Value))
	for Value in [Chr(0xD800), Chr(0xDBFF), Chr(0xDC00), Chr(0xDFFF), Chr(0xDC00) . Chr(0xDC00), Chr(0xD7FF) . Chr(0xDC00),
			Chr(0xD800) . Chr(0xDBFF), Chr(0xDBFF) . Chr(0xE000), "", "abc", Chr(0x1F600) . "a"]
		AssertTrue(HotstringsTerminatorRecordCharacter(Value) == false, "not one character: " . StrLen(Value))
}
Test("delimiter rules: a delimiter is one whole character (terminator-record-rules)", _HTRR_OneCharacter)

_HTRR_BootSnapshots() {
	_HTR_WithRuntime(Body)
	Body() {
		global _HotstringsTerminatorRecords
		AssertTrue(HotstringsTerminatorRecordsInitBoot(0) == false, "no configuration was admitted")
		for Wrong in [1, "text", {}, {Source: "x"}, {Document: Map()}, {Source: 5, Document: Map()}, {Source: "x", Document: "x"}]
			_HTRR_Refuses("TypeError", "admitted configuration snapshot", HotstringsTerminatorRecordsInitBoot.Bind(Wrong),
				"an incomplete start is a fault")
		AssertEqual(0, _HotstringsTerminatorRecords)
		Source := "hotstrings.terminators = [" . _HTRR_Row() . "]`n"
		AssertTrue(HotstringsTerminatorRecordsInitBoot({Source: Source, Document: TOML_ParseDocument(Source)}) == true)
		AssertEqual(Source, _HotstringsTerminatorRecords.Source)
		_HTRR_Refuses("Error", "already initialized", HotstringsTerminatorRecordsInit.Bind(""), "one start only")
	}
}
Test("delimiter rules: the start reads one admitted configuration (terminator-record-rules)", _HTRR_BootSnapshots)





; ====================================
; ====================================
; ======= 2/ The displayed row =======
; ====================================
; ====================================

_HTRR_DisplayedRow() {
	_HTR_WithRuntime(Body)
	Body() {
		global _HotstringsTerminatorRecords
		_HTRR_Refuses("ValueError", "initialized source owner", HotstringsTerminatorRecordCapture.Bind({}), "nothing is displayed yet")
		HotstringsTerminatorRecordsInit("hotstrings.terminators = [" . _HTRR_Row() . "]`n")
		Owner := _HotstringsTerminatorRecords, Record := Owner.Records[1]
		_HTRR_Refuses("ValueError", "does not belong", HotstringsTerminatorRecordCapture.Bind(Record.Clone()), "a copy is not the row")
		Shown := HotstringsTerminatorRecordCapture(Record)
		AssertTrue(HotstringsTerminatorRecordCurrent(Shown) == true, "the row as displayed")
		for Wrong in [0, "text", {}, {Owner: Owner, Record: Record}]
			AssertTrue(HotstringsTerminatorRecordCurrent(Wrong) == false, "an incomplete row")
		for Field, Value in Map("Owner", Owner.Clone(), "Record", Record.Clone(), "Source", "other", "Key", "other", "Char", "§",
				"Label", "Other", "Consume", false, "Enabled", false) {
			Changed := Shown.Clone()
			Changed.%Field% := Value
			AssertTrue(HotstringsTerminatorRecordCurrent(Changed) == false, "another " . Field)
			Changed.DeleteProp(Field)
			AssertTrue(HotstringsTerminatorRecordCurrent(Changed) == false, "without its " . Field)
		}
		for Wrong in [Map("Owner", 0), Map("Record", 0), Map("Source", 5)]
			for Field, Value in Wrong {
				Changed := Shown.Clone()
				Changed.%Field% := Value
				AssertTrue(HotstringsTerminatorRecordCurrent(Changed) == false, "a broken " . Field)
			}
		_HotstringsTerminatorRecords := 0
		AssertTrue(HotstringsTerminatorRecordCurrent(Shown) == false, "after its owner is gone")
		Shown.Owner := 0
		AssertTrue(HotstringsTerminatorRecordCurrent(Shown) == false, "and no owner is not its owner")
	}
}
Test("delimiter rules: a displayed row is current only while nothing of it changed (terminator-record-rules)", _HTRR_DisplayedRow)

_HTRR_RowInAnotherSource() {
	_HTR_WithRuntime(Body)
	Body() {
		global _HotstringsTerminatorRecords
		List(Changes := Map()) => "hotstrings.terminators = [" . _HTRR_Row(Changes) . "]`n"
		HotstringsTerminatorRecordsInit(List())
		Shown := HotstringsTerminatorRecordCapture(_HotstringsTerminatorRecords.Records[1])
		Edit(Source, Mode := "remove", Key := "mine") => HotstringsTerminatorRecordPlan(Source,
			Map("mode", Mode, "key", Key, "admission", Shown, "enabled", false))
		AssertEqual(0, Edit(List()).Settings.Records.Length, "the same file")
		Kept := Edit("other = 1`n" . List(), "state")
		AssertTrue(Kept.Settings.Records[1].Enabled == false, "another line of the file may change")
		for Source in [List(Map("key", '"else"')), List(Map("char", '"§"')), List(Map("label", '"Else"')),
				List(Map("consume", "false")), List() . "hotstrings.terminator_states.mine = false`n", "other = 1`n"]
			_HTRR_Refuses("ValueError", "changed before editing", Edit.Bind(Source), "the row changed in the file: " . Source)
		_HTRR_Refuses("ValueError", "changed before editing", Edit.Bind(List(), "remove", "else"), "another key")
		_HTRR_Refuses("ValueError", "changed before editing", () => HotstringsTerminatorRecordPlan(List(), Map("mode", "remove", "admission", Shown)), "no key")
		_HTRR_Refuses("ValueError", "changed before editing", Edit.Bind(List(), "upsert"), "a row is removed or switched")
	}
}
Test("delimiter rules: an edit of a displayed row needs that row in the file (terminator-record-rules)", _HTRR_RowInAnotherSource)

; An owner that holds no text source is refused as uninitialized, before any of
; its fields is read.
_HTRR_CaptureNeedsATextSource() {
	_HTR_WithRuntime(Body)
	Body() {
		global _HotstringsTerminatorRecords
		for Owner in [{ Records: [] }, { Records: [], Source: 5 }] {
			_HotstringsTerminatorRecords := Owner
			_HTRR_Refuses("ValueError", "initialized source owner", HotstringsTerminatorRecordCapture.Bind({}),
				"an owner without a text source, case " . A_Index)
		}
	}
}
Test("delimiter rules: a row is only captured from an owner with a text source (terminator-record-rules)",
	_HTRR_CaptureNeedsATextSource)

; A row's source must be a text: a number that reads as the owner's source is
; still not the source the row was drawn from.
_HTRR_RowSourceIsAText() {
	_HTR_WithRuntime(Body)
	Body() {
		global _HotstringsTerminatorRecords
		Document := TOML_ParseDocument("hotstrings.terminators = [" . _HTRR_Row() . "]`n")
		AssertTrue(HotstringsTerminatorRecordsInitBoot({ Source: "1", Document: Document }) == true)
		Shown := HotstringsTerminatorRecordCapture(_HotstringsTerminatorRecords.Records[1])
		AssertTrue(HotstringsTerminatorRecordCurrent(Shown) == true, "control: the row as displayed")
		Shown.Source := 1
		AssertTrue(HotstringsTerminatorRecordCurrent(Shown) == false, "a number is no source")
	}
}
Test("delimiter rules: the source of a displayed row is a text (terminator-record-rules)", _HTRR_RowSourceIsAText)

; N occupied keys leave a free one among N + 1 candidates: the search goes that
; far, even when no shipped delimiter adds to the count.
_HTRR_FreshKeyGoesFarEnough() {
	global HSE_Terminators
	Saved := HSE_Terminators
	try {
		HSE_Terminators := { all: (*) => [] }
		AssertExact("mine", _HotstringsTerminatorFreshKey([], Map(), "mine"), "the preferred key when free")
		Stored := [Map("key", "mine"), Map("key", "mine_1")]
		AssertExact("mine_2", _HotstringsTerminatorFreshKey(Stored, Map(), "mine"), "past every taken one")
		AssertExact("mine_3", _HotstringsTerminatorFreshKey(Stored, Map("mine_2", true), "mine"), "a state holds its key too")
	} finally HSE_Terminators := Saved
}
Test("delimiter rules: a fresh key is found past every taken one (terminator-record-rules)", _HTRR_FreshKeyGoesFarEnough)
