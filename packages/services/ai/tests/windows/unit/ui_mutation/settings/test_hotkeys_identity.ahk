; tests/unit/ai/ui_mutation/test_hotkeys_identity.ahk

; ==============================================================================
; MODULE: AI Hotkey Physical Identity Mutation Tests
; DESCRIPTION:
; Pins how one native hotkey spelling becomes a textual and a physical identity:
; prefix parsing, code bounds, the layout snapshot, the digit-row rule and the
; validity of a published identity.
; ==============================================================================

#Requires AutoHotkey v2.0





; ===============================
; ===============================
; ======= 1/ Spec Parsing =======
; ===============================
; ===============================

_HKM_AssertParsed(Spec, Key, Modifiers, Wildcard) {
	Parsed := _LLM_Menu_ParseHotkeyNativeSpec(Spec)
	AssertTrue(Parsed is Map, "<" . Spec . "> must parse")
	AssertEqual(3, Parsed.Count)
	AssertEqual(Key, Parsed["key"], "key of <" . Spec . ">")
	AssertEqual(Wildcard, Parsed["wildcard"], "wildcard of <" . Spec . ">")
	AssertEqual(StrLen(Modifiers), Parsed["modifiers"].Count,
		"modifier count of <" . Spec . ">")
	Loop Parse Modifiers
		AssertEqual(true, Parsed["modifiers"].Get(A_LoopField, false),
			A_LoopField . " in <" . Spec . ">")
}

_HKM_SpecParsing() {
	_HKM_AssertParsed("a", "a", "", false)
	_HKM_AssertParsed("  Tab ", "tab", "", false)
	_HKM_AssertParsed("~a", "a", "", false)
	_HKM_AssertParsed("$a", "a", "", false)
	_HKM_AssertParsed("*a", "a", "", true)
	_HKM_AssertParsed("^a", "a", "^", false)
	_HKM_AssertParsed("!a", "a", "!", false)
	_HKM_AssertParsed("+a", "a", "+", false)
	_HKM_AssertParsed("#a", "a", "#", false)
	_HKM_AssertParsed("~$*#+!^F1", "f1", "^!+#", true)
	_HKM_AssertParsed("^*~$!a", "a", "^!", true)
	; A prefix symbol after the first key character belongs to the key.
	for Key in ["a^b", "a~", "a*", "a<", "a>"]
		_HKM_AssertParsed("^" . Key, Key, "^", false)
}
Test("[hotkeys-identity] prefixes are read in any order and stop at the key",
	_HKM_SpecParsing)

_HKM_SpecParsingRefusals() {
	for Spec in ["", "  ", "^", "*", "~", "<^a", ">!a", "^<a", "*>a", "a & b", "^&"]
		AssertEqual(false, _LLM_Menu_ParseHotkeyNativeSpec(Spec),
			"<" . Spec . "> must be refused")
	for Spec in [5, Map(), ["a"]]
		AssertEqual(false, _LLM_Menu_ParseHotkeyNativeSpec(Spec),
			"a " . Type(Spec) . " is not a spec")
}
Test("[hotkeys-identity] sided, combined, bare and non-text specs are refused",
	_HKM_SpecParsingRefusals)





; ===================================
; ===================================
; ======= 2/ Textual Identity =======
; ===================================
; ===================================

_HKM_IdentityPrefix() {
	All := Map("#", true, "+", true, "!", true, "^", true)
	AssertEqual("*^!+#", _LLM_Menu_HotkeyIdentityPrefix(
		Map("modifiers", All, "wildcard", true)))
	AssertEqual("^!+#", _LLM_Menu_HotkeyIdentityPrefix(
		Map("modifiers", All, "wildcard", false)))
	AssertEqual("", _LLM_Menu_HotkeyIdentityPrefix(Map("modifiers", Map())),
		"no wildcard entry means no wildcard")
	for Symbol in ["^", "!", "+", "#"]
		AssertEqual(Symbol, _LLM_Menu_HotkeyIdentityPrefix(
			Map("modifiers", Map(Symbol, true))))
	for Bad in [false, 5, "^", Map(), Map("modifiers", "^"), Map("modifiers", 0)]
		AssertEqual(false, _LLM_Menu_HotkeyIdentityPrefix(Bad),
			"a malformed parse has no prefix")
}
Test("[hotkeys-identity] the prefix has one order and refuses a malformed parse",
	_HKM_IdentityPrefix)

