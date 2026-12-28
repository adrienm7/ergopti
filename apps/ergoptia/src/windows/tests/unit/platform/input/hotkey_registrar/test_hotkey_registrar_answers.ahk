; tests/unit/platform/input/hotkey_registrar/test_hotkey_registrar_answers.ahk

; ==============================================================================
; MODULE: Hotkey registrar refusals, owner labels and retirement
; DESCRIPTION:
; What the registrar answers for a key that is not text, a chord Windows cannot
; express, a single native option prefix, a conflict between two spellings of
; one chord, a stale publication and a chord bound again after its release.
; It reuses the native doubles of the transaction tests and the log capture of
; the text sender's output guards.
; ==============================================================================

#Requires AutoHotkey v2.0



_HRAN_NonTextKeyNamesNothing() {
	for Index, Key in [5, 65, 1.5, [], Map()]
		AssertEqual("", HotkeyRegistrarPhysicalKey(Key), "non-text key " . Index)
	AssertEqual("", HotkeyRegistrarPhysicalKey(""))
}
Test("hotkey registrar: a key that is not text names no physical key",
	_HRAN_NonTextKeyNamesNothing)

_HRAN_LoneNativePrefixIsNotPartOfTheKey() {
	for Index, Prefix in ["~", "$", "*"] {
		Descriptor := HotkeyRegistrarResolvedNativeDescriptor(Prefix . "n",
			_HKRT_LetterNResolver)
		Assert(Descriptor is Map, Prefix . "n names the letter N")
		AssertEqual(Prefix . "n", Descriptor["logical_spec"], "prefix " . Prefix)
		AssertEqual(Prefix . "vk4E", Descriptor["native_spec"], "prefix " . Prefix)
	}
}
Test("hotkey registrar: a lone native prefix is never read as part of the key",
	_HRAN_LoneNativePrefixIsNotPartOfTheKey)

_HRAN_OwnerLabels() {
	_HKRT_Reset()
	Handle := _HotkeyRegistrarBindOwned("Ctrl+J", _HKRT_First, , _HKRT_NativeHotkey,
		_HKRT_Probe)
	Assert(Handle != "")
	AssertEqual("anonymous", HotkeyRegistrarLiveSpecs()[1]["owner"],
		"an unlabeled internal binding is listed as anonymous")
	_HKRT_Reset()
	Handle := HotkeyRegistrarBind("Ctrl+Alt+Shift+F13", _HKRT_First)
	Assert(Handle != "", "the public bind must register")
	try {
		AssertEqual(1, HotkeyRegistrarLiveSpecs().Length)
		AssertEqual("port", HotkeyRegistrarLiveSpecs()[1]["owner"],
			"a binding made through the port is listed as the port's")
	} finally {
		AssertTrue(HotkeyRegistrarUnbind(Handle))
	}
}
Test("hotkey registrar: the live list names who holds each binding", _HRAN_OwnerLabels)

_HRAN_ModifierWindowsLacksReservesNothing() {
	global _HKRT_Events
	_HKRT_Reset()
	AssertEqual("", _HKRT_Reserve("Fn+A", _HKRT_First))
	AssertEqual(0, _HKRT_Events.Length, "nothing reaches the native layer")
	AssertEqual(0, HotkeyRegistrarLiveCount())
}
Test("hotkey registrar: a modifier Windows does not expose reserves nothing",
	_HRAN_ModifierWindowsLacksReservesNothing)

_HRAN_FrozenSpellingOfAHeldChordIsRefused() {
	_HKRT_Reset()
	Textual := _HKRT_Bind("Ctrl+V", _HKRT_First, "textual")
	Assert(Textual != "")
	Descriptor := HotkeyRegistrarResolvedNativeDescriptor("^v", _HKRT_LetterVResolver)
	Log := _INTS_LogOf(() => AssertEqual("", _HotkeyRegistrarReserveResolvedOwned("Ctrl+V",
		_HKRT_Second, "frozen", Descriptor, _HKRT_NativeHotkey, _HKRT_Probe),
		"one logical chord keeps one owner whatever its spelling"))
	AssertContains(Log, "owner 'textual' already holds it", "the refusal names the holder")
	AssertEqual(1, HotkeyRegistrarLiveCount())
}
Test("hotkey registrar: the frozen spelling of a held chord is refused",
	_HRAN_FrozenSpellingOfAHeldChordIsRefused)

