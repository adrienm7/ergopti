; tests/unit/platform/input/hotkey_registrar/test_hotkey_registrar_states.ahk

; ==============================================================================
; MODULE: Hotkey registrar states, stolen bindings and what the log says
; DESCRIPTION:
; What a binding is while Windows is asked, before and after; what a call does
; to a binding another owner took; the reports of each refusal; and the real
; hotkeys a physical broker creates. The native doubles are those of
; test_hotkey_registrar_transactions.ahk.
; ==============================================================================

#Requires AutoHotkey v2.0



; A binding's state as "phase native dispatch", the last « callback » or its value.
_HRSB_State(Entry) {
	State := Entry["state"]
	return State["phase"] . " " . State["native"] . " "
		. (HasMethod(State["dispatch"], "Call") ? "callback" : State["dispatch"])
}

; A native double that notes the state of the binding it is asked about.
_HRSB_Noting(Seen, Name, Args*) {
	global HOTKEY_REGISTRAR_SPECS
	Seen.Push(Args[Args.Length] . ": " . _HRSB_State(HOTKEY_REGISTRAR_SPECS[Name]))
	return _HKRT_NativeHotkey(Name, Args*)
}

_HRSB_EachState() {
	global HOTKEY_REGISTRAR_BINDINGS, HOTKEY_REGISTRAR_SPECS
	_HKRT_Reset()
	Seen := [], Native := _HRSB_Noting.Bind(Seen)
	Expect(Asked, After) {
		AssertEqual(Asked, Seen.Length ? Seen.Pop() : "nothing")
		AssertEqual(After, _HRSB_State(HOTKEY_REGISTRAR_SPECS["^j"]))
	}
	Handle := _HKRT_Reserve("Ctrl+J", _HKRT_First, , Native)
	Expect("Off: reserving off 0", "reserved off 0")
	AssertTrue(_HotkeyRegistrarActivate(Handle, Native))
	Expect("On: enabling off callback", "active on callback")
	AssertTrue(_HotkeyRegistrarSetEnabled(Handle, false, Native))
	Expect("Off: disabling on callback", "disabled off 0")
	AssertTrue(_HotkeyRegistrarSetEnabled(Handle, true, Native))
	Expect("On: enabling off callback", "active on callback")
	AssertTrue(_HotkeyRegistrarRetire(Handle, Native))
	Expect("Off: retiring on callback", "retired off 0")
	AssertEqual(0, HotkeyRegistrarLiveCount())
	Handle := _HKRT_Reserve("Ctrl+J", _HKRT_First, , Native)
	Seen.Pop()
	AssertTrue(_HotkeyRegistrarAbort(Handle))
	Expect("nothing", "retired off 0")
	Handle := _HKRT_Bind("Ctrl+J", _HKRT_First, , Native)
	AssertTrue(_HotkeyRegistrarSetEnabled(Handle, false, Native))
	Seen.Length := 0
	AssertTrue(_HotkeyRegistrarRetire(Handle, Native))
	Expect("nothing", "retired off 0")
	AssertEqual(0, HotkeyRegistrarLiveCount(), "a chord released while disabled is held no more")
	AssertEqual("only unknown 0", _HRSB_State(Map("state", _HotkeyRegistrarState("only"))),
		"a state nobody confirmed says so")
}
Test("hotkey registrar: each call takes a binding through its states (registrar-states)", _HRSB_EachState)

_HRSB_RolledBackClaim() {
	global _HKRT_BeforeInstallHook, _HKRT_ThrowInstallSpecs, HOTKEY_REGISTRAR_SPECS
	_HKRT_Reset()
	Claims := []
	_HKRT_BeforeInstallHook := (Name, *) => Claims.Push(HOTKEY_REGISTRAR_SPECS[Name])
	_HKRT_ThrowInstallSpecs["^j"] := true
	AssertEqual("", _HKRT_Reserve("Ctrl+J", _HKRT_First))
	AssertEqual("retired off 0", _HRSB_State(Claims[1]), "who still holds the refused claim sees it is over")
	AssertEqual(false, _HotkeyRegistrarRollbackClaim(Claims[1], Claims[1]["state"], 0, false),
		"a claim is given back once")
}
Test("hotkey registrar: a refused claim is given back (registrar-states)", _HRSB_RolledBackClaim)