_HKM_TextualIdentity() {
	Cases := Map("+^A", "^+a", "~$!tab", "!tab", "*#a", "*#a",
		"vk1", "vk01", "VK0041", "vk41", "^vkFF", "^vkff", "vk0", "", "vk100", "",
		"sc1", "sc001", "!SC01E", "!sc01e", "sc1ff", "sc1ff", "sc200", "", "sc0", "",
		"sc100", "sc100", "vkffffffffffffffff", "", "scffffffffffffffff", "",
		"xvk0041", "xvk0041", "vk0041z", "vk0041z", "scrolllock", "scrolllock",
		"vk0041sc01e", "vk0041sc01e", "", "", "<a", "", "a & b", "")
	for Spec, Expected in Cases {
		AssertEqual(Expected, _LLM_Menu_HotkeyNativeIdentity(Spec),
			"identity of <" . Spec . ">")
		AssertEqual(Expected, _LLM_Menu_NavNativeIdentity(Spec),
			"navigation identity of <" . Spec . ">")
	}
	AssertEqual("", _LLM_Menu_HotkeyNativeIdentity(Map()))
}
Test("[hotkeys-identity] one spelling per textual identity, codes kept in range",
	_HKM_TextualIdentity)





; ==================================
; ==================================
; ======= 3/ Layout Snapshot =======
; ==================================
; ==================================

_HKM_ResolverSnapshot() {
	AssertTrue(_LLM_Menu_HotkeyKeyResolverSnapshot(_HKM_PermissiveKey)
		== _HKM_PermissiveKey, "a resolver is already a snapshot")
	Reads := []
	Snapshot := _LLM_Menu_HotkeyKeyResolverSnapshot(_HKM_CountingPort(Reads))
	AssertEqual(1, Reads.Length, "the layout is read when the snapshot is taken")
	AssertEqual(0x51, Snapshot.Call("q")["code"])
	AssertEqual(0x77, Snapshot.Call("f8")["code"])
	AssertEqual("sc", Snapshot.Call("up")["axis"])
	AssertEqual(1, Reads.Length, "and never again")
	AssertEqual(false, _LLM_Menu_HotkeyKeyResolverSnapshot(_HKM_FailingPort()),
		"no layout, no snapshot")
	; Without an argument the running keyboard layout answers.
	Native := _LLM_Menu_HotkeyKeyResolverSnapshot()
	AssertEqual(0x09, Native.Call("tab")["code"])
}
Test("[hotkeys-identity] a snapshot reads the injected layout exactly once",
	_HKM_ResolverSnapshot)

_HKM_DigitRow() {
	Seen := []
	Shifted(Key) {
		Seen.Push(Key)
		return _HKM_Key("vk", 0xAA, "+")
	}
	for Digit in ["0", "1", "5", "9"] {
		Resolved := _LLM_Menu_NavDigitRowKey(Shifted, Digit)
		AssertEqual(3, Resolved.Count)
		AssertEqual("vk", Resolved["axis"])
		AssertEqual(0x30 + Digit, Resolved["code"])
		AssertEqual("", Resolved["implicit_modifiers"],
			"a digit is its bare digit-row key")
	}
	for Key in ["a", "12", "x1", "1x", "/", ":", 5] {
		Resolved := _LLM_Menu_NavDigitRowKey(Shifted, Key)
		AssertEqual(0xAA, Resolved["code"], "<" . Key . "> keeps the layout's answer")
		AssertEqual("+", Resolved["implicit_modifiers"])
	}
	AssertEqual(11, Seen.Length, "the layout answers once per key")
	AssertEqual("0", Seen[1])
	AssertEqual("12", Seen[6])
}
Test("[hotkeys-identity] only a single digit is named by its digit-row key",
	_HKM_DigitRow)

