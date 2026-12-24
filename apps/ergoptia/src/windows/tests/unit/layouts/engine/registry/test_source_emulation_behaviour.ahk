; tests/unit/layouts/engine/registry/test_source_emulation_behaviour.ahk

; ==============================================================================
; MODULE: Layout Source Emulation Behaviour Tests (Windows)
; DESCRIPTION:
; layouts/engine/keylayout/source_emulation.ahk on small tables of its own: which
; side of a modifier matches which, every malformed record refused with the place
; it sits at, the exact threshold of a tap-hold for a release, another key and
; the passing time, and the rules of dead keys, shortcuts, remaps and held
; layers the shared corpus only meets through whole layouts.
; ==============================================================================

#Requires AutoHotkey v2.0





; ==========================
; ==========================
; ======= 1/ Helpers =======
; ==========================
; ==========================

; A table with the given records and one native base layer.
_SEB_Table(Records := 0) {
	Table := Map("format", "ergopti-layout-emulation", "version", 1, "layers", [_SEB_Layer("base", [], Map())])
	if IsObject(Records)
		for Name, Value in Records
			Table[Name] := Value
	return Table
}

_SEB_Layer(Id, Required, Keys, Native := 1, Optional := 0) {
	return Map("id", Id, "native", Native, "keys", Keys,
		"selectors", [Map("required", Required, "optional", IsObject(Optional) ? Optional : [])])
}

_SEB_Session(Records := 0) => SourceEmulation_NewSession(SourceEmulation_Compile(_SEB_Table(Records)))

_SEB_Held(Ids*) {
	Held := Map()
	for Id in Ids
		Held[Id] := true
	return Held
}

; One press as text: its actions, then whether the key is the engine's.
_SEB_Press(Session, Code, Held := 0, Now := 0, Before := "") {
	Result := SourceEmulation_Press(Session, Code, IsObject(Held) ? Held : Map(), Now, Before)
	return _LSE_Actions(Result["actions"]) . (Result["consumed"] ? " taken" : " left")
}

_SEB_Release(Session, Code, Now := 0) {
	Result := SourceEmulation_Release(Session, Code, Now)
	return _LSE_Actions(Result["actions"]) . (Result["consumed"] ? " taken" : " left")
}

_SEB_TapHold(Key, Hold, Value, Threshold := 200) {
	return Map("key", Key, "tap", Map("text", "t"), Hold, Value, "threshold_ms", Threshold)
}





; ============================
; ============================
; ======= 2/ Selectors =======
; ============================
; ============================

_SEB_Sides() {
	Matches := (Required, Pressed, Optional := 0) => SourceEmulation_SelectorMatches(
		Map("required", Required, "optional", IsObject(Optional) ? Optional : []), Pressed)
	AssertTrue(Matches([], []), "no modifier for no modifier")
	AssertFalse(Matches([], ["shift"]), "a held modifier must be allowed")
	AssertFalse(Matches(["shift"], []), "a required modifier must be held")
	AssertTrue(Matches(["shift"], ["shift_left"]), "either side stands for the unsided id")
	AssertTrue(Matches(["shift_right"], ["shift"]), "and the unsided id for either side")
	AssertFalse(Matches(["shift_right"], ["shift_left"]), "one side never stands for the other")
	AssertTrue(Matches(["alt"], ["alt_right"]), "AltGr is a side of Alt")
	AssertFalse(Matches(["shift"], ["alt"]), "two families never match")
	AssertFalse(Matches(["shift", "alt"], ["shift"]), "every required one is needed")
	AssertTrue(Matches(["shift"], ["shift", "caps_lock"], ["caps_lock"]), "an optional one may be held")
	AssertTrue(Matches(["shift"], ["shift"], ["caps_lock"]), "or not")
	AssertFalse(Matches(["shift"], ["shift", "alt"], ["caps_lock"]), "another one may not")
	AssertFalse(Matches(["roya"], ["roya_left"]), "a custom modifier has no sides, whatever its name")
}
Test("source emulation behaviour: a modifier matches its family or its side", _SEB_Sides)

