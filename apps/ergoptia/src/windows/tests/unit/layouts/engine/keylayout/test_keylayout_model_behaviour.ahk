; tests/unit/layouts/engine/keylayout/test_keylayout_model_behaviour.ahk

; ==============================================================================
; MODULE: Keylayout Reader And Level Table Behaviour
; DESCRIPTION:
; Small synthetic .keylayout texts, each written to separate one rule of the
; reader (which element a tag belongs to, which duplicate wins, which modifier
; combination selects a keyMap, how far a base chain goes) or of the dead-key
; state machine and its character-keyed tables. The shipped layouts replay in
; test_keylayout_emulation.ahk; they hold few of these edges.
; ==============================================================================

#Requires AutoHotkey v2.0





; ==========================
; ==========================
; ======= 1/ Helpers =======
; ==========================
; ==========================

; Wraps the parts of a layout around one default <layout first="0">.
_KMB_Doc(Body, Name := "Demo") {
	return '<keyboard name="' . Name . '"><layouts><layout first="0" last="0" mapSet="s" modifiers="m"/></layouts>'
		. Body . "</keyboard>"
}

_KMB_ModifierMap(Selects := "", DefaultIndex := 0) {
	return '<modifierMap id="m" defaultIndex="' . DefaultIndex . '">' . Selects . "</modifierMap>"
}

_KMB_Select(MapIndex, Keys*) {
	Out := '<keyMapSelect mapIndex="' . MapIndex . '">'
	for Combination in Keys
		Out .= '<modifier keys="' . Combination . '"/>'
	return Out . "</keyMapSelect>"
}

_KMB_Set(Body, Id := "s") {
	return '<keyMapSet id="' . Id . '">' . Body . "</keyMapSet>"
}

; The error Fn raised, 0 when it returned.
_KMB_Caught(Fn) {
	try Fn()
	catch as Err
		return Err
	return 0
}

_KMB_Refused(ExpectedType, ExpectedExtra, Fn, Label) {
	Err := _KMB_Caught(Fn)
	AssertTrue(IsObject(Err), Label . ": refused")
	AssertEqual(ExpectedType, Type(Err), Label . ": " . Err.Message)
	AssertEqual(ExpectedExtra, Err.Extra, Label . ": the refusal names the culprit")
	return Err
}

_KMB_Codes(KeyMap) {
	Out := ""
	for Key in KeyMap["keys"]
		Out .= (A_Index > 1 ? "," : "") . Key["code"] . "=" . (Key.Has("output") ? Key["output"] : "@" . Key["action"])
	return Out
}

_KMB_Pressed(Names*) {
	Pressed := Map()
	for Name in Names
		Pressed[Name] := true
	return Pressed
}

_KMB_AssertResolved(Kind, Text, State, Action, Actual, Label) {
	AssertEqual(Kind, Actual["Kind"], Label . ": kind")
	AssertEqual(Text, Actual["Text"], Label . ": text")
	AssertEqual(State, Actual["State"], Label . ": state")
	AssertEqual(Action, Actual["Action"], Label . ": action")
}





; ===========================
; ===========================
; ======= 2/ Decoding =======
; ===========================
; ===========================

_KMB_Entities() {
	Rows := [["plain", "plain"], ["a&lt;b&gt;c&amp;d&quot;e&apos;f", 'a<b>c&d"e' . Chr(39) . "f"],
		["&#x41;&#66;c", "ABc"], ["&#xe9;", Chr(0xE9)], ["&amp;lt;", "&lt;"], ["&#xD7FF;", Chr(0xD7FF)],
		["&#xE000;", Chr(0xE000)], ["&#x10FFFF;", Chr(0x10FFFF)], ["x &nbsp; y &lt", "x &nbsp; y &lt"], ["", ""]]
	for Row in Rows
		AssertEqual(Row[2], Keylayout_DecodeEntities(Row[1]), "decoding " . Row[1])
	for Reference in ["#xD800", "#xDFFF", "#x110000", "#1114112"]
		_KMB_Refused("ValueError", Reference, Keylayout_DecodeEntities.Bind("a&" . Reference . ";"), Reference)
}
Test("keylayout behaviour: character references decode once, inside the Unicode scalar range", _KMB_Entities)