_HKM_DigitRowFailsClosed() {
	AssertEqual(false, _LLM_Menu_NavDigitRowKey((Key) => false, "5"))
	AssertEqual("refused", _LLM_Menu_NavDigitRowKey((Key) => "refused", "5"),
		"the snapshot's own refusal is returned")
	AssertEqual(false, _LLM_Menu_NavDigitRowKey((Key) => false, "a"))
}
Test("[hotkeys-identity] a digit the layout refuses stays refused",
	_HKM_DigitRowFailsClosed)





; ====================================
; ====================================
; ======= 4/ Physical Identity =======
; ====================================
; ====================================

_HKM_ResolvedDescriptor() {
	Resolver := _HKM_Resolver(Map("5", _HKM_Key("vk", 0x35, "+"),
		"up", _HKM_Key("sc", 0x148)))
	Descriptor := _LLM_Menu_HotkeyResolvedDescriptor("^5", Resolver)
	AssertTrue(Descriptor is Map)
	AssertEqual("^+vk0035", Descriptor["identity"])
	AssertEqual("^+vk35", Descriptor["native_spec"])
	AssertEqual("^5", Descriptor["logical_spec"])
	AssertEqual("^+vk0035", _LLM_Menu_HotkeyPhysicalIdentity("^5", Resolver))
	AssertEqual("*!sc0148", _LLM_Menu_HotkeyPhysicalIdentity("!*Up", Resolver))
	AssertEqual(false, _LLM_Menu_HotkeyResolvedDescriptor("^6", Resolver))
	AssertEqual("", _LLM_Menu_HotkeyPhysicalIdentity("^6", Resolver))
	Reads := []
	AssertEqual("^vk0051", _LLM_Menu_HotkeyPhysicalIdentity("^q",
		_HKM_CountingPort(Reads)))
	AssertEqual(1, Reads.Length)
	AssertEqual("^vk0009", _LLM_Menu_HotkeyPhysicalIdentity("^tab"),
		"the running layout answers by default")
}
Test("[hotkeys-identity] a spec resolves to its physical key and layout modifiers",
	_HKM_ResolvedDescriptor)

_HKM_ResolvedDescriptorFailsClosed() {
	AssertEqual(false, _LLM_Menu_HotkeyResolvedDescriptor("^tab", _HKM_FailingPort()),
		"a layout that cannot be read must not fall back to another one")
	AssertEqual("", _LLM_Menu_HotkeyPhysicalIdentity("^tab", _HKM_FailingPort()))
	; A resolver whose second answer differs describes no stable physical key.
	Calls := []
	Unstable(Key) {
		Calls.Push(Key)
		return _HKM_Key("vk", 0x40 + Calls.Length)
	}
	AssertEqual(false, _LLM_Menu_HotkeyResolvedDescriptor("^a", Unstable))
	AssertEqual(2, Calls.Length, "the descriptor is built, then checked")
}
Test("[hotkeys-identity] an unreadable layout or unstable resolver is refused",
	_HKM_ResolvedDescriptorFailsClosed)

_HKM_PhysicalIdentityValidity() {
	for Identity in ["vk0001", "vk0041", "vk00FF", "sc0001", "sc0100", "sc01FF",
			"*vk0041", "^vk0041", "!vk0041", "+vk0041", "#vk0041", "*^!+#sc0148"]
		AssertEqual(true, _LLM_Menu_HotkeyPhysicalIdentityIsValid(Identity),
			"<" . Identity . "> is valid")
	for Identity in ["", "vk0000", "sc0000", "vk0100", "sc0200", "vk41", "vk041",
			"vk00410", "vk00ff", "VK0041", "xx0041", "0041", "!^vk0041", "^*vk0041",
			"^^vk0041", "~vk0041", "xvk0041", "vk0041x", "vk004G"]
		AssertEqual(false, _LLM_Menu_HotkeyPhysicalIdentityIsValid(Identity),
			"<" . Identity . "> is invalid")
	for Value in [5, 0, Map(), ["vk0041"]]
		AssertEqual(false, _LLM_Menu_HotkeyPhysicalIdentityIsValid(Value),
			"a " . Type(Value) . " is not an identity")
}
Test("[hotkeys-identity] a physical identity has one spelling and a bounded code",
	_HKM_PhysicalIdentityValidity)
