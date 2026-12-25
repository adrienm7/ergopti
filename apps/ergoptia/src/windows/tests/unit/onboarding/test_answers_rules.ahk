; tests/unit/onboarding/test_answers_rules.ahk

; ==============================================================================
; MODULE: Onboarding Answer Rules Tests
; DESCRIPTION:
; The first-run wizard may write only what its catalogue lists, with a value the
; row can take. A catalogue that cannot be read asks nothing, and a payload with
; one wrong answer writes nothing at all. A re-run starts from the values in
; force, shown as the page reads them.
; ==============================================================================

#Requires AutoHotkey v2.0





; ================================
; ================================
; ======= 1/ Catalogue ===========
; ================================
; ================================

; A catalogue of one page, the body given as JSON members.
_OAR_Text(Page, Version := "1", Driver := "windows") {
	return '{"schema_version":' . Version . ',"platforms":{"' . Driver . '":{"pages":[' . Page . ']}}}'
}

_OAR_Index(Page) {
	return OnboardingCatalogueIndex(_OAR_Text(Page))
}

_OAR_Refused(Page, Fragment) {
	try _OAR_Index(Page)
	catch ValueError as Err {
		AssertContains(Err.Message, Fragment)
		return
	}
	Assert(false, "accepted a catalogue that must be refused for " . Fragment)
}

_OAR_CatalogueShape() {
	for Text in ['[]', '{"schema_version":2,"platforms":{"windows":{"pages":[]}}}', '{"platforms":{}}']
		AssertThrows(OnboardingCatalogueIndex.Bind(Text), "an unsupported format is refused")
	for Text in ['{"schema_version":1}', '{"schema_version":1,"platforms":[]}',
		_OAR_Text("", "1", "linux"), '{"schema_version":1,"platforms":{"windows":[]}}',
		'{"schema_version":1,"platforms":{"windows":{"pages":{}}}}']
		AssertThrows(OnboardingCatalogueIndex.Bind(Text), "a catalogue without pages for Windows is refused")
	AssertEqual(0, _OAR_Index("").Count == 0 ? 1 : 0, "an index holds pages and entries")
	Empty := _OAR_Index("")
	AssertEqual(0, Empty["pages"].Length)
	AssertEqual(0, Empty["entries"].Count)
	_OAR_Refused('[]', "malformed page")
}
Test("onboarding rules: an unreadable catalogue asks nothing (onboarding-rules-catalogue)", _OAR_CatalogueShape)

_OAR_Claims() {
	Index := _OAR_Index('{"id":"p","master":{"path":"a.enabled"},"sub_switch":{"path":"a.sub"},'
		. '"magic_key":{"path":"a.magic","default":"*","max_characters":2},'
		. '"groups":[{"path":"a.group","default":0,"value":1,"items":['
		. '{"path":"a.item","default":0,"value":1},'
		. '{"path":"a.list","default":[],"member":1,"members":["x","y"]},'
		. '{"path":"a.hold","default":"none","value":"on","tap_hold_key":"caps","customised_value":"mine"}],'
		. '"groups":[{"items":[{"path":"a.nested","default":1,"value":0}]}]}]}')
	Kinds := ""
	for Path, Entry in Index["entries"]
		Kinds .= Path . ":" . Entry["kind"] . " "
	AssertEqual("a.enabled:switch a.group:choice a.hold:tap_hold_key a.item:choice a.list:members "
		. "a.magic:character a.nested:choice a.sub:switch ", Kinds)
	E := Index["entries"]
	AssertEqual(false, E["a.enabled"]["default"], "a switch is neutral when off")
	AssertEqual(2, E["a.magic"]["max_characters"])
	AssertEqual("*", E["a.magic"]["default"])
	AssertEqual(1, E["a.group"]["value"])
	AssertEqual("y", E["a.list"]["allowed"][2])
	AssertEqual("caps", E["a.hold"]["key"])
	AssertEqual("mine", E["a.hold"]["customised"])
	AssertFalse(E["a.item"].Has("key"))
}
Test("onboarding rules: every catalogue row claims one writable path (onboarding-rules-claims)", _OAR_Claims)

_OAR_MalformedRows() {
	_OAR_Refused('{"master":{}}', "unnamed row")
	_OAR_Refused('{"master":[]}', "unnamed row")
	_OAR_Refused('{"master":{"path":""}}', "unnamed row")
	_OAR_Refused('{"master":{"path":"x"},"sub_switch":{"path":"x"}}', "writes x twice")
	_OAR_Refused('{"groups":{}}', "malformed checklist")
	_OAR_Refused('{"groups":[[]]}', "malformed checklist group")
	_OAR_Refused('{"groups":[{"items":[[]]}]}', "unnamed row")
	Member := '{"groups":[{"items":[{"path":"l","default":[],"member":1,"members":'
	for Bad in ['{}', '[]', '"a"']
		_OAR_Refused(Member . Bad . '}]}]}', "without the members allowed")
	Hold := '{"groups":[{"items":[{"path":"h","default":0,"value":1,"tap_hold_key":'
	for Bad in ['"","customised_value":"c"', '3,"customised_value":"c"', '"k"',
		'"k","customised_value":""', '"k","customised_value":1']
		_OAR_Refused(Hold . Bad . '}]}]}', "tap-hold key without an id or a customised value")
	Magic := '{"magic_key":{"path":"m","default":"*"'
	for Bad in ['', ',"max_characters":0', ',"max_characters":"3"', ',"max_characters":1.5']
		_OAR_Refused(Magic . Bad . '}}', "no length limit")
}
Test("onboarding rules: a row the wizard could not honour refuses the catalogue (onboarding-rules-rows)",
	_OAR_MalformedRows)