_SEB_ReportedOrder() {
	AssertThrows(() => SourceEmulation_Contract("author"), "an unknown contract field")
	AssertThrows(() => SourceEmulation_NewSession(Map()), "a session needs a compiled table")
	AssertThrows(() => SourceEmulation_NewSession(0))
	; The order a remap names the hand's modifiers in, Caps Lock left out as a lock.
	Session := _SEB_Session(Map("remaps", [Map("key", "CapsLock", "to", "Escape"), Map("key", "Insert", "to", "")]))
	AssertEqual("key:Escape[shift+control+alt+alt_right+meta] taken", _SEB_Press(Session, "CapsLock",
		_SEB_Held("meta", "caps_lock", "alt_right", "shift", "alt", "control")))
	AssertEqual(" taken", _SEB_Press(Session, "Insert", _SEB_Held("shift")), "an empty target disables the key")
	AssertEqual(" left", _SEB_Press(Session, "KeyA"), "another key is Windows'")
}
Test("source emulation behaviour: a remap keeps the hand's modifiers", _SEB_ReportedOrder)





; ===========================
; ===========================
; ======= 3/ Refusals =======
; ===========================
; ===========================

; Compiles a table with one record changed; returns the message, "" when accepted.
_SEB_Refusal(Records) {
	try SourceEmulation_Compile(_SEB_Table(Records))
	catch Error as Err
		return Err.Message
	return ""
}

_SEB_KeyRefusal(Mapping, Extra := 0) {
	Records := IsObject(Extra) ? Extra : Map()
	Records["layers"] := [_SEB_Layer("base", [], Map("KeyA", Mapping))]
	return _SEB_Refusal(Records)
}

_SEB_TableRefusals() {
	AssertThrows(() => SourceEmulation_Compile([]), "a table is a map")
	AssertContains(_SEB_Refusal(Map("version", "1")), "version 1 table", "a version is a number")
	AssertEqual("", _SEB_Refusal(Map()), "the bare table is accepted")
	for Name in ["modifiers", "layers", "shortcuts", "tap_holds", "remaps"]
		AssertContains(_SEB_Refusal(Map(Name, Map())), "malformed " . Name . " list")
	for Wrong in [3, Map("mode", "held"), Map("id", "roya", "mode", "sticky"), Map("id", "roya")]
		AssertContains(_SEB_Refusal(Map("modifiers", [Wrong])), "malformed custom modifier", "modifier #" . A_Index)
	for Missing in ["id", "selectors", "keys"] {
		Layer := _SEB_Layer("base", [], Map())
		Layer.Delete(Missing)
		AssertContains(_SEB_Refusal(Map("layers", [Layer])), "malformed layer", "a layer without " . Missing)
	}
	Layer := _SEB_Layer("base", [], Map())
	Layer["selectors"].Push(Map("required", []))
	AssertContains(_SEB_Refusal(Map("layers", [Layer])), "no modifier list at layers[1].selectors[2]")
	Layer["selectors"][2] := "shift"
	AssertContains(_SEB_Refusal(Map("layers", [Layer])), "no modifier list at layers[1].selectors[2]")
	AssertContains(_SEB_Refusal(Map("layers", [_SEB_Layer("base", [], Map(), 1, ["hyper"])])),
		"unknown modifier 'hyper'", "an optional one is checked too")
	AssertContains(_SEB_Refusal(Map("layers", [_SEB_Layer("base", ["alt_middle"], Map())])), "unknown modifier 'alt_middle'")
	AssertEqual("", _SEB_Refusal(Map("layers", [_SEB_Layer("base", ["kana", "alt_left", "meta_right", "caps_lock"], Map())])),
		"Kana, the sides and Caps Lock are known")
	for Wrong in [Map("key", "Insert"), Map("to", "Escape"), "Insert"]
		AssertContains(_SEB_Refusal(Map("remaps", [Wrong])), "malformed remap", "remap #" . A_Index)
	for Wrong in [Map("key", "KeyA"), Map("send_key", "KeyA"), 0]
		AssertContains(_SEB_Refusal(Map("shortcuts", [Wrong])), "malformed shortcut at shortcuts[1]", "shortcut #" . A_Index)
	AssertContains(_SEB_Refusal(Map("shortcuts", [Map("key", "KeyA", "send_key", "KeyB", "modifiers", [], "send_modifiers", ["hyper"])])),
		"unknown modifier 'hyper' at shortcuts[1]")
}
Test("source emulation behaviour: each malformed record is refused by its place", _SEB_TableRefusals)