_KMB_Printable() {
	for Code in [0x20, 0x7E, 0xA0, 0xE9]
		AssertTrue(Keylayout_IsPrintable(Chr(Code)), Format("U+{:04X} types something", Code))
	for Code in [0x10, 0x1F, 0x7F, 0x80, 0x9F]
		AssertFalse(Keylayout_IsPrintable(Chr(Code)), Format("U+{:04X} is a control character", Code))
	AssertFalse(Keylayout_IsPrintable(""), "an empty output types nothing")
	AssertTrue(Keylayout_IsPrintable("ab"))
	AssertFalse(Keylayout_IsPrintable("ab" . Chr(0x10)), "one control character is enough, wherever it is")
}
Test("keylayout behaviour: C0 and C1 characters bound what is visible", _KMB_Printable)





; ==========================
; ==========================
; ======= 3/ Parsing =======
; ==========================
; ==========================

_KMB_DefaultLayout() {
	Text := '<keyboard name="Demo &amp; Co"><layouts><layout first="1" last="2" mapSet="other" modifiers="n"/>'
		. '<layout first="0" last="0" mapSet="s" modifiers="m"/><layout first="0" last="0" mapSet="other" modifiers="n"/></layouts>'
		. '<modifierMap id="n" defaultIndex="7"/><modifierMap id="m" defaultIndex="4"/>'
		. _KMB_Set("", "other") . _KMB_Set("") . "</keyboard>"
	Canonical := Keylayout_ParseCanonical(Text)
	AssertEqual(1, Canonical["schema"])
	AssertEqual("Demo & Co", Canonical["name"])
	AssertEqual("s", Canonical["map_set"], "the first layout whose range starts at 0, not the first nor the last listed")
	AssertEqual(4, Canonical["default_index"], "its own modifierMap")
	AssertEqual(2, Canonical["key_map_sets"].Length)
	AssertEqual("other", Canonical["key_map_sets"][1]["id"], "the sets keep their order in the file")
	AssertEqual("s", Canonical["key_map_sets"][2]["id"])
	AssertEqual(0, Keylayout_ParseCanonical(_KMB_Doc('<modifierMap id="m"/>' . _KMB_Set("")))["default_index"],
		"no defaultIndex is the first keyMap")
	AssertEqual("", Keylayout_ParseCanonical(StrReplace(Text, ' name="Demo &amp; Co"'))["name"])
}
Test("keylayout behaviour: the layout of keyboard type 0 names the set and the modifiers read", _KMB_DefaultLayout)

_KMB_Refusals() {
	_KMB_Refused("TypeError", "", () => Keylayout_ParseCanonical(12), "a number")
	Err := _KMB_Refused("ValueError", "", () => Keylayout_ParseCanonical('<keyboard><layouts><layout first="1"/></layouts></keyboard>'),
		"no first=0")
	AssertContains(Err.Message, 'first="0"')
	_KMB_Refused("ValueError", "s", () => Keylayout_ParseCanonical(_KMB_Doc(_KMB_ModifierMap())), "no keyMapSet")
	_KMB_Refused("ValueError", "m", () => Keylayout_ParseCanonical(_KMB_Doc(_KMB_Set(""))), "no modifierMap")
	for Row in [['<modifierMap/>', "modifierMap has no id"], ['<keyMapSet/>', "keyMapSet has no id"],
			['<action/>', "action has no id"], [_KMB_Set("<keyMap/>"), "keyMap has no valid index"],
			[_KMB_Set('<keyMap index="0"><key output="a"/></keyMap>'), "key has no valid code"],
			[_KMB_Set('<keyMap index="1" baseIndex="x"/>'), "keyMap has no valid baseIndex"],
			['<modifierMap id="m" defaultIndex="x"/>', "modifierMap has no valid defaultIndex"],
			['<modifierMap id="m"><keyMapSelect/></modifierMap>', "keyMapSelect has no valid mapIndex"]] {
		Body := Row[1]
		Err := _KMB_Caught(() => Keylayout_ParseCanonical(_KMB_Doc(_KMB_ModifierMap() . _KMB_Set("") . Body)))
		AssertEqual("ValueError", Type(Err), Body)
		AssertContains(Err.Message, Row[2])
	}
}
Test("keylayout behaviour: an incomplete layout is refused with the element at fault", _KMB_Refusals)

