; tests/unit/shortcuts/engine/capsword/test_caps_word_auto_off_policy.ahk

; ==============================================================================
; MODULE: CapsWord Auto-Off Policy Corpus
; DESCRIPTION:
; Replays _shared/tests/corpus/caps_word/auto_off_vectors.json against the AHK
; port of the CapsWord auto-off policy, the same hand-written vectors the macOS
; and Linux suites replay against _shared/keyboard/engine/caps_word_auto_off.lua.
; ==============================================================================

#Requires AutoHotkey v2.0




_CWAOP_Corpus() {
	global _SharedDir
	return JsonParse(FSReadUtf8Exact(_SharedDir . "\tests\corpus\caps_word\auto_off_vectors.json"))
}

_CWAOP_Compile(Corpus, Idle, Terminators, PointerSet, &Reason := "") {
	return CapsWordAutoOffCompile(Map(
		"idle_timeout_seconds", Idle,
		"terminators", Terminators,
		"pointer", Corpus["pointer_sets"][PointerSet],
		"key_kinds", Corpus["key_kinds"]), Corpus["pointer_kinds"], &Reason)
}

_CWAOP_Join(List) {
	Out := ""
	for Item in List
		Out .= (A_Index == 1 ? "" : ",") . Item
	return Out
}

_CWAOP_CompileVectors() {
	Corpus := _CWAOP_Corpus()
	AssertEqual(18, Corpus["compile"].Length, "complete compile vectors")
	for Row in Corpus["compile"] {
		Policy := _CWAOP_Compile(Corpus, Row["idle"], Row["terminators"], Row["pointer"], &Reason)
		if Row["valid"] {
			Assert(Policy is Map, Row["name"] . " must compile, refused: " . Reason)
			AssertEqual(Row["idle_ms"], CapsWordAutoOffIdleDelayMs(Policy), Row["name"] . " delay")
		} else {
			AssertEqual("", Policy, Row["name"] . " must be refused")
			AssertEqual(Row["reason"], Reason, Row["name"] . " reason")
		}
	}
	AssertEqual("", CapsWordAutoOffCompile(Map("idle_timeout_seconds", 0, "terminators", [],
		"pointer", Corpus["pointer_sets"]["all_true"]), [], &Reason), "no declared pointer kind")
	AssertEqual("invalid_pointer_kinds", Reason)
	AssertEqual("", CapsWordAutoOffCompile("", Corpus["pointer_kinds"], &Reason), "no settings")
	AssertEqual("invalid_settings", Reason)
}
Test("caps-word auto-off policy: compiles valid settings and names each refusal", _CWAOP_CompileVectors)

_CWAOP_TextVectors() {
	Corpus := _CWAOP_Corpus()
	AssertEqual(40, Corpus["text"].Length, "complete text vectors")
	for Row in Corpus["text"] {
		Policy := _CWAOP_Compile(Corpus, 0, Row["terminators"], "all_true")
		AssertEqual(Row["expected"], CapsWordAutoOffEndsOnText(Policy, Row["text"]),
			Format("U+{:04X}… with [{2}]", Row["text"] == "" ? 0 : Ord(Row["text"]), _CWAOP_Join(Row["terminators"])))
	}
}
Test("caps-word auto-off policy: a typed payload ends CapsWord only through a checked delimiter", _CWAOP_TextVectors)

_CWAOP_KeyVectors() {
	Corpus := _CWAOP_Corpus()
	for Row in Corpus["keys"] {
		Policy := _CWAOP_Compile(Corpus, 0, Row["terminators"], "all_true")
		AssertEqual(Row["expected"], CapsWordAutoOffEndsOnKey(Policy, Row["key"]), Row["key"])
	}
	Policy := _CWAOP_Compile(Corpus, 0, ["space"], "all_true")
	for Key in Corpus["unknown_keys"]
		AssertThrows(CapsWordAutoOffEndsOnKey.Bind(Policy, Key), "unknown key '" . Key . "' must throw")
}
Test("caps-word auto-off policy: native keys answer by delimiter key, unknown keys throw", _CWAOP_KeyVectors)

