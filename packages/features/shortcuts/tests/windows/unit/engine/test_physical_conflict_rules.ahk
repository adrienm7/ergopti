; tests/unit/shortcuts/engine/test_physical_conflict_rules.ahk

; ==============================================================================
; MODULE: Physical Shortcut Policy and Native Names
; DESCRIPTION:
; The edges of the collision policy, of the delivery getter and of the hotkey
; names of physical slots (shortcuts/engine/physical_delivery.ahk): every
; malformed claim is unproven, never free.
; ==============================================================================

#Requires AutoHotkey v2.0

_PCR_Request(Changes := unset) {
	Request := Map("slot", "physical_ctrl_KeyQ", "action", "copy", "code", 16,
		"mods", Map("ctrl", true), "aliases", Map("q", true))
	if IsSet(Changes) {
		for Key, Value in Changes
			Request[Key] := Value
	}
	return Request
}

_PCR_Chord(Changes := unset) {
	Claim := Map("kind", "chord", "binding", "other", "code", 16, "mods", Map("ctrl", true))
	if IsSet(Changes) {
		for Key, Value in Changes
			Claim[Key] := Value
	}
	return Claim
}

; The policy answer and the binding it names, starting from a stale binding.
_PCR_Check(Request, Claims) {
	Binding := "stale"
	Found := PhysicalConflictsCheck(Request, Claims, &Binding)
	return { Found: Found, Binding: Binding }
}

_PCR_Expect(Found, Binding, Claims, Label, Request := unset) {
	Answer := _PCR_Check(IsSet(Request) ? Request : _PCR_Request(), Claims)
	AssertEqual(Found, Answer.Found, Label)
	AssertEqual(Binding, Answer.Binding, Label . " (binding)")
}

_PCR_Without(Source, Key) {
	Copy := Source.Clone()
	Copy.Delete(Key)
	return Copy
}

_PCR_Malformed() {
	for Key in ["slot", "action", "code", "mods", "aliases"] {
		_PCR_Expect("", "", [], "a request without " . Key, _PCR_Without(_PCR_Request(), Key))
		_PCR_Expect("", "", [], "a request with a bad " . Key,
			_PCR_Request(Map(Key, Key == "slot" || Key == "action" ? 5 : "x")))
	}
	_PCR_Expect("", "", [], "a request that is no table", "x")
	Answer := _PCR_Check(_PCR_Request(), "x")
	AssertEqual("", Answer.Found, "claims that are no list")
	_PCR_Expect("", "", ["x"], "a claim that is no table")
	_PCR_Expect("", "", [_PCR_Without(_PCR_Chord(), "binding")], "a claim without binding")
	_PCR_Expect("", "", [_PCR_Chord(Map("binding", 4))], "a numeric binding")
	_PCR_Expect("", "", [_PCR_Without(_PCR_Chord(), "kind")], "a claim without kind")
	_PCR_Expect("", "", [_PCR_Chord(Map("kind", "other"))], "an unknown kind")
	_PCR_Expect("", "", [Map("kind", "other", "binding", "other", "codes", [16])],
		"an unknown kind is not read as a prefix")
	_PCR_Expect("", "", [_PCR_Without(_PCR_Chord(), "code")], "a chord without code")
	_PCR_Expect("", "", [_PCR_Chord(Map("code", "16"))], "a chord with a text code")
	_PCR_Expect("", "", [_PCR_Without(_PCR_Chord(), "mods")], "a chord without modifiers")
	Logical := Map("kind", "logical", "binding", "other", "key", "q", "mods", Map("ctrl", true))
	_PCR_Expect("", "", [_PCR_Without(Logical, "key")], "a logical claim without key")
	_PCR_Expect("", "", [_PCR_Without(Logical, "mods")], "a logical claim without modifiers")
	Prefix := Map("kind", "prefix", "binding", "other", "codes", [16])
	_PCR_Expect("", "", [_PCR_Without(Prefix, "codes")], "a prefix without codes")
	Prefix["codes"] := ["16"]
	_PCR_Expect("", "", [Prefix], "a prefix with a text code")
}
Test("physical policy: a malformed request or claim is unproven, never free", _PCR_Malformed)