_KMB_UnreadableTags() {
	Good := _KMB_ModifierMap() . "`n" . _KMB_Set('<keyMap index="0">`n<key code="1" output="<"/>`n%</keyMap>')
	Read(Extra) => Keylayout_ParseCanonical(_KMB_Doc(StrReplace(Good, "%", Extra)))
	AssertEqual("1=<", _KMB_Codes(Read("")["key_map_sets"][1]["key_maps"][1]), "a bracket inside a value opens no tag")
	AssertEqual("1=<,2=b", _KMB_Codes(Read('<note level=high> < <key code="2" output="b"/>')["key_map_sets"][1]["key_maps"][1]),
		"an unknown element or a lone bracket is skipped, and the next key still read")
	Err := _KMB_Refused("ValueError", "key", () => Read("<key code=2 output=b/>"), "an unquoted key")
	AssertContains(Err.Message, "line 4 ", "the line the tag stands on")
	_KMB_Refused("ValueError", "action", () => Read("</action x>"), "a malformed closing tag")
	AssertEqual("1=<", _KMB_Codes(Read('<!-- <key code="2" output="b"/>`n<key broken> -->')["key_map_sets"][1]["key_maps"][1]),
		"a comment is no layout, over several lines too")
	AssertEqual("1=<,2=b", _KMB_Codes(Read('<!--a--><key code="2" output="b"/><!--c-->')["key_map_sets"][1]["key_maps"][1]),
		"each comment ends at its own end")
}
Test("keylayout behaviour: only an unreadable tag of the grammar is refused", _KMB_UnreadableTags)

_KMB_KeyMaps() {
	Body := _KMB_ModifierMap() . '<keyMap index="8"><key code="1" output="outside"/></keyMap>'
		. _KMB_Set('<key code="1" output="nowhere"/>'
			. '<keyMap index="3"><key code="5" output="five" action="ignored"/><key code="2" action="act"/>'
			. '<key code="9"/><key code="9" output="late"/><key code="5" output="second"/></keyMap>'
			. '<key code="7" output="closed"/>'
			. '<keyMap index="1" baseIndex="3"/><key code="7" output="self-closed"/>'
			. '<keyMap index="2" baseMapSet="t" baseIndex="0"><key code="4" output=""/></keyMap>'
			. '<keyMap index="3"><key code="6" output="more"/></keyMap>')
		. '<keyMap index="0"><key code="1" output="after"/></keyMap>'
		. _KMB_Set('<keyMap index="0"/>', "t")
	Sets := Keylayout_ParseCanonical(_KMB_Doc(Body))["key_map_sets"]
	AssertEqual(2, Sets.Length)
	Maps := Sets[1]["key_maps"]
	AssertEqual(3, Maps.Length, "a repeated index continues its keyMap")
	AssertEqual(3, Maps[1]["index"], "file order, not numeric order")
	AssertEqual("5=five,2=@act,9=late,6=more", _KMB_Codes(Maps[1]),
		"output before action, the first key of a code, and none from outside a keyMap")
	AssertFalse(Maps[1].Has("base"))
	AssertEqual(1, Maps[2]["index"])
	AssertEqual(0, Maps[2]["keys"].Length, "a self-closed keyMap receives no key")
	AssertEqual("s", Maps[2]["base"]["set"], "a base without a set stays in its own")
	AssertEqual(3, Maps[2]["base"]["index"])
	AssertEqual("t", Maps[3]["base"]["set"])
	AssertEqual(0, Maps[3]["base"]["index"])
	AssertEqual("4=", _KMB_Codes(Maps[3]), "an empty output is still a key of the file")
}
Test("keylayout behaviour: a key belongs to the keyMap open around it", _KMB_KeyMaps)

