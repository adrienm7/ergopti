; tests/unit/platform/input/test_key_state_held_keys.ahk

; ==============================================================================
; MODULE: KeyState held keys, waits and the press ledger
; DESCRIPTION:
; What is held for the user when AutoHotkey, the press ledger and Windows do not
; agree, how long a release is waited for, what the tray learns when the ledger
; cannot start, and what the adapter holds before anything happened.
; ==============================================================================

#Requires AutoHotkey v2.0
#Include %A_LineFile%\..\..\..\..\support\platform_child.ahk



_KSHK_Fresh() {
	PlatformChildExpect("key_state.ahk", "fresh", "before: 0 0", "before, Kana: 0 1",
		"probe: hkl=0 rmenu_sc=0 altgr_vk=0 valid=0 kana=0 altgr_level=0 source=unresolved", "intent: 0 -1 -1 -1 0",
		"ledger: <0> <>")
}
Test("key state: a fresh driver has read no layout and seen no key (key-state-held-keys)", _KSHK_Fresh)

_KSHK_FailingLedger() {
	PlatformChildExpect("key_state.ahk", "failing", "before: 0 0", "before, Kana: 0 1",
		"error KeyState: The press ledger cannot be read (no ledger): keys read as AutoHotkey sees them.",
		"press: <0>", "press: <0>")
}
Test("key state: a ledger that fails is reported once (key-state-held-keys)", _KSHK_FailingLedger)

; Runs Body with the keys AutoHotkey sees down (Down) and a ledger that answers
; Flags for the scan codes it holds; 0 is no ledger.
_KSHK_With(Down, Ledger, Body) {
	Saved := KS_NativeKeyPressPort()
	Query(Sc) {
		return {flags: Ledger.Get(Sc, 0), sequence: 40 + Sc}
	}
	try {
		KS_NativeKeyPressPort(Ledger is Map ? Query : 0)
		return _TSCR_With([[GetKeyState, (Self, Name, Mode := "") => Mode == "P" && _TSCR_Has(Down, Name)]], Body)
	} finally
		KS_NativeKeyPressPort(Saved)
}

_KSHK_Physical() {
	_KSHK_With(["LShift"], 0, Check)
	Check() {
		AssertEqual(1, KS_IsDown("LShift"))
		AssertEqual(0, KS_IsDown("RShift"))
		AssertEqual(0, KS_IsUp("LShift"))
		AssertEqual(1, KS_IsUp("RShift"))
		AssertEqual(0, _KS_NativeKeyPress("LShift"), "no ledger holds nothing")
	}
	_TSCR_With([[GetKeyState, _KSLC_Fails]], Fails)
	Fails() {
		AssertEqual(0, KS_IsDown("LShift"), "a key nobody can read is up")
		AssertEqual(1, KS_IsUp("LShift"))
	}
	for Row in [[true, true], [false, false]] {
		Toggled := Row[1]
		AssertEqual(Row[2], _TSCR_With([[GetKeyState, (Self, Name, Mode) => Name == "CapsLock" && Mode == "T" && Toggled]],
			KS_CapsLockToggleState))
	}
}
Test("key state: a key is down when a finger holds it (key-state-held-keys)", _KSHK_Physical)

_KSHK_Held() {
	; Flags: 1 the real key is down, 2 its press was hidden from AutoHotkey.
	Ledger := Map(0x1E, 1, 0x1F, 2, 0x20, 3, 1, 2)
	_KSHK_With(["SC01E"], Ledger, Check)
	Check() {
		; [key, held, real]
		for Row in [["SC01E", 1, 1], ["SC01F", 1, 0], ["SC020", 1, 1], ["SC021", 0, 0], ["SC001", 1, 0]] {
			AssertEqual(Row[2], KS_IsHeld(Row[1]), Row[1])
			AssertEqual(Row[3], KS_RealPressState(Row[1]), Row[1])
		}
	}
	AssertEqual(0, _KSHK_With([], Ledger, () => KS_IsHeld("SC01E")), "a press the ledger only watched is not held by it")
	AssertEqual(1, _KSHK_With(["SC01E"], 0, () => KS_IsHeld("SC01E")))
	AssertEqual(0, _KSHK_With([], 0, () => KS_IsHeld("SC01E")))
	AssertEqual(-1, _KSHK_With([], 0, () => KS_RealPressState("SC01E")))
	AssertEqual(70, _KSHK_With([], Ledger, () => KS_PressSequence("SC01E")))
	AssertEqual(1, _TSCR_With([[GetKeySC, (*) => 0]], () => _KSHK_With([], Map(0x138, 2), () => KS_IsHeld("RAlt"))),
		"a layout that gives right Alt no scan code does not hide it")
}
Test("key state: a key the ledger hid is still held (key-state-held-keys)", _KSHK_Held)

_KSHK_EitherShift() {
	for Row in [[Map(0x2A, 2), 1], [Map(0x36, 2), 1], [Map(0x2A, 2, 0x36, 2), 1], [Map(), 0]]
		AssertEqual(Row[2], _KSHK_With([], Row[1], KS_ShiftIsHeld), "row " . A_Index)
}
Test("key state: either Shift is a held Shift (key-state-held-keys)", _KSHK_EitherShift)

