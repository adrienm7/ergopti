; tests/unit/platform/input/test_key_state_probes.ahk

; ==============================================================================
; MODULE: KeyState answers for held keys, user intent and layout probes
; DESCRIPTION:
; What the adapter answers about a key held through the ledger or by another
; program, which keystrokes advance the user-intent generation, and what each
; keyboard-layout probe reads or refuses.
; ==============================================================================

#Requires AutoHotkey v2.0



; The log lines written while Callback runs, joined.
_INKS_LogOf(Callback) {
	global LOGGER_RING_BUFFER, LOGGER_RING_CURSOR
	State := _TLOG_CaptureLoggerState()
	try {
		LOGGER_RING_BUFFER := [], LOGGER_RING_CURSOR := 0
		Callback.Call()
		Text := ""
		for Line in LOGGER_RING_BUFFER
			Text .= Line . "`n"
		return Text
	} finally
		_TLOG_RestoreLoggerState(State)
}

_INKS_Query(Seen, Sc) {
	Seen.Push(Sc)
	return {flags: 0, sequence: 9}
}

_INKS_NoOwnerStaysSilent() {
	Saved := KS_NativeKeyPressPort()
	try {
		KS_NativeKeyPressPort(0)
		Text := _INKS_LogOf(() => AssertEqual(0, KS_PressSequence("SC038")))
		AssertFalse(InStr(Text, "press ledger"), "no owner is not a failing ledger")
		AssertEqual(-1, KS_RealPressState("SC038"), "no owner: unknown")
	} finally
		KS_NativeKeyPressPort(Saved)
}
Test("key state: with no ledger owner a key is unknown and nothing is logged", _INKS_NoOwnerStaysSilent)

_INKS_LedgerQueriedByScanCode() {
	Saved := KS_NativeKeyPressPort()
	try {
		Seen := []
		KS_NativeKeyPressPort(_INKS_Query.Bind(Seen))
		AssertEqual(9, KS_PressSequence("sc1FF"))
		AssertEqual(0, KS_PressSequence("sc200"), "0x200 is past the last scan code")
		AssertEqual(0, KS_PressSequence("nosuchkey"), "a key with no scan code")
		AssertEqual(9, KS_PressSequence("RAlt"))
		AssertEqual(2, Seen.Length)
		AssertEqual(0x1FF, Seen[1])
		AssertEqual(0x138, Seen[2], "RAlt is held under the right Alt scan code")
	} finally
		KS_NativeKeyPressPort(Saved)
}
Test("key state: the ledger is asked only for real scan codes", _INKS_LedgerQueriedByScanCode)

_INKS_ContextResetKeys() {
	for VK in [0x09, 0x0D, 0x1B, 0x20, 0x25, 0x26, 0x27, 0x28, 0x21, 0x22, 0x23, 0x24,
			0x2D, 0x2E]
		AssertTrue(KS_IsContextResetKey(VK), Format("key 0x{:02X} moves or edits the caret", VK))
	for VK in [0x08, 0x10, 0x1F, 0x29, 0x2C, 0x2F, 0x30, 0x41]
		AssertFalse(KS_IsContextResetKey(VK), Format("key 0x{:02X} keeps the typed context", VK))
	AssertThrows(() => KS_IsContextResetKey("9"), "a virtual key is an integer")
}
Test("key state: exactly the caret-moving keys reset the typed context", _INKS_ContextResetKeys)

_INKS_PeerCallbacksCountOnce() {
	First := KS_RecordPhysicalKeyDown(65, 30, "prefix", 1000)
	AssertEqual(First, KS_RecordPhysicalKeyDown(65, 30, "dispatcher", 1000),
		"the second hook sees the same keystroke")
	AssertEqual(First, KS_GetPhysicalInputGeneration())
	Expected := First
	for Sample in [[65, 30, "dispatcher", 1000], [66, 30, "prefix", 1000],
			[66, 31, "dispatcher", 1000], [66, 31, "prefix", 1001]]
		AssertEqual(++Expected, KS_RecordPhysicalKeyDown(Sample*),
			"a new keystroke advances the generation (" . A_Index . ")")
	KS_RecordPhysicalInput()
	AssertEqual(Expected + 2, KS_RecordPhysicalKeyDown(66, 31, "dispatcher", 1001),
		"a pointer action in between separates the two hooks")
}
Test("key state: two hooks seeing one keystroke advance user intent once", _INKS_PeerCallbacksCountOnce)