_CWAOP_PointerVectors() {
	Corpus := _CWAOP_Corpus()
	for Row in Corpus["pointer"] {
		Policy := _CWAOP_Compile(Corpus, 0, [], Row["pointer"])
		AssertEqual(Row["expected"], CapsWordAutoOffEndsOnPointer(Policy, Row["kind"]),
			Row["pointer"] . ":" . Row["kind"])
	}
	Policy := _CWAOP_Compile(Corpus, 0, [], "all_true")
	for Kind in Corpus["unknown_kinds"]
		AssertThrows(CapsWordAutoOffEndsOnPointer.Bind(Policy, Kind), "undeclared kind '" . Kind . "' must throw")
}
Test("caps-word auto-off policy: pointer kinds answer, undeclared kinds throw", _CWAOP_PointerVectors)

; The policy of one event row: the shipped settings, but for the key kinds the
; row checks ("on") or unchecks ("off") and its own delimiters.
_CWAOP_WithKeys(Corpus, Row) {
	static Shipped := ["space", "nbsp", "nnbsp", "tab", "enter", "comma", "semicolon", "period"]
	KeyKinds := Corpus["key_kinds"].Clone()
	for Kind in Row.Get("on", [])
		KeyKinds[Kind] := 1
	for Kind in Row.Get("off", [])
		KeyKinds[Kind] := 0
	Policy := CapsWordAutoOffCompile(Map("idle_timeout_seconds", 0, "terminators", Row.Get("terminators", Shipped),
		"pointer", Corpus["pointer_sets"]["all_true"], "key_kinds", KeyKinds), Corpus["pointer_kinds"], &Reason)
	Assert(Policy is Map, "the row's settings must compile: " . Reason)
	return Policy
}

; The verdict of the policy on one corpus event, whatever its type.
_CWAOP_EventEnds(Policy, Row) {
	switch Row["type"] {
		case "text": return CapsWordAutoOffEndsOnText(Policy, Row["text"])
		case "key": return CapsWordAutoOffEndsOnKeystroke(Policy, Row["key"], Row["mods"])
		case "chord": return CapsWordAutoOffEndsOnChord(Policy, Row["mods"])
		case "action": return CapsWordAutoOffEndsOnAction(Policy, Row["action"])
		case "pointer": return CapsWordAutoOffEndsOnPointer(Policy, Row["kind"])
	}
	throw ValueError("unknown event type " . Row["type"])
}

_CWAOP_EventVectors() {
	Corpus := _CWAOP_Corpus()
	AssertEqual(145, Corpus["events"].Length, "complete event vectors")
	for Row in Corpus["events"] {
		Policy := _CWAOP_WithKeys(Corpus, Row)
		AssertEqual(Row["ends"], _CWAOP_EventEnds(Policy, Row), Row["name"])
	}
}
Test("caps-word auto-off policy: every event that does not continue the word ends it, and no other", _CWAOP_EventVectors)

_CWAOP_EventRefusals() {
	Corpus := _CWAOP_Corpus()
	Policy := _CWAOP_WithKeys(Corpus, Map())
	AssertThrows(CapsWordAutoOffEndsOnKeystroke.Bind(Policy, "", []), "an empty key must throw")
	AssertThrows(CapsWordAutoOffEndsOnKeystroke.Bind(Policy, "left", ""), "missing modifiers must throw")
	AssertThrows(CapsWordAutoOffEndsOnAction.Bind(Policy, ""), "a missing action must throw")
	AssertThrows(CapsWordAutoOffEndsOnChord.Bind(Policy, ["cmd"]), "an unknown modifier must throw")
	AssertEqual("", CapsWordAutoOffCompile(Map("idle_timeout_seconds", 0, "terminators", [],
		"pointer", Corpus["pointer_sets"]["all_true"]), Corpus["pointer_kinds"], &Reason), "settings without key kinds")
	AssertEqual("invalid_key_kinds", Reason)
	Extra := Corpus["key_kinds"].Clone()
	Extra["surprise"] := 1
	for Bad in [["", "invalid_key_kinds"], [Map(), "invalid_key_kinds"], [Extra, "unknown_key_kind"]] {
		AssertEqual("", CapsWordAutoOffCompile(Map("idle_timeout_seconds", 0, "terminators", [],
			"pointer", Corpus["pointer_sets"]["all_true"], "key_kinds", Bad[1]), Corpus["pointer_kinds"], &Reason))
		AssertEqual(Bad[2], Reason)
	}
}
Test("caps-word auto-off policy: an unnamed key, action or modifier throws", _CWAOP_EventRefusals)