_KSHK_ForeignPress() {
	global _TH_SyntheticHeldKeys
	Saved := _TH_SyntheticHeldKeys
	Foreign(Key, State, Physical := (*) => false) {
		return _KSLC_Over((*) => State, () => KS_ForeignPressHeld(Key, Physical))["answer"]
	}
	try {
		_TH_SyntheticHeldKeys := Map()
		AssertEqual(true, Foreign("LShift", 0x8000))
		AssertEqual(true, Foreign("LShift", -32768), "Windows answers a signed number")
		AssertEqual(false, Foreign("LShift", 1), "a key that came up since the last question is up")
		AssertEqual(true, Foreign("LButton", 0x8000), "the first virtual key counts")
		AssertEqual(false, _TSCR_With([[GetKeyVK, (*) => 0]], () => Foreign("LShift", 0x8000)),
			"a name without a key is not held")
		AssertEqual(false, Foreign("LShift", 0x8000, _KSLC_Fails), "a question that fails holds nothing")
		_TH_SyntheticHeldKeys := 0
		AssertEqual(true, Foreign("LShift", 0x8000), "a driver that holds nothing explains nothing")
	} finally
		_TH_SyntheticHeldKeys := Saved
}
Test("key state: a press Windows alone holds is another program's (key-state-held-keys)", _KSHK_ForeignPress)

; Waits for SC01E with a clock that Sleep moves by Step; the key comes up after Turns.
_KSHK_Wait(Ledger, ForeignTurns, Turns, TimeoutSec, Step := 10) {
	Asked := [], Clock := 1000, Left := Turns, Foreign := ForeignTurns
	Ports := Map("key_wait", (Options) => (Asked.Push(Options), "waited"), "tick", () => Clock,
		"sleep", (Ms) => (Asked.Push(Ms), Clock += Step, Left -= 1, Foreign -= 1), "foreign_held", (Name) => Foreign > 0)
	Query(Sc) {
		return {flags: Left > 0 ? Ledger : 0, sequence: 1}
	}
	Saved := KS_NativeKeyPressPort()
	try {
		KS_NativeKeyPressPort(Ledger ? Query : 0)
		Answer := _TSCR_With([[GetKeyState, (*) => false]], () => KS_WaitReleased("SC01E", TimeoutSec, Ports))
	} finally
		KS_NativeKeyPressPort(Saved)
	return Map("answer", Answer, "asked", Asked)
}

_KSHK_WaitsForTheRelease() {
	Done := _KSHK_Wait(0, 0, 0, 0.5)
	AssertEqual("waited", Done["answer"], "a press AutoHotkey saw is waited by AutoHotkey")
	AssertEqual("T0.5", Done["asked"][1])
	Done := _KSHK_Wait(1, 0, 5, 0.5)
	AssertEqual("waited", Done["answer"], "so is one the ledger only watched")
	Done := _KSHK_Wait(2, 0, 3, 0.5)
	AssertEqual(true, Done["answer"], "a press the ledger hid is watched there")
	AssertEqual(3, Done["asked"].Length)
	AssertEqual(10, Done["asked"][1])
	Done := _KSHK_Wait(0, 3, 0, 0.5)
	AssertEqual(true, Done["answer"], "another program's press is watched in Windows")
	AssertEqual(3, Done["asked"].Length)
	Done := _KSHK_Wait(2, 0, 1000, 0.05)
	AssertEqual(false, Done["answer"], "a release nobody sees costs the timeout")
	AssertEqual(5, Done["asked"].Length, "to the millisecond")
	; Fifty milliseconds and nothing: the bound itself is a timeout.
	AssertEqual(false, _KSHK_Wait(2, 0, 2, 0.05, 50)["answer"])
}
Test("key state: a release is waited for where the press is known (key-state-held-keys)", _KSHK_WaitsForTheRelease)

_KSHK_WaitDefaults() {
	Asked := []
	Answer := _TSCR_With([[KeyWait, (Self, Name, Options) => (Asked.Push(Name . " " . Options), 1)],
		[KS_ForeignPressHeld, (*) => false]], () => _KSHK_With([], 0, () => KS_WaitReleased("SC01E", 0.5)))
	AssertEqual(1, Answer)
	AssertEqual("SC01E T0.5", Asked[1])
	Turns := 2, Slept := []
	Answer := _TSCR_With([[KS_ForeignPressHeld, (*) => Turns > 0], [Sleep, (Self, Ms) => (Slept.Push(Ms), Turns -= 1)]],
		() => _KSHK_With([], 0, () => KS_WaitReleased("SC01E", 30)))
	AssertEqual(true, Answer)
	AssertEqual(2, Slept.Length)
}
Test("key state: without ports the real wait is used (key-state-held-keys)", _KSHK_WaitDefaults)