_SEB_MappingRefusals() {
	Where := "malformed mapping at layers.base.KeyA"
	for Wrong in ["a", Map(), Map("text", 4), Map("text", "a", "compose", 4), Map("key", 4), Map("disabled", 0),
			Map("repeat", 3), Map("repeat", 0), Map("repeat", 1, "text", ""), Map("magic", "star"), Map("dead_key", "acute")]
		AssertContains(_SEB_KeyRefusal(Wrong), Where, "mapping #" . A_Index)
	for Good in [Map("text", ""), Map("text", "a", "compose", "b"), Map("key", "Escape"), Map("disabled", 1),
			Map("repeat", 1), Map("repeat", 2, "text", "x")]
		AssertEqual("", _SEB_KeyRefusal(Good), "accepted mapping #" . A_Index)
	Magic := () => Map("magic", Map("star", Map("rules", [], "fallback", "")), "magic_types_max", 2)
	AssertEqual("", _SEB_KeyRefusal(Map("magic", "star"), Magic()))
	AssertContains(_SEB_KeyRefusal(Map("magic", "star", "text", ""), Magic()), Where)
	Layer := _SEB_Layer("base", [], Map())
	Layer["compose_keys"] := ["KeyA"]
	AssertContains(_SEB_Refusal(Map("layers", [Layer])), "malformed compose keys at layers.base")
	Layer["compose_keys"] := Map("KeyA", Map("key", "Escape"))
	AssertContains(_SEB_Refusal(Map("layers", [Layer])), "malformed mapping at layers.base.compose_keys.KeyA",
		"only a text or a dead key answers a dead key")
	Layer["compose_keys"] := Map("KeyA", Map("dead_key", "of the keylayout"))
	AssertEqual("", _SEB_Refusal(Map("layers", [Layer])), "a dead key of the .keylayout needs no table")
}
Test("source emulation behaviour: a key is one text, key, dead key, repeat or magic", _SEB_MappingRefusals)

_SEB_DeadKeyRefusals() {
	Dead := (Inputs, DeadInputs := 0) => Map("dead_keys", Map("acute", Map("terminator", "´", "inputs", Inputs,
		"dead_inputs", IsObject(DeadInputs) ? DeadInputs : Map())))
	AssertEqual("", _SEB_Refusal(Dead(Map("e", Map("text", "é")))))
	AssertEqual("", _SEB_Refusal(Dead(Map("e", Map("next", "acute")))), "a rule may only lead to a dead key")
	for Wrong in [Map(), Map("text", 4), Map("next", "grave"), Map("text", "é", "next", "grave"), "é"]
		AssertContains(_SEB_Refusal(Dead(Map("e", Wrong))), "malformed dead key at dead_keys.acute.inputs.e", "rule #" . A_Index)
	AssertContains(_SEB_Refusal(Dead(Map(), Map("grave", Map()))), "at dead_keys.acute.dead_inputs.grave")
	AssertContains(_SEB_Refusal(Map("dead_keys", Map("acute", Map("terminator", "´", "dead_inputs", Map())))),
		"at dead_keys.acute.inputs.", "both rule tables are needed")
	AssertContains(_SEB_Refusal(Map("dead_keys", Map("acute", Map("inputs", Map(), "dead_inputs", Map())))),
		"malformed dead key at dead_keys.acute.", "a terminator is needed")
	AssertContains(_SEB_Refusal(Map("dead_keys", [])), "malformed dead keys")
}
Test("source emulation behaviour: a dead-key rule types a text or leads to a known dead key", _SEB_DeadKeyRefusals)

