; tests/unit/settings/data/test_number_row_decisions.ahk

; ==============================================================================
; MODULE: Number Row Decision Tests
; DESCRIPTION:
; What the number-row ordering may do on a layout and who may change it: which
; key descriptors count, which orderings a row admits and why not, when the
; edge keys join, which platforms offer each choice and when a captured choice
; is still allowed to be written.
; ==============================================================================

#Requires AutoHotkey v2.0
#Include %A_ScriptDir%/support/metrics/refusal.ahk




_TNRD_Text(Text) => Map("Kind", "text", "Text", Text)
_TNRD_Dead(Action, State, Text) => Map("Kind", "dead", "Action", Action, "State", State, "Text", Text)
_TNRD_Key(Plain, Shift) => Map("plain", Plain, "shift", Shift)

_TNRD_Join(Map_) => Map_["digits"] . "/" . Map_["symbols"]

; Ten keys, 1 to 0, each built from its digit.
_TNRD_Row(Build) {
	Levels := []
	loop 10
		Levels.Push(Build.Call(Mod(A_Index, 10) . ""))
	return Levels
}

_TNRD_ModeIsOneOfThreeExactNames() {
	for Name in ["native", "digits", "symbols"]
		AssertEqual(Name, NumberRowPolicyMode(Name))
	for Value in ["Native", "DIGITS", "symbol", "", 1, Map()]
		AssertEqual("", NumberRowPolicyMode(Value), "not a stored ordering")
}
Test("number row: only the three exact ordering names are a choice", _TNRD_ModeIsOneOfThreeExactNames)

_TNRD_SymbolsShiftFindsTheDigitLevel() {
	for Row in [
		["digit unshifted", "1", _TNRD_Text("1"), _TNRD_Text("&"), true, true],
		["digit on shift", "1", _TNRD_Text("&"), _TNRD_Text("1"), true, false],
		["digit on a dead key pair", "1", _TNRD_Dead("a", "s", "^"), _TNRD_Text("1"), true, false],
		["a dead key showing the digit is no digit", "1", _TNRD_Dead("a", "s", "1"), _TNRD_Text("1"), true, false],
		["digit on both", "1", _TNRD_Text("1"), _TNRD_Text("1"), false, false],
		["digit on neither", "1", _TNRD_Text("&"), _TNRD_Text("2"), false, false],
		["not a digit", "a", _TNRD_Text("a"), _TNRD_Text("b"), false, false],
		["two digits", "12", _TNRD_Text("12"), _TNRD_Text("b"), false, false],
		["a number, not text", 1, _TNRD_Text("1"), _TNRD_Text("&"), false, false],
		["unshifted level missing", "1", 0, _TNRD_Text("1"), false, false],
		["shifted level missing", "1", _TNRD_Text("1"), 0, false, false],
	] {
		Verdict := NumberRowPolicySymbolsShift(Row[2], Row[3], Row[4])
		AssertEqual(Row[5], Verdict["supported"], Row[1] . ": supported")
		AssertEqual(Row[6], Verdict["shift"], Row[1] . ": shift")
	}
}
Test("number row: symbols emission finds the level holding the digit", _TNRD_SymbolsShiftFindsTheDigitLevel)

; A key whose unshifted level is the candidate and Shift level a symbol: it is
; supported exactly when the candidate is a usable descriptor.
_TNRD_DescriptorUsable(Candidate) => NumberRowPolicySymbolsShift("1", Candidate, _TNRD_Text("1"))["supported"]