; Starts the ledger with this answer or failure; returns what the caller, the
; log and the tray learn.
_KSHK_Start(Before, StartFn, Cause := "") {
	Saved := KS_LedgerFailure(), Answer := ["unset"], Asked := []
	try {
		KS_LedgerFailure(Before)
		Text := _INTS_LogOf(() => Answer[1] := KeyboardArbiterEnsureForLedger(StartFn, () => (Asked.Push(1), Cause)))
		return Map("answer", Answer[1], "log", Text, "tray", KS_LedgerFailure(), "asked", Asked.Length)
	} finally
		KS_LedgerFailure(Saved)
}

_KSHK_LedgerStarts() {
	Done := _KSHK_Start("", (*) => true)
	AssertEqual(true, Done["answer"])
	AssertEqual("", Done["log"], "a start with nothing to repair says nothing")
	Done := _KSHK_Start("it was refused", (*) => true)
	AssertEqual(true, Done["answer"])
	AssertEqual("", Done["tray"], "the problem leaves the tray")
	AssertContains(Done["log"], "[SUCCESS] [KeyboardArbiter] stage=ledger_start outcome=recovered")
	Done := _KSHK_Start("", (*) => false, "no hook")
	AssertEqual(false, Done["answer"])
	AssertEqual("no hook", Done["tray"])
	AssertContains(Done["log"], "outcome=not_started")
	AssertContains(Done["log"], "[WARNING] [KeyboardArbiter] [diagnosis] code=keyboard_core_degraded detail=no hook")
	Done := _KSHK_Start("", _TSAR_Fails.Bind("the library is missing"), "another cause")
	AssertEqual(false, Done["answer"])
	AssertEqual("the library is missing", Done["tray"], "the failure itself is the cause")
	AssertEqual(0, Done["asked"], "nobody is asked for another")
	AssertContains(Done["log"], "[ERROR] [KeyboardArbiter] stage=ledger_start outcome=raised detail=the library is missing.")
}
Test("key state: a ledger that cannot start shows in the tray (key-state-held-keys)", _KSHK_LedgerStarts)

_KSHK_IntentRefusals() {
	Refused(Kind, Text, Args*) {
		Raised := 0
		try KS_RecordPhysicalKeyDown(Args*)
		catch as Err
			Raised := Err
		AssertEqual(Kind, Type(Raised))
		AssertEqual(Text, Raised.Message)
	}
	Before := KS_GetPhysicalInputGeneration()
	Refused("TypeError", "Physical key identity must be integer VK/SC values.", "65", 30, "prefix", 1)
	Refused("TypeError", "Physical key identity must be integer VK/SC values.", 65, "30", "prefix", 1)
	Refused("ValueError", "Physical key source must be 'prefix' or 'dispatcher'.", 65, 30, 5, 1)
	Refused("ValueError", "Physical key source must be 'prefix' or 'dispatcher'.", 65, 30, "other", 1)
	Refused("TypeError", "Physical key event epoch must be an integer.", 65, 30, "prefix", "1")
	AssertEqual(Before, KS_GetPhysicalInputGeneration(), "a refused key is no intent")
	Raised := ""
	try KS_IsContextResetKey("9")
	catch TypeError as Err
		Raised := Err.Message
	AssertEqual("Context reset requires an integer virtual key.", Raised)
}
Test("key state: a key without a clear identity is refused (key-state-held-keys)", _KSHK_IntentRefusals)

_KSHK_IntentPairs() {
	; Both hooks see one key; the same hook twice, or a pointer in between, is another.
	First := KS_RecordPhysicalKeyDown(65, 30, "prefix", 500)
	AssertEqual(First, KS_RecordPhysicalKeyDown(65, 30, "dispatcher", 500))
	AssertEqual(First + 1, KS_RecordPhysicalKeyDown(65, 30, "prefix", 500), "both hooks were heard already")
	AssertEqual(First + 1, KS_RecordPhysicalKeyDown(65, 30, "dispatcher", 500))
	Pointer := KS_RecordPhysicalInput()
	AssertEqual(First + 2, Pointer)
	AssertEqual(Pointer + 1, KS_RecordPhysicalKeyDown(65, 30, "prefix", 500))
	AssertEqual(Pointer + 2, KS_RecordPhysicalInput())
	AssertEqual(-1, _KS_LastPhysicalKeyVk, "a pointer leaves no key to pair with")
	AssertEqual(-1, _KS_LastPhysicalKeySc)
	AssertEqual(-1, _KS_LastPhysicalKeyEpoch)
	AssertEqual(0, _KS_LastPhysicalKeySources.Count)
}
Test("key state: each action of the user counts once (key-state-held-keys)", _KSHK_IntentPairs)

_KSHK_PortNames() {
	AssertEqual(1, _KSHK_With(["LShift"], 0, () => ADAPTER_KEY_STATE["isDown"].Call("LShift")))
	AssertEqual(0, _KSHK_With(["LShift"], 0, () => ADAPTER_KEY_STATE["isUp"].Call("LShift")))
}
Test("key state: the port gives its two questions under their names (key-state-held-keys)", _KSHK_PortNames)