_CWAOP_ContactVectors() {
	Corpus := _CWAOP_Corpus()
	AssertEqual(10, Corpus["contacts"].Length, "complete contact vectors")
	for Row in Corpus["contacts"] {
		Watch := CapsWordContactWatch(Row["armed_at"], Row["resting_ms"])
		for Index, Frame in Row["frames"]
			AssertEqual(Frame["new"], Watch.Observe(Frame["source"], Frame["contacts"], Frame["at"]),
				Row["name"] . ", frame " . Index)
	}
}
Test("caps-word auto-off policy: a new contact is told from a resting finger and a palm", _CWAOP_ContactVectors)

_CWAOP_IdleVectors() {
	Corpus := _CWAOP_Corpus()
	for Row in Corpus["idle"] {
		Policy := _CWAOP_Compile(Corpus, Row["idle"], [], "all_true")
		AssertEqual(Row["expected"], CapsWordAutoOffIdleExpired(Policy, Row["last"], Row["now"]),
			Format("{1} s from {2} to {3}", Row["idle"], Row["last"], Row["now"]))
	}
}
Test("caps-word auto-off policy: the delay expires only once whole, never at 0", _CWAOP_IdleVectors)

_CWAOP_WithTerminatorVectors() {
	Corpus := _CWAOP_Corpus()
	for Row in Corpus["with_terminator"] {
		Out := CapsWordAutoOffWithTerminator(Row["list"], Row["key"], Row["checked"], &Reason)
		Assert(Out is Array, Row["key"] . " refused: " . Reason)
		AssertEqual(_CWAOP_Join(Row["expected"]), _CWAOP_Join(Out), Row["key"])
	}
	for Row in Corpus["with_terminator_refusals"] {
		AssertEqual("", CapsWordAutoOffWithTerminator(Row["list"], Row["key"], Row["checked"], &Reason), Row["reason"])
		AssertEqual(Row["reason"], Reason, Row["reason"])
	}
}
Test("caps-word auto-off policy: a checkbox change is stored in catalogue order", _CWAOP_WithTerminatorVectors)

_CWAOP_TerminatorRows() {
	Corpus := _CWAOP_Corpus()
	Drawn := []
	for Row in CapsWordAutoOffTerminatorRows() {
		if Row.Has("separator") {
			Drawn.Push("-")
			continue
		}
		Drawn.Push(Row["key"])
		AssertEqual("terminators.label_" . Row["key"], Row["label_key"], Row["key"] . " label")
	}
	AssertEqual(_CWAOP_Join(Corpus["terminator_rows"]), _CWAOP_Join(Drawn), "catalogue order and separators")
}
Test("caps-word auto-off policy: the delimiter rows are the generated catalogue", _CWAOP_TerminatorRows)

; The hotstring engine appends a user's custom delimiter to its own Terminators
; instance at run time, with a label and no label_key. The Linux port drew it
; from the shared catalogue table and its menu raised (9597632f71); here the
; policy reads a private instance, so a custom entry added anywhere else is
; neither drawn, nor stored, nor a CapsWord delimiter.
_CWAOP_CustomDelimiterStaysOut() {
	Before := CapsWordAutoOffTerminatorRows().Length
	Engine := Terminators()
	AssertTrue(Engine.addCustom("custom_µ", ["µ"], "µ", false), "the fixture adds a custom delimiter")
	Rows := CapsWordAutoOffTerminatorRows()
	AssertEqual(Before, Rows.Length, "no custom row is drawn")
	for Row in Rows
		Assert(Row.Has("separator") || Type(Row["label_key"]) == "String", "every drawn row has a label key")
	AssertFalse(CapsWordAutoOffIsTerminatorKey("custom_µ"), "a custom delimiter is not a CapsWord delimiter")
	AssertEqual("", CapsWordAutoOffWithTerminator(["space"], "custom_µ", 1, &Reason), "a custom delimiter is not stored")
	AssertEqual("unknown_terminator", Reason)
}
Test("caps-word auto-off policy: a custom hotstring delimiter stays out of the rows and the policy", _CWAOP_CustomDelimiterStaysOut)
