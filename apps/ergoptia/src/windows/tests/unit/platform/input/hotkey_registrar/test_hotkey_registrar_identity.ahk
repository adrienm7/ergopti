; tests/unit/platform/input/hotkey_registrar/test_hotkey_registrar_identity.ahk

; ==============================================================================
; MODULE: Hotkey registrar native key identity and resolved descriptors
; DESCRIPTION:
; Which physical key a hotkey spec names on one keyboard layout, what the
; descriptor built from it freezes, and which hand-altered descriptors the
; registrar refuses to trust.
; ==============================================================================

#Requires AutoHotkey v2.0



_HRIDM_Scan(Packed, *) {
	return Packed
}

_HRIDM_Identity(Key, Packed) {
	Port := Map("vk_scan", _HRIDM_Scan.Bind(Packed))
	return _HotkeyRegistrarResolveNativeKeyIdentityAtLayout(0x0409, Port, Key)
}

_HRIDM_Answer(Axis, Code, Implicit, *) {
	return Map("axis", Axis, "code", Code, "implicit_modifiers", Implicit)
}

_HRIDM_Resolver(Axis, Code, Implicit := "") {
	return _HRIDM_Answer.Bind(Axis, Code, Implicit)
}

_HRIDM_Throw(*) {
	throw Error("injected resolver failure")
}

_HRIDM_LayoutRefusals() {
	for Index, Layout in [(*) => 0, (*) => "us", _HRIDM_Throw, 5] {
		AssertEqual(false, HotkeyRegistrarResolveNativeKeyIdentity("a",
			Map("get_layout", Layout)), "layout port " . Index . " names no layout")
		AssertEqual(false, HotkeyRegistrarNativeKeyResolverSnapshot(
			Map("get_layout", Layout)), "no resolver without a layout (" . Index . ")")
	}
	Answer := HotkeyRegistrarResolveNativeKeyIdentity("a", Map("get_layout",
		(*) => 0x0409, "vk_scan", _HRIDM_Scan.Bind(0x41)))
	AssertEqual(0x41, Answer["code"])
}
Test("hotkey registrar: an unreadable keyboard layout resolves no key", _HRIDM_LayoutRefusals)

_HRIDM_CharacterKeys() {
	Samples := [
		["a", 0x0041, 0x41, ""], ["A", 0x0141, 0x41, ""], ["z", 0x015A, 0x5A, ""],
		["[", 0x015B, 0x5B, "+"], ["@", 0x0140, 0x40, "+"], ["6", 0x0236, 0x36, "^"],
		["6", 0x0436, 0x36, "!"], ["6", 0x0136, 0x36, "+"], ["6", 0x0336, 0x36, "^+"],
		["6", 0x0536, 0x36, "!+"], ["a", 0x0541, 0x41, "!"], ["a", -1, 0x41, ""],
		["m", -1, 0x4D, ""]
	]
	for Index, Sample in Samples {
		Answer := _HRIDM_Identity(Sample[1], Sample[2])
		Assert(Answer is Map, "case " . Index . " must resolve")
		AssertEqual("vk", Answer["axis"], "case " . Index)
		AssertEqual(Sample[3], Answer["code"], "case " . Index)
		AssertEqual(Sample[4], Answer["implicit_modifiers"], "case " . Index)
	}
	; AltGr, an unknown shift state, no virtual key, no key and a broken answer.
	for Index, Sample in [["6", 0x0636], ["6", 0x0836], ["6", 0x0100], ["é", -1],
			["1", -1], ["6", "x"]]
		AssertEqual(false, _HRIDM_Identity(Sample[1], Sample[2]), "refusal " . Index)
	AssertEqual(false, _HotkeyRegistrarResolveNativeKeyIdentityAtLayout(1,
		Map("vk_scan", 7), "a"), "an unusable scan port resolves nothing")
}
Test("hotkey registrar: a character resolves to its key and layout modifiers", _HRIDM_CharacterKeys)