_KMB_ActionsAndTerminators() {
	Body := _KMB_ModifierMap() . _KMB_Set("")
		. '<when state="lost" output="0"/>'
		. '<actions><action id="b"><when output="b" next=""/><when state="acute" output="" next="deep"/>'
		. '<when state="acute" output="second"/></action><when state="late" output="1"/>'
		. '<action id="a"/><when state="self" output="2"/><action id="b"><when state="again" output="3"/></action></actions>'
		. '<terminators><when state="acute" output="´"/><when state="deep"/><when output="nameless"/>'
		. '<when state="acute" output="second"/></terminators><when state="after" output="4"/>'
	Canonical := Keylayout_ParseCanonical(_KMB_Doc(Body))
	Actions := Canonical["actions"]
	AssertEqual(2, Actions.Length)
	AssertEqual("b", Actions[1]["id"], "file order")
	AssertEqual("a", Actions[2]["id"])
	AssertEqual(0, Actions[2]["whens"].Length, "a self-closed action has no state")
	Whens := Actions[1]["whens"]
	AssertEqual(2, Whens.Length, "the first state of an action, the first action of an id, nothing from outside")
	AssertEqual("none", Whens[1]["state"], "no state is the neutral one")
	AssertEqual("b", Whens[1]["output"])
	AssertEqual("", Whens[1]["next"])
	AssertEqual("acute", Whens[2]["state"])
	AssertFalse(Whens[2].Has("output"), "an empty output is left out")
	AssertEqual("deep", Whens[2]["next"])
	Terminators := Canonical["terminators"]
	AssertEqual(2, Terminators.Length, "only named states between the terminators tags")
	AssertEqual("acute", Terminators[1]["state"])
	AssertEqual("´", Terminators[1]["output"])
	AssertEqual("deep", Terminators[2]["state"])
	AssertEqual("", Terminators[2]["output"])
}
Test("keylayout behaviour: a when belongs to its open action, else to the terminators", _KMB_ActionsAndTerminators)

_KMB_Modifiers() {
	Tokens := ["shift", "shift", "rightShift", "shift", "anyShift", "shift", "option", "option", "rightOption", "option",
		"anyOption", "option", "control", "control", "rightControl", "control", "anyControl", "control",
		"command", "command", "caps", "caps"]
	loop Tokens.Length // 2 {
		Token := Tokens[A_Index * 2 - 1], Name := Tokens[A_Index * 2]
		Parsed := _Keylayout_ParseModifierKeys(" " . Token . "`t")
		AssertEqual(1, Parsed["Required"].Count, Token)
		AssertTrue(Parsed["Required"].Has(Name), Token . " is " . Name)
		AssertEqual(0, Parsed["Optional"].Count, Token)
		Parsed := _Keylayout_ParseModifierKeys(Token . "?")
		AssertEqual(0, Parsed["Required"].Count, Token . "?")
		AssertTrue(Parsed["Optional"].Has(Name), Token . "? may be held")
	}
	Parsed := _Keylayout_ParseModifierKeys("anyShift? caps? shift")
	AssertFalse(Parsed["Optional"].Has("shift"), "a modifier required once is no longer optional")
	AssertTrue(Parsed["Required"].Has("shift") && Parsed["Optional"].Has("caps"))
	for Unknown in ["fn", "Shift", "fn?"]
		_KMB_Refused("ValueError", Unknown, _Keylayout_ParseModifierKeys.Bind("caps " . Unknown), Unknown)
}
Test("keylayout behaviour: left, right and any modifiers fold onto five names", _KMB_Modifiers)