; Whether the block that reads and publishes ownership ran without interruption.
_HRSB_Uninterrupted() {
	_HKRT_Reset()
	Open := 0
	Real := _HotkeyRegistrarOwnsSpec
	Check(Self, Entry) {
		if !A_IsCritical
			Open += 1
		Spec := Entry["spec"]
		return HOTKEY_REGISTRAR_SPECS.Has(Spec) && HOTKEY_REGISTRAR_SPECS[Spec] == Entry
	}
	Cycle() {
		Handle := _HKRT_Bind("Ctrl+J", _HKRT_First)
		_HotkeyRegistrarSetEnabled(Handle, false, _HKRT_NativeHotkey)
		_HotkeyRegistrarRetire(Handle, _HKRT_NativeHotkey)
		_HotkeyRegistrarAbort(_HKRT_Reserve("Ctrl+K", _HKRT_First))
		_HKRT_ThrowInstallSpecs["^l"] := true
		_HKRT_Reserve("Ctrl+L", _HKRT_First)
	}
	_TSCR_With([[_HotkeyRegistrarOwnsSpec, Check]], Cycle)
	AssertEqual(0, Open, "a press must never see half a change of owner")
	AssertFalse(A_IsCritical, "and the caller is interruptible again")
}
Test("hotkey registrar: ownership changes in one step (registrar-states)", _HRSB_Uninterrupted)

_HRSB_StolenBinding() {
	global HOTKEY_REGISTRAR_SPECS, HOTKEY_REGISTRAR_BINDINGS, _HKRT_Events
	; Each call, on a binding whose spec another owner took, then on one whose spec is gone.
	for Steal in [(Name) => HOTKEY_REGISTRAR_SPECS[Name] := Map("state", _HotkeyRegistrarState("active")),
			(Name) => HOTKEY_REGISTRAR_SPECS.Delete(Name)] {
		for Index, Act in [_HotkeyRegistrarActivate, _HotkeyRegistrarAbort, _HotkeyRegistrarRetire,
				(Handle, Native*) => _HotkeyRegistrarSetEnabled(Handle, false, Native*)] {
			_HKRT_Reset()
			Handle := Index <= 2 ? _HKRT_Reserve("Ctrl+J", _HKRT_First) : _HKRT_Bind("Ctrl+J", _HKRT_First)
			Before := HOTKEY_REGISTRAR_BINDINGS[Handle]["state"], Asked := _HKRT_Events.Length
			Steal.Call("^j")
			AssertEqual(false, Index == 2 ? Act.Call(Handle) : Act.Call(Handle, _HKRT_NativeHotkey), "call " . Index)
			AssertTrue(HOTKEY_REGISTRAR_BINDINGS[Handle]["state"] == Before, "nothing changes, call " . Index)
			AssertEqual(Asked, _HKRT_Events.Length, "Windows is not asked, call " . Index)
		}
	}
}
Test("hotkey registrar: a binding another owner took is left alone (registrar-states)", _HRSB_StolenBinding)

_HRSB_WrongMoment() {
	global _HKRT_Events, _HKRT_AfterActionHook, _HKRT_BeforeActionHook
	_HKRT_Reset()
	for Handle in ["hotkey#999", 5] {
		AssertEqual(false, _HotkeyRegistrarActivate(Handle, _HKRT_NativeHotkey))
		AssertEqual(false, _HotkeyRegistrarRetire(Handle, _HKRT_NativeHotkey))
	}
	AssertEqual("", HotkeyRegistrarPhysicalIdentityOf(5))
	Active := _HKRT_Bind("Ctrl+J", _HKRT_First)
	Asked := _HKRT_Events.Length
	AssertEqual(false, _HotkeyRegistrarActivate(Active, _HKRT_NativeHotkey), "it is active already")
	AssertEqual(Asked, _HKRT_Events.Length)
	Nested := []
	_HKRT_BeforeActionHook := (*) => Nested.Push(_HotkeyRegistrarRetire(Active, _HKRT_NativeHotkey))
	AssertTrue(_HotkeyRegistrarRetire(Active, _HKRT_NativeHotkey))
	AssertEqual(false, Nested[1], "a release under way is not started twice")
	AssertEqual(Asked + 1, _HKRT_Events.Length)
	_HotkeyRegistrarDispatch(Map("state", _HotkeyRegistrarState("disabled")))
	AssertEqual(0, _HKRT_FirstCalls, "a press on an inert binding runs nothing")
	AssertEqual(true, _HotkeyRegistrarRequireState(true, "unused"))
}
Test("hotkey registrar: a call that comes at the wrong moment changes nothing (registrar-states)", _HRSB_WrongMoment)

