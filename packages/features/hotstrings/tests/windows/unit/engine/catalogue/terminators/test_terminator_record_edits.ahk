; tests/unit/hotstrings/engine/catalogue/terminators/test_terminator_record_edits.ahk

; ==============================================================================
; MODULE: Edits of the User's Own Delimiters
; DESCRIPTION:
; What adding, changing, removing and switching a delimiter writes in the
; configuration, what it leaves there, and which edits are refused.
; ==============================================================================

#Requires AutoHotkey v2.0

global _HTRE_ONE := 'hotstrings.terminators = [{ key = "one", char = "¤", label = "One", consume = false }]`n'

_HTRE_Record(Key, Char, Consume := false) {
	return Map("key", Key, "char", Char, "label", "Label", "consume", TOML_Bool(Consume))
}

_HTRE_Plan(Source, Operation*) {
	return HotstringsTerminatorRecordPlan(Source, Map(Operation*))
}





; ===============================
; ===============================
; ======= 1/ What is kept =======
; ===============================
; ===============================

_HTRE_AddAndChange() {
	global _HTRE_ONE
	Added := _HTRE_Plan(_HTRE_ONE, "mode", "add", "record", _HTRE_Record("one", "§", true))
	AssertEqual(2, Added.Settings.Records.Length)
	AssertTrue(Added.Settings.Records[2].Key == "one_1", "a free key beside the taken one")
	AssertTrue(Added.Settings.Records[2].Char == "§" && Added.Settings.Records[2].Consume)
	AssertTrue(Added.Settings.Records[2].Enabled, "a new delimiter is on")
	Free := _HTRE_Plan(_HTRE_ONE, "mode", "add", "record", _HTRE_Record("two", "§"))
	AssertTrue(Free.Settings.Records[2].Key == "two", "a free key is taken as it is")
	Shipped := _HTRE_Plan("", "mode", "add", "record", _HTRE_Record("space", "§"))
	AssertTrue(Shipped.Settings.Records[1].Key == "space_1", "the key of a shipped delimiter is taken")
	Changed := _HTRE_Plan(_HTRE_ONE, "mode", "upsert", "record", Map("key", "one", "char", "€"))
	AssertEqual(1, Changed.Settings.Records.Length, "a change adds nothing")
	AssertTrue(Changed.Settings.Records[1].Char == "€")
	AssertTrue(Changed.Settings.Records[1].Label == "One", "what the change does not name stays")
	New := _HTRE_Plan(_HTRE_ONE, "mode", "upsert", "record", _HTRE_Record("two", "€"))
	AssertEqual(2, New.Settings.Records.Length, "an unknown key is a new delimiter")
	AssertTrue(New.Settings.Records[1].Char == "¤" && New.Settings.Records[2].Char == "€")
	AssertFalse(InStr(New.Content, "terminator_states"), "no state is written when none was stored")
}
Test("delimiter edits: adding and changing touch one delimiter (terminator-record-edits)", _HTRE_AddAndChange)

_HTRE_SwitchAndRemove() {
	global _HTRE_ONE
	Two := StrReplace(_HTRE_ONE, " }]", ' }, { key = "two", char = "§", label = "Two", consume = true }]')
	Off := _HTRE_Plan(Two, "mode", "state", "key", "two", "enabled", 0)
	AssertTrue(Off.Settings.Records[1].Enabled && !Off.Settings.Records[2].Enabled, "only the second is turned off")
	AssertTrue(TOML_ParseDocument(Off.Content)["hotstrings"]["terminator_states"]["two"].Value == false)
	On := _HTRE_Plan(Off.Content, "mode", "state", "key", "two", "enabled", 1)
	AssertTrue(On.Settings.Records[2].Enabled == true, "and on again")
	Gone := _HTRE_Plan(Two, "mode", "remove", "key", "one")
	AssertEqual(1, Gone.Settings.Records.Length)
	AssertTrue(Gone.Settings.Records[1].Key == "two", "the other stays")
	AssertFalse(InStr(Gone.Content, "terminator_states"), "removing writes no state")
}
Test("delimiter edits: switching and removing touch one delimiter (terminator-record-edits)", _HTRE_SwitchAndRemove)

