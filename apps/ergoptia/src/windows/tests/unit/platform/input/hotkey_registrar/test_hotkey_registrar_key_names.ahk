; tests/unit/platform/input/hotkey_registrar/test_hotkey_registrar_key_names.ahk

; ==============================================================================
; MODULE: Hotkey registrar key names, layouts and hand-made descriptors
; DESCRIPTION:
; Which spellings name one key, which named keys keep a scan code of their own,
; what the real layout and key functions of Windows answer, and which answers of
; a resolver, or fields of a descriptor, are refused. The resolver doubles are
; those of test_hotkey_registrar_identity.ahk.
; ==============================================================================

#Requires AutoHotkey v2.0
#Include %A_LineFile%\..\..\..\..\..\support\platform_child.ahk



_HRKN_Spellings() {
	for Spelling, Name in Map("Esc", "escape", "RETURN", "enter", "bs", "backspace", "Del", "delete", "ins", "insert")
		AssertEqual(Name, HotkeyRegistrarPhysicalKey(Spelling), Spelling)
	for Name in ["ctrl", "Control", "alt", "SHIFT", "LCtrl", "rwin", "vk10", "vkA5"]
		AssertEqual(true, HotkeyRegistrarKeyIsModifier(Name), Name)
	for Name in ["a", "vk41", "sc11d", "", "ctrlx"]
		AssertEqual(false, HotkeyRegistrarKeyIsModifier(Name), "« " . Name . " »")
	AssertEqual(false, HotkeyRegistrarKeyIsModifier([]), "a list is no key")
}
Test("hotkey registrar: every spelling of a key names that key (registrar-key-names)", _HRKN_Spellings)

_HRKN_SpecRefusals() {
	AssertEqual("^s", HotkeyRegistrarNativeSpec(["ctrl"], "s"))
	AssertEqual("^tab", HotkeyRegistrarNativeSpec(["ctrl"], "Tab"))
	AssertEqual("", HotkeyRegistrarNativeSpec("ctrl", "s"), "the modifiers are a list")
	AssertEqual("", HotkeyRegistrarNativeSpec([["ctrl"]], "s"), "of names")
	AssertEqual("", HotkeyRegistrarNativeSpec(["ctrl"], ""), "a modifier alone is no hotkey")
}
Test("hotkey registrar: a hotkey needs named modifiers and a key (registrar-key-names)", _HRKN_SpecRefusals)

; A number-pad key shares its virtual key with these, never its scan code.
_HRKN_ScanCodeKeys() {
	Port := Map("get_sc", (*) => 0x11, "get_vk", (*) => 0x22)
	for Name in ["NumpadEnter", "Delete", "Del", "Insert", "Ins", "Up", "Down", "Left", "Right", "Home", "End",
			"PgUp", "PgDn"] {
		Answer := _HotkeyRegistrarResolveNativeKeyIdentityAtLayout(1, Port, Name)
		AssertEqual("sc", Answer["axis"], Name)
		AssertEqual(0x11, Answer["code"], Name)
		AssertEqual("", Answer["implicit_modifiers"], Name)
	}
	for Name in ["Enter", "Tab", "F5"] {
		Answer := _HotkeyRegistrarResolveNativeKeyIdentityAtLayout(1, Port, Name)
		AssertEqual("vk", Answer["axis"], Name)
		AssertEqual(0x22, Answer["code"], Name)
		AssertEqual("", Answer["implicit_modifiers"], Name)
	}
}
Test("hotkey registrar: a key the number pad repeats keeps its scan code (registrar-key-names)", _HRKN_ScanCodeKeys)

_HRKN_RealKeyboard() {
	Thread := DllCall("GetCurrentThreadId", "UInt")
	AssertEqual(DllCall("GetKeyboardLayout", "UInt", Thread, "Ptr"), _HotkeyRegistrarGetKeyboardLayout())
	Asked := []
	Answer := _TSCR_With([[DllCall, (Self, Args*) => (Asked.Push(Args), 77)]], _HotkeyRegistrarGetKeyboardLayout)
	AssertEqual(77, Answer)
	AssertEqual(0, Asked[1][3], "the thread 0 is the one that asks")
	; [key, axis, code] on any Latin layout.
	for Row in [["a", "vk", 0x41], ["F5", "vk", 0x74], ["Up", "sc", 0x148]] {
		Answer := HotkeyRegistrarResolveNativeKeyIdentity(Row[1])
		Assert(Answer is Map, Row[1] . " must resolve")
		AssertEqual(Row[2], Answer["axis"], Row[1])
		AssertEqual(Row[3], Answer["code"], Row[1])
	}
}
Test("hotkey registrar: the keys of the real keyboard are resolved (registrar-key-names)", _HRKN_RealKeyboard)