_HRSB_ReserveRefusals() {
	_HKRT_Reset()
	; [chord, callback, descriptor, the report, "" when the caller reports]
	Rows := [["Ctrl+J", 5, 0, "[ERROR] [adapters.hotkey_registrar] bind(): callback must be a function."],
		["Ctrl+J+K", _HKRT_First, 0, "[ERROR] [adapters.hotkey_registrar] bind(): refusing 'Ctrl+J+K' — "],
		["Ctrl+LShift", _HKRT_First, 0, "refusing 'Ctrl+LShift' — its key is a modifier key"],
		["Fn+A", _HKRT_First, 0, "bind(): 'Fn+A' names a modifier Windows does not expose."],
		["Ctrl+J", _HKRT_First, 5, ""], ["Ctrl+J", _HKRT_First, "", ""], ["Ctrl+J", _HKRT_First, Map(), ""]]
	Answer := ["unset"]
	Reserve(Row) {
		Answer[1] := _HotkeyRegistrarReserveOwned(Row[1], Row[2], "test", _HKRT_NativeHotkey, _HKRT_Probe, 0, Row[3])
	}
	for Index, Row in Rows {
		Answer[1] := "unset"
		Text := _INTS_LogOf(Reserve.Bind(Row))
		AssertEqual("", Answer[1], "row " . Index)
		if (Row[4] == "")
			AssertEqual("", Text, "row " . Index)
		else
			AssertContains(Text, Row[4], "row " . Index)
	}
	AssertEqual("", _HotkeyRegistrarReserveResolvedOwned("Ctrl+J", _HKRT_First, "test", 0, _HKRT_NativeHotkey,
		_HKRT_Probe), "a frozen reservation never falls back to the text of the chord")
	AssertEqual(0, HotkeyRegistrarLiveSpecs().Length)
	Assert(_HotkeyRegistrarReserveOwned("Ctrl+J", _HKRT_First, , _HKRT_NativeHotkey, _HKRT_Probe) != "")
	AssertEqual("anonymous", HotkeyRegistrarLiveSpecs()[1]["owner"])
}
Test("hotkey registrar: a refused reservation says why (registrar-states)", _HRSB_ReserveRefusals)

; Two chords one layout puts on the same key: only the frozen spec tells.
_HRSB_OneKeyTwoCharacters() {
	_HKRT_Reset()
	Resolver := _HRIDM_Resolver("vk", 0x36)
	Reserve(Chord, Spec, Owner) {
		return _HotkeyRegistrarReserveResolvedOwned(Chord, _HKRT_First, Owner,
			HotkeyRegistrarResolvedNativeDescriptor(Spec, Resolver), _HKRT_NativeHotkey, _HKRT_Probe)
	}
	Assert(Reserve("Ctrl+6", "^6", "first") != "")
	Text := _INTS_LogOf(() => AssertEqual("", Reserve("Ctrl+-", "^-", "second"), "the key has an owner"))
	AssertContains(Text, "[WARNING] [adapters.hotkey_registrar] bind(): refusing 'Ctrl+-' — owner 'first' already holds it.")
	; The text of the second chord has an owner too, which is not the one in the way.
	_HKRT_Reset()
	Assert(_HKRT_Reserve("Ctrl+-", _HKRT_First, "textual") != "")
	Assert(Reserve("Ctrl+6", "^6", "first") != "")
	Text := _INTS_LogOf(() => AssertEqual("", Reserve("Ctrl+-", "^-", "second")))
	AssertContains(Text, "owner 'first' already holds it.")
}
Test("hotkey registrar: two characters of one key have one owner (registrar-states)", _HRSB_OneKeyTwoCharacters)