_KMB_SelectScope() {
	Body := '<keyMapSelect mapIndex="9"><modifier keys="caps"/></keyMapSelect>'
		. '<modifierMap id="m"><modifier keys="command"/><keyMapSelect mapIndex="2"><modifier keys="shift caps? option"/>'
		. '<modifier/></keyMapSelect><modifier keys="control"/></modifierMap><keyMapSelect mapIndex="8"/>' . _KMB_Set("")
	Selects := Keylayout_ParseCanonical(_KMB_Doc(Body))["selects"]
	AssertEqual(1, Selects.Length, "a selection outside a modifierMap selects nothing")
	AssertEqual(2, Selects[1]["index"])
	AssertEqual(2, Selects[1]["modifiers"].Length, "a combination outside a selection is not one of its own")
	First := Selects[1]["modifiers"][1]
	AssertEqual(2, First["required"].Length)
	AssertEqual("option", First["required"][1], "names are sorted")
	AssertEqual("shift", First["required"][2])
	AssertEqual(1, First["optional"].Length)
	AssertEqual("caps", First["optional"][1])
	AssertEqual(0, Selects[1]["modifiers"][2]["required"].Length, "no keys attribute is no modifier")
	Replaced := Keylayout_ParseCanonical(_KMB_Doc(_KMB_ModifierMap(_KMB_Select(1, "caps"), 1) . _KMB_ModifierMap("", 6) . _KMB_Set("")))
	AssertEqual(6, Replaced["default_index"], "a repeated modifierMap replaces the earlier one")
	AssertEqual(0, Replaced["selects"].Length)
}
Test("keylayout behaviour: a modifier combination belongs to the selection open around it", _KMB_SelectScope)





; =============================
; =============================
; ======= 4/ Resolution =======
; =============================
; =============================

; Keys 1 to 9 on keyMap 0, keyMap 1 built over it.
_KMB_Model() {
	static Text := _KMB_Doc(_KMB_ModifierMap(_KMB_Select(1, "shift caps?", "command") . _KMB_Select(2, "shift option?"))
		. _KMB_Set('<keyMap index="0"><key code="1" output="q"/><key code="2" action="e"/><key code="3" action="dead"/>'
			. '<key code="4" action="mute"/><key code="5" action="missing"/><key code="6" output="&#x10;"/>'
			. '<key code="7" action="bare"/><key code="8" action="control"/></keyMap>'
			. '<keyMap index="1" baseIndex="0"><key code="1" output="Q"/></keyMap>')
		. '<actions><action id="e"><when output="e"/><when state="acute" output="é"/><when state="chain" next="acute"/></action>'
		. '<action id="dead"><when next="acute"/><when state="acute" output="´´"/></action>'
		. '<action id="mute"><when state="acute" output="&#x10;"/></action>'
		. '<action id="bare"><when next="nameless"/></action>'
		. '<action id="control"><when output="&#x1;"/></action></actions>'
		. '<terminators><when state="acute" output="´"/><when state="chain" output="&#x10;"/></terminators>')
	return Keylayout_Parse(Text)
}