_TNRD_OnlyCompleteDescriptorsCount() {
	AssertTrue(_TNRD_DescriptorUsable(_TNRD_Text("&")), "text")
	AssertTrue(_TNRD_DescriptorUsable(_TNRD_Dead("a", "s", "^")), "dead key")
	for Row in [
		["not a map", "text"], ["no kind", Map("Text", "&")], ["kind not text", Map("Kind", 1, "Text", "&")],
		["kind a record", Map("Kind", Map(), "Text", "&")],
		["kind in capitals", Map("Kind", "Text", "Text", "&")], ["unknown kind", Map("Kind", "key", "Text", "&")],
		["no text", Map("Kind", "text")], ["empty text", _TNRD_Text("")], ["numeric text", _TNRD_Text(5)],
		["dead in capitals", Map("Kind", "Dead", "Action", "a", "State", "s", "Text", "^")],
		["dead without action", Map("Kind", "dead", "State", "s", "Text", "^")],
		["dead without state", Map("Kind", "dead", "Action", "a", "Text", "^")],
		["dead without text", Map("Kind", "dead", "Action", "a", "State", "s")],
		["empty action", _TNRD_Dead("", "s", "^")], ["numeric action", _TNRD_Dead(1, "s", "^")],
		["empty state", _TNRD_Dead("a", "", "^")], ["numeric state", _TNRD_Dead("a", 1, "^")],
		["empty dead text", _TNRD_Dead("a", "s", "")], ["numeric dead text", _TNRD_Dead("a", "s", 1)],
	]
		AssertFalse(_TNRD_DescriptorUsable(Row[2]), Row[1])
}
Test("number row: an incomplete key descriptor types nothing", _TNRD_OnlyCompleteDescriptorsCount)

_TNRD_AvailabilityByRowContent() {
	Symbol := _TNRD_Text("&"), Dead := _TNRD_Dead("a", "s", "^")
	for Row in [
		["symbol then digit", (D) => _TNRD_Key(Symbol, _TNRD_Text(D)), "/already_symbols_first"],
		["dead key then digit", (D) => _TNRD_Key(Dead, _TNRD_Text(D)), "/already_symbols_first"],
		["digit then symbol", (D) => _TNRD_Key(_TNRD_Text(D), Symbol), "already_digits_first/"],
		["digit twice", (D) => _TNRD_Key(_TNRD_Text(D), _TNRD_Text(D)), "digits_on_both/digits_on_both"],
		["symbol twice", (D) => _TNRD_Key(Symbol, Symbol), "symbols_on_both/symbols_on_both"],
		["digit alone", (D) => _TNRD_Key(_TNRD_Text(D), 0), "incomplete/incomplete"],
		["digit on shift alone", (D) => _TNRD_Key(0, _TNRD_Text(D)), "incomplete/incomplete"],
		["symbol alone", (D) => _TNRD_Key(Symbol, 0), "no_digits/no_digits"],
		["symbol on shift alone", (D) => _TNRD_Key(0, Symbol), "no_digits/no_digits"],
		["empty keys", (D) => _TNRD_Key(0, 0), "no_digits/no_digits"],
		["keys that are no record", (D) => "key", "no_digits/no_digits"],
		["records without levels", (D) => Map(), "no_digits/no_digits"],
	]
		AssertEqual(Row[3], _TNRD_Join(NumberRowPolicyAvailability(_TNRD_Row(Row[2]))), Row[1])
}
Test("number row: each row content admits only the orderings that change it", _TNRD_AvailabilityByRowContent)

_TNRD_OneDifferentKeyMakesTheRowMixed() {
	Levels := _TNRD_Row((D) => _TNRD_Key(_TNRD_Text("&"), _TNRD_Text(D)))
	Levels[10] := _TNRD_Key(_TNRD_Text("0"), _TNRD_Text("&"))
	AssertEqual("mixed/mixed", _TNRD_Join(NumberRowPolicyAvailability(Levels)))
	; The last key is the digit 0, not 10.
	Levels[10] := _TNRD_Key(_TNRD_Text("&"), _TNRD_Text("0"))
	AssertEqual("/already_symbols_first", _TNRD_Join(NumberRowPolicyAvailability(Levels)))
	Short := _TNRD_Row((D) => _TNRD_Key(0, 0))
	Short.Pop()
	for Levels in [Short, Map()]
		AssertRefused("ValueError", "The number-row availability needs the ten digit keys.",
			NumberRowPolicyAvailability.Bind(Levels))
}
Test("number row: the ten keys are judged together", _TNRD_OneDifferentKeyMakesTheRowMixed)

