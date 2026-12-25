; tests/unit/core/text/toml/read_write_rules/toml_rule_helpers.ahk

; ==============================================================================
; MODULE: TOML Rule Test Helpers
; DESCRIPTION:
; Shared by the table-driven TOML tests: typed text of a value, rows of expected
; outcomes, a private folder, captured log lines and interval counters. It
; registers no test and changes no state by being included.
; ==============================================================================

#Requires AutoHotkey v2.0

_TCWR_Set(Section, Key, Value) => { Section: Section, Key: Key, Value: Value }
_TCWR_Delete(Section, Key) => { Section: Section, Key: Key, Delete: 1 }
_TCWR_Remove(Section, Key) => { Section: Section, Key: Key, Delete: 1, WholeValue: 1 }

; Runs Callback in a folder of its own and removes the folder and every reader
; state its files left, whatever the callback did.
_TFRB_InFolder(Callback) {
	global _ParseTomlCache, _TomlReadFailures, _TomlUnreadableFiles, _TomlFileCache
	static Sequence := 0
	Sequence += 1
	Folder := A_Temp . "\toml_rules_" . A_ScriptHwnd . "_" . A_TickCount . "_" . Sequence
	DirCreate(Folder)
	try Callback(Folder)
	finally {
		for State in [_ParseTomlCache, _TomlReadFailures, _TomlUnreadableFiles, _TomlFileCache] {
			for Path in State.Clone()
				if InStr(Path, Folder) == 1
					State.Delete(Path)
		}
		DirDelete(Folder, true)
	}
}

; The log lines of Tag that Callback writes, without their time stamp.
_TFRB_Logged(Tag, Callback, OnLine := 0) {
	global _LOGGER_TEST_SINK, _LOGGER_DEDUP_KEY, _LOGGER_DEDUP_COUNT
	Lines := [], Saved := _LOGGER_TEST_SINK
	; The logger withholds a line equal to the previous one.
	_LOGGER_DEDUP_KEY := "", _LOGGER_DEDUP_COUNT := 0
	Collect(Line) {
		At := InStr(Line, "[" . Tag . "]", true)
		if !At
			return
		Lines.Push(SubStr(Line, At + StrLen(Tag) + 3))
		if OnLine
			OnLine.Call()
	}
	LoggerSetTestSink(Collect)
	try Callback()
	finally _LOGGER_TEST_SINK := Saved
	return Lines
}

; How much Callback added to each interval counter.
_TFRB_Counted(Callback) {
	Owner := _PerfCountersOwner(), Saved := Owner.Counts, Added := Map()
	Owner.Counts := Added
	try Callback()
	finally {
		for Name, Amount in Added
			Saved[Name] := Saved.Get(Name, 0) + Amount
		Owner.Counts := Saved
	}
	return Added
}

; Runs Body with a folder and every loader cache of the session put aside.
_TLEF_Isolated(Body) {
	global _TomlFileCache, _TomlCountCache, _TomlFileSectionCounts, HotstringGroupConfig, ScriptInformation, _HotstringBoundSources, _HotstringExtensionPaths
	Caches := [_TomlFileCache, _TomlCountCache, _TomlFileSectionCounts, HotstringGroupConfig]
	Personal := ScriptInformation["PersonalTomlPath"], MagicKey := ScriptInformation["MagicKey"]
	Bound := IsSet(_HotstringBoundSources) ? _HotstringBoundSources : unset, Extensions := IsSet(_HotstringExtensionPaths) ? _HotstringExtensionPaths : unset
	try {
		_TomlFileCache := Map(), _TomlCountCache := Map(), _TomlFileSectionCounts := Map(), HotstringGroupConfig := Map()
		_HotstringBoundSources := Map(), _HotstringExtensionPaths := Map()
		_TFRB_InFolder(Body)
	} finally {
		_TomlFileCache := Caches[1], _TomlCountCache := Caches[2], _TomlFileSectionCounts := Caches[3], HotstringGroupConfig := Caches[4]
		ScriptInformation["PersonalTomlPath"] := Personal, ScriptInformation["MagicKey"] := MagicKey
		_HotstringBoundSources := IsSet(Bound) ? Bound : unset, _HotstringExtensionPaths := IsSet(Extensions) ? Extensions : unset
		HotstringsResolveBumpGen()
	}
}

; A value as text with its type, so "1", 1, 1.0 and a typed Boolean differ.
_TLSB_Show(Value) {
	if Value is TOML_Bool
		return "bool:" . Value.Value
	if Value is String
		return "s:" . Value
	if Value is Integer
		return "i:" . Value
	if Value is Float
		return "f:" . Value
	if Value is Array {
		Text := ""
		for Item in Value
			Text .= (A_Index == 1 ? "" : "|") . _TLSB_Show(Item)
		return "[" . Text . "]"
	}
	if Value is Map {
		Text := ""
		for Key, Item in Value
			Text .= (A_Index == 1 ? "" : "|") . Key . "=" . _TLSB_Show(Item)
		return "{" . Text . "}"
	}
	return Type(Value)
}

; What the call answers, or the error it raises: "ValueError: the message".
_TLSB_Outcome(Callback, Arguments*) {
	try return _TLSB_Show(Callback(Arguments*))
	catch Error as Err
		return Type(Err) . ": " . Err.Message
}

; The rows [expected, arguments...] whose outcome differs, "" when none does.
_TLSB_Mismatches(Callback, Rows) {
	Report := ""
	for Row in Rows {
		Expected := Row.RemoveAt(1)
		Actual := _TLSB_Outcome(Callback, Row*)
		if !(Actual == Expected)
			Report .= "`n  row " . A_Index . " " . _TLSB_Show(Row) . " expected <" . Expected . "> got <" . Actual . ">"
	}
	return Report
}

_TLSB_Rows(Callback, Rows) {
	AssertEqual("", _TLSB_Mismatches(Callback, Rows), "every row answers as stated")
}