_SEB_MagicRefusals() {
	Table := (Rules, Fallback := "", Longest := 2) => Map("magic", Map("star", Map("rules", Rules, "fallback", Fallback)),
		"magic_types_max", Longest)
	Rule := (After, Types) => Map("after", After, "types", Types)
	Emoji := Chr(0x1F600)
	AssertEqual("", _SEB_Refusal(Table([Rule("a", "bc")], "de")), "two characters of two allowed")
	AssertEqual("", _SEB_Refusal(Table([Rule("a", Emoji . Emoji)], Emoji . Emoji)), "a surrogate pair is one character")
	AssertContains(_SEB_Refusal(Table([], "def")), "fallback longer than 2 characters at magic.star")
	AssertContains(_SEB_Refusal(Table([], Emoji . Emoji . Emoji)), "fallback longer than 2 characters")
	for Wrong in [Rule("", "b"), Rule("a", ""), Rule("a", "bcd"), Rule(1, "b"), Rule("a", 1), "a"]
		AssertContains(_SEB_Refusal(Table([Rule("a", "b"), Wrong])), "malformed rule at magic.star.rules[2]", "rule #" . A_Index)
	for Wrong in [0, -1, "2"]
		AssertContains(_SEB_Refusal(Table([], "", Wrong)), "without magic_types_max", "maximum #" . A_Index)
	AssertEqual("", _SEB_Refusal(Map("magic", Map())), "no magic key needs no maximum")
	AssertContains(_SEB_Refusal(Map("magic", [])), "malformed magic keys")
	AssertContains(_SEB_Refusal(Map("magic", Map("star", Map("rules", [])), "magic_types_max", 2)), "malformed magic key at magic.star")
}
Test("source emulation behaviour: a magic key types no more than the source model allows", _SEB_MagicRefusals)

_SEB_TapHoldRefusals() {
	Refusal := (Entry, Extra := 0) => _SEB_Refusal(_SEB_With(Extra, "tap_holds", [Entry]))
	AssertEqual("", Refusal(_SEB_TapHold("Space", "hold_modifier", "shift", 1)), "one millisecond is a threshold")
	for Threshold in [0, -5, "200", 0.5]
		AssertContains(Refusal(_SEB_TapHold("Space", "hold_modifier", "shift", Threshold)), "malformed tap-hold at tap_holds[1]",
			"threshold #" . A_Index)
	AssertContains(Refusal("Space"), "malformed tap-hold at tap_holds[1]")
	AssertContains(Refusal(Map("key", "Space", "tap", Map("text", "t"), "threshold_ms", 200)), "needs one hold", "no hold at all")
	AssertContains(Refusal(_SEB_TapHold("Space", "hold_modifier", "hyper")), "unknown modifier 'hyper'")
	Entry := _SEB_TapHold("Space", "hold_layer", "base")
	Entry["tap"] := Map("repeat", 1)
	AssertContains(Refusal(Entry), "malformed mapping at tap_holds[1].tap", "a tap has no text before it to repeat")
	AssertContains(_SEB_Refusal(Map("tap_holds", [_SEB_TapHold("Space", "hold_layer", "base"), _SEB_TapHold("Space", "hold_layer", "base")])),
		"two roles", "a key is one tap-hold")
	Roya := Map("modifiers", [Map("id", "roya", "mode", "held", "keys", ["Tab"])])
	AssertContains(Refusal(_SEB_TapHold("Tab", "hold_layer", "base"), Roya), "The key Tab has two roles")
	AssertEqual("", Refusal(_SEB_TapHold("Space", "hold_modifier", "roya"), Roya), "a declared custom modifier can be held")
}
_SEB_With(Records, Name, Value) {
	Records := IsObject(Records) ? Records.Clone() : Map()
	Records[Name] := Value
	return Records
}
Test("source emulation behaviour: a tap-hold has one hold, one threshold and its own key", _SEB_TapHoldRefusals)

_SEB_WhatItHolds() {
	Compile := (Records := 0) => SourceEmulation_Compile(_SEB_Table(Records))
	Empty := Compile()
	AssertFalse(SourceEmulation_HasRecords(Empty), "native layers alone are the .keylayout's")
	AssertEqual(0, SourceEmulation_Keys(Empty).Count)
	AssertFalse(SourceEmulation_HasEmulatedLayer(Empty))
	AssertTrue(SourceEmulation_HasEmulatedLayer(Compile(Map("layers", [_SEB_Layer("a", [], Map()), _SEB_Layer("b", ["shift"], Map(), 0)]))))
	Records := Map("Tab", Map("modifiers", [Map("id", "roya", "mode", "held", "keys", ["Tab"])]),
		"Space", Map("tap_holds", [_SEB_TapHold("Space", "hold_modifier", "shift")]),
		"Insert", Map("remaps", [Map("key", "Insert", "to", "Escape")]),
		"KeyQ", Map("shortcuts", [Map("key", "KeyQ", "modifiers", ["control"], "send_key", "KeyA", "send_modifiers", [])]),
		"KeyX", Map("layers", [_SEB_Layer("base", [], Map("KeyX", Map("text", "x")))]))
	All := Map()
	for Code, Record in Records {
		Model := Compile(Record)
		AssertTrue(SourceEmulation_HasRecords(Model), Code . " is something a .keylayout does not hold")
		Keys := SourceEmulation_Keys(Model)
		AssertTrue(Keys.Count == 1 && Keys.Has(Code), Code . " is the one key to take")
		for Name, Value in Record
			All[Name] := Value
	}
	AssertEqual(5, SourceEmulation_Keys(Compile(All)).Count, "every role gives its keys")
	AssertTrue(SourceEmulation_HoldsModifierKey(Compile(All), "Tab"))
	AssertFalse(SourceEmulation_HoldsModifierKey(Compile(All), "Space"), "a tap-hold is no modifier key")
}
Test("source emulation behaviour: every role gives the host its key", _SEB_WhatItHolds)