_HRIDM_NumericAndNamedKeys() {
	Port := Map("get_vk", (*) => 5, "get_sc", (*) => 5)
	Samples := [["vk41", "vk", 0x41], ["VKFF", "vk", 0xFF], ["sc1ff", "sc", 0x1FF],
		["SC001", "sc", 1]]
	for Index, Sample in Samples {
		Answer := _HotkeyRegistrarResolveNativeKeyIdentityAtLayout(1, Port, Sample[1])
		Assert(Answer is Map, Sample[1] . " must resolve")
		AssertEqual(Sample[2], Answer["axis"], Sample[1])
		AssertEqual(Sample[3], Answer["code"], Sample[1])
		AssertEqual("", Answer["implicit_modifiers"], Sample[1])
	}
	; A malformed numeric suffix is never looked up as a named key.
	for Index, Key in ["vk00", "sc000", "sc200", "vk4", "sc12", "vk123", "", 5]
		AssertEqual(false, _HotkeyRegistrarResolveNativeKeyIdentityAtLayout(1, Port, Key),
			"refused key " . Index)
	AssertEqual(false, _HotkeyRegistrarResolveNativeKeyIdentityAtLayout(1, 0, "Up"),
		"no port, no identity")
	for Index, Code in [0, -1, "5", 0x100]
		AssertEqual(false, _HotkeyRegistrarResolveNativeKeyIdentityAtLayout(1,
			Map("get_vk", _HRIDM_Scan.Bind(Code)), "f5"), "virtual key answer " . Index)
	for Index, Code in [0, 0x200]
		AssertEqual(false, _HotkeyRegistrarResolveNativeKeyIdentityAtLayout(1,
			Map("get_sc", _HRIDM_Scan.Bind(Code)), "Up"), "scan code answer " . Index)
	AssertEqual(0xFF, _HotkeyRegistrarResolveNativeKeyIdentityAtLayout(1,
		Map("get_vk", (*) => 0xFF), "f5")["code"])
	AssertEqual(0x1FF, _HotkeyRegistrarResolveNativeKeyIdentityAtLayout(1,
		Map("get_sc", (*) => 0x1FF), "Up")["code"])
	for Index, BadPort in [Map("get_vk", 5), Map("get_vk", _HRIDM_Throw)]
		AssertEqual(false, _HotkeyRegistrarResolveNativeKeyIdentityAtLayout(1, BadPort, "f5"),
			"unusable named port " . Index)
}
Test("hotkey registrar: numeric and named suffixes keep their own key axis", _HRIDM_NumericAndNamedKeys)

_HRIDM_DescriptorFreezesPrefixes() {
	Resolver := _HRIDM_Resolver("vk", 0x4E)
	Samples := [["*^n", "*^vk4E", "*^n", "*^vk004E"], ["~$^n", "~$^vk4E", "~$^n", "^vk004E"],
		["+^n", "^+vk4E", "^+n", "^+vk004E"], ["#!N", "!#vk4E", "!#n", "!#vk004E"]]
	for Index, Sample in Samples {
		Descriptor := HotkeyRegistrarResolvedNativeDescriptor(Sample[1], Resolver)
		Assert(Descriptor is Map, Sample[1] . " must resolve")
		AssertEqual(Sample[2], Descriptor["native_spec"], Sample[1])
		AssertEqual(Sample[3], Descriptor["logical_spec"], Sample[1])
		AssertEqual(Sample[4], Descriptor["identity"], Sample[1])
		Assert(HotkeyRegistrarResolvedDescriptorIsValid(Descriptor), Sample[1] . " is trusted")
	}
	for Index, Spec in ["", "  ", "^", "a & b", "<^a", ">!a", 5]
		AssertEqual(false, HotkeyRegistrarResolvedNativeDescriptor(Spec, Resolver),
			"spec " . Index . " names no single key")
}
Test("hotkey registrar: a descriptor keeps wildcard, pass-through and modifier order",
	_HRIDM_DescriptorFreezesPrefixes)

_HRIDM_DescriptorImplicitModifiers() {
	for Index, Implicit in ["^", "!", "+", "^+", "!+"] {
		Descriptor := HotkeyRegistrarResolvedNativeDescriptor("6",
			_HRIDM_Resolver("vk", 0x36, Implicit))
		Assert(Descriptor is Map, "layout modifiers " . Implicit . " must be accepted")
		AssertEqual(Implicit . "vk36", Descriptor["native_spec"])
		AssertEqual("6", Descriptor["logical_spec"])
		AssertEqual(Implicit . "vk0036", Descriptor["identity"])
		AssertEqual("character", Descriptor["kind"])
		Assert(HotkeyRegistrarResolvedDescriptorIsValid(Descriptor),
			"a layout-shifted character stays trusted with " . Implicit)
	}
	for Index, Implicit in ["+^", "x", "^!", 5]
		AssertEqual(false, HotkeyRegistrarResolvedNativeDescriptor("6",
			_HRIDM_Resolver("vk", 0x36, Implicit)), "layout modifiers " . Index)
}
Test("hotkey registrar: only canonical layout modifiers are accepted", _HRIDM_DescriptorImplicitModifiers)