_TNRD_EffectiveOrdering() {
	Availability := Map("digits", "", "symbols", "already_symbols_first")
	for Row in [["digits", "digits", ""], ["symbols", "native", "already_symbols_first"],
		["native", "native", ""], ["", "native", ""], ["DIGITS", "native", ""]] {
		Result := NumberRowPolicyEffective(Row[1], Availability)
		AssertEqual(Row[2], Result["mode"], Row[1])
		AssertEqual(Row[3], Result["reason"], Row[1] . " reason")
	}
}
Test("number row: an inert choice falls back to the layout and says why", _TNRD_EffectiveOrdering)

_TNRD_EdgeKeys() {
	Good := _TNRD_Key(_TNRD_Text("a"), _TNRD_Text("b"))
	Three := (Last) => [Good, Good, Last]
	for Row in [
		["all swappable", Three.Call(Good), "digits", ""],
		["symbols ordering too", Three.Call(Good), "symbols", ""],
		["case differs", Three.Call(_TNRD_Key(_TNRD_Text("a"), _TNRD_Text("A"))), "digits", ""],
		["same text, different kind", Three.Call(_TNRD_Key(_TNRD_Text("^"), _TNRD_Dead("a", "s", "^"))), "digits", ""],
		["same on both", Three.Call(_TNRD_Key(_TNRD_Text("a"), _TNRD_Text("a"))), "digits", "edges_same"],
		["no unshifted level", Three.Call(_TNRD_Key(0, _TNRD_Text("b"))), "digits", "edges_incomplete"],
		["no shifted level", Three.Call(_TNRD_Key(_TNRD_Text("a"), 0)), "digits", "edges_incomplete"],
		["no record", Three.Call("key"), "digits", "edges_incomplete"],
		["native row", Three.Call(Good), "native", "no_ordering"],
		["unknown ordering", Three.Call(Good), "other", "no_ordering"],
	]
		AssertEqual(Row[4], NumberRowPolicyEdgesAvailability(Row[2], Row[3]), Row[1])
	for Edges in [[Good, Good], Map()]
		AssertRefused("ValueError", "The edge-key availability needs the three edge keys.",
			NumberRowPolicyEdgesAvailability.Bind(Edges, "digits"))
}
Test("number row: the edge keys join only when swapping them changes something", _TNRD_EdgeKeys)

_TNRD_CapableByPlatform() {
	for Row in [
		["ahk", "native", false, true], ["hs", "native", false, true], ["linux", "native", false, true],
		["web", "native", false, false], ["AHK", "native", false, false], ["ahk", "digits", false, true],
		["HS", "native", false, false], ["Linux", "native", false, false], ["AHK", "digits", true, false],
		["hs", "digits", true, false], ["linux", "digits", true, false], ["ahk", "symbols", true, true],
		["ahk", "symbols", false, false], ["ahk", "symbols", "1", false], ["ahk", "symbols", 2, false],
		["hs", "symbols", true, false], ["ahk", "other", true, false], [5, "native", true, false],
	]
		AssertEqual(Row[4], NumberRowPolicyCapable(Row[1], Row[2], Row[3]) ? true : false,
			Row[1] . " " . Row[2] . " " . Row[3])
}
Test("number row: digits and symbols are offered on Windows only", _TNRD_CapableByPlatform)


_TNRD_Snapshot(Owner, NativeOwner) => Map("owner", Owner, "source", "registry", "native_owner", NativeOwner,
	"generation", 3, "lifecycle", 2, "hkl", 67896332, "platform", "ahk", "mode", "native",
	"master", true, "paused", false, "symbols", true, "blocked", false, "caps", false)