_KMB_IndexedModel() {
	Model := _KMB_Model()
	AssertEqual("Demo", Model["Name"])
	AssertEqual("s", Model["MapSet"])
	AssertEqual(0, Model["DefaultIndex"])
	AssertEqual(2, Model["Selects"].Length)
	AssertEqual("output", Model["KeyMapSets"]["s"][0][1]["Kind"])
	AssertEqual("q", Model["KeyMapSets"]["s"][0][1]["Value"])
	AssertEqual("action", Model["KeyMapSets"]["s"][0][2]["Kind"])
	AssertEqual("e", Model["KeyMapSets"]["s"][0][2]["Value"])
	AssertEqual("s", Model["Bases"]["s"][1][1])
	AssertEqual(0, Model["Bases"]["s"][1][2])
	AssertFalse(Model["Bases"]["s"].Has(0))
	AssertEqual("", Model["Actions"]["e"]["none"]["Next"], "an absent next is no state")
	AssertEqual("", Model["Actions"]["dead"]["none"]["Output"], "an absent output is no text")
	AssertEqual("´", Model["Terminators"]["acute"])
}
Test("keylayout behaviour: the keystroke model indexes the canonical form", _KMB_IndexedModel)

_KMB_ModifierSelection() {
	Model := _KMB_Model()
	AssertEqual(0, Keylayout_KeyMapIndex(Model, Map()), "nothing held is the default keyMap")
	AssertEqual(1, Keylayout_KeyMapIndex(Model, _KMB_Pressed("shift")), "the first matching selection wins")
	AssertEqual(1, Keylayout_KeyMapIndex(Model, _KMB_Pressed("shift", "caps")), "an optional modifier may be held")
	AssertEqual(0, Keylayout_KeyMapIndex(Model, _KMB_Pressed("caps")), "an optional modifier alone selects nothing")
	AssertEqual(1, Keylayout_KeyMapIndex(Model, _KMB_Pressed("command")), "a second combination of one selection")
	AssertEqual(2, Keylayout_KeyMapIndex(Model, _KMB_Pressed("shift", "option")), "a later selection")
	AssertEqual(0, Keylayout_KeyMapIndex(Model, _KMB_Pressed("shift", "control")), "a modifier no combination names matches none")
	AssertEqual(0, Keylayout_KeyMapIndex(Model, _KMB_Pressed("shift", "caps", "option")))
}
Test("keylayout behaviour: a selection needs its modifiers and tolerates only its optional ones", _KMB_ModifierSelection)

_KMB_BaseChain() {
	Model := _KMB_Model()
	AssertEqual("Q", Keylayout_KeyEntry(Model, 1, 1)["Value"], "a keyMap's own key hides its base's")
	AssertEqual("e", Keylayout_KeyEntry(Model, 1, 2)["Value"], "another key comes from the base")
	AssertEqual("", Keylayout_KeyEntry(Model, 1, 99), "a key neither holds")
	AssertEqual("", Keylayout_KeyEntry(Model, 5, 1), "a keyMap the set does not hold")
	Chain := '<keyMap index="8"><key code="1" output="ninth"/></keyMap><keyMap index="7" baseIndex="8"><key code="2" output="eighth"/></keyMap>'
	loop 7
		Chain .= '<keyMap index="' . (7 - A_Index) . '" baseIndex="' . (8 - A_Index) . '"/>'
	Deep := Keylayout_Parse(_KMB_Doc(_KMB_ModifierMap() . _KMB_Set(Chain)))
	AssertEqual("eighth", Keylayout_KeyEntry(Deep, 0, 2)["Value"], "eight keyMaps are read")
	AssertEqual("ninth", Keylayout_KeyEntry(Deep, 1, 1)["Value"])
	Err := _KMB_Refused("ValueError", "", () => Keylayout_KeyEntry(Deep, 0, 1), "a ninth keyMap")
	AssertContains(Err.Message, "too deep")
	Lost := Keylayout_Parse(_KMB_Doc(_KMB_ModifierMap() . _KMB_Set('<keyMap index="0" baseMapSet="gone" baseIndex="0"/>')))
	_KMB_Refused("ValueError", "gone", () => Keylayout_KeyEntry(Lost, 0, 1), "a base in an undefined set")
}
Test("keylayout behaviour: a base chain is followed over eight keyMaps", _KMB_BaseChain)