_HRSB_LoggedLife() {
	global _HKRT_ThrowOnSpecs, _HKRT_ThrowOffSpecs, _HKRT_ThrowInstallSpecs, _HKRT_NativeBindings
	Handles := []
	Step(Line, Act) {
		AssertContains(_INTS_LogOf(Act), "[adapters.hotkey_registrar] " . Line)
	}
	_HKRT_Reset()
	Step("Reserved Ctrl+J → hotkey#1.", () => Handles.Push(_HKRT_Reserve("Ctrl+J", _HKRT_First)))
	Handle := Handles[1]
	_HKRT_ThrowOnSpecs["^j"] := true
	Step("activate(): native On refused 'Ctrl+J' without mutation: injected On refusal",
		() => _HotkeyRegistrarActivate(Handle, _HKRT_NativeHotkey))
	_HKRT_ThrowOnSpecs.Delete("^j")
	Step("Activated Ctrl+J (hotkey#1).", () => _HotkeyRegistrarActivate(Handle, _HKRT_NativeHotkey))
	_HKRT_ThrowOffSpecs["^j"] := true
	Step("setEnabled(): native Off refused 'Ctrl+J' without mutation: injected Off refusal",
		() => _HotkeyRegistrarSetEnabled(Handle, false, _HKRT_NativeHotkey))
	Step("unbind(): native Off refused 'Ctrl+J' without mutation: injected Off refusal",
		() => _HotkeyRegistrarRetire(Handle, _HKRT_NativeHotkey))
	_HKRT_ThrowOffSpecs.Delete("^j")
	Step("Ctrl+J enabled=false.", () => _HotkeyRegistrarSetEnabled(Handle, false, _HKRT_NativeHotkey))
	_HKRT_ThrowOnSpecs["^j"] := true
	Step("setEnabled(): native On refused 'Ctrl+J'",
		() => _HotkeyRegistrarSetEnabled(Handle, true, _HKRT_NativeHotkey))
	_HKRT_ThrowOnSpecs.Delete("^j")
	Step("Ctrl+J enabled=true.", () => _HotkeyRegistrarSetEnabled(Handle, true, _HKRT_NativeHotkey))
	Step("Released Ctrl+J (hotkey#1).", () => _HotkeyRegistrarRetire(Handle, _HKRT_NativeHotkey))
	Handle := _HKRT_Bind("Ctrl+K", _HKRT_First)
	_HotkeyRegistrarSetEnabled(Handle, false, _HKRT_NativeHotkey)
	Step("Released Ctrl+K (" . Handle . ").", () => _HotkeyRegistrarRetire(Handle, _HKRT_NativeHotkey))
	Handle := _HKRT_Reserve("Ctrl+K", _HKRT_First)
	Step("Aborted reserved Ctrl+K (" . Handle . ").", () => _HotkeyRegistrarAbort(Handle))
	_HKRT_ThrowInstallSpecs["^l"] := true
	Step("bind(): native reserve-Off refused 'Ctrl+L' without mutation: injected validation failure",
		() => _HKRT_Reserve("Ctrl+L", _HKRT_First))
	_HKRT_NativeBindings["^m"] := {callback: _HKRT_Second, enabled: true}
	Step("bind(): refusing 'Ctrl+M' — another producer already owns this process variant.",
		() => _HKRT_Reserve("Ctrl+M", _HKRT_First))
}
Test("hotkey registrar: each step of a binding's life is logged (registrar-states)", _HRSB_LoggedLife)