_TNRD_With(Base, Field, Value) {
	Copy := Base.Clone()
	Copy[Field] := Value
	return Copy
}

_TNRD_Without(Base, Field) {
	Copy := Base.Clone()
	Copy.Delete(Field)
	return Copy
}

_TNRD_ReadySnapshot() {
	Good := _TNRD_Snapshot(Map(), Map())
	for Row in [["source", {}], ["source", "a"], ["source", 7], ["generation", 0],
		["generation", 9007199254740991], ["lifecycle", 0], ["paused", true], ["caps", true], ["hkl", -5]]
		AssertTrue(NumberRowPolicyReady(_TNRD_With(Good, Row[1], Row[2]), "digits"), "admits " . Row[1])
	AssertTrue(NumberRowPolicyReady(Good, "symbols"))
	Bad := [["owner", "me"], ["native_owner", "me"], ["source", ""], ["source", 0], ["source", 1.5],
		["mode", "Native"], ["generation", -1], ["generation", 9007199254740992], ["generation", "3"],
		["lifecycle", -1], ["lifecycle", 1.0], ["hkl", 0], ["hkl", "1"], ["master", false], ["blocked", true],
		["master", 2], ["master", "1"], ["paused", 2], ["symbols", -1], ["blocked", ""], ["caps", 1.0],
		["platform", "hs"]]
	for Row in Bad
		AssertFalse(NumberRowPolicyReady(_TNRD_With(Good, Row[1], Row[2]), "digits") ? true : false,
			"refuses " . Row[1] . " = " . String(Row[2]))
	for Field in ["owner", "source", "native_owner", "generation", "lifecycle", "hkl", "platform", "mode",
		"master", "paused", "symbols", "blocked", "caps"]
		AssertFalse(NumberRowPolicyReady(_TNRD_Without(Good, Field), "digits") ? true : false, "needs " . Field)
	AssertFalse(NumberRowPolicyReady("snapshot", "digits") ? true : false)
	AssertFalse(NumberRowPolicyReady(Good, "other") ? true : false, "an unknown choice")
	AssertFalse(NumberRowPolicyReady(_TNRD_With(Good, "symbols", false), "symbols") ? true : false,
		"symbols without the capability")
}
Test("number row: a choice needs a complete, unblocked snapshot of an enabled driver", _TNRD_ReadySnapshot)

_TNRD_IntentSurvivesOnlyAnUnchangedCapture() {
	Owner := Map(), NativeOwner := Map()
	Captured := _TNRD_Snapshot(Owner, NativeOwner)
	AssertTrue(NumberRowPolicyIntent(Captured, _TNRD_Snapshot(Owner, NativeOwner), "digits"), "nothing moved")
	for Row in [["owner", Map()], ["source", "Registry"], ["source", 7], ["native_owner", Map()],
		["generation", 4], ["lifecycle", 3], ["hkl", 1036], ["mode", "digits"], ["paused", true],
		["symbols", false], ["caps", true]]
		AssertFalse(NumberRowPolicyIntent(Captured, _TNRD_With(Captured, Row[1], Row[2]), "digits") ? true : false,
			Row[1] . " changed since the capture")
	Native := _TNRD_With(Captured, "platform", "hs")
	AssertFalse(NumberRowPolicyIntent(Captured, _TNRD_With(Captured, "platform", "hs"), "native") ? true : false,
		"platform changed since the capture")
	AssertTrue(NumberRowPolicyIntent(Native, Native.Clone(), "native"), "the same platform")
	Blocked := _TNRD_With(Captured, "blocked", true)
	AssertFalse(NumberRowPolicyIntent(Blocked, Captured, "digits") ? true : false, "a capture that was refused")
	AssertFalse(NumberRowPolicyIntent(Captured, Blocked, "digits") ? true : false, "blocked since")
}
Test("number row: a capture is retired by any change before the write", _TNRD_IntentSurvivesOnlyAnUnchangedCapture)