_KMB_Resolution() {
	Model := _KMB_Model()
	_KMB_AssertResolved("text", "q", "", "", Keylayout_Resolve(Model, 0, 1), "an output")
	_KMB_AssertResolved("none", "", "", "", Keylayout_Resolve(Model, 0, 6), "a control character output")
	_KMB_AssertResolved("none", "", "", "", Keylayout_Resolve(Model, 0, 99), "no key")
	_KMB_AssertResolved("text", "e", "", "e", Keylayout_Resolve(Model, 0, 2), "an action's neutral output")
	_KMB_AssertResolved("dead", "´", "acute", "dead", Keylayout_Resolve(Model, 0, 3), "a dead key types its terminator alone")
	_KMB_AssertResolved("dead", "bare", "nameless", "bare", Keylayout_Resolve(Model, 0, 7), "a dead key without a terminator is named by its action")
	_KMB_AssertResolved("none", "", "", "mute", Keylayout_Resolve(Model, 0, 4), "an action with no neutral state")
	_KMB_AssertResolved("none", "", "", "control", Keylayout_Resolve(Model, 0, 8), "an action typing a control character")
	_KMB_Refused("ValueError", "missing", () => Keylayout_Resolve(Model, 0, 5), "an undefined action")
}
Test("keylayout behaviour: a key resolves to text, a dead key or nothing", _KMB_Resolution)

_KMB_Steps() {
	Model := _KMB_Model()
	; State, key code, text typed, state after
	for Row in [["none", 1, "q", "none"], ["none", 3, "", "acute"], ["none", 6, "", "none"],
			["acute", 2, "é", "none"], ["acute", 3, "´´", "none"], ["acute", 1, "´q", "none"],
			["acute", 4, "", "none"], ["acute", 99, "´", "none"], ["acute", 7, "´", "nameless"],
			["chain", 2, "", "acute"], ["chain", 1, "q", "none"], ["chain", 3, "", "acute"],
			["nameless", 2, "e", "none"]] {
		Step := Keylayout_Step(Model, Row[1], 0, Row[2])
		Label := "key " . Row[2] . " in state " . Row[1]
		AssertEqual(Row[3], Step["Output"], Label . ": typed")
		AssertEqual(Row[4], Step["Next"], Label . ": state after")
	}
}
Test("keylayout behaviour: each keystroke composes, chains or releases the pending dead key", _KMB_Steps)





; =========================
; =========================
; ======= 5/ Tables =======
; =========================
; =========================

_KMB_TableText(Extra := "", Terminators := '<when state="acute" output="´"/><when state="deep" output="˝"/>') {
	return _KMB_Doc(_KMB_ModifierMap(_KMB_Select(1, "shift") . _KMB_Select(2, "caps") . _KMB_Select(3, "option")
			. _KMB_Select(4, "option shift"))
		. _KMB_Set('<keyMap index="0"><key code="10" action="e"/><key code="11" action="dead"/><key code="12" output="x"/>'
				. '<key code="13" output="&#x10;"/></keyMap>'
			. '<keyMap index="1"><key code="10" action="E"/></keyMap><keyMap index="2"><key code="10" action="E"/></keyMap>'
			. '<keyMap index="3"><key code="10" action="euro"/>' . Extra . '</keyMap>'
			. '<keyMap index="4"><key code="12" output="X"/></keyMap>')
		. '<actions><action id="e"><when output="e"/><when state="acute" output="é"/></action>'
		. '<action id="E"><when output="E"/><when state="acute" output="É"/></action>'
		. '<action id="dead"><when next="acute"/><when state="acute" next="deep"/></action>'
		. '<action id="euro"><when output="€"/><when state="acute" output="&#x10;"/></action>'
		. '<action id="other"><when output="e"/><when state="acute" output="ê"/></action>'
		. '<action id="chained"><when output="e"/><when state="acute" output="é" next="deep"/></action>'
		. '<action id="same"><when output="e"/><when state="acute" output="é"/></action>'
		. '<action id="silent"><when state="acute" output="!"/></action></actions>'
		. "<terminators>" . Terminators . "</terminators>")
}