_INKS_ForeignPress() {
	global _TH_SyntheticHeldKeys
	Saved := _TH_SyntheticHeldKeys
	try {
		_TH_SyntheticHeldKeys := Map()
		AssertFalse(KS_ForeignPressHeld("LShift"), "a key that is up")
		SendInput("{LShift down}")
		AssertTrue(KS_ForeignPressHeld("LShift"), "an injected press Windows still holds")
		AssertFalse(KS_ForeignPressHeld("LShift", (*) => true), "a physical press is not foreign")
		_TH_SyntheticHeldKeys := Map("RShift", true)
		AssertTrue(KS_ForeignPressHeld("LShift"), "another synthetic hold does not explain it")
		_TH_SyntheticHeldKeys := Map("LShift", true)
		AssertFalse(KS_ForeignPressHeld("LShift"), "the driver's own hold is not foreign")
	} finally {
		SendInput("{LShift up}")
		_TH_SyntheticHeldKeys := Saved
	}
}
Test("key state: a press held by another program is told apart from the driver's own", _INKS_ForeignPress)

_INKS_LayoutCascade() {
	Thread := DllCall("GetKeyboardLayout", "UInt", DllCall("GetCurrentThreadId", "UInt"), "Ptr")
	AssertEqual(1234, KS_ResolveKeyboardLayout((*) => 1234), "the foreground layout wins")
	AssertEqual(Thread, KS_ResolveKeyboardLayout((*) => 0), "then this thread's layout")
	Buf := Buffer(A_PtrSize, 0)
	DllCall("SystemParametersInfo", "UInt", 0x0059, "UInt", 0, "Ptr", Buf, "UInt", 0)
	Default := NumGet(Buf, 0, "Ptr")
	Text := _INKS_LogOf(() => AssertEqual(Default, KS_ResolveKeyboardLayout((*) => 0, (*) => 0),
		"then the system default input language"))
	AssertFalse(InStr(Text, "KS_ResolveKeyboardLayout failed"), "the last step reads cleanly")
}
Test("key state: the keyboard layout falls back from window to thread to system", _INKS_LayoutCascade)

_INKS_AltGrProbeNamesTheRefusal() {
	Message := ""
	try KS_ProbeAltGrLayout(0)
	catch ValueError as Err
		Message := Err.Message
	AssertContains(Message, "HKL 0")
}
Test("key state: the AltGr probe says why it refuses HKL 0", _INKS_AltGrProbeNamesTheRefusal)

_INKS_CharacterToKey() {
	Hkl := KS_ResolveKeyboardLayout()
	Direct := KS_DirectScanCodeForChar(Hkl, "a")
	Assert(Direct > 0, "the test layout types 'a' unshifted")
	Found := KS_ScanScancodeForChar(Hkl, "a")
	AssertEqual(Direct, Found["scan"])
	AssertEqual(KS_KeyScanForChar(Hkl, "a") & 0xFF, Found["vk"])
	Missing := KS_ScanScancodeForChar(Hkl, "☃")
	AssertEqual(0, Missing["scan"])
	AssertEqual(0, Missing["vk"])
	AssertEqual(0, KS_DirectScanCodeForChar(Hkl, "☃"), "a character the layout lacks")
	AssertEqual(0, KS_DirectScanCodeForChar(Hkl, "A"), "a character needing Shift")
	Text := _INKS_LogOf(() => AssertEqual(0, KS_DirectScanCodeForChar("x", "a")))
	AssertContains(Text, "KS_DirectScanCodeForChar failed")
}
Test("key state: a character resolves to the unshifted key that types it", _INKS_CharacterToKey)