_HRKN_ResolverBounds() {
	AssertEqual(false, _HRIDM_Identity("6", 0x0736), "AltGr with Shift is still AltGr")
	Answer := _HotkeyRegistrarResolveNativeKeyIdentityAtLayout(1, Map(), "vk01")
	AssertEqual(1, Answer["code"], "the first virtual key is one")
	Answer := _HotkeyRegistrarResolveNativeKeyIdentityAtLayout(1, Map("get_vk", (*) => 1), "f5")
	AssertEqual(1, Answer["code"])
	; A port that cannot answer is refused quietly; one that breaks is reported.
	for Port in [Map("vk_scan", 7), Map("vk_scan", (*) => "x")]
		AssertEqual("", _INTS_LogOf(_HotkeyRegistrarResolveNativeKeyIdentityAtLayout.Bind(1, Port, "a")))
	AssertEqual("", _INTS_LogOf(_HotkeyRegistrarResolveNativeKeyIdentityAtLayout.Bind(1, Map("get_vk", 7), "f5")))
	Text := _INTS_LogOf(_HotkeyRegistrarResolveNativeKeyIdentityAtLayout.Bind(1, Map("get_vk", _HRIDM_Throw), "f5"))
	AssertContains(Text, "[ERROR] [HotkeyRegistrar] Could not resolve native hotkey key 'f5': injected resolver failure")
}
Test("hotkey registrar: a key nobody can resolve is refused (registrar-key-names)", _HRKN_ResolverBounds)

_HRKN_ParsedSpecs() {
	for Spec in [5, "", "  ", "a & b", "^", "<^a"]
		AssertEqual(false, _HotkeyRegistrarParseNativeSpec(Spec), "« " . String(Spec) . " »")
	AssertEqual(false, _HotkeyRegistrarDescriptorPrefix(0))
	AssertEqual(false, _HotkeyRegistrarDescriptorPrefix(Map()), "a spec without modifiers was not parsed")
	AssertEqual("^", _HotkeyRegistrarDescriptorPrefix(Map("modifiers", Map("^", true))), "no wildcard unless said")
}
Test("hotkey registrar: a spec that names no single key is refused (registrar-key-names)", _HRKN_ParsedSpecs)