global _KMB_KEYCODES := Map("SC010", 10, "SC011", 11, "SC012", 12, "SC013", 13, "SC014", 14)

_KMB_LevelTables() {
	global _KMB_KEYCODES
	Tables := KeylayoutTables_Build(Keylayout_Parse(_KMB_TableText()), _KMB_KEYCODES)
	Levels := Tables["Levels"]
	AssertEqual(5, Levels.Count)
	for Level, Expected in Map("base", 3, "shift", 1, "caps", 1, "altgr", 1, "altgr_shift", 1)
		AssertEqual(Expected, Levels[Level].Count, Level . ": only the keys that type something")
	for Level, Text in Map("base", "e", "shift", "E", "caps", "E", "altgr", "€")
		AssertEqual(Text, Levels[Level]["SC010"]["Text"], Level)
	AssertEqual("X", Levels["altgr_shift"]["SC012"]["Text"])
	AssertEqual("text", Levels["base"]["SC012"]["Kind"])
	AssertEqual("", Levels["base"]["SC012"]["State"])
	AssertEqual("dead", Levels["base"]["SC011"]["Kind"])
	AssertEqual("´", Levels["base"]["SC011"]["Text"])
	AssertEqual("acute", Levels["base"]["SC011"]["State"])
	AssertEqual(2, Tables["DeadKeys"].Count, "both tables come from one build")
}
Test("keylayout behaviour: each level lists what its keys type", _KMB_LevelTables)

_KMB_DeadTables() {
	global _KMB_KEYCODES
	Tables := KeylayoutTables_DeadKeys(Keylayout_Parse(_KMB_TableText()), _KMB_KEYCODES)
	Acute := Tables["acute"]
	AssertEqual("´", Acute["Terminator"])
	AssertEqual("˝", Tables["deep"]["Terminator"])
	AssertEqual(0, Tables["deep"]["Inputs"].Count, "no key composes in that state")
	Inputs := Acute["Inputs"]
	AssertEqual(4, Inputs.Count, "e, E, the dead key itself and the euro; never a plain output")
	AssertEqual("é", Inputs["e"]["Output"])
	AssertEqual("", Inputs["e"]["Next"], "the neutral state is written as none")
	AssertEqual("É", Inputs["E"]["Output"], "letter case tells two inputs apart")
	AssertEqual("", Inputs["´"]["Output"])
	AssertEqual("deep", Inputs["´"]["Next"], "a dead key pressed twice chains")
	AssertEqual("", Inputs["€"]["Output"], "a control character composes to nothing")
	Same := KeylayoutTables_DeadKeys(Keylayout_Parse(_KMB_TableText('<key code="14" action="same"/><key code="13" action="silent"/>')),
		_KMB_KEYCODES)["acute"]["Inputs"]
	AssertEqual(4, Same.Count, "two keys composing alike are one input, and a key that types nothing alone is none")
	AssertEqual("é", Same["e"]["Output"])
}
Test("keylayout behaviour: a dead-key table is keyed by the character typed after it", _KMB_DeadTables)

_KMB_DeadTableRefusals() {
	global _KMB_KEYCODES
	for Action in ["other", "chained"] {
		Text := _KMB_TableText('<key code="14" action="' . Action . '"/>')
		_KMB_Refused("ValueError", "acute + e", () => KeylayoutTables_DeadKeys(Keylayout_Parse(Text), _KMB_KEYCODES),
			"two e with another " . (Action == "other" ? "output" : "next state"))
	}
	Text := _KMB_TableText("", '<when state="deep" output="x"/>')
	_KMB_Refused("ValueError", "acute", () => KeylayoutTables_DeadKeys(Keylayout_Parse(Text), _KMB_KEYCODES),
		"a state without a terminator")
}
Test("keylayout behaviour: an ambiguous or unterminated dead-key state is refused", _KMB_DeadTableRefusals)