_INKS_KeyLevels() {
	Hkl := KS_ResolveKeyboardLayout()
	Levels := KS_LayoutKeyLevels(Hkl, [0x02, 0x0E, 0x0F, 0x1C, 0x1E])
	AssertEqual(KS_LayoutDigitRowSymbols(Hkl)[0x02], Levels[0x02]["plain"])
	AssertEqual(KS_LayoutDigitRowShiftedSymbols(Hkl)[0x02], Levels[0x02]["shift"])
	Assert(Levels[0x02]["shift"] != "" && Levels[0x02]["shift"] != Levels[0x02]["plain"])
	AssertEqual("a", StrLower(Levels[0x1E]["plain"]))
	AssertEqual("a", StrLower(Levels[0x1E]["shift"]))
	for Sc in [0x0E, 0x0F, 0x1C] {
		AssertEqual("", Levels[Sc]["plain"], "Backspace, Tab and Enter type no character")
		AssertEqual("", Levels[Sc]["shift"], "a control character is not a symbol")
	}
	Empty := KS_LayoutKeyLevels(0, [0x02])
	AssertEqual("", Empty[0x02]["plain"])
	AssertEqual("", Empty[0x02]["shift"])
}
Test("key state: each key's two levels hold only the characters it types", _INKS_KeyLevels)

_INKS_KeyTextCaps() {
	Hkl := KS_ResolveKeyboardLayout()
	Vk := KS_KeyScanForChar(Hkl, "a") & 0xFF
	AssertTrue(KS_KeyTextNoStateChange(Vk, 0x1E, Hkl).Text == "a", "no Shift, no Caps")
	AssertTrue(KS_KeyTextNoStateChange(Vk, 0x1E, Hkl, false, true).Text == "A", "Caps on")
	AssertTrue(KS_KeyTextNoStateChange(Vk, 0x1E, Hkl, true).Text == "A", "Shift held")
}
Test("key state: Caps and Shift change what a key types", _INKS_KeyTextCaps)

_INKS_InstalledLayouts() {
	Layouts := KS_InstalledKeyboardLayouts()
	AssertEqual(DllCall("GetKeyboardLayoutList", "Int", 0, "Ptr", 0, "Int"), Layouts.Length)
	Active := DllCall("GetKeyboardLayout", "UInt", 0, "Ptr")
	Found := false
	for Hkl in Layouts
		Found := Found || Hkl == Active
	AssertTrue(Found, "the active layout is one of the installed ones")
}
Test("key state: the installed layouts list the active one", _INKS_InstalledLayouts)

_INKS_Read(Reads, Count, Text, *) {
	Reads.Push(1)
	return {Count: Count, Text: Text}
}

_INKS_ShiftRefused(Vk, Sc, Hkl, Shift, Caps) {
	return Shift ? 0 : {Count: 1, Text: "a"}
}

_KSLC_Same(Value, *) {
	return Value
}

_INKS_NativeLevelRefusals() {
	Reads := []
	for Hkl in [0, "x", 1.5]
		AssertEqual(0, KS_NativeKeyLevel(0x31, 0x02, Hkl, false, false,
			_INKS_Read.Bind(Reads, 1, "a")), "an explicit layout handle is required")
	AssertEqual(0, Reads.Length, "a refused layout is never read")
	Sixteen := "abcdefghijklmnop"
	AssertEqual(Sixteen, KS_NativeKeyLevel(0x31, 0x02, 1, false, false,
		_INKS_Read.Bind(Reads, 16, Sixteen))["Text"])
	TooLong := KS_NativeKeyLevel(0x31, 0x02, 1, false, false,
		_INKS_Read.Bind(Reads, 17, Sixteen . "q"))
	Assert(TooLong is Integer && TooLong == 0, "a refusal is the integer 0")
	for Inherited in [{Base: {Count: 1, Text: "a"}}, {Base: {Count: 1}, Text: "a"}, {Base: {Text: "a"}, Count: 1}] {
		Refused := KS_NativeKeyLevel(0x31, 0x02, 1, false, false, _KSLC_Same.Bind(Inherited))
		Assert(Refused is Integer && Refused == 0, "only the observation's own values count, row " . A_Index)
	}
	AssertEqual(0, KS_NativeNumberRowLevels(1, false, _INKS_ShiftRefused, (*) => 0x31),
		"one unreadable level refuses the whole row")
}
Test("key state: an incomplete native observation is refused whole", _INKS_NativeLevelRefusals)