_HRIDM_DescriptorRefusals() {
	Refused := [["6", _HRIDM_Resolver("sc", 0x36)], ["6", _HRIDM_Resolver("vk", 0)],
		["6", _HRIDM_Resolver("vk", "6")], ["6", _HRIDM_Resolver("zz", 0x36)],
		["f5", _HRIDM_Resolver("vk", 0x100)], ["f5", _HRIDM_Resolver("sc", 0x200)],
		["f5", _HRIDM_Resolver("vk", 0x74, "^")], ["f5", _HRIDM_Throw], ["f5", (*) => 0]]
	for Index, Sample in Refused
		AssertEqual(false, HotkeyRegistrarResolvedNativeDescriptor(Sample[1], Sample[2]),
			"answer " . Index . " must yield no descriptor")
	Named := HotkeyRegistrarResolvedNativeDescriptor("^f5", _HRIDM_Resolver("sc", 0x1FF))
	AssertEqual("^f5", Named["native_spec"], "a named suffix keeps its AutoHotkey name")
	AssertEqual("^sc01FF", Named["identity"])
	AssertEqual("named", Named["kind"])
	Assert(HotkeyRegistrarResolvedDescriptorIsValid(Named))
}
Test("hotkey registrar: an unusable key answer yields no descriptor", _HRIDM_DescriptorRefusals)

_HRIDM_Valid(Kind, Axis, Code, Native, Logical, Identity, Implicit := "") {
	return Map("kind", Kind, "axis", Axis, "code", Code, "native_spec", Native,
		"logical_spec", Logical, "identity", Identity, "implicit_modifiers", Implicit,
		"resolver", _HRIDM_Resolver(Axis, Code, Implicit))
}

_HRIDM_TamperedDescriptorsAreRefused() {
	AssertTrue(HotkeyRegistrarResolvedDescriptorIsValid(
		_HRIDM_Valid("character", "vk", 0x36, "^vk36", "^6", "^vk0036")))
	AssertTrue(HotkeyRegistrarResolvedDescriptorIsValid(
		_HRIDM_Valid("named", "vk", 0x74, "^f5", "^f5", "^vk0074")))
	Bare := _HRIDM_Valid("character", "vk", 0x36, "^vk36", "^6", "^vk0036")
	Bare.Delete("implicit_modifiers")
	AssertTrue(HotkeyRegistrarResolvedDescriptorIsValid(Bare),
		"no layout modifiers reads as none")
	Samples := [
		_HRIDM_Valid("named", "vk", 0x4E, "^n", "^n", "^vk004E"),
		_HRIDM_Valid("named", "vk", 0x74, "^f5", "^f5", "^vk0074", "^"),
		_HRIDM_Valid("named", "vk", 0x100, "^f5", "^f5", "^vk0100"),
		_HRIDM_Valid("named", "sc", 0x200, "^f5", "^f5", "^sc0200"),
		_HRIDM_Valid("character", "vk", 0x36, "^VK36", "^6", "^vk0036"),
		_HRIDM_Valid("character", "vk", 0x36, "^vk37", "^6", "^vk0036"),
		_HRIDM_Valid("character", "vk", 0x36, "~^vk36", "^6", "^vk0036"),
		_HRIDM_Valid("character", "vk", 0x36, "$^vk36", "^6", "^vk0036"),
		_HRIDM_Valid("character", "vk", 0x36, "^vk36", "^6", "!vk0036"),
		_HRIDM_Valid("character", "vk", 0x36, "^vk36", "^6", "^vk0037"),
		_HRIDM_Valid("character", "vk", 0x36, "^vk36", "^6", "^sc0036"),
		_HRIDM_Valid("character", "sc", 0x36, "^sc036", "^6", "^sc0036"),
		_HRIDM_Valid("character", "vk", 0x36, "^vk36", "^f5", "^vk0036"),
		_HRIDM_Valid("other", "vk", 0x36, "^vk36", "^6", "^vk0036"),
		_HRIDM_Valid("named", "vk", 0x74, "^f5", "", "^vk0074")
	]
	for Index, Descriptor in Samples
		AssertFalse(HotkeyRegistrarResolvedDescriptorIsValid(Descriptor),
			"tampered descriptor " . Index)
	for Index, Resolver in [0, _HRIDM_Throw, (*) => 0, _HRIDM_Resolver("vk", 0x37),
			_HRIDM_Resolver("sc", 0x36), _HRIDM_Resolver("vk", 0x36, "^")] {
		Stale := _HRIDM_Valid("character", "vk", 0x36, "^vk36", "^6", "^vk0036")
		Stale["resolver"] := Resolver
		AssertFalse(HotkeyRegistrarResolvedDescriptorIsValid(Stale),
			"a descriptor its own resolver no longer confirms: " . Index)
	}
	AssertFalse(HotkeyRegistrarResolvedDescriptorIsValid("^vk36"))
}
Test("hotkey registrar: a tampered descriptor is never trusted", _HRIDM_TamperedDescriptorsAreRefused)