; ============================
; ============================
; ======= 4/ Tap-holds =======
; ============================
; ============================

_SEB_ThresholdEdges() {
	New := () => _SEB_Session(Map("tap_holds", [_SEB_TapHold("Space", "hold_modifier", "shift")]))
	Session := New()
	AssertEqual(0, SourceEmulation_PendingDelay(Session, 5), "nothing pending, nothing to wait for")
	AssertEqual(" taken", _SEB_Press(Session, "Space", , 1000), "the press waits")
	AssertEqual(200, SourceEmulation_PendingDelay(Session, 1000))
	AssertEqual(1, SourceEmulation_PendingDelay(Session, 1199))
	AssertEqual(1, SourceEmulation_PendingDelay(Session, 5000), "a late timer still gets a delay")
	AssertEqual(" taken", _SEB_Press(Session, "Space", , 1100), "its auto-repeat is ignored")
	AssertEqual(200 - 150, SourceEmulation_PendingDelay(Session, 1150), "and does not restart the wait")
	AssertEqual("text:t taken", _SEB_Release(Session, "Space", 1199), "released one millisecond before: the tap")
	AssertEqual(" left", _SEB_Release(Session, "Space", 1200), "a second release is Windows'")
	Session := New()
	_SEB_Press(Session, "Space", , 1000)
	AssertEqual(" taken", _SEB_Release(Session, "Space", 1200), "released at the threshold: no tap")
	Session := New()
	_SEB_Press(Session, "Space", , 1000)
	AssertEqual("", _LSE_Actions(SourceEmulation_Tick(Session, 1199)))
	AssertEqual("modifier:shift:down", _LSE_Actions(SourceEmulation_Tick(Session, 1200)), "held from the threshold on")
	AssertEqual("", _LSE_Actions(SourceEmulation_Tick(Session, 1300)), "once")
	AssertEqual("modifier:shift:up taken", _SEB_Release(Session, "Space", 1400))
	AssertEqual("", _LSE_Actions(SourceEmulation_Reset(Session)), "nothing is left to release")
	Session := New()
	_SEB_Press(Session, "Space", , 1000)
	AssertEqual("text:t left", _SEB_Press(Session, "KeyA", , 1199), "another key before the threshold types the tap first")
	AssertEqual(" taken", _SEB_Release(Session, "Space", 1250), "the tap is typed once")
	Session := New()
	_SEB_Press(Session, "Space", , 1000)
	AssertEqual("modifier:shift:down left", _SEB_Press(Session, "KeyA", , 1200), "at the threshold it goes under the hold")
	AssertEqual("modifier:shift:up", _LSE_Actions(SourceEmulation_Reset(Session)), "a reset gives the modifier back")
	AssertEqual(" left", _SEB_Release(Session, "Space", 1300), "and forgets the key")
}
Test("source emulation behaviour: a tap-hold turns at exactly its threshold", _SEB_ThresholdEdges)