_OAR_Controls() {
	Choices := '"choices":[{"writes":[{"path":"c.a","value":1,"default":0},{"path":"c.b","value":"x","default":"z"}]},'
		. '{"writes":[{"path":"c.a","value":2,"default":9}]}]'
	Index := _OAR_Index('{"controls":[{"available":1,' . Choices . '}]}')
	A := Index["entries"]["c.a"]
	AssertEqual("control", A["kind"])
	AssertEqual(0, A["default"], "the first write names the neutral value")
	AssertEqual(2, A["values"].Length)
	AssertEqual(2, A["values"][2])
	AssertEqual("z", Index["entries"]["c.b"]["default"])
	for Page in ['{"controls":[{"available":0,' . Choices . '}]}', '{"controls":[{' . Choices . '}]}']
		AssertEqual(0, _OAR_Index(Page)["entries"].Count, "a control this driver lacks claims nothing")
	for Bad in ['[]', '{"choices":{}}', '{"choices":[{}]}']
		_OAR_Refused('{"controls":[' . Bad . ']}', "malformed control")
	for Bad in ['{}', '{"writes":[]}', '{"writes":{}}', '[]']
		_OAR_Refused('{"controls":[{"available":1,"choices":[' . Bad . ',' . Bad . ']}]}', "choice without writes")
	for Bad in ['{}', '[]', '{"path":""}', '{"path":3}']
		_OAR_Refused('{"controls":[{"available":1,"choices":[{"writes":[' . Bad . ']},{"writes":[' . Bad . ']}]}]}',
			"unnamed control write")
	_OAR_Refused('{"master":{"path":"c.a"},"controls":[{"available":1,' . Choices . '}]}', "writes c.a twice")
}
Test("onboarding rules: a control takes only what its choices write (onboarding-rules-control)", _OAR_Controls)





; ===============================
; ===============================
; ======= 2/ Answers ============
; ===============================
; ===============================

_OAR_Entry(Kind, Extra*) {
	Entry := Map("kind", Kind)
	loop Extra.Length // 2
		Entry[Extra[A_Index * 2 - 1]] := Extra[A_Index * 2]
	return Entry
}

_OAR_Refusal(Entry, Value) => _OnboardingAnswerRefusal(Entry, Value)

_OAR_AnswerValues() {
	Gate := _OAR_Entry("switch")
	AssertEqual("", _OAR_Refusal(Gate, 0))
	AssertEqual("", _OAR_Refusal(Gate, 1))
	for Bad in [2, -1, "1", 1.0]
		AssertEqual("a category switch takes true or false", _OAR_Refusal(Gate, Bad))
	Control := _OAR_Entry("control", "values", [1, "a"])
	AssertEqual("", _OAR_Refusal(Control, "a"))
	for Bad in [2, "A", "1", 1.0]
		AssertEqual("a control takes one of the values its choices write", _OAR_Refusal(Control, Bad))
	Choice := _OAR_Entry("choice", "value", "on", "default", "off")
	AssertEqual("", _OAR_Refusal(Choice, "on"))
	AssertEqual("", _OAR_Refusal(Choice, "off"))
	AssertEqual("an imported item takes its recommendation or its neutral value", _OAR_Refusal(Choice, "ON"))
	AssertEqual("", _OAR_Refusal(_OAR_Entry("tap_hold_key", "value", 1, "default", 0), 1))
	Members := _OAR_Entry("members", "allowed", ["x", "y"])
	for Good in [[], ["x"], ["y", "x"]]
		AssertEqual("", _OAR_Refusal(Members, Good))
	for Bad in ["x", ["x", "x"], ["z"], [1], ["X"]]
		AssertEqual("a list takes distinct members the setting allows", _OAR_Refusal(Members, Bad))
}
Test("onboarding rules: each answer is judged by its row (onboarding-rules-values)", _OAR_AnswerValues)