_HRSB_LostOwnership() {
	global _HKRT_BeforeInstallHook, _HKRT_BeforeProbeHook, _HKRT_AfterActionHook, _HKRT_BeforeActionHook
	global _HKRT_ThrowInstallSpecs, _HKRT_ThrowOnSpecs, _HKRT_ThrowOffSpecs, _HKRT_NativeBindings
	Expect(Detail, Act) {
		Raised := ""
		Text := _INTS_LogOf(Try_)
		Try_() {
			try Act.Call()
			catch as Err
				Raised := Err.Message
		}
		AssertEqual(Detail, Raised)
		AssertContains(Text, "[ERROR] [adapters.hotkey_registrar] " . Detail . ".")
	}
	_HKRT_Reset()
	_HKRT_NativeBindings["^j"] := {callback: _HKRT_First, enabled: true}
	_HKRT_BeforeProbeHook := _HKRT_CorruptClaimState
	Expect("bind(): could not roll back an occupied claim for 'Ctrl+J'", () => _HKRT_Reserve("Ctrl+J", _HKRT_First))
	_HKRT_Reset()
	_HKRT_BeforeInstallHook := _HKRT_CorruptClaimState
	_HKRT_ThrowInstallSpecs["^j"] := true
	Expect("bind(): could not roll back refused reserve-Off for 'Ctrl+J'", () => _HKRT_Reserve("Ctrl+J", _HKRT_First))
	; [whether Windows refuses the action, the action, the report]
	SwitchTo(Want) => (Handle) => _HotkeyRegistrarSetEnabled(Handle, Want, _HKRT_NativeHotkey)
	Activate := (Handle) => _HotkeyRegistrarActivate(Handle, _HKRT_NativeHotkey)
	Retire := (Handle) => _HotkeyRegistrarRetire(Handle, _HKRT_NativeHotkey)
	Rows := [[true, "reserved", Activate, "activate(): could not restore the exact pre-call state for hotkey#1"],
		[false, "reserved", Activate, "activate(): ownership changed after native On for hotkey#1"],
		[true, "active", Retire, "unbind(): could not restore the exact pre-call state for hotkey#1"],
		[false, "active", Retire, "unbind(): ownership changed after native Off for hotkey#1"],
		[true, "active", SwitchTo(false), "setEnabled(): could not restore the exact pre-call state for hotkey#1"],
		[false, "active", SwitchTo(false), "setEnabled(): ownership changed after native Off for hotkey#1"],
		[false, "disabled", SwitchTo(true), "setEnabled(): ownership changed after native On for hotkey#1"]]
	for Row in Rows {
		_HKRT_Reset()
		Handle := Row[2] == "reserved" ? _HKRT_Reserve("Ctrl+J", _HKRT_First) : _HKRT_Bind("Ctrl+J", _HKRT_First)
		if (Row[2] == "disabled")
			_HotkeyRegistrarSetEnabled(Handle, false, _HKRT_NativeHotkey)
		if Row[1] {
			_HKRT_ThrowOnSpecs["^j"] := true, _HKRT_ThrowOffSpecs["^j"] := true
			_HKRT_BeforeActionHook := _HKRT_CorruptClaimState
		} else
			_HKRT_AfterActionHook := _HKRT_CorruptClaimState
		Expect(Row[4], Row[3].Bind(Handle))
	}
}
Test("hotkey registrar: a lost ownership stops with the call and the chord (registrar-states)", _HRSB_LostOwnership)

_HRSB_Probes() {
	_HKRT_Reset()
	Failure := "treating it as occupied."
	Text := _INTS_LogOf(() => _HotkeyRegistrarNativeExists("^!+f20", , , _HRIDM_Throw))
	AssertContains(Text, "Could not select the global HotIf context for '^!+f20': injected resolver failure; " . Failure)
	Text := _INTS_LogOf(() => _HotkeyRegistrarNativeExists("^!+f20", , _HRIDM_Throw))
	AssertContains(Text, "Could not probe native variant '^!+f20': injected resolver failure; " . Failure)
	Broken := [[Hotkey, _HRIDM_Throw]]
	Text := _INTS_LogOf(() => _TSCR_With(Broken, () => AssertTrue(_HotkeyRegistrarNativeExists("^!+f20"))))
	AssertContains(Text, "Could not probe native variant '^!+f20': injected resolver failure; " . Failure)
	Text := _INTS_LogOf(() => _TSCR_With(Broken, () => AssertTrue(_HotkeyRegistrarBrokerProbe("^!+f20"))))
	AssertContains(Text, "The physical broker probe failed closed: injected resolver failure")
	Hotkey("^!+f23", (*) => 0, "Off")
	AssertEqual(false, _HotkeyRegistrarNativeExists("^!+f23", _HKRT_NativeHotkey),
		"a test's own native layer never reads the real one")
}
Test("hotkey registrar: a probe that cannot answer says occupied (registrar-states)", _HRSB_Probes)

; The global variant of a hotkey is made and asked for, whatever criterion the
; calling thread had.
_HRSB_GlobalContext() {
	try {
		HotIf((*) => false)
		_HotkeyRegistrarSelectGlobalContext()
		Hotkey("^!+f22", (*) => 0, "Off")
	} finally HotIf()
	AssertTrue(_HotkeyRegistrarNativeExists("^!+f22"))
}
Test("hotkey registrar: a hotkey is made outside the caller's criterion (registrar-states)", _HRSB_GlobalContext)