_HRKN_ResolverAnswers() {
	AssertEqual(false, HotkeyRegistrarResolvedNativeDescriptor("a", Map("get_layout", (*) => 0)),
		"without a layout nothing is frozen")
	Asked := []
	AssertEqual(false, HotkeyRegistrarResolvedNativeDescriptor("", Map("get_layout", (*) => (Asked.Push(1), 1))))
	AssertEqual(0, Asked.Length, "a spec without a key asks no layout")
	; [spec, resolver's answer, whether it is taken]
	for Row in [["f5", Map("axis", "vk", "implicit_modifiers", ""), false],
			["f5", Map("axis", "vk", "code", 1, "implicit_modifiers", ""), true],
			["f5", Map("axis", "vk", "code", 0xFF, "implicit_modifiers", ""), true],
			["f5", Map("axis", "vk", "code", 0x74), true],
			["f5", Map("code", 0x74), false]] {
		Descriptor := HotkeyRegistrarResolvedNativeDescriptor(Row[1], _HRKN_Answer.Bind(Row[2]))
		AssertEqual(Row[3], Descriptor is Map)
		if Row[3]
			AssertEqual("", Descriptor["implicit_modifiers"])
		else
			AssertEqual(false, Descriptor)
	}
}
_HRKN_Answer(Answer, *) {
	return Answer
}
Test("hotkey registrar: a descriptor needs a key, not its layout modifiers (registrar-key-names)", _HRKN_ResolverAnswers)

_HRKN_DescriptorFields() {
	Good := () => _HRIDM_Valid("character", "vk", 0x36, "^vk36", "^6", "^vk0036")
	AssertEqual(true, HotkeyRegistrarResolvedDescriptorIsValid(Good()))
	for Field in ["identity", "native_spec", "logical_spec", "kind", "axis", "code", "implicit_modifiers", "resolver"] {
		for Value in [[], ""] {
			if (Field == "implicit_modifiers" && Value is String)
				continue
			Descriptor := Good()
			Descriptor[Field] := Value
			AssertEqual(false, HotkeyRegistrarResolvedDescriptorIsValid(Descriptor), Field . " " . Type(Value))
		}
	}
	Asked := [], Descriptor := Good()
	Descriptor["implicit_modifiers"] := "^!"
	Descriptor["resolver"] := (*) => (Asked.Push(1), 0)
	AssertEqual(false, HotkeyRegistrarResolvedDescriptorIsValid(Descriptor), "AltGr is no layout modifier")
	AssertEqual(0, Asked.Length, "a descriptor refused by its own fields asks nobody")
	for Field in ["native_spec", "logical_spec"] {
		Descriptor := Good()
		Descriptor.Delete(Field)
		Descriptor["resolver"] := (*) => (Asked.Push(1), 0)
		AssertEqual(false, HotkeyRegistrarResolvedDescriptorIsValid(Descriptor), Field)
		AssertEqual(0, Asked.Length, "nor one without its " . Field)
	}
	; [what is wrong, descriptor]
	Rows := [["a code in text", _HRIDM_Valid("character", "vk", "54", "^vk36", "^6", "^vk0036")],
		["an unknown kind", _HRIDM_Valid("other", "vk", 0x36, "^6", "^6", "^vk0036")],
		["the code 0", _HRIDM_Valid("named", "vk", 0, "^f5", "^f5", "^vk0000")],
		["a short identity", _HRIDM_Valid("character", "vk", 0x36, "^vk36", "^6", "^vk36")],
		["a sided native spec", _HRIDM_Valid("character", "vk", 0x36, "<^vk36", "^6", "^vk0036")],
		["another native modifier", _HRIDM_Valid("character", "vk", 0x36, "!vk36", "^6", "^vk0036")],
		["another logical modifier", _HRIDM_Valid("character", "vk", 0x36, "!vk36", "^6", "!vk0036")]]
	for Row in Rows
		AssertEqual(false, HotkeyRegistrarResolvedDescriptorIsValid(Row[2]), Row[1])
	for Row in [_HRIDM_Valid("named", "vk", 1, "^f5", "^f5", "^vk0001"),
			_HRIDM_Valid("named", "vk", 0xFF, "^f5", "^f5", "^vk00FF")]
		AssertEqual(true, HotkeyRegistrarResolvedDescriptorIsValid(Row), Row["identity"])
}
Test("hotkey registrar: a descriptor with one wrong field is refused (registrar-key-names)", _HRKN_DescriptorFields)

_HRKN_ResolverConfirms() {
	Descriptor := _HRIDM_Valid("named", "vk", 1, "^f5", "^f5", "^vk0001")
	Descriptor["resolver"] := _HRKN_Answer.Bind(Map("axis", "vk", "implicit_modifiers", ""))
	AssertEqual(false, HotkeyRegistrarResolvedDescriptorIsValid(Descriptor), "an answer without a code confirms nothing")
	Descriptor["resolver"] := _HRKN_Answer.Bind(Map("axis", "vk", "code", 1))
	AssertEqual(true, HotkeyRegistrarResolvedDescriptorIsValid(Descriptor), "no layout modifiers reads as none")
	Descriptor.Delete("code")
	Descriptor["resolver"] := _HRKN_Answer.Bind(Map("axis", "vk", "code", 1))
	AssertEqual(false, HotkeyRegistrarResolvedDescriptorIsValid(Descriptor), "a missing code is not the code 1")
}
Test("hotkey registrar: the resolver of a descriptor must confirm it (registrar-key-names)", _HRKN_ResolverConfirms)

_HRKN_Startup() {
	PlatformChildExpect("registrar_startup.ahk", "startup", "chord=", "identity=", "live=Array 0", "released 0",
		"switched 0", "activated 0", "given back 0", "bound <>")
}
Test("hotkey registrar: a question asked while the driver starts finds nothing bound (registrar-key-names)",
	_HRKN_Startup)

_HRKN_FirstHandle() {
	PlatformChildExpect("registrar_startup.ahk", "first", "hotkey#1", "hotkey#2")
}
Test("hotkey registrar: the first binding of the driver is number one (registrar-key-names)", _HRKN_FirstHandle)