_PCR_Chords() {
	_PCR_Expect(1, "other", [_PCR_Chord()], "the same code and modifiers")
	_PCR_Expect(0, "", [_PCR_Chord(Map("code", 17))], "another key")
	for Role in ["ctrl", "alt", "shift", "super"] {
		Mods := Map("ctrl", true)
		Mods[Role] := Role != "ctrl"
		_PCR_Expect(0, "", [_PCR_Chord(Map("mods", Mods))], "a different " . Role)
		Mods := Map()
		Mods[Role] := true
		AssertFalse(_PhysicalConflictModsEqual(Mods, Map()), Role . " on one side only")
		AssertTrue(_PhysicalConflictModsEqual(Mods, Mods.Clone()))
	}
	AssertFalse(_PhysicalConflictModsEqual("x", Map()), "no set on the left")
	AssertFalse(_PhysicalConflictModsEqual(Map(), "x"), "no set on the right")
	_PCR_Expect(0, "", [_PCR_Chord(Map("binding", "keyboard__physical_ctrl_KeyQ"))], "the slot itself")
	_PCR_Expect(1, "second", [_PCR_Chord(Map("binding", "keyboard__physical_ctrl_KeyQ")),
		_PCR_Chord(Map("binding", "second"))], "the claims after the slot's own are still read")
	_PCR_Expect(0, "", [_PCR_Chord()], "a slot set to none takes nothing", _PCR_Request(Map("action", "none")))
}
Test("physical policy: a chord collides on the same key and modifiers only", _PCR_Chords)

_PCR_Logical() {
	Claim := Map("kind", "logical", "binding", "logic", "key", "q", "mods", Map("ctrl", true))
	_PCR_Expect(1, "logic", [Claim], "an alias of the key under the same modifiers")
	Claim["key"] := "a"
	_PCR_Expect(0, "", [Claim], "another letter")
	Claim["key"] := "q", Claim["mods"] := Map("alt", true)
	_PCR_Expect(0, "", [Claim], "other modifiers")
}
Test("physical policy: a logical claim collides through the key's aliases", _PCR_Logical)

_PCR_Prefix() {
	Claim := Map("kind", "prefix", "binding", "wild", "codes", [3, 16])
	_PCR_Expect(1, "wild", [Claim], "a wildcard holds the key under any modifier")
	Claim["unmodified_only"] := false
	_PCR_Expect(1, "wild", [Claim], "not limited to the plain key")
	Claim["unmodified_only"] := true
	_PCR_Expect("", "", [Claim], "a modified press of a plain-key owner stays unproven")
	_PCR_Expect(1, "wild", [Claim], "the plain key is proved", _PCR_Request(Map("mods", Map())))
	_PCR_Expect(1, "wild", [Claim], "an unheld role is no modifier", _PCR_Request(Map("mods", Map("ctrl", false))))
	Claim["codes"] := [3]
	_PCR_Expect(0, "", [Claim], "another key")
}
Test("physical policy: a prefix claim holds every listed key", _PCR_Prefix)

_PCR_Getter() {
	global _LOGGER_TEST_SINK
	Saved := _LOGGER_TEST_SINK
	Lines := []
	try {
		LoggerSetTestSink((Line) => Lines.Push(Line))
		AssertTrue(PhysicalAvailabilityReady(() => 1))
		AssertFalse(PhysicalAvailabilityReady(() => 0))
		AssertFalse(PhysicalAvailabilityReady(() => 2))
		AssertFalse(PhysicalAvailabilityReady(() => "1"), "a text is no acknowledgment")
		AssertFalse(PhysicalAvailabilityReady("x"), "no getter")
		AssertEqual(0, Lines.Length, "nothing to report yet")
		AssertFalse(PhysicalAvailabilityReady(_PCR_Throw))
	} finally _LOGGER_TEST_SINK := Saved
	AssertEqual(1, Lines.Length)
	AssertContains(Lines[1], "The physical delivery getter failed: qualification lost.")
}
_PCR_Throw() {
	throw Error("qualification lost")
}
Test("physical policy: only an exact yes qualifies the delivery", _PCR_Getter)