_HTRE_FileLayouts() {
	global _HTRE_ONE
	Rows := 'terminators = [{ key = "one", char = "¤", label = "One", consume = false }]'
	States := "# before the states`n[hotstrings.terminator_states]`none = true`n# after the states`n[other]`nkept = 1`n"
	for Source in ["[hotstrings]`n" . Rows . "`n" . States, "[hotstrings]", "[hotstrings]`nkept = 1`n",
			"[other]`nkept = 1", _HTRE_ONE . "[other.hotstrings]`nterminators = 1`n",
			"[hotstrings.other]`nterminators = 1`n", "other.terminators = 2`n", ""] {
		Before := TOML_ParseDocument(Source)
		Plan := _HTRE_Plan(Source, "mode", "add", "record", _HTRE_Record("two", "§"))
		After := TOML_ParseDocument(Plan.Content)
		Known := Plan.Settings.Records.Length
		AssertTrue(Plan.Settings.Records[Known].Char == "§", "added to: " . Source)
		AssertTrue(TOML_SameValue(Before.Get("other", 0), After.Get("other", 0)), "and nothing else of: " . Source)
		AssertTrue(Before.Get("hotstrings", Map()).Get("kept", 0) == After["hotstrings"].Get("kept", 0))
		AssertFalse(InStr(Plan.Content, "`n`n"), "no empty line is left")
		AssertTrue(SubStr(Plan.Content, -1) == "`n", "the last line is ended")
		for Comment in ["# before the states", "# after the states"]
			AssertEqual(InStr(Source, Comment) > 0, InStr(Plan.Content, Comment) > 0, "the comments stay")
	}
	Edited := _HTRE_Plan("[hotstrings]`nkept = 1`n[other]`nx = 1`n", "mode", "add", "record", _HTRE_Record("two", "§"))
	AssertTrue(InStr(Edited.Content, "[hotstrings]`nterminators = ") == 1, "the list goes under the header the file already has")
	AssertTrue(_HTRE_Plan(_HTRE_ONE, "mode", "remove", "key", "one").Content == "[hotstrings]`nterminators = []`n",
		"the last one leaves an empty list")
	Kept := _HTRE_Plan("[hotstrings]`n" . Rows . "`n" . States, "mode", "remove", "key", "one")
	AssertTrue(TOML_ParseDocument(Kept.Content)["hotstrings"]["terminator_states"]["one"].Value, "a stored state is kept")
	Marked := _HTRE_Plan(Chr(0xFEFF) . _HTRE_ONE, "mode", "remove", "key", "one")
	AssertEqual(0xFEFF, Ord(Marked.Content), "the mark at the start of the file stays")
	AssertEqual(Ord("["), Ord(SubStr(Marked.Content, 2)), "once")
}
Test("delimiter edits: every layout of the file keeps what the edit does not name (terminator-record-edits)", _HTRE_FileLayouts)

_HTRE_InlineTable() {
	Source := 'hotstrings = { terminators = [], terminator_states = { gone = false }, kept = 3 } # note`n'
	Plan := _HTRE_Plan(Source, "mode", "add", "record", _HTRE_Record("two", "§"))
	Hotstrings := TOML_ParseDocument(Plan.Content)["hotstrings"]
	AssertEqual(3, Hotstrings["kept"])
	AssertTrue(Hotstrings["terminator_states"]["gone"].Value == false, "the state of another key stays")
	AssertTrue(Hotstrings["terminator_states"]["two"].Value == true)
	AssertContains(Plan.Content, "# note")
	AssertTrue(InStr(Plan.Content, "[hotstrings]") == 0, "no second table is opened")
}
Test("delimiter edits: a table written on one line stays on one line (terminator-record-edits)", _HTRE_InlineTable)





; The list of a user may hold rows that are no delimiter: they stay where they are.
_HTRE_OddRows() {
	Source := 'hotstrings.terminators = [5, { char = "x" }, { key = 7 }]`n'
	Added := _HTRE_Plan(Source, "mode", "add", "record", _HTRE_Record("two", "§"))
	Rows := TOML_ParseDocument(Added.Content)["hotstrings"]["terminators"]
	AssertEqual(4, Rows.Length)
	AssertTrue(Rows[1] == 5 && Rows[2]["char"] == "x" && Rows[3]["key"] == 7 && Rows[4]["key"] == "two")
}
Test("delimiter edits: rows that are no delimiter are kept (terminator-record-edits)", _HTRE_OddRows)

; A file whose last line is not ended: what is put after it starts its own line.
_HTRE_UnendedLine() {
	Source := "[hotstrings]`nterminators = []`n[hotstrings.terminator_states]`n# of the states`none = true`n[other]`nkept = 1"
	Plan := _HTRE_Plan(Source, "mode", "add", "record", _HTRE_Record("two", "§"))
	AssertExact("kept = 1`n# of the states`n", SubStr(Plan.Content, InStr(Plan.Content, "kept")))
	Inline := _HTRE_Plan("hotstrings = { terminators = [] }", "mode", "add", "record", _HTRE_Record("two", "§"))
	AssertExact("`n", SubStr(Inline.Content, -1))
}
Test("delimiter edits: a last line without an end keeps its own line (terminator-record-edits)", _HTRE_UnendedLine)





; ==================================
; ==================================
; ======= 2/ What is refused =======
; ==================================
; ==================================