_SEB_CustomHolds() {
	Session := _SEB_Session(Map("modifiers", [Map("id", "roya", "mode", "held", "keys", ["Tab"]),
			Map("id", "lock", "mode", "locked", "keys", ["Insert"])],
		"tap_holds", [_SEB_TapHold("Space", "hold_modifier", "roya")],
		"layers", [_SEB_Layer("base", [], Map(), 1), _SEB_Layer("signs", ["roya"], Map("KeyA", Map("text", "α")), 0)]))
	_SEB_Press(Session, "Space", , 0)
	AssertEqual("", _LSE_Actions(SourceEmulation_Tick(Session, 200)), "a custom modifier is no key of the system")
	AssertTrue(SourceEmulation_Active(Session, "roya"))
	AssertEqual("text:α taken", _SEB_Press(Session, "KeyA", , 300))
	AssertEqual(" taken", _SEB_Press(Session, "KeyB", , 300), "an emulated layer types nothing on its other keys")
	AssertEqual(" taken", _SEB_Release(Session, "Space", 400))
	AssertFalse(SourceEmulation_Active(Session, "roya"))
	AssertEqual(" left", _SEB_Press(Session, "KeyA", , 500))
	; The lock survives its release and turns off at the next press.
	_SEB_Press(Session, "Insert"), _SEB_Release(Session, "Insert")
	AssertTrue(SourceEmulation_Active(Session, "lock"))
	_SEB_Press(Session, "Insert")
	AssertFalse(SourceEmulation_Active(Session, "lock"))
	AssertEqual(" taken", _SEB_Press(Session, "Insert"))
	AssertFalse(SourceEmulation_Active(Session, "lock"), "its auto-repeat does not toggle it")
	_SEB_Press(Session, "Tab")
	SourceEmulation_Reset(Session)
	AssertFalse(SourceEmulation_Active(Session, "roya"), "a reset forgets a held custom modifier")
}
Test("source emulation behaviour: custom modifiers hold or lock their layer", _SEB_CustomHolds)





; ====================================
; ====================================
; ======= 5/ Layers and chords =======
; ====================================
; ====================================

_SEB_Shortcuts() {
	Shortcut := (Key, Modifiers, Send) => Map("key", Key, "modifiers", Modifiers, "send_key", Send, "send_modifiers", ["control"])
	Session := _SEB_Session(Map("shortcuts", [Shortcut("KeyQ", ["control"], "KeyA"), Shortcut("KeyQ", ["control", "caps_lock"], "KeyB"),
		Shortcut("KeyW", ["control", "caps_lock"], "KeyC")]))
	AssertEqual("key:KeyA[control] taken", _SEB_Press(Session, "KeyQ", _SEB_Held("control")))
	AssertEqual("key:KeyA[control] taken", _SEB_Press(Session, "KeyQ", _SEB_Held("control", "caps_lock")), "Caps Lock is ignored")
	AssertEqual("key:KeyC[control] taken", _SEB_Press(Session, "KeyW", _SEB_Held("control", "caps_lock")), "unless it is named")
	AssertEqual(" left", _SEB_Press(Session, "KeyW", _SEB_Held("control")), "and then it is needed")
	AssertEqual(" left", _SEB_Press(Session, "KeyQ", _SEB_Held("control", "shift")), "another modifier is another shortcut")
	AssertEqual(" left", _SEB_Press(Session, "KeyE", _SEB_Held("control")), "another key too")
	; The sent modifiers are the caller's to change.
	Sent := SourceEmulation_Press(Session, "KeyQ", _SEB_Held("control"), 0)["actions"][1]
	Sent["modifiers"].Push("alt")
	AssertEqual("key:KeyA[control] taken", _SEB_Press(Session, "KeyQ", _SEB_Held("control")))
}
Test("source emulation behaviour: a shortcut needs exactly its modifiers", _SEB_Shortcuts)

_SEB_LayerChoice() {
	Hidden := _SEB_Layer("hidden", ["shift"], Map("KeyA", Map("text", "hidden")), 0)
	Hidden["selectable"] := 0
	Session := _SEB_Session(Map("layers", [_SEB_Layer("base", [], Map("KeyA", Map("text", "a"), "KeyD", Map("disabled", 1),
			"KeyK", Map("key", "Escape", "modifiers", ["alt"]))), Hidden,
		_SEB_Layer("first", ["shift"], Map("KeyA", Map("text", "first"))), _SEB_Layer("second", ["shift"], Map("KeyA", Map("text", "second")))]))
	AssertEqual("text:a taken", _SEB_Press(Session, "KeyA"))
	AssertEqual("text:first taken", _SEB_Press(Session, "KeyA", _SEB_Held("shift")), "the first layer the selectors choose")
	AssertEqual(" taken", _SEB_Press(Session, "KeyD"), "a disabled key types nothing")
	AssertEqual("key:Escape[alt] taken", _SEB_Press(Session, "KeyK"))
	AssertEqual(" left", _SEB_Press(Session, "KeyA", _SEB_Held("alt")), "no layer, no emulation")
}
Test("source emulation behaviour: the first selectable layer of the held modifiers types", _SEB_LayerChoice)