_HRSB_BrokerKeepsNativePorts() {
	global _HRLC_HotIfCalls, _HKRT_NativeBindings
	_HKRT_Reset()
	Handle := HotkeyRegistrarReservePhysicalBroker("Cmd+SC027", _HKRT_First, "broker",
		_HRLC_ScanDescriptor("#sc027"), (*) => true, _HRLC_Ports())
	Asked := []
	Explicit(Name, Action) {
		Asked.Push(Action)
		return _HKRT_NativeHotkey(Name, Action)
	}
	Selected := _HRLC_HotIfCalls["retained"]
	AssertTrue(_HotkeyRegistrarActivate(Handle, Explicit))
	AssertEqual(1, Asked.Length, "a port the caller names is used")
	AssertEqual(Selected + 1, _HRLC_HotIfCalls["retained"], "in the broker's own context")
	AssertTrue(HotkeyRegistrarSetEnabled(Handle, false), "the broker's own port is used otherwise")
	AssertFalse(_HKRT_NativeBindings["#sc027"].enabled)
	AssertEqual(true, HotkeyRegistrarSetEnabled(Handle, true))
	AssertTrue(_HKRT_NativeBindings["#sc027"].enabled)
	AssertTrue(HotkeyRegistrarUnbind(Handle))
	AssertFalse(_HKRT_NativeBindings["#sc027"].enabled)
}
Test("hotkey registrar: a broker is switched in its own context (registrar-states)", _HRSB_BrokerKeepsNativePorts)

_HRSB_RealBroker() {
	_HKRT_Reset()
	Descriptor := _HRLC_ScanDescriptor("#sc07d")
	Handle := HotkeyRegistrarReservePhysicalBroker("Cmd+SC07D", _HKRT_First, "broker", Descriptor, (*) => false)
	Assert(Handle != "", "nothing holds this key")
	AssertFalse(_HotkeyRegistrarNativeExists("#sc07d"), "the hotkey exists under its criterion only")
	Listed() {
		for Field in _HRAN_ListedLevel("#sc07d")
			if (Field = "Off")
				return "off"
		return "on"
	}
	AssertEqual("off", Listed())
	AssertTrue(_HotkeyRegistrarActivate(Handle))
	AssertEqual("on", Listed(), "it is on once activated")
	AssertTrue(HotkeyRegistrarUnbind(Handle))
	AssertEqual("off", Listed())
	; Another producer's hotkey on the same key, for every window.
	_HKRT_Reset()
	Hotkey("#sc07c", (*) => 0, "Off")
	AssertEqual("", HotkeyRegistrarReservePhysicalBroker("Cmd+SC07C", _HKRT_First, "broker",
		_HRLC_ScanDescriptor("#sc07c"), (*) => false), "a key someone holds everywhere is refused")
}
Test("hotkey registrar: a real broker lives under its own criterion (registrar-states)", _HRSB_RealBroker)

_HRSB_RealBinding() {
	_HKRT_Reset()
	Listed() {
		for Field in _HRAN_ListedLevel("^!+f14")
			if (Field = "Off")
				return "off"
		return "on"
	}
	Handle := HotkeyRegistrarBind("Ctrl+Alt+Shift+F14", _HKRT_First)
	Assert(Handle != "")
	try {
		AssertEqual("on", Listed(), "a bound chord is live")
		AssertTrue(HotkeyRegistrarSetEnabled(Handle, false))
		AssertEqual("off", Listed())
	} finally
		HotkeyRegistrarUnbind(Handle)
}
Test("hotkey registrar: a bound chord is live in Windows until it is switched off (registrar-states)", _HRSB_RealBinding)

_HRSB_PortNames() {
	_HKRT_Reset()
	Handle := ADAPTER_HOTKEY_REGISTRAR["bind"].Call("Ctrl+Alt+Shift+F13", _HKRT_First)
	Assert(Handle != "")
	AssertEqual(true, ADAPTER_HOTKEY_REGISTRAR["setEnabled"].Call(Handle, false))
	AssertEqual(true, ADAPTER_HOTKEY_REGISTRAR["unbind"].Call(Handle))
}
Test("hotkey registrar: the port gives its three methods under their names (registrar-states)", _HRSB_PortNames)