_HTRE_WrongRequests() {
	global _HTRE_ONE
	One := _HTRE_ONE, Good := _HTRE_Record("two", "§")
	Refuses(Kind, Words, Source, Operation*) => _HTRR_Refuses(Kind, Words, _HTRE_Plan.Bind(Source, Operation*), Words)
	_HTRR_Refuses("TypeError", "explicit operation", HotstringsTerminatorRecordPlan.Bind(One, "add"), "an operation is a map")
	Refuses("TypeError", "explicit operation", One, "key", "one")
	Refuses("ValueError", "Unsupported", One, "mode", "rename", "key", "one")
	Refuses("ValueError", "namespace is not a table", "hotstrings = 5`n", "mode", "add", "record", Good)
	Refuses("ValueError", "list is not an array", "hotstrings.terminators = 5`n", "mode", "add", "record", Good)
	Refuses("TypeError", "requires a record", One, "mode", "add")
	Refuses("TypeError", "requires a record", One, "mode", "add", "record", "§")
	Refuses("TypeError", "nonempty preferred key", One, "mode", "add", "record", Map("char", "§"))
	Refuses("TypeError", "nonempty preferred key", One, "mode", "add", "record", _HTRE_Record(5, "§"))
	Refuses("TypeError", "nonempty preferred key", One, "mode", "add", "record", _HTRE_Record("", "§"))
	Refuses("ValueError", "addressable record and state", "hotstrings.terminator_states = 5`n", "mode", "add", "record", Good)
	Refuses("TypeError", "keyed record", One, "mode", "upsert")
	Refuses("TypeError", "keyed record", One, "mode", "upsert", "record", Map("char", "§"))
	Refuses("ValueError", "violates the catalogue policy", One, "mode", "upsert", "record", Map("key", "one", "label", "New"))
	Refuses("TypeError", "exact key", One, "mode", "remove")
	Refuses("TypeError", "exact key", One, "mode", "remove", "key", 5)
	Refuses("ValueError", "no admitted record owner", One, "mode", "remove", "key", "two")
	Refuses("TypeError", "strict Boolean", One, "mode", "state", "enabled", 1)
	Refuses("TypeError", "strict Boolean", One, "mode", "state", "key", "one")
	for Enabled in ["1", 2, -1, 0.0]
		Refuses("TypeError", "strict Boolean", One, "mode", "state", "key", "one", "enabled", Enabled)
	Refuses("ValueError", "no admitted record owner", One, "mode", "state", "key", "two", "enabled", 1)
	Refuses("ValueError", "no admitted record owner", One . "hotstrings.terminator_states = 5`n",
		"mode", "state", "key", "one", "enabled", 1)
}
Test("delimiter edits: an incomplete request says what is missing (terminator-record-edits)", _HTRE_WrongRequests)

_HTRE_WrongRecords() {
	global _HTRE_ONE
	for Mode in ["add", "upsert"]
		for Record in [_HTRE_Record("two", "¤"), _HTRE_Record("two", "."), _HTRE_Record("two", "ab"), Map("key", "two", "char", "§")]
			_HTRR_Refuses("ValueError", "violates the catalogue policy",
				_HTRE_Plan.Bind(_HTRE_ONE, "mode", Mode, "record", Record), Mode . " of an unusable delimiter")
	Two := StrReplace(_HTRE_ONE, " }]", ' }, { key = "two", char = "§", label = "Two", consume = true }]')
	_HTRR_Refuses("ValueError", "displaced an admitted sibling",
		_HTRE_Plan.Bind(Two, "mode", "upsert", "record", _HTRE_Record("one", "§")), "the character of the next one")
	_HTRR_Refuses("ValueError", "violates the catalogue policy",
		_HTRE_Plan.Bind(Two, "mode", "upsert", "record", _HTRE_Record("two", "¤")), "the character of the one before")
	Off := _HTRE_Plan(_HTRE_ONE . "hotstrings.terminator_states.one = false`n", "mode", "upsert", "record", _HTRE_Record("one", "€"))
	AssertTrue(Off.Settings.Records[1].Enabled == false, "a change leaves a delimiter that is off as it is")
}
Test("delimiter edits: a character has one delimiter only (terminator-record-edits)", _HTRE_WrongRecords)

; The written text is read again before it replaces the file.
_HTRE_WrongImage() {
	global _HTRE_ONE
	Plan() => _EXP_Answer(() => _HTRE_Plan(_HTRE_ONE, "mode", "remove", "key", "one"))
	AssertExact("ValueError: The terminator image changed a foreign semantic owner.",
		_HUI_With([[_HotstringsTerminatorRecordImage, (*) => "[hotstrings]`nterminators = []`nother = 1`n"]], Plan))
}
Test("delimiter edits: a text that says something else is not written (terminator-record-edits)", _HTRE_WrongImage)