_SEB_HeldNativeLayer() {
	Layers := [_SEB_Layer("base", [], Map()), _SEB_Layer("signs", ["roya", "alt_right", "shift"], Map("KeyA", Map("text", "α")))]
	Session := _SEB_Session(Map("modifiers", [Map("id", "roya", "mode", "held", "keys", [])], "layers", Layers,
		"tap_holds", [_SEB_TapHold("Space", "hold_layer", "signs")]))
	_SEB_Press(Session, "Space", , 0)
	SourceEmulation_Tick(Session, 200)
	AssertEqual("text:α taken", _SEB_Press(Session, "KeyA", , 300), "the held layer's own key")
	AssertEqual("key:KeyB[shift+control+alt_right+roya] taken", _SEB_Press(Session, "KeyB", _SEB_Held("control", "shift"), 300),
		"a key of its keyMap goes out with the layer's and the hand's modifiers, each once")
	_SEB_Release(Session, "Space", 400)
	AssertEqual(" left", _SEB_Press(Session, "KeyB", _SEB_Held("control"), 500), "the hold is over")
}
Test("source emulation behaviour: a held native layer sends the key with the layer's modifiers", _SEB_HeldNativeLayer)

_SEB_AltGrModifier() {
	Session := _SEB_Session(Map("modifiers", [Map("id", "mod4", "mode", "held", "keys", ["AltRight"])],
		"remaps", [Map("key", "Insert", "to", "Escape")]))
	AssertEqual("key:Escape[alt_right] taken", _SEB_Press(Session, "Insert", _SEB_Held("alt_right")), "AltGr of the system")
	_SEB_Press(Session, "AltRight")
	AssertEqual("key:Escape[] taken", _SEB_Press(Session, "Insert", _SEB_Held("alt_right")), "an AltGr holding Mod4 is no AltGr")
}
Test("source emulation behaviour: an AltGr that holds a custom modifier is not reported", _SEB_AltGrModifier)





; ============================
; ============================
; ======= 6/ Dead keys =======
; ============================
; ============================

_SEB_DeadSession() {
	Base := _SEB_Layer("base", [], Map("KeyE", Map("text", "e"), "KeyF", Map("text", "f", "compose", "e"), "KeyN", Map("text", ""),
		"Quote", Map("dead_key", "acute"), "KeyG", Map("dead_key", "grave"), "KeyR", Map("repeat", 1), "KeyZ", Map("text", "z"), "Escape", Map("key", "Escape")))
	Base["compose_keys"] := Map("KeyO", Map("text", "e"), "KeyP", Map("dead_key", "grave"), "KeyU", Map("text", "u"))
	return _SEB_Session(Map("layers", [Base], "remaps", [Map("key", "Insert", "to", "")],
		"dead_keys", Map("acute", Map("terminator", "´", "inputs", Map("e", Map("text", "é"), "x", Map("text", "", "next", "grave")),
				"dead_inputs", Map("grave", Map("text", "^", "next", "grave"))),
			"grave", Map("terminator", "", "inputs", Map("e", Map("text", "è")), "dead_inputs", Map()))))
}