_OAR_TriggerCharacter() {
	Entry := _OAR_Entry("character", "max_characters", 2)
	for Good in ["a", "★★", Chr(0x1F600) . Chr(0x1F600), "é "]
		AssertEqual("", _OAR_Refusal(Entry, Good), Good)
	for Bad in ["", " ", "`t", "a`nb", "a" . Chr(0x7F), "a" . Chr(0x1F), 1]
		AssertEqual("the trigger character must be visible text", _OAR_Refusal(Entry, Bad))
	for Long in ["abc", Chr(0x1F600) . "ab"]
		AssertEqual("the trigger character is at most 2 characters", _OAR_Refusal(Entry, Long))
	AssertEqual(1, _OnboardingCharacterCount(Chr(0x1F600)), "a character outside the BMP counts once")
	AssertEqual(3, _OnboardingCharacterCount("a" . Chr(0x10000) . "b"))
	AssertEqual(1, _OnboardingCharacterCount(Chr(0xDBFF) . Chr(0xDFFF)))
	AssertEqual(2, _OnboardingCharacterCount(Chr(0xE000) . Chr(0xD7FF)))
}
Test("onboarding rules: the trigger character is short visible text (onboarding-rules-character)",
	_OAR_TriggerCharacter)

_OAR_Op(Path, Value) => Map("path", Path, "value", Value)

_OAR_Split() {
	Index := Map("entries", Map(
		"hold.caps", _OAR_Entry("tap_hold_key", "value", 1, "default", 0, "key", "caps"),
		"hold.tab", _OAR_Entry("tap_hold_key", "value", "on", "default", "off", "key", "tab")))
	AssertEqual("the answers carry no operations", OnboardingAnswerRows(Index, "x"))
	AssertEqual("the answers carry no operations", OnboardingTapHoldKeys(Index, Map()))
	AssertEqual(0, OnboardingAnswerRows(Index, []).Length)
	Keys := OnboardingTapHoldKeys(Index, [_OAR_Op("hold.caps", 1), _OAR_Op("hold.tab", "off")])
	AssertEqual(1, Keys.Length, "an unchecked key is imported into nothing")
	AssertEqual("caps", Keys[1])
	for Bad in [[1], [Map("path", "hold.caps")], [Map("value", 1)]]
		AssertEqual("operation 1 is not a path and a value", OnboardingTapHoldKeys(Index, Bad))
	AssertEqual("operation 2 names no wizard path",
		OnboardingTapHoldKeys(Index, [_OAR_Op("hold.caps", 1), _OAR_Op("hold.none", 1)]))
	AssertEqual("operation 1 names no wizard path", OnboardingTapHoldKeys(Index, [_OAR_Op(3, 1)]))
	AssertEqual("hold.caps is answered twice",
		OnboardingTapHoldKeys(Index, [_OAR_Op("hold.caps", 0), _OAR_Op("hold.caps", 1)]))
	AssertEqual("hold.caps: an imported item takes its recommendation or its neutral value",
		OnboardingTapHoldKeys(Index, [_OAR_Op("hold.caps", 2)]))
}
Test("onboarding rules: one wrong answer refuses the whole payload (onboarding-rules-payload)", _OAR_Split)

_OAR_ForeignPathRefused() {
	Index := Map("entries", Map("not.a.manifest.path", _OAR_Entry("switch")))
	Why := OnboardingAnswerRows(Index, [_OAR_Op("not.a.manifest.path", 1)])
	AssertEqual(1, InStr(Why, "not.a.manifest.path is not a configuration path of this driver: ", true))
}
Test("onboarding rules: a catalogue path the manifest lacks writes nothing (onboarding-rules-manifest)",
	_OAR_ForeignPathRefused)





; ======================================
; ======================================
; ======= 3/ Values in force ===========
; ======================================
; ======================================

_OAR_TapHoldStates() {
	Index := Map("entries", Map(
		"k.a", _OAR_Entry("tap_hold_key", "value", 1, "key", "a", "customised", "mine"),
		"k.b", _OAR_Entry("tap_hold_key", "value", 0, "key", "b", "customised", "mine"),
		"k.c", _OAR_Entry("tap_hold_key", "value", 1, "key", "c", "customised", "mine"),
		"other", _OAR_Entry("switch")))
	Values := OnboardingTapHoldValues(Index, Map("a", "recommended", "b", "customised"))
	AssertEqual(2, Values.Count, "an unreported key starts neutral")
	AssertTrue(Values["k.a"] is TOML_Bool)
	AssertEqual(1, Values["k.a"].Value)
	AssertEqual("mine", Values["k.b"])
	try {
		OnboardingTapHoldValues(Index, Map("a", "odd"))
		Assert(false, "an unknown state must not be shown as neutral")
	} catch ValueError as Err
		AssertContains(Err.Message, "unknown tap-hold key state odd")
}
Test("onboarding rules: a configured tap-hold key is shown as it is (onboarding-rules-taphold)",
	_OAR_TapHoldStates)

_OAR_ValuesJson() {
	AssertEqual("{}", OnboardingValuesJson(Map()))
	Values := Map("a", TOML_Bool(true), "b", TOML_Bool(false), "c", 'x"y', "d", 3, "e", 1.5,
		"f", ["m", "n"], "g", [], "h", Map())
	AssertEqual('{"a":true,"b":false,"c":"x\"y","d":3,"e":1.5,"f":["m","n"],"g":[]}',
		OnboardingValuesJson(Values), "a value the page cannot show is left out")
	AssertEqual("[]", _OnboardingListJson([]))
}
Test("onboarding rules: values reach the page as JSON of their type (onboarding-rules-json)", _OAR_ValuesJson)