_HRAN_StalePublicationIsRefused() {
	global HOTKEY_REGISTRAR_BINDINGS
	_HKRT_Reset()
	Handle := _HKRT_Reserve("Ctrl+J", _HKRT_First)
	Entry := HOTKEY_REGISTRAR_BINDINGS[Handle]
	Stale := _HotkeyRegistrarState("reserved", 0, "off")
	AssertFalse(_HotkeyRegistrarPublishLiveState(Entry, Stale,
		_HotkeyRegistrarState("active", _HKRT_First, "on"), true))
	AssertEqual("reserved", Entry["state"]["phase"])
	AssertEqual("Ctrl+J", HotkeyRegistrarChordOf(Handle), "a refusal retires nothing")
}
Test("hotkey registrar: a publication over a stale state changes nothing",
	_HRAN_StalePublicationIsRefused)

_HRAN_ReleasedDisabledChordCanBeBoundAgain() {
	_HKRT_Reset()
	Handle := _HKRT_Bind("Ctrl+J", _HKRT_First, "first")
	AssertTrue(_HotkeyRegistrarSetEnabled(Handle, false, _HKRT_NativeHotkey))
	AssertTrue(_HotkeyRegistrarRetire(Handle, _HKRT_NativeHotkey))
	AssertEqual(0, HotkeyRegistrarLiveSpecs().Length, "a released chord has no owner")
	Assert(_HKRT_Bind("Ctrl+J", _HKRT_Second, "second") != "",
		"the next owner must get the released chord")
}
Test("hotkey registrar: a chord released while disabled can be bound again",
	_HRAN_ReleasedDisabledChordCanBeBoundAgain)

_HRAN_StealOwnership(Name, Options) {
	global HOTKEY_REGISTRAR_SPECS
	HOTKEY_REGISTRAR_SPECS[Name]["state"] := _HotkeyRegistrarState("corrupt")
}

_HRAN_LostPublicationNamesTheChord() {
	global _HKRT_AfterInstallHook
	_HKRT_Reset()
	_HKRT_AfterInstallHook := _HRAN_StealOwnership
	Message := ""
	try _HKRT_Reserve("Ctrl+J", _HKRT_First)
	catch as Err
		Message := Err.Message
	AssertContains(Message, "for 'Ctrl+J'", "the invariant error names the lost chord")
}
Test("hotkey registrar: a lost reservation reports which chord it was",
	_HRAN_LostPublicationNamesTheChord)

; The window text behind ListHotkeys is the only place AutoHotkey shows the
; input level of a live variant.
_HRAN_ListedLevel(KeyName) {
	ListHotkeys()
	Text := ControlGetText("Edit1", "ahk_id " . A_ScriptHwnd)
	WinHide("ahk_id " . A_ScriptHwnd)
	for Line in StrSplit(Text, "`n", "`r") {
		Fields := StrSplit(Line, "`t")
		if Fields.Length > 1 && Fields[Fields.Length] == KeyName
			return Fields
	}
	return []
}

_HRAN_BrokerVariantIgnoresOrdinaryInjectedInput() {
	_HKRT_Reset()
	Descriptor := HotkeyRegistrarResolvedNativeDescriptor("#sc07e",
		_HotkeyRegistrarResolveNativeKeyIdentityAtLayout.Bind(0x0409, Map()))
	Handle := HotkeyRegistrarReservePhysicalBroker("Cmd+SC07E", _HKRT_First, "broker",
		Descriptor, (*) => false)
	Assert(Handle != "", "the broker must reserve")
	try {
		Fields := _HRAN_ListedLevel("#sc07e")
		Assert(Fields.Length > 1, "the reserved variant is listed")
		Level := ""
		for Field in Fields
			if Field == "2"
				Level := Field
		AssertEqual("2", Level, "the broker listens above input level 1")
	} finally {
		AssertTrue(HotkeyRegistrarUnbind(Handle))
	}
}
Test("hotkey registrar: a physical broker ignores ordinary injected input",
	_HRAN_BrokerVariantIgnoresOrdinaryInjectedInput)