_SEB_DeadKeys() {
	Session := _SEB_DeadSession()
	AssertEqual(" taken", _SEB_Press(Session, "Quote"), "a dead key types nothing")
	AssertEqual("text:é taken", _SEB_Press(Session, "KeyE"))
	AssertEqual("text:e taken", _SEB_Press(Session, "KeyE"), "once")
	_SEB_Release(Session, "Quote"), _SEB_Press(Session, "Quote")
	AssertEqual("text:é taken", _SEB_Press(Session, "KeyF"), "a key composes by its own identity")
	_SEB_Release(Session, "Quote"), _SEB_Press(Session, "Quote")
	AssertEqual("text:´ | text: taken", _SEB_Press(Session, "KeyN"), "a key without a text ends the dead key")
	_SEB_Release(Session, "Quote"), _SEB_Press(Session, "Quote")
	AssertEqual("text:´ | key:Escape[] taken", _SEB_Press(Session, "Escape"), "so does a key action, after the terminator")
	_SEB_Release(Session, "Quote"), _SEB_Press(Session, "Quote")
	AssertEqual("text:^ taken", _SEB_Press(Session, "KeyG"), "a dead key answers a dead key with its text")
	AssertEqual("text:è taken", _SEB_Press(Session, "KeyE"), "and leaves the next one pending")
	_SEB_Release(Session, "KeyG"), _SEB_Press(Session, "KeyG")
	AssertEqual("text:z taken", _SEB_Press(Session, "KeyZ"), "an empty terminator types nothing")
}
Test("source emulation behaviour: a dead key composes, chains or ends with its terminator", _SEB_DeadKeys)

_SEB_DeadKeysOverNative() {
	Session := _SEB_DeadSession()
	_SEB_Press(Session, "Quote")
	AssertEqual("text:é taken", _SEB_Press(Session, "KeyO"), "a key of the .keylayout composes")
	AssertEqual(" left", _SEB_Press(Session, "KeyO"), "and is the .keylayout's again")
	_SEB_Release(Session, "Quote"), _SEB_Press(Session, "Quote")
	AssertEqual("text:´ left", _SEB_Press(Session, "KeyU"), "one without a rule types after the terminator")
	_SEB_Release(Session, "Quote"), _SEB_Press(Session, "Quote")
	AssertEqual("text:^ taken", _SEB_Press(Session, "KeyP"))
	AssertEqual(" taken", _SEB_Press(Session, "KeyP"), "its auto-repeat types nothing")
	AssertEqual("text:è taken", _SEB_Press(Session, "KeyE"), "the dead key it led to is pending")
	_SEB_Release(Session, "Quote"), _SEB_Press(Session, "Quote")
	AssertEqual("text:´ taken", _SEB_Press(Session, "Insert"), "a disabled key still ends the dead key")
	_SEB_Release(Session, "Quote"), _SEB_Press(Session, "Quote")
	AssertEqual("text:´ left", _SEB_Press(Session, "KeyE", _SEB_Held("alt")), "so does a key no layer types")
	_SEB_Release(Session, "Quote"), _SEB_Press(Session, "Quote")
	AssertEqual(" taken", _SEB_Press(Session, "KeyR", , , ""), "a repeat with nothing to repeat")
	AssertEqual("text:é taken", _SEB_Press(Session, "KeyR", , , "one"), "leaves the dead key to the next text")
}
Test("source emulation behaviour: a pending dead key reaches the native keys", _SEB_DeadKeysOverNative)

_SEB_ContextText() {
	Tables := Map("star", Map("rules", [Map("after", "e", "types", "1"), Map("after", "the", "types", "2"), Map("after", "he", "types", "3")],
		"fallback", "f"))
	Star := Map("magic", "star")
	AssertEqual("2", SourceEmulation_ContextText(Tables, Star, "the"), "the longest context wins, wherever it is listed")
	AssertEqual("3", SourceEmulation_ContextText(Tables, Star, "he"))
	AssertEqual("1", SourceEmulation_ContextText(Tables, Star, "E e"), "a context is the end of the text")
	AssertEqual("f", SourceEmulation_ContextText(Tables, Star, "E"), "in its own case")
	AssertEqual("own", SourceEmulation_ContextText(Tables, Map("magic", "star", "text", "own"), "x"), "the key's text before the fallback")
	Emoji := Chr(0x1F600)
	AssertEqual(Emoji, SourceEmulation_ContextText(Tables, Map("repeat", 1), "a" . Emoji))
	AssertEqual("a", SourceEmulation_ContextText(Tables, Map("repeat", 2), "a" . Emoji), "a pair is one step back")
	AssertEqual(Emoji, SourceEmulation_ContextText(Tables, Map("repeat", 2), Emoji . "b"))
	AssertEqual("", SourceEmulation_ContextText(Tables, Map("repeat", 2), "a"), "nothing two characters back")
	AssertEqual("z", SourceEmulation_ContextText(Tables, Map("repeat", 2, "text", "z"), "a"))
}
Test("source emulation behaviour: a repeat or magic key reads the end of the text", _SEB_ContextText)