_PCR_Parsed(Code, Mods*) {
	ModSet := Map()
	for Name in Mods
		ModSet[Name] := true
	return Map("code", Code, "mods", ModSet)
}

_PCR_Names() {
	Model := { Native: Map("KeyQ", "sc010", "Empty", "", "Short", "SC10", "Long", "SC0100", "Named", "xSC010") }
	All := _PCR_Parsed("KeyQ", "super", "shift", "alt", "ctrl")
	AssertEqual("^!+#SC010", PhysicalShortcutSpec(All, Model))
	AssertEqual("SC010", PhysicalShortcutSpec(_PCR_Parsed("KeyQ"), Model))
	AssertEqual("", PhysicalShortcutSpec(0, Model), "no slot")
	for Code in ["Nope", "Empty", "Short", "Long", "Named"]
		AssertEqual("", PhysicalShortcutSpec(_PCR_Parsed(Code), Model), Code . " has no Windows key")
	AssertEqual("ctrl+alt+shift+cmd+sc010", PhysicalShortcutChord(All, Model))
	AssertEqual("sc010", PhysicalShortcutChord(_PCR_Parsed("KeyQ"), Model))
}
Test("physical policy: a slot's hotkey name and registrar chord carry its modifiers", _PCR_Names)

_PCR_Read(Spec, ScanOf := unset) {
	return PhysicalShortcutParseSpec(Spec, IsSet(ScanOf) ? ScanOf : (Key) => Key == "a" ? 30 : 0)
}

_PCR_ReadKeys() {
	Read := _PCR_Read("~$*^!+#SC010")
	AssertEqual(16, Read["code"])
	AssertEqual(4, Read["mods"].Count)
	AssertTrue(Read["mods"].Has("ctrl") && Read["mods"].Has("alt") && Read["mods"].Has("shift")
		&& Read["mods"].Has("super"))
	AssertTrue(Read["wildcard"])
	AssertFalse(Read.Has("mouse"))
	Plain := _PCR_Read("^a")
	AssertEqual(30, Plain["code"], "a key name is resolved")
	AssertEqual(1, Plain["mods"].Count)
	AssertFalse(Plain["wildcard"])
	AssertEqual(0x1E, _PCR_Read("vk41sc01E")["code"], "a virtual key with its scan code")
	for Name in ["LButton", "rbutton", "MButton", "XButton1", "XButton2", "WheelUp", "WheelDown",
		"WheelLeft", "WheelRight"] {
		Mouse := _PCR_Read("^" . Name)
		AssertTrue(Mouse["mouse"], Name . " is a mouse hotkey")
		AssertEqual(0, Mouse["code"])
		AssertTrue(Mouse["mods"].Has("ctrl"))
		AssertFalse(Mouse["wildcard"])
	}
	AssertTrue(_PCR_Read("*WheelUp")["wildcard"])
}
Test("physical policy: a hotkey name reads back as its key and modifiers", _PCR_ReadKeys)

_PCR_Unreadable() {
	global _LOGGER_TEST_SINK
	for Bad in [5, ""]
		AssertEqual(0, _PCR_Read(Bad), "no hotkey name reads as 0")
	for Scan in [0, -1, "30", 1.5]
		AssertEqual(0, _PCR_Read("b", ((Value, *) => Value).Bind(Scan)), "no scan code, no claim")
	AssertEqual(1, _PCR_Read("b", (*) => 1)["code"], "the lowest scan code counts")
	Saved := _LOGGER_TEST_SINK
	Lines := []
	try {
		LoggerSetTestSink((Line) => Lines.Push(Line))
		AssertEqual(0, _PCR_Read("^Mystery", (Key) => _PCR_Throw()))
	} finally _LOGGER_TEST_SINK := Saved
	AssertEqual(1, Lines.Length)
	AssertContains(Lines[1], "The key of hotkey '^Mystery' could not be resolved: qualification lost.")
}
Test("physical policy: a hotkey whose key cannot be resolved reads as nothing", _PCR_Unreadable)
